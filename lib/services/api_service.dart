import 'dart:convert';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'api_cache.dart';
import 'lock_service.dart';

/// Every screen goes through this one class to talk to the website's
/// backend. Change [baseUrl] to your real domain before building.
///
/// This mirrors MOBILE-API-DOCS.md exactly — if you add a new
/// endpoint on the PHP side (e.g. buy-airtime.php), add one matching
/// method here.
class ApiService {
  static const String baseUrl = 'https://katsinasub.com/api/v1/mobile';

  final _storage = const FlutterSecureStorage();

  Future<String?> get _token => _storage.read(key: 'auth_token');

  Future<Map<String, String>> _authHeaders() async {
    final token = await _token;
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  // For multipart/form-data requests (file uploads) — http.MultipartRequest
  // sets its own Content-Type (with boundary) automatically, so we must NOT
  // send 'application/json' here or the server can't parse the upload.
  Future<Map<String, String>> _authHeaderOnly() async {
    final token = await _token;
    return {if (token != null) 'Authorization': 'Bearer $token'};
  }

  Future<Map<String, dynamic>> register({
    required String fullName,
    required String username,
    required String phone,
    required String email,
    required String password,
    required String confirmPassword,
    String? referralCode,
    String? deviceId,
    bool acceptTerms = false,
  }) async {
    ApiCache.clear();
    final res = await _post(
      Uri.parse('$baseUrl/register.php'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'device_id': deviceId ?? '',
        'accept_terms': acceptTerms,
        'full_name': fullName,
        'username': username,
        'phone': phone,
        'email': email,
        'password': password,
        'confirm_password': confirmPassword,
        'referral_code': referralCode ?? '',
        'device_name': 'Flutter App',
      }),
    );
    final data = jsonDecode(res.body);
    if (data['success'] == true) {
      await _storage.write(key: 'auth_token', value: data['token']);
      await LockService.instance.clearForNewSession(); // a new sign-in must set the fingerprint up again
      ApiCache.clear(); // nothing fetched before this login may be reused
    }
    return data;
  }

  Future<Map<String, dynamic>> login({
    required String loginId,
    required String password,
  }) async {
    ApiCache.clear();
    LockService.instance.resetSessionUnlock();
    final res = await _post(
      Uri.parse('$baseUrl/login.php'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'login_id': loginId,
        'password': password,
        'device_name': 'Flutter App',
      }),
    );
    final data = jsonDecode(res.body);
    if (data['success'] == true) {
      await _storage.write(key: 'auth_token', value: data['token']);
      await LockService.instance.clearForNewSession(); // a new sign-in must set the fingerprint up again
      ApiCache.clear(); // nothing fetched before this login may be reused
    }
    return data;
  }

  /// "Continue with Google": the server checks Google's token and signs in the existing account with
  /// the same email (it never creates an account).
  Future<Map<String, dynamic>> googleLogin(String idToken) async {
    ApiCache.clear();
    LockService.instance.resetSessionUnlock();
    final res = await _post(
      Uri.parse('$baseUrl/google-login.php'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'id_token': idToken, 'device_name': 'Flutter App'}),
    );
    final data = jsonDecode(res.body);
    if (data['success'] == true) {
      await _storage.write(key: 'auth_token', value: data['token']);
      await LockService.instance.clearForNewSession(); // a new sign-in must set the fingerprint up again
      ApiCache.clear(); // nothing fetched before this login may be reused
    }
    return data;
  }

  Future<void> logout({String? fcmToken}) async {
    final headers = await _authHeaders();
    try {
      await _post(Uri.parse('$baseUrl/logout.php'), headers: headers, body: jsonEncode({'fcm_token': fcmToken ?? ''}));
    } catch (_) {
      // Offline: still sign out on this phone.
    } finally {
      await _storage.delete(key: 'auth_token');
      ApiCache.clear();
      LockService.instance.resetSessionUnlock();
      await LockService.instance.clearForNewSession(); // the fingerprint leaves this phone at logout
    }
  }

  Future<bool> isLoggedIn() async => (await _token) != null;

  Future<Map<String, dynamic>> me({bool forceRefresh = false}) async {
    if (forceRefresh) {
      try {
        return await _fetchStore('me', Uri.parse('$baseUrl/me.php'));
      } catch (_) {
        final c = peekMe(); // offline: keep showing what we have
        return c ?? {'success': false, 'message': 'No connection.'};
      }
    }
    return _getCached('me', Uri.parse('$baseUrl/me.php'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  /// Used only by the app-lock screen to check a typed PIN, without
  /// placing any order. Same PIN as the website's transaction PIN.
  Future<Map<String, dynamic>> verifyPin(String transactionPin) async {
    final res = await _post(
      Uri.parse('$baseUrl/verify-pin.php'),
      headers: await _authHeaders(),
      body: jsonEncode({'transaction_pin': transactionPin}),
    );
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> receipt(String reference) async {
    final key = 'receipt:$reference';
    final hit = ApiCache.peek(key);
    if (hit is Map) return Map<String, dynamic>.from(hit);
    final res = await http.get(
      Uri.parse('$baseUrl/receipt.php?ref=${Uri.encodeQueryComponent(reference)}'),
      headers: await _authHeaders(),
    ).timeout(const Duration(seconds: 25));
    final j = jsonDecode(res.body);
    // Only a finished receipt can be kept; a pending one may still change.
    if (j is Map && j['success'] == true && ['successful', 'failed', 'refunded', 'approved', 'rejected'].contains('${j['status']}')) {
      ApiCache.put(key, j);
    }
    return j;
  }

  Future<Map<String, dynamic>> walletSummary({
    int page = 1, String category = 'all', String q = '', String status = 'all', String direction = '', String from = '', String to = '',
  }) async {
    final uri = Uri.parse('$baseUrl/wallet-summary.php').replace(queryParameters: {
      'page': '$page', 'category': category, 'q': q, 'status': status,
      if (direction.isNotEmpty) 'direction': direction,
      if (from.isNotEmpty) 'from': from,
      if (to.isNotEmpty) 'to': to,
    });
    final isDefault = page == 1 && category == 'all' && q.isEmpty && status == 'all' && direction.isEmpty && from.isEmpty && to.isEmpty;
    if (isDefault) return _getCached('history:default', uri, ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
    final res = await http.get(uri, headers: await _authHeaders());
    return jsonDecode(res.body);
  }

  /// The statement (CSV text) for the same filters as the History screen; null if it failed.
  Future<String?> walletStatementCsv({
    String category = 'all', String q = '', String status = 'all', String direction = '', String from = '', String to = '',
  }) async {
    final uri = Uri.parse('$baseUrl/wallet-statement.php').replace(queryParameters: {
      'category': category, 'q': q, 'status': status,
      if (direction.isNotEmpty) 'direction': direction,
      if (from.isNotEmpty) 'from': from,
      if (to.isNotEmpty) 'to': to,
    });
    final res = await http.get(uri, headers: await _authHeaders()).timeout(const Duration(seconds: 60));
    return res.statusCode == 200 ? res.body : null;
  }

  /// The same statement as data (customer, period, totals, rows) so the app can build a PDF; null if it failed.
  Future<Map<String, dynamic>?> walletStatementData({
    String category = 'all', String q = '', String status = 'all', String direction = '', String from = '', String to = '',
  }) async {
    final uri = Uri.parse('$baseUrl/wallet-statement.php').replace(queryParameters: {
      'format': 'json', 'category': category, 'q': q, 'status': status,
      if (direction.isNotEmpty) 'direction': direction,
      if (from.isNotEmpty) 'from': from,
      if (to.isNotEmpty) 'to': to,
    });
    final res = await http.get(uri, headers: await _authHeaders()).timeout(const Duration(seconds: 60));
    if (res.statusCode != 200) return null;
    final d = jsonDecode(res.body);
    return (d is Map && d['success'] == true) ? Map<String, dynamic>.from(d) : null;
  }

  /// The verification result as a PDF, asked from the provider by the server at this moment. null if it could not be fetched.
  Future<Uint8List?> identitySlipPdf(String reference) async {
    try {
      final res = await http.get(Uri.parse('$baseUrl/identity-slip.php?ref=${Uri.encodeQueryComponent(reference)}'), headers: await _authHeaders()).timeout(const Duration(seconds: 60));
      if (res.statusCode == 200 && (res.headers['content-type'] ?? '').contains('application/pdf')) return res.bodyBytes;
    } catch (_) {}
    return null;
  }

  // ---------- support tickets ----------
  Future<Map<String, dynamic>> supportTickets() async {
    final res = await http.get(Uri.parse('$baseUrl/tickets.php'), headers: await _authHeaders()).timeout(const Duration(seconds: 30));
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> supportTicket(int id) async {
    final res = await http.get(Uri.parse('$baseUrl/tickets.php?id=$id'), headers: await _authHeaders()).timeout(const Duration(seconds: 30));
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> _ticketPost(Map<String, dynamic> body) async {
    try {
      final res = await http.post(Uri.parse('$baseUrl/tickets.php'), headers: await _authHeaders(), body: jsonEncode(body)).timeout(const Duration(seconds: 30));
      return jsonDecode(res.body);
    } catch (_) {
      return {'success': false, 'message': 'Could not reach the server. Please check your connection.'};
    }
  }

  /// $attachment: a screenshot or PDF the customer picked, same as Live Chat — sent as multipart/form-data when present.
  Future<Map<String, dynamic>> createSupportTicket({required String category, required String subject, required String message, String reference = '', File? attachment}) =>
      _ticketPostMaybeFile({'action': 'create', 'category': category, 'subject': subject, 'message': message, 'reference': reference}, attachment);
  Future<Map<String, dynamic>> replySupportTicket(int id, String message, {File? attachment}) =>
      _ticketPostMaybeFile({'action': 'reply', 'id': '$id', 'message': message}, attachment);

  Future<Map<String, dynamic>> _ticketPostMaybeFile(Map<String, String> fields, File? attachment) async {
    if (attachment == null) return _ticketPost(fields);
    try {
      final request = http.MultipartRequest('POST', Uri.parse('$baseUrl/tickets.php'));
      request.headers.addAll(await _authHeaderOnly());
      request.fields.addAll(fields);
      request.files.add(await http.MultipartFile.fromPath('attachment', attachment.path));
      final streamed = await request.send();
      final body = await streamed.stream.bytesToString();
      return jsonDecode(body);
    } catch (_) {
      return {'success': false, 'message': 'Could not reach the server. Please check your connection.'};
    }
  }
  Future<Map<String, dynamic>> closeSupportTicket(int id) => _ticketPost({'action': 'close', 'id': id});

  Future<Map<String, dynamic>> dataPlans() async {
    return _getCached('dataplans', Uri.parse('$baseUrl/data-plans.php'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  Future<Map<String, dynamic>> networks() async {
    return _getCached('networks', Uri.parse('$baseUrl/networks.php'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  Future<Map<String, dynamic>> buyData({
    required int planId,
    required String phone,
    required String transactionPin,
    bool confirmedMismatch = false,
    int? voucherId,
  }) => _guard(() => _rawBuyData(planId: planId, phone: phone, transactionPin: transactionPin, confirmedMismatch: confirmedMismatch, voucherId: voucherId));

  Future<Map<String, dynamic>> _rawBuyData({
    required int planId,
    required String phone,
    required String transactionPin,
    bool confirmedMismatch = false,
    int? voucherId,
  }) async {
    final res = await _post(
      Uri.parse('$baseUrl/buy-data.php'),
      headers: await _authHeaders(),
      body: jsonEncode({
        'plan_id': planId,
        'phone': phone,
        'transaction_pin': transactionPin,
        'confirmed_mismatch': confirmedMismatch,
        if (voucherId != null) 'voucher_id': voucherId,
      }),
    );
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> buyAirtime({
    required String network,
    required String phone,
    required double amount,
    required String transactionPin,
    bool confirmedMismatch = false,
    int? voucherId,
  }) => _guard(() => _rawBuyAirtime(network: network, phone: phone, amount: amount, transactionPin: transactionPin, confirmedMismatch: confirmedMismatch, voucherId: voucherId));

  Future<Map<String, dynamic>> _rawBuyAirtime({
    required String network,
    required String phone,
    required double amount,
    required String transactionPin,
    bool confirmedMismatch = false,
    int? voucherId,
  }) async {
    final res = await _post(
      Uri.parse('$baseUrl/buy-airtime.php'),
      headers: await _authHeaders(),
      body: jsonEncode({
        'network': network,
        'phone': phone,
        'amount': amount,
        'transaction_pin': transactionPin,
        'confirmed_mismatch': confirmedMismatch,
        if (voucherId != null) 'voucher_id': voucherId,
      }),
    );
    return jsonDecode(res.body);
  }

  // ---- Cable TV (two-step: verify, then pay) ----

  Future<Map<String, dynamic>> cablePlans() async {
    return _getCached('cableplans', Uri.parse('$baseUrl/cable-plans.php'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  Future<Map<String, dynamic>> verifyCable({required int planId, required String smartcard}) async {
    final res = await _post(
      Uri.parse('$baseUrl/verify-cable.php'),
      headers: await _authHeaders(),
      body: jsonEncode({'plan_id': planId, 'smartcard': smartcard}),
    );
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> buyCable({
    required int planId,
    required String smartcard,
    required String phone,
    required String transactionPin,
  }) => _guard(() => _rawBuyCable(planId: planId, smartcard: smartcard, phone: phone, transactionPin: transactionPin));

  Future<Map<String, dynamic>> _rawBuyCable({
    required int planId,
    required String smartcard,
    required String phone,
    required String transactionPin,
  }) async {
    final res = await _post(
      Uri.parse('$baseUrl/buy-cable.php'),
      headers: await _authHeaders(),
      body: jsonEncode({
        'plan_id': planId,
        'smartcard': smartcard,
        'phone': phone,
        'transaction_pin': transactionPin,
      }),
    );
    return jsonDecode(res.body);
  }

  // ---- Electricity (two-step: verify, then pay) ----

  Future<Map<String, dynamic>> electricityDiscos() async {
    return _getCached('discos', Uri.parse('$baseUrl/electricity-discos.php'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  Future<Map<String, dynamic>> verifyElectricity({
    required String disco,
    required String meterType,
    required String meterNumber,
  }) async {
    final res = await _post(
      Uri.parse('$baseUrl/verify-electricity.php'),
      headers: await _authHeaders(),
      body: jsonEncode({'disco': disco, 'meter_type': meterType, 'meter_number': meterNumber}),
    );
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> buyElectricity({
    required String disco,
    required String meterType,
    required String meterNumber,
    required String phone,
    required double amount,
    required String transactionPin,
  }) => _guard(() => _rawBuyElectricity(disco: disco, meterType: meterType, meterNumber: meterNumber, phone: phone, amount: amount, transactionPin: transactionPin));

  Future<Map<String, dynamic>> _rawBuyElectricity({
    required String disco,
    required String meterType,
    required String meterNumber,
    required String phone,
    required double amount,
    required String transactionPin,
  }) async {
    final res = await _post(
      Uri.parse('$baseUrl/buy-electricity.php'),
      headers: await _authHeaders(),
      body: jsonEncode({
        'disco': disco,
        'meter_type': meterType,
        'meter_number': meterNumber,
        'phone': phone,
        'amount': amount,
        'transaction_pin': transactionPin,
      }),
    );
    return jsonDecode(res.body);
  }

  // ---- Exam Pins ----
  Future<Map<String, dynamic>> examPlans() async {
    return _getCached('examplans', Uri.parse('$baseUrl/exam-plans.php'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  Future<Map<String, dynamic>> buyExamPin({required String exam, required int quantity, required String phone, required String transactionPin}) => _guard(() => _rawBuyExamPin(exam: exam, quantity: quantity, phone: phone, transactionPin: transactionPin));

  Future<Map<String, dynamic>> _rawBuyExamPin({required String exam, required int quantity, required String phone, required String transactionPin}) async {
    final res = await _post(Uri.parse('$baseUrl/buy-exam-pin.php'), headers: await _authHeaders(),
        body: jsonEncode({'exam': exam, 'quantity': quantity, 'phone': phone, 'transaction_pin': transactionPin}));
    return jsonDecode(res.body);
  }

  // ---- Bulk Buy ----
  Future<Map<String, dynamic>> _bulkGet(String query) async {
    try {
      final res = await http.get(Uri.parse('$baseUrl/bulk-buy.php$query'), headers: await _authHeaders()).timeout(const Duration(seconds: 30));
      return Map<String, dynamic>.from(jsonDecode(res.body));
    } catch (_) {
      return {'success': false, 'message': 'Could not reach the server. Please check your connection.'};
    }
  }

  Future<Map<String, dynamic>> bulkBuyOptions() => _bulkGet('');
  Future<Map<String, dynamic>> bulkBuyOrder(String reference) => _bulkGet('?ref=${Uri.encodeQueryComponent(reference)}');

  /// `unknown: true` means we do not know whether the server took the order: retry with the SAME request id.
  Future<Map<String, dynamic>> bulkBuy(Map<String, dynamic> body) async {
    try {
      final res = await _post(Uri.parse('$baseUrl/bulk-buy.php'), headers: await _authHeaders(), body: jsonEncode(body)).timeout(const Duration(seconds: 60));
      return Map<String, dynamic>.from(jsonDecode(res.body));
    } catch (_) {
      return {'success': false, 'unknown': true, 'message': 'We could not confirm your order. Check your Transaction History before trying again.'};
    }
  }

  // ---- The Guide robot (works without login; explains how the platform works) ----
  Future<Map<String, dynamic>> guide(String message, String lang) async {
    final res = await http.post(Uri.parse('$baseUrl/guide.php'), headers: {'Content-Type': 'application/json'}, body: jsonEncode({'message': message, 'lang': lang}));
    return jsonDecode(res.body);
  }

  // ---- Phone numbers used before (suggestions while typing in Data / Airtime) ----
  Future<Map<String, dynamic>> phoneHistory() async {
    final res = await http.get(Uri.parse('$baseUrl/phone-history.php'), headers: await _authHeaders());
    return jsonDecode(res.body);
  }

  Future<void> hidePhoneHistory({String? phone, bool all = false}) async {
    await http.post(Uri.parse('$baseUrl/phone-history.php'), headers: await _authHeaders(),
        body: jsonEncode(all ? {'action': 'hide_all'} : {'action': 'hide', 'phone': phone}));
  }

  // ---- Restricted reward vouchers (discount on Data / Airtime under the admin's rules) ----
  Future<Map<String, dynamic>> vouchers() async {
    final res = await http.get(Uri.parse('$baseUrl/vouchers.php'), headers: await _authHeaders());
    return jsonDecode(res.body);
  }

  /// Order summary BEFORE paying. Without [voucherId] it returns the rewards that work for this purchase.
  /// (Plain http.post on purpose: a quote must not refresh every cached screen the way a purchase does.)
  Future<Map<String, dynamic>> voucherQuote({required String service, int? planId, String? network, double? amount, double? price, int? voucherId}) async {
    final res = await http.post(Uri.parse('$baseUrl/vouchers.php'), headers: await _authHeaders(),
        body: jsonEncode({'service': service, if (planId != null) 'plan_id': planId, if (network != null) 'network': network, if (amount != null) 'amount': amount, if (price != null) 'price': price, if (voucherId != null) 'voucher_id': voucherId}));
    return jsonDecode(res.body);
  }

  // ---- Account level (Level 0 / 1 / 2) and BVN verification ----
  Future<Map<String, dynamic>> kycStatus() async {
    final res = await http.get(Uri.parse('$baseUrl/verify-identity.php'), headers: await _authHeaders());
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> verifyBvnKyc({required String bvn, required String dob, required String phone, required bool consent}) async {
    final res = await _post(Uri.parse('$baseUrl/verify-identity.php'), headers: await _authHeaders(),
        body: jsonEncode({'bvn': bvn, 'dob': dob, 'phone': phone, 'consent': consent}));
    return jsonDecode(res.body);
  }

  // ---- Transfer To KATSINASUB User ----
  Future<Map<String, dynamic>> transfer({required String identifier, required double amount, required String transactionPin}) async {
    final res = await _post(Uri.parse('$baseUrl/transfer.php'), headers: await _authHeaders(),
        body: jsonEncode({'identifier': identifier, 'amount': amount, 'transaction_pin': transactionPin}));
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> transferHistory() async {
    return _getCached('transfer_history', Uri.parse('$baseUrl/transfer-history.php'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  Future<Map<String, dynamic>> lookupTransferRecipient(String query) async {
    final res = await http.get(Uri.parse('$baseUrl/lookup-transfer-recipient.php?q=${Uri.encodeComponent(query)}'), headers: await _authHeaders());
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> transferLimitRequests() async {
    return _getCached('transfer_limit_req', Uri.parse('$baseUrl/transfer-limit-request.php'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  Future<Map<String, dynamic>> requestTransferLimit({required double requestedLimit, String reason = ''}) async {
    final res = await _post(Uri.parse('$baseUrl/transfer-limit-request.php'), headers: await _authHeaders(),
        body: jsonEncode({'requested_limit': requestedLimit, 'reason': reason}));
    return jsonDecode(res.body);
  }

  // ---- Bulk SMS ----
  Future<Map<String, dynamic>> bulkSmsInfo() async {
    return _getCached('bulksms', Uri.parse('$baseUrl/buy-bulk-sms.php'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  Future<Map<String, dynamic>> buyBulkSms({String? senderId, required String message, required String recipients, required String transactionPin}) => _guard(() => _rawBuyBulkSms(senderId: senderId, message: message, recipients: recipients, transactionPin: transactionPin));

  Future<Map<String, dynamic>> _rawBuyBulkSms({String? senderId, required String message, required String recipients, required String transactionPin}) async {
    final res = await _post(Uri.parse('$baseUrl/buy-bulk-sms.php'), headers: await _authHeaders(),
        body: jsonEncode({'sender_id': senderId ?? '', 'message': message, 'recipients': recipients, 'transaction_pin': transactionPin}));
    return jsonDecode(res.body);
  }

  // ---- NIN / BVN Verification ----
  Future<Map<String, dynamic>> verifyNin({required String method, required String slipType, required String nin, required String transactionPin, bool consent = false}) async {
    final res = await _post(Uri.parse('$baseUrl/verify-nin.php'), headers: await _authHeaders(),
        body: jsonEncode({'method': method, 'slip_type': slipType, 'nin': nin, 'transaction_pin': transactionPin, 'consent': consent}));
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> verifyBvn({required String bvn, required String transactionPin, String slipType = 'standard', bool consent = false}) async {
    final res = await _post(Uri.parse('$baseUrl/verify-bvn.php'), headers: await _authHeaders(),
        body: jsonEncode({'bvn': bvn, 'slip_type': slipType, 'transaction_pin': transactionPin, 'consent': consent}));
    return jsonDecode(res.body);
  }

  /// Prices, open slips and the failed-verification charges, as the admin set them (for the confirm pop-up).
  Future<Map<String, dynamic>> identityInfo() async {
    try {
      final res = await http.get(Uri.parse('$baseUrl/identity-info.php'), headers: await _authHeaders()).timeout(const Duration(seconds: 30));
      return jsonDecode(res.body);
    } catch (_) {
      return {'success': false};
    }
  }

  // ---- Services the admin created (Admin > Custom Services) ----
  Future<Map<String, dynamic>> customServices() async {
    return _getCached('cs:list', Uri.parse('$baseUrl/custom-services.php'));
  }

  Future<Map<String, dynamic>> customService(String slug) async {
    return _getCached('cs:$slug', Uri.parse('$baseUrl/custom-services.php?slug=${Uri.encodeQueryComponent(slug)}'));
  }

  Future<Map<String, dynamic>> orderCustomService(Map<String, dynamic> body) async {
    try {
      final res = await _post(Uri.parse('$baseUrl/custom-service-order.php'), headers: await _authHeaders(), body: jsonEncode(body));
      return jsonDecode(res.body);
    } catch (_) {
      return {'success': false, 'status': 'processing', 'message': 'Could not reach the server. Check your connection; your order may still have been placed, so check My Orders before trying again.'};
    }
  }

  Future<Map<String, dynamic>> customServiceOrders() async {
    try {
      final res = await http.get(Uri.parse('$baseUrl/custom-service-orders.php'), headers: await _authHeaders()).timeout(const Duration(seconds: 30));
      return jsonDecode(res.body);
    } catch (_) {
      return {'success': false};
    }
  }

  // ---- Recharge / Data Card Printing ----
  Future<Map<String, dynamic>> cardPlans({required String cardType}) async {
    return _getCached('cardplans:$cardType', Uri.parse('$baseUrl/card-plans.php?type=$cardType'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  /// Always fresh (never cached): used to keep the recharge card stock on screen up to date while the page is open.
  Future<Map<String, dynamic>> cardPlansLive({required String cardType}) async {
    final res = await http.get(Uri.parse('$baseUrl/card-plans.php?type=$cardType'), headers: await _authHeaders());
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> buyCard({required String cardType, required int planId, required int quantity, required String transactionPin}) => _guard(() => _rawBuyCard(cardType: cardType, planId: planId, quantity: quantity, transactionPin: transactionPin));

  Future<Map<String, dynamic>> _rawBuyCard({required String cardType, required int planId, required int quantity, required String transactionPin}) async {
    final res = await _post(Uri.parse('$baseUrl/buy-card.php'), headers: await _authHeaders(),
        body: jsonEncode({'card_type': cardType, 'plan_id': planId, 'quantity': quantity, 'transaction_pin': transactionPin}));
    return jsonDecode(res.body);
  }

  // ---- Airtime to Cash ----
  Future<Map<String, dynamic>> airtimeToCash() async {
    return _getCached('a2c', Uri.parse('$baseUrl/airtime-to-cash.php'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  Future<Map<String, dynamic>> submitAirtimeToCash({required String network, required double amountSent, required String senderPhone}) async {
    final res = await _post(Uri.parse('$baseUrl/airtime-to-cash.php'), headers: await _authHeaders(),
        body: jsonEncode({'network': network, 'amount_sent': amountSent, 'sender_phone': senderPhone}));
    return jsonDecode(res.body);
  }

  // ---- Bonus Transfer ----
  Future<Map<String, dynamic>> bonusTransfer({required double amount}) async {
    final res = await _post(Uri.parse('$baseUrl/bonus-transfer.php'), headers: await _authHeaders(), body: jsonEncode({'amount': amount}));
    return jsonDecode(res.body);
  }

  // ---- Account Settings ----
  Future<Map<String, dynamic>> changePassword({required String currentPassword, required String newPassword, required String confirmPassword}) async {
    final res = await _post(Uri.parse('$baseUrl/account-settings.php'), headers: await _authHeaders(),
        body: jsonEncode({'form': 'password', 'current_password': currentPassword, 'new_password': newPassword, 'confirm_password': confirmPassword}));
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> changePin({required String newPin, required String confirmPin}) async {
    final res = await _post(Uri.parse('$baseUrl/account-settings.php'), headers: await _authHeaders(),
        body: jsonEncode({'form': 'pin', 'new_pin': newPin, 'confirm_pin': confirmPin}));
    return jsonDecode(res.body);
  }

  // ---- Delete account (admin approves or rejects) ----
  Future<Map<String, dynamic>> deleteAccountStatus() async {
    final res = await http.get(Uri.parse('$baseUrl/delete-account.php'), headers: await _authHeaders());
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> requestAccountDeletion({required String reason}) async {
    final res = await _post(Uri.parse('$baseUrl/delete-account.php'), headers: await _authHeaders(), body: jsonEncode({'reason': reason}));
    return jsonDecode(res.body);
  }

  // ---- Referral ----
  Future<Map<String, dynamic>> referral() async {
    return _getCached('referral', Uri.parse('$baseUrl/referral.php'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  // ---- Notifications ----
  Future<Map<String, dynamic>> notifications() async {
    // ?peek=1: reading in the background must not mark the notifications as read (that would hide the bell badge).
    return _getCached('notifications', Uri.parse('$baseUrl/notifications.php?peek=1'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  /// Called when the customer opens the notifications screen: marks them read on the server,
  /// then refreshes the bell badge.
  Future<void> markNotificationsRead() async {
    try {
      await http.get(Uri.parse('$baseUrl/notifications.php'), headers: await _authHeaders()).timeout(const Duration(seconds: 12));
      await me(forceRefresh: true);
    } catch (_) {}
    ApiCache.notifyChanged();
  }

  // ---- Fund Wallet ----
  Future<Map<String, dynamic>> fundWalletInfo() async {
    return _getCached('fundinfo', Uri.parse('$baseUrl/fund-wallet.php'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  // kycType ('bvn' | 'nin') and kycNumber are only sent after the server
  // has answered kyc_required — i.e. the provider asked for the customer's ID.
  Future<Map<String, dynamic>> createVirtualAccount({String? kycType, String? kycNumber}) async {
    final res = await _post(Uri.parse('$baseUrl/fund-wallet.php'), headers: await _authHeaders(),
        body: jsonEncode({
          'action': 'create_virtual_account',
          if (kycNumber != null) 'kyc_type': kycType,
          if (kycNumber != null) 'kyc_number': kycNumber,
        }));
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> createVirtualAccountBillstack({String? kycType, String? kycNumber}) async {
    final res = await _post(Uri.parse('$baseUrl/fund-wallet.php'), headers: await _authHeaders(),
        body: jsonEncode({
          'action': 'create_virtual_account_billstack',
          if (kycNumber != null) 'kyc_type': kycType,
          if (kycNumber != null) 'kyc_number': kycNumber,
        }));
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> fundWalletInit({required String method, required double amount}) async {
    final res = await _post(Uri.parse('$baseUrl/fund-wallet-init.php'), headers: await _authHeaders(),
        body: jsonEncode({'method': method, 'amount': amount}));
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> verifyTransaction({required String reference}) async {
    final res = await http.get(Uri.parse('$baseUrl/verify-transaction.php?reference=$reference'), headers: await _authHeaders());
    return jsonDecode(res.body);
  }

  // ---- Forgot / Reset Password (no auth token yet) ----
  Future<Map<String, dynamic>> forgotPassword({required String email}) async {
    final res = await _post(Uri.parse('$baseUrl/forgot-password.php'),
        headers: {'Content-Type': 'application/json'}, body: jsonEncode({'email': email}));
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> resetPassword({required String email, required String code, required String password, required String confirmPassword}) async {
    final res = await _post(Uri.parse('$baseUrl/reset-password.php'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email, 'code': code, 'password': password, 'confirm_password': confirmPassword}));
    return jsonDecode(res.body);
  }

  // ---- Live Chat ----
  Future<Map<String, dynamic>> fetchChat() async {
    final res = await http.get(Uri.parse('$baseUrl/chat.php'), headers: await _authHeaders());
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> sendChatMessage(String message, {File? attachment}) async {
    if (attachment == null) {
      final res = await _post(Uri.parse('$baseUrl/chat.php'), headers: await _authHeaders(), body: jsonEncode({'message': message}));
      return jsonDecode(res.body);
    }
    // A photo/screenshot/PDF was picked — send as multipart/form-data,
    // exactly like the website's chat-api.php expects.
    final request = http.MultipartRequest('POST', Uri.parse('$baseUrl/chat.php'));
    request.headers.addAll(await _authHeaderOnly());
    request.fields['message'] = message;
    request.files.add(await http.MultipartFile.fromPath('attachment', attachment.path));
    final streamed = await request.send();
    final body = await streamed.stream.bytesToString();
    return jsonDecode(body);
  }

  // ---- NIN/BVN Verification History ----
  Future<Map<String, dynamic>> identityHistory() async {
    final res = await http.get(Uri.parse('$baseUrl/identity-history.php'), headers: await _authHeaders());
    return jsonDecode(res.body);
  }

  // ---- Email / Phone Verification ----
  Future<Map<String, dynamic>> sendEmailVerification() async {
    final res = await _post(Uri.parse('$baseUrl/verify-email.php'), headers: await _authHeaders(), body: jsonEncode({'action': 'send'}));
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> confirmEmailVerification(String code) async {
    final res = await _post(Uri.parse('$baseUrl/verify-email.php'), headers: await _authHeaders(), body: jsonEncode({'action': 'verify', 'code': code}));
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> sendPhoneVerification() async {
    final res = await _post(Uri.parse('$baseUrl/verify-phone.php'), headers: await _authHeaders(), body: jsonEncode({'action': 'send'}));
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> confirmPhoneVerification(String code) async {
    final res = await _post(Uri.parse('$baseUrl/verify-phone.php'), headers: await _authHeaders(), body: jsonEncode({'action': 'verify', 'code': code}));
    return jsonDecode(res.body);
  }

  // ---- Push Notifications ----
  Future<Map<String, dynamic>> registerDevice({required String fcmToken, required String platform}) async {
    final res = await _post(Uri.parse('$baseUrl/register-device.php'), headers: await _authHeaders(),
        body: jsonEncode({'fcm_token': fcmToken, 'platform': platform}));
    return jsonDecode(res.body);
  }

  // ---- Support ----
  Future<Map<String, dynamic>> supportInfo() async {
    return _getCached('support', Uri.parse('$baseUrl/support-info.php'), ttl: const Duration(seconds: 30), soft: const Duration(seconds: 15));
  }

  // ---------------------------------------------------------------------
  // Purchases: if the connection drops while the server is still working,
  // the customer must NOT be told a vague "could not reach the server".
  // We ask the server for the newest order of the last minutes and show
  // exactly the response that Transaction History / the receipt shows.
  // ---------------------------------------------------------------------
  Future<Map<String, dynamic>> _guard(Future<Map<String, dynamic>> Function() call) async {
    final started = DateTime.now();
    try {
      return await call().timeout(const Duration(seconds: 120));
    } catch (_) {
      return _recoverAfterCutOff(DateTime.now().difference(started).inSeconds + 15);
    }
  }

  Future<Map<String, dynamic>> _recoverAfterCutOff(int seconds) async {
    for (var i = 0; i < 3; i++) {
      try {
        await Future.delayed(Duration(seconds: i == 0 ? 2 : 4));
        final res = await http
            .get(Uri.parse('$baseUrl/latest-transaction.php?seconds=$seconds'), headers: await _authHeaders())
            .timeout(const Duration(seconds: 12));
        final j = jsonDecode(res.body);
        if (j is Map && j['found'] == true) {
          final st = '${j['status']}';
          final msg = '${j['message'] ?? ''}';
          if (st == 'successful') return {'success': true, 'status': 'successful', 'message': msg, 'reference': j['reference']};
          if (st == 'failed') return {'success': false, 'status': 'failed', 'message': msg, 'reference': j['reference']};
          if (i == 2) return {'success': true, 'status': 'processing', 'message': msg.isNotEmpty ? msg : 'Your order is being processed.', 'reference': j['reference']};
          continue;
        }
      } catch (_) {}
    }
    return {
      'success': false,
      'message': 'We could not confirm the result because of a weak connection. Please open Transaction History to check it before trying again. If nothing appears there, you were not charged.',
    };
  }

  // ---- Rewards & programmes ----
  Future<Map<String, dynamic>> rewards() async {
    return _getCached('rewards', Uri.parse('$baseUrl/rewards.php'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  Future<Map<String, dynamic>> claimReward(int id) async {
    final res = await _post(Uri.parse('$baseUrl/rewards.php'), headers: await _authHeaders(), body: jsonEncode({'action': 'claim', 'reward_id': id}));
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> redeemReward({required int id, required String phone, String network = '', required String pin, bool confirmMismatch = false}) async {
    final res = await _post(Uri.parse('$baseUrl/rewards.php'),
        headers: await _authHeaders(),
        body: jsonEncode({'action': 'redeem', 'reward_id': id, 'phone': phone, 'network': network, 'pin': pin, 'confirm_mismatch': confirmMismatch}));
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> programs() async {
    return _getCached('programs', Uri.parse('$baseUrl/programs.php'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  Future<Map<String, dynamic>> programDetail(int id) async {
    return _getCached('program_detail:$id', Uri.parse('$baseUrl/programs.php?id=$id'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
  }

  Future<Map<String, dynamic>> joinProgram(int id) async {
    final res = await _post(Uri.parse('$baseUrl/programs.php'), headers: await _authHeaders(), body: jsonEncode({'action': 'join', 'program_id': id}));
    return jsonDecode(res.body);
  }

  // ---- Change email (old email first, then the new one) ----
  Future<Map<String, dynamic>> emailChangeState() async {
    final res = await http.get(Uri.parse('$baseUrl/email-change.php'), headers: await _authHeaders());
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> emailChange(String action, {String? code, String? email}) async {
    final res = await _post(Uri.parse('$baseUrl/email-change.php'),
        headers: await _authHeaders(), body: jsonEncode({'action': action, if (code != null) 'code': code, if (email != null) 'email': email}));
    return jsonDecode(res.body);
  }

  // ---- Saved beneficiaries ----
  Future<List<dynamic>> beneficiaries(String type) async {
    final j = await _getCached('ben:$type', Uri.parse('$baseUrl/beneficiaries.php?type=$type'), ttl: const Duration(seconds: 25), soft: const Duration(seconds: 15));
    return (j['success'] == true) ? (j['beneficiaries'] as List<dynamic>? ?? []) : [];
  }

  Future<Map<String, dynamic>> addBeneficiary({required String type, required String value, String name = ''}) async {
    final res = await _post(Uri.parse('$baseUrl/beneficiaries.php'),
        headers: await _authHeaders(), body: jsonEncode({'action': 'add', 'type': type, 'value': value, 'name': name}));
    return jsonDecode(res.body);
  }

  Future<Map<String, dynamic>> deleteBeneficiary(int id) async {
    final res = await _post(Uri.parse('$baseUrl/beneficiaries.php'),
        headers: await _authHeaders(), body: jsonEncode({'action': 'delete', 'id': id}));
    return jsonDecode(res.body);
  }

  // ---------------------------------------------------------------------
  // Speed: answers that need no provider are kept, shown at once, and refreshed quietly.
  // ---------------------------------------------------------------------
  /// The reward voucher the customer ticked on a purchase screen (see VoucherSummary). It is sent with the next
  /// cable / electricity / exam-pin / bulk-SMS / card / NIN / BVN purchase. The SERVER re-checks every rule of the
  /// voucher, so a wrong or stale value can only cause a refusal, never a discount the admin did not allow.
  static final ValueNotifier<int?> pendingVoucher = ValueNotifier<int?>(null);
  static const _voucherEndpoints = ['buy-cable.php', 'buy-electricity.php', 'buy-exam-pin.php', 'buy-bulk-sms.php', 'buy-card.php', 'verify-nin.php', 'verify-bvn.php'];

  Future<http.Response> _post(Uri uri, {Map<String, String>? headers, Object? body, Encoding? encoding}) async {
    final isVoucherPurchase = _voucherEndpoints.any((e) => uri.path.endsWith(e));
    if (isVoucherPurchase && pendingVoucher.value != null && body is String) {
      try {
        final m = jsonDecode(body);
        if (m is Map && m['voucher_id'] == null) { m['voucher_id'] = pendingVoucher.value; body = jsonEncode(m); }
      } catch (_) {}
    }
    final r = await http.post(uri, headers: headers, body: body, encoding: encoding);
    if (isVoucherPurchase) pendingVoucher.value = null; // a voucher is single use: forget it after every purchase attempt
    // Anything that may have changed because of this request is dropped from the cache.
    // Saved copies are kept (so pages still open instantly) and re-fetched quietly; screens redraw
    // when the new data lands.
    final path = uri.path;
    if (path.endsWith('login.php') || path.endsWith('register.php') || path.endsWith('logout.php')) return r;
    const affected = ['me', 'history', 'notifications', 'rewards', 'programs', 'program_detail', 'fundinfo', 'ben:', 'referral', 'transfer_', 'a2c', 'bulksms', 'cs:'];
    for (final e in _uris.entries.toList()) {
      if (affected.any((p) => e.key.startsWith(p))) {
        _fetchStore(e.key, e.value, notify: true).then((_) {}, onError: (_) {});
      }
    }
    return r;
  }

  // Where each cached page comes from, so a full refresh can re-ask for every page the customer used.
  static final Map<String, Uri> _uris = {};
  // The same page asked twice at the same moment is fetched once.
  static final Map<String, Future<Map<String, dynamic>>> _inflight = {};
  static bool _dirty = false; // set when any fetch brought in different data

  Future<Map<String, dynamic>> _fetchStore(String key, Uri uri, {bool notify = false}) {
    _uris[key] = uri;
    // Keyed by login "generation" too, so a request that began before a login/logout is never reused.
    final k = '${ApiCache.epoch}|$key';
    final running = _inflight[k];
    if (running != null) return running;
    // NOTE: the callback must NOT return a value. `() => _inflight.remove(k)` returned this very
    // future, so it waited for itself and never finished (pages stuck on loading).
    final f = _fetchStoreNow(key, uri, notify: notify).whenComplete(() { _inflight.remove(k); });
    _inflight[k] = f;
    return f;
  }

  Future<Map<String, dynamic>> _fetchStoreNow(String key, Uri uri, {required bool notify}) async {
    final epochAtStart = ApiCache.epoch;
    final res = await http.get(uri, headers: await _authHeaders()).timeout(const Duration(seconds: 12));
    final j = jsonDecode(res.body);
    // Only keep the answer if nobody logged in or out while it was on its way.
    if (j is Map && j['success'] == true && epochAtStart == ApiCache.epoch) {
      final changed = ApiCache.put(key, j);
      if (changed) _dirty = true;
      if (changed && notify) ApiCache.notifyChanged();
    }
    // A service the admin has since locked or removed must not keep opening from the saved copy.
    if (j is Map && j['success'] != true && key.startsWith('cs:') && (res.statusCode == 404 || res.statusCode == 503)) {
      ApiCache.invalidate([key]);
    }
    return Map<String, dynamic>.from(j as Map);
  }

  // WhatsApp-style: if anything is saved for a page it is returned AT ONCE, whatever its age. If it is
  // older than a few seconds, a quiet refresh runs in the background and screens that listen to
  // ApiCache.refreshTick redraw when something changed. Only a page that has never been opened
  // has to wait for the server, and even then it never throws (it returns success:false), so a
  // screen can never be left spinning forever.
  Future<Map<String, dynamic>> _getCached(String key, Uri uri, {Duration ttl = const Duration(seconds: 25), Duration soft = const Duration(seconds: 15)}) async {
    final hit = ApiCache.peek(key);
    final age = ApiCache.age(key);
    if (hit is Map && age != null) {
      if (age > const Duration(seconds: 5)) {
        _fetchStore(key, uri, notify: true).then((_) {}, onError: (_) {});
      }
      return Map<String, dynamic>.from(hit);
    }
    try {
      return await _fetchStore(key, uri);
    } catch (_) {
      return {'success': false, 'message': 'No connection. Pull down to try again.'};
    }
  }

  Map<String, dynamic>? peekKey(String key) { final c = ApiCache.peek(key); return c is Map ? Map<String, dynamic>.from(c) : null; }
  Map<String, dynamic>? peekMe() { final c = ApiCache.peek('me'); return c is Map ? Map<String, dynamic>.from(c) : null; }
  Map<String, dynamic>? peekNotifications() { final c = ApiCache.peek('notifications'); return c is Map ? Map<String, dynamic>.from(c) : null; }
  Map<String, dynamic>? peekHistory() { final c = ApiCache.peek('history:default'); return c is Map ? Map<String, dynamic>.from(c) : null; }

  /// Called when the app opens (and after login): fetches the pages a customer is likely to open
  /// next, all at the same time, so each of them opens instantly.
  Future<bool> hasSession() async {
    final t = await _token;
    return t != null && t.isNotEmpty;
  }

  static Future<bool>? _refreshing;
  static DateTime? lastFullRefresh;

  /// Refreshes the app's data now. `full` (pull-to-refresh, coming back to the app) re-asks for every
  /// page that has been used; the 60-second background refresh (`full: false`) only re-asks for what
  /// changes fast. Saved data is never thrown away or marked old, so nothing ever waits on this.
  Future<bool> refreshAll({bool full = true}) {
    final running = _refreshing;
    if (running != null) return running;
    final f = _refreshNow(full).whenComplete(() { _refreshing = null; });
    _refreshing = f;
    return f;
  }

  static const _hotKeys = ['me', 'history:default', 'notifications', 'rewards', 'dataplans', 'networks'];

  /// Returns true when fresh data arrived. It waits at most 5 seconds; slower answers still land
  /// in the background and the screens redraw when they do.
  Future<bool> _refreshNow(bool full) async {
    if (!await hasSession()) return false;
    final epochAtStart = ApiCache.epoch;
    if (full && _uris.isEmpty) {
      try { await warmUp().timeout(const Duration(seconds: 5)); } catch (_) {}
    }
    final jobs = <String, Uri>{
      for (final e in _uris.entries) if (full || _hotKeys.contains(e.key)) e.key: e.value,
    };
    if (jobs.isEmpty) return false;
    _dirty = false;
    var gotFresh = false;
    final all = Future.wait(jobs.entries.map((e) => _fetchStore(e.key, e.value).then<void>((r) {
          if (r['success'] == true) gotFresh = true;
        }, onError: (_) {})));
    try { await all.timeout(const Duration(seconds: 5)); } catch (_) {}
    lastFullRefresh = DateTime.now();
    if (_dirty && epochAtStart == ApiCache.epoch) ApiCache.notifyChanged();
    return gotFresh;
  }

  Future<void> warmUp() async {
    final jobs = <Future<dynamic>>[
      me(), walletSummary(), notifications(), rewards(), programs(), transferHistory(), transferLimitRequests(), referral(), supportInfo(), fundWalletInfo(),
      networks(), dataPlans(), customServices(), customService('smile'), customService('alpha'), customService('kirani'), cablePlans(), electricityDiscos(), examPlans(), bulkSmsInfo(),
      cardPlans(cardType: 'recharge'), cardPlans(cardType: 'data'), airtimeToCash(), beneficiaries('phone'), beneficiaries('transfer'),
    ];
    await Future.wait(jobs.map((f) => f.then<void>((_) {}, onError: (_) {})));
  }
}
