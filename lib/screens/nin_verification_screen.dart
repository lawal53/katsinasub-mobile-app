import 'package:flutter/material.dart' hide Text;
import '../currency.dart';
import '../widgets/voucher_widgets.dart';
import '../l10n.dart';
import '../services/identity_pdf_actions.dart';
import '../widgets/pin_field.dart';
import '../services/api_service.dart';
import 'identity_history_screen.dart';
import 'receipt_screen.dart';
import '../purchase_result.dart';
import '../widgets/phone_field.dart';

class NinVerificationScreen extends StatefulWidget {
  const NinVerificationScreen({super.key});
  @override
  State<NinVerificationScreen> createState() => _NinVerificationScreenState();
}

class _NinVerificationScreenState extends State<NinVerificationScreen> {
  final _api = ApiService();
  final _ninCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  String _method = 'number';
  String _slipType = 'regular';
  bool _busy = false;
  bool _consent = false;
  bool _loaded = false;

  // as the admin set them (Admin > Settings): open slips and prices, "by phone" open or locked, failure charge
  List<Map<String, dynamic>> _slips = [
    {'key': 'regular', 'label': 'Regular Slip', 'price': 0.0},
    {'key': 'standard', 'label': 'Standard Slip', 'price': 0.0},
    {'key': 'premium', 'label': 'Premium Slip', 'price': 0.0},
  ];
  bool _phoneOn = true;
  double _phoneFail = 50;

  @override
  void initState() {
    super.initState();
    _loadInfo();
  }

  @override
  void dispose() {
    _ninCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInfo() async {
    final r = await _api.identityInfo();
    if (!mounted) return;
    if (r['success'] == true && r['nin'] is Map) {
      final n = Map<String, dynamic>.from(r['nin']);
      final list = [for (final s in (n['slips'] as List? ?? [])) Map<String, dynamic>.from(s)];
      setState(() {
        if (list.isNotEmpty) _slips = list;
        if (!_slips.any((s) => s['key'] == _slipType)) _slipType = '${_slips.first['key']}';
        _phoneOn = n['phone_on'] != false;
        _phoneFail = ((n['phone_fail_charge'] as num?) ?? 50).toDouble();
        if (!_phoneOn && _method == 'phone') _method = 'number';
        _loaded = true;
      });
    } else {
      setState(() => _loaded = true);
    }
  }

  double get _price {
    for (final s in _slips) {
      if (s['key'] == _slipType) return _priceOf(s);
    }
    return 0;
  }

  /// The price of one slip for the method the customer picked (By NIN or By Phone), as the website shows it.
  double _priceOf(Map<String, dynamic> s) {
    final v = (_method == 'phone' ? s['phone_price'] : null) ?? s['price'];
    return double.tryParse('${v ?? 0}') ?? 0;
  }

  String _slipOption(Map<String, dynamic> s) {
    final p = _priceOf(s);
    return p > 0 ? '${s['label']} - ₦${nairaAmount(p)}' : '${s['label']}';
  }

  String get _slipLabel {
    for (final s in _slips) {
      if (s['key'] == _slipType) return '${s['label']}';
    }
    return _slipType;
  }

  /// The money warning, as the admin set it, shown before anything is charged.
  String get _warning {
    final price = '₦${nairaAmount(_price)}';
    if (_method == 'phone' && _phoneFail > 0) {
      return '$price will be deducted from your wallet for a $_slipLabel NIN verification (by phone number).\n\nIf it fails, a ₦${nairaAmount(_phoneFail)} charge still applies and only the rest is refunded.';
    }
    return '$price will be deducted from your wallet for a $_slipLabel NIN verification (by NIN number).\n\nIf it fails, you get a full refund.';
  }

  Future<void> _confirmAndSubmit() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Please confirm'),
        content: Text(_warning),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Yes, verify')),
        ],
      ),
    );
    if (ok == true) await _submit();
  }

  Future<void> _submit() async {
    final slip = _slipType;
    setState(() => _busy = true);
    Map<String, dynamic> res;
    try {
      res = await _api.verifyNin(method: _method, slipType: slip, nin: _ninCtrl.text.trim(), transactionPin: _pinCtrl.text, consent: _consent);
    } catch (_) {
      // We do not know whether the request reached the server: never call that "failed".
      res = {'success': false, 'status': 'processing', 'message': 'We could not get a reply. Please check your Verification History before trying again.'};
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (!mounted) return;

    if (res['success'] == true) {
      final ref = '${res['reference']}';
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Verification Result'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('NIN: ${res['nin']}'),
              Text('Name: ${res['full_name'] ?? '-'}'),
              Text('DOB: ${res['dob'] ?? '-'}'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptScreen(reference: ref)));
              },
              child: const Text('View full details'),
            ),
            if (slip != 'information') TextButton(onPressed: () => showIdentityPdfSheet(ctx, ref, 'nin'), child: const Text('Generate PDF')),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      );
      if (mounted) Navigator.pop(context);
    } else {
      await showPurchaseResult(context, res);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('NIN Verification'), actions: [
        IconButton(
          icon: const Icon(Icons.history),
          tooltip: tr('Verification History'),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const IdentityHistoryScreen())),
        ),
      ]),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(8)),
                  child: Text(
                    _phoneOn && _phoneFail > 0
                        ? 'By Phone Number: a ₦${nairaAmount(_phoneFail)} charge still applies even if it fails (only the remainder is refunded). By NIN Number: full refund if it fails.'
                        : 'If a verification fails, you get a full refund.',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
                const SizedBox(height: 16),
                const Text('Method', style: TextStyle(fontWeight: FontWeight.bold)),
                SegmentedButton<String>(
                  segments: [
                    const ButtonSegment(value: 'number', label: Text('By NIN')),
                    if (_phoneOn) const ButtonSegment(value: 'phone', label: Text('By Phone')),
                  ],
                  selected: {_method},
                  onSelectionChanged: (s) {
                    setState(() => _method = s.first);
                    _loadInfo();
                  },
                ),
                const SizedBox(height: 12),
                const Text('Slip Type', style: TextStyle(fontWeight: FontWeight.bold)),
                DropdownButtonFormField<String>(
                  value: _slipType,
                  isExpanded: true,
                  items: [for (final s in _slips) DropdownMenuItem(value: '${s['key']}', child: Text(_slipOption(s), overflow: TextOverflow.ellipsis))],
                  onChanged: (v) => setState(() => _slipType = v!),
                ),
                const SizedBox(height: 12),
                if (_method == 'phone')
                  PhoneField(controller: _ninCtrl, labelText: 'Phone Number')
                else
                  TextField(controller: _ninCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'NIN Number (11 digits)', border: OutlineInputBorder())),
                const SizedBox(height: 12),
                PinField(controller: _pinCtrl),
                const SizedBox(height: 12),
                VoucherSummary(service: 'nin', price: _price, item: 'NIN verification'),
                const SizedBox(height: 8),
                CheckboxListTile(
                  value: _consent,
                  onChanged: (v) => setState(() => _consent = v ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('I acknowledge that I have gotten consent from the data subject to use their data for verification purposes on our platform', style: TextStyle(fontSize: 13.5, height: 1.4)),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: (_busy || !_consent) ? null : _confirmAndSubmit,
                  child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Text('Verify NIN'),
                ),
              ],
            ),
    );
  }
}
