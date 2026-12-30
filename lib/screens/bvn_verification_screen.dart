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

class BvnVerificationScreen extends StatefulWidget {
  const BvnVerificationScreen({super.key});
  @override
  State<BvnVerificationScreen> createState() => _BvnVerificationScreenState();
}

class _BvnVerificationScreenState extends State<BvnVerificationScreen> {
  final _api = ApiService();
  final _bvnCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  bool _busy = false;
  bool _consent = false;
  bool _loaded = false;
  double _price = 100;
  String _slipType = 'standard';
  List<Map<String, dynamic>> _slips = [
    {'key': 'standard', 'label': 'Standard Slip', 'price': 100},
  ];
  double _failCharge = 0;

  @override
  void initState() {
    super.initState();
    _loadInfo();
  }

  @override
  void dispose() {
    _bvnCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInfo() async {
    final r = await _api.identityInfo();
    if (!mounted) return;
    setState(() {
      if (r['success'] == true && r['bvn'] is Map) {
        final list = [for (final x in (r['bvn']['slips'] as List? ?? [])) Map<String, dynamic>.from(x)];
        if (list.isNotEmpty) _slips = list;
        if (!_slips.any((x) => x['key'] == _slipType)) _slipType = '${_slips.first['key']}';
        _price = ((r['bvn']['price'] as num?) ?? 100).toDouble();
        _failCharge = ((r['bvn']['fail_charge'] as num?) ?? 0).toDouble();
      }
      _loaded = true;
    });
  }

  double get _slipPrice {
    for (final x in _slips) {
      if (x['key'] == _slipType) return ((x['price'] as num?) ?? _price).toDouble();
    }
    return _price;
  }

  String get _slipLabel {
    for (final x in _slips) {
      if (x['key'] == _slipType) return '${x['label']}';
    }
    return _slipType;
  }

  /// The money warning, as the admin set it, shown before anything is charged.
  String get _warning {
    final head = '₦${nairaAmount(_slipPrice)} will be deducted from your wallet for a $_slipLabel BVN verification.';
    return _failCharge > 0
        ? '$head\n\nIf it fails, a ₦${nairaAmount(_failCharge)} charge still applies and only the rest is refunded.'
        : '$head\n\nIf it fails, you get a full refund.';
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
    setState(() => _busy = true);
    Map<String, dynamic> res;
    try {
      res = await _api.verifyBvn(bvn: _bvnCtrl.text.trim(), transactionPin: _pinCtrl.text, slipType: _slipType, consent: _consent);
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
            children: [Text('BVN: ${res['bvn']}'), Text('Name: ${res['full_name'] ?? '-'}'), Text('DOB: ${res['dob'] ?? '-'}')],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptScreen(reference: ref)));
              },
              child: const Text('View full details'),
            ),
            TextButton(onPressed: () => showIdentityPdfSheet(ctx, ref, 'bvn'), child: const Text('Generate PDF')),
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
      appBar: AppBar(title: const Text('BVN Verification'), actions: [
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
                    _failCharge > 0
                        ? 'BVN verification is by BVN number only. If it fails, a ₦${nairaAmount(_failCharge)} charge still applies and only the rest is refunded.'
                        : 'BVN verification is by BVN number only. If it fails, you get a full refund.',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(controller: _bvnCtrl, keyboardType: TextInputType.number, maxLength: 11, decoration: const InputDecoration(labelText: 'BVN Number (11 digits)', border: OutlineInputBorder())),
                const SizedBox(height: 12),
                const Text('Slip Type', style: TextStyle(fontWeight: FontWeight.bold)),
                DropdownButtonFormField<String>(
                  value: _slipType,
                  isExpanded: true,
                  items: [for (final x in _slips) DropdownMenuItem(value: '${x['key']}', child: Text('${x['label']}', overflow: TextOverflow.ellipsis))],
                  onChanged: (v) => setState(() => _slipType = v!),
                ),
                const SizedBox(height: 12),
                PinField(controller: _pinCtrl),
                const SizedBox(height: 12),
                VoucherSummary(service: 'bvn', price: _slipPrice, item: 'BVN verification'),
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
                  child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Text('Verify BVN'),
                ),
              ],
            ),
    );
  }
}
