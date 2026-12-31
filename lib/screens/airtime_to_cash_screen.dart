import 'package:flutter/material.dart' hide Text;
import '../widgets/voucher_widgets.dart';
import '../l10n.dart';
import '../currency.dart';
import '../services/api_service.dart';
import 'receipt_screen.dart' show statusColor, statusLabel;
import 'support_menu.dart';
import '../widgets/phone_field.dart';
import 'verify_contact_screen.dart';
import 'identity_verification_screen.dart';
import '../widgets/history_list.dart';

/// Airtime-to-Cash — same per-network discount, destination number and
/// live "you'll receive ₦X" hint as the website, plus the same request
/// history with status and admin notes.
class AirtimeToCashScreen extends StatefulWidget {
  const AirtimeToCashScreen({super.key});
  @override
  State<AirtimeToCashScreen> createState() => _AirtimeToCashScreenState();
}

class _AirtimeToCashScreenState extends State<AirtimeToCashScreen> {
  final _api = ApiService();
  final _amountCtrl = TextEditingController();
  final _senderPhoneCtrl = TextEditingController();

  Map<String, dynamic>? _data;
  String? _network;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
    _amountCtrl.addListener(() => setState(() {}));
  }

  Future<void> _load() async {
    final res = await _api.airtimeToCash();
    if (!mounted) return;
    setState(() {
      _data = res;
      final nets = res['success'] == true ? (res['networks'] as List) : [];
      _network = nets.isNotEmpty ? nets.first as String : null;
    });
  }

  // 'email' / 'identity' when the account is below Level 2 (the server checks this too), otherwise null.
  String? get _kycRequired {
    final v = _data?['kyc_required'];
    return v == null ? null : '$v';
  }

  Widget _kycBanner() {
    final needEmail = _kycRequired == 'email';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(color: const Color(0xFFFDECEC), borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(needEmail
              ? 'To use Airtime to Cash you need a Level 2 account. Verify your email first, then verify your identity with your BVN.'
              : 'To use Airtime to Cash you need a Level 2 account. Verify your identity with your BVN.', style: const TextStyle(color: Color(0xFFB3261E))),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => needEmail ? const VerifyContactScreen(type: 'email') : const IdentityVerificationScreen()));
              await _api.me();
              _load();
            },
            child: Text(needEmail ? 'Verify email' : 'Verify BVN'),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic>? get _networkCfg {
    final detail = (_data?['networks_detail'] as List<dynamic>?) ?? [];
    for (final n in detail) {
      if (n['network'] == _network) return Map<String, dynamic>.from(n);
    }
    return null;
  }

  double get _discountPercent => (_networkCfg?['discount_percent'] as num?)?.toDouble() ?? 0;
  String get _destination => '${_networkCfg?['destination_number'] ?? '-'}';

  double get _payout {
    final amt = parseAmount(_amountCtrl.text);
    return amt > 0 ? amt * (1 - _discountPercent / 100) : 0;
  }

  Future<void> _submit() async {
    setState(() => _busy = true);
    Map<String, dynamic> res;
    try {
      res = await _api.submitAirtimeToCash(
        network: _network!,
        amountSent: parseAmount(_amountCtrl.text),
        senderPhone: _senderPhoneCtrl.text.trim(),
      );
    } catch (e) {
      res = {'success': false, 'message': 'Could not reach the server. Please check your connection.'};
    }
    setState(() => _busy = false);
    if (!mounted) return;
    final needsSupport = res['success'] == true && res['contact_support'] == true;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(res['success'] == true ? Icons.hourglass_top : Icons.error, color: res['success'] == true ? Colors.orange : Colors.red, size: 44),
        title: Text(res['success'] == true ? 'Request Received' : 'Failed'),
        content: Text('${res['message'] ?? ''}'),
        actions: [
          if (needsSupport)
            FilledButton(
              onPressed: () { Navigator.pop(ctx); showSupportMenu(context); },
              child: const Text('Contact Support'),
            )
          else
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
    if (res['success'] == true) {
      _amountCtrl.clear();
      _senderPhoneCtrl.clear();
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_data == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (_data!['success'] != true) {
      return Scaffold(appBar: AppBar(title: const Text('Airtime to Cash')), body: Center(child: Text('${_data!['message'] ?? 'Could not load.'}')));
    }
    final networks = (_data!['networks'] as List).cast<String>();
    final requests = _data!['requests'] as List<dynamic>;

    if (networks.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Airtime to Cash')),
        body: const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Airtime to Cash is not available right now.'))),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Airtime to Cash')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_kycRequired != null) _kycBanner(),
          const Text('Convert Airtime to Cash', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          const Text('Send airtime to the number shown below and get paid to your wallet, minus the network\'s discount.', style: TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 16),
          const Text('Network', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: networks.map<Widget>((n) => ChoiceChip(
                  label: Text(n),
                  selected: _network == n,
                  onSelected: (_) => setState(() => _network = n),
                )).toList(),
          ),
          const SizedBox(height: 12),
          if (_network != null)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.4), borderRadius: BorderRadius.circular(10)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Discount: ${_discountPercent.toStringAsFixed(0)}%', style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  const Text('After you submit, contact support to confirm your request — they\'ll then send you the number to send the airtime to.', style: TextStyle(fontSize: 12.5)),
                ],
              ),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _amountCtrl,
            inputFormatters: [ThousandsInputFormatter()],
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tr("Amount You'll Send (₦)"), border: const OutlineInputBorder()),
          ),
          if (_amountCtrl.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text("You'll receive: ₦${nairaAmount(_payout)}", style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600)),
            ),
          const SizedBox(height: 12),
          PhoneField(controller: _senderPhoneCtrl, labelText: tr("Number You'll Send From"), hintText: '08012345678'),
          if (_network != null && parseAmount(_amountCtrl.text) > 0) ...[
            const SizedBox(height: 14),
            OrderSummaryCard(
              item: '$_network Airtime to Cash',
              priceLabel: 'Airtime you send',
              price: parseAmount(_amountCtrl.text),
              extra: [
                if (_discountPercent > 0) ['Conversion deduction', '${_discountPercent.toStringAsFixed(_discountPercent % 1 == 0 ? 0 : 1)}%'],
              ],
              payLabel: "You'll receive in wallet",
              toPay: _payout,
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy || _network == null || _kycRequired != null ? null : _submit,
            child: _busy ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Submit Request'),
          ),
          const SizedBox(height: 24),
          const Text('Previous Requests', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (requests.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Text('No requests yet.')),
          HistoryList(items: requests, builder: (r) {
            final status = '${r['status']}';
            final displayLabel = status == 'awaiting_airtime' ? 'Send Airtime Now' : (status == 'pending' ? 'Contact Support' : statusLabel(status));
            return Card(
              child: ListTile(
                title: Text('${r['network']} — ₦${nairaAmount(r['amount_sent'])}'),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Payout: ₦${nairaAmount(r['payout_amount'])} • Sent to: ${r['send_to_number'] ?? '-'}', style: const TextStyle(fontSize: 12)),
                    Text('${r['created_at']}', style: const TextStyle(fontSize: 11, color: Colors.black45)),
                    if (r['admin_note'] != null && '${r['admin_note']}'.isNotEmpty)
                      Text('${r['admin_note']}', style: const TextStyle(fontSize: 11, fontStyle: FontStyle.italic)),
                  ],
                ),
                isThreeLine: true,
                trailing: status == 'pending'
                    ? TextButton(onPressed: () => showSupportMenu(context), child: const Text('Contact Support', style: TextStyle(fontSize: 11.5)))
                    : Text(displayLabel, style: TextStyle(fontWeight: FontWeight.bold, color: statusColor(status), fontSize: 12)),
              ),
            );
          }),
        ],
      ),
    );
  }
}
