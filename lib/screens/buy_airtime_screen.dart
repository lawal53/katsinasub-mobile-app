import 'package:flutter/material.dart' hide Text;
import '../l10n.dart';
import '../currency.dart';
import '../widgets/pin_field.dart';
import '../widgets/service_picker.dart';
import '../purchase_result.dart';
import '../services/api_service.dart';
import '../widgets/phone_field.dart';
import '../widgets/beneficiary_picker.dart';
import '../widgets/voucher_widgets.dart';
import '../widgets/phone_suggestions.dart';
import 'dart:async';

class BuyAirtimeScreen extends StatefulWidget {
  /// Set by "Buy again" on a receipt: the phone number to fill in.
  final String? initialPhone;
  /// Set when opened from a reward voucher.
  final Map<String, dynamic>? voucher;
  const BuyAirtimeScreen({super.key, this.initialPhone, this.voucher});
  @override
  State<BuyAirtimeScreen> createState() => _BuyAirtimeScreenState();
}

class _BuyAirtimeScreenState extends State<BuyAirtimeScreen> {
  final _api = ApiService();
  final _phoneCtrl = TextEditingController();
  final _saveBen = ValueNotifier<bool>(false);
  final _benName = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();

  List<dynamic> _networks = [];
  String? _selectedNetwork;
  double _minAmount = 50;
  double _maxAmount = 0; // 0 = no maximum
  bool _loading = true;
  bool _submitting = false;

  // Reward voucher support (the server re-checks every rule when the purchase is made).
  Map<String, dynamic>? _voucher;
  List<dynamic> _eligible = [];
  Map<String, dynamic>? _summary;
  String? _quoteError;
  Timer? _quoteTimer;

  @override
  void initState() {
    super.initState();
    _voucher = widget.voucher;
    if ((widget.initialPhone ?? '').isNotEmpty) _phoneCtrl.text = widget.initialPhone!;
    _load();
    _amountCtrl.addListener(() { setState(() {}); _scheduleQuote(); });
  }

  @override
  void dispose() {
    _quoteTimer?.cancel();
    super.dispose();
  }

  void _scheduleQuote() {
    _quoteTimer?.cancel();
    _summary = null;
    if (_selectedNetwork == null || !_amountInRange) { _eligible = []; return; }
    _quoteTimer = Timer(const Duration(milliseconds: 500), _refreshQuote);
  }

  Future<void> _refreshQuote() async {
    final net = _selectedNetwork;
    if (net == null || !_amountInRange) return;
    final face = parseAmount(_amountCtrl.text);
    try {
      final res = await _api.voucherQuote(service: 'airtime', network: net, amount: face, voucherId: _voucher == null ? null : (_voucher!['id'] as num).toInt());
      if (!mounted || net != _selectedNetwork || face != parseAmount(_amountCtrl.text)) return;
      setState(() {
        _quoteError = null;
        _eligible = (res['eligible'] as List?) ?? [];
        if (res['success'] == true && res['summary'] is Map) {
          _summary = Map<String, dynamic>.from(res['summary']);
        } else {
          _summary = null;
          if (_voucher != null) _quoteError = '${res['message'] ?? 'This reward cannot be used for this purchase.'}';
        }
      });
    } catch (_) {}
  }

  void _pickVoucher(int? id) {
    setState(() {
      _voucher = id == null ? null : Map<String, dynamic>.from(_eligible.firstWhere((v) => (v['id'] as num).toInt() == id));
      _summary = null;
    });
    _refreshQuote();
  }

  Future<void> _load() async {
    final res = await _api.networks();
    setState(() {
      _networks = res['success'] == true ? res['networks'] : [];
      // Opened from a reward for ONE network: start on that network.
      final vn = ((_voucher?['networks'] as List?) ?? []);
      if (vn.length == 1 && _networks.any((n) => '${n['name']}'.toUpperCase() == '${vn.first}'.toUpperCase())) {
        _selectedNetwork = _networks.firstWhere((n) => '${n['name']}'.toUpperCase() == '${vn.first}'.toUpperCase())['name'];
      }
      if (res['success'] == true) {
        _minAmount = (res['min_amount'] as num?)?.toDouble() ?? 50;
        _maxAmount = (res['max_amount'] as num?)?.toDouble() ?? 0;
      }
      _loading = false;
    });
  }

  double get _ratePer100 {
    final n = _networks.firstWhere((n) => n['name'] == _selectedNetwork, orElse: () => null);
    return n == null ? 100.0 : (n['rate_per_100'] as num).toDouble();
  }

  bool get _amountInRange {
    final face = parseAmount(_amountCtrl.text);
    if (face < _minAmount) return false;
    if (_maxAmount > 0 && face > _maxAmount) return false;
    return true;
  }

  double get _charge {
    final face = parseAmount(_amountCtrl.text);
    return (face * _ratePer100 / 100);
  }

  Future<void> _submit({bool confirmedMismatch = false}) async {
    setState(() => _submitting = true);
    final res = await _api.buyAirtime(
      network: _selectedNetwork!,
      phone: _phoneCtrl.text.trim(),
      amount: parseAmount(_amountCtrl.text),
      transactionPin: _pinCtrl.text,
      confirmedMismatch: confirmedMismatch,
      voucherId: _summary != null && _voucher != null ? (_voucher!['id'] as num).toInt() : null,
    );
    setState(() => _submitting = false);
    if (!mounted) return;

    // The API replies with confirm_required=true when the phone number's
    // detected network doesn't match what was selected (e.g. a ported
    // number). Show a confirm dialog and, if accepted, resend with
    // confirmedMismatch: true — same behaviour as the website.
    if (res['confirm_required'] == true) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Network mismatch'),
          content: Text(res['message'] ?? ''),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Yes, it\'s correct')),
          ],
        ),
      );
      if (confirm == true) {
        await _submit(confirmedMismatch: true);
      }
      return;
    }

    if (res['success'] == true && _saveBen.value) saveBeneficiary(type: 'phone', value: _phoneCtrl.text, name: _benName.text.trim());
    await showPurchaseResult(context, res);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    return Scaffold(
      appBar: AppBar(title: const Text('Buy Airtime')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_voucher != null)
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.tertiaryContainer.withOpacity(0.4), borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                const Icon(Icons.card_giftcard, size: 20),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Using reward: ${_voucher!['title']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text('${_voucher!['rules']}', style: const TextStyle(fontSize: 11.5, color: Colors.black54)),
                ])),
                if (widget.voucher == null) IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => _pickVoucher(null)),
              ]),
            ),
          const StepLabel('Select Network'),
          ServiceGrid(
            names: _networks.map<String>((n) => '${n['name']}').toList(),
            selected: _selectedNetwork,
            onPick: (n) { setState(() { _selectedNetwork = n; }); _scheduleQuote(); },
          ),
          if (_selectedNetwork != null) ...[
          const SizedBox(height: 22),
          PhoneField(controller: _phoneCtrl, labelText: tr('Phone Number'), hintText: tr('08012345678')),
          PhoneSuggestions(controller: _phoneCtrl),
          BeneficiaryPicker(type: 'phone', controller: _phoneCtrl, saveFlag: _saveBen, nameCtrl: _benName),
          const SizedBox(height: 12),
          TextField(
            controller: _amountCtrl,
            inputFormatters: [ThousandsInputFormatter()],
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: tr('Airtime Amount (₦)'),
              helperText: 'Min ₦${_minAmount.toStringAsFixed(0)}' + (_maxAmount > 0 ? ' — Max ₦${_maxAmount.toStringAsFixed(0)}' : ''),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          PinField(controller: _pinCtrl),
          const SizedBox(height: 16),
          if (widget.voucher == null)
            VoucherPicker(eligible: _eligible, selectedId: _summary != null && _voucher != null ? (_voucher!['id'] as num).toInt() : null, onChanged: _pickVoucher),
          if (_quoteError != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFFDECEC), borderRadius: BorderRadius.circular(12)),
              child: Text(_quoteError!, style: const TextStyle(color: Color(0xFFB3261E), fontSize: 13)),
            ),
          OrderSummaryCard(
            item: '$_selectedNetwork airtime ₦${nairaAmount(parseAmount(_amountCtrl.text))}',
            price: ((_summary?['price'] ?? _charge) as num).toDouble(),
            discount: ((_summary?['discount'] ?? 0) as num).toDouble(),
            method: _summary?['method'] as String?,
            toPay: ((_summary?['to_pay'] ?? _charge) as num).toDouble(),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _submitting || _selectedNetwork == null || !_amountInRange ? null : () => _submit(),
            child: _submitting ? const CircularProgressIndicator() : const Text('Buy Airtime'),
          ),
          ],
        ],
      ),
    );
  }
}
