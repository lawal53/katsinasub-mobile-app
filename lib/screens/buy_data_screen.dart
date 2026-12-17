import 'package:flutter/material.dart' hide Text;
import '../l10n.dart';
import '../currency.dart';
import '../purchase_result.dart';
import '../widgets/pin_field.dart';
import '../widgets/service_picker.dart';
import '../services/api_service.dart';
import '../widgets/phone_field.dart';
import '../widgets/beneficiary_picker.dart';
import '../widgets/voucher_widgets.dart';
import '../widgets/phone_suggestions.dart';

/// Buy Data — step by step, same as the website: pick a network, then a
/// plan type (SME, Gifting, ...), then a plan, and only then the phone
/// number, PIN and Buy button appear.
class BuyDataScreen extends StatefulWidget {
  /// Set by "Buy again" on a receipt: the phone number to fill in.
  final String? initialPhone;
  /// Set when opened from a reward voucher: only the networks/plans that voucher works for are shown.
  final Map<String, dynamic>? voucher;
  const BuyDataScreen({super.key, this.initialPhone, this.voucher});
  @override
  State<BuyDataScreen> createState() => _BuyDataScreenState();
}

class _BuyDataScreenState extends State<BuyDataScreen> {
  final _api = ApiService();
  final _phoneCtrl = TextEditingController();
  final _saveBen = ValueNotifier<bool>(false);
  final _benName = TextEditingController();
  final _pinCtrl = TextEditingController();
  List<dynamic> _plans = [];
  bool _loading = true;
  bool _busy = false;
  String? _network;
  String? _type;
  Map<String, dynamic>? _plan;

  // Reward voucher support: the server re-checks every rule when the purchase is made.
  Map<String, dynamic>? _voucher;
  List<dynamic> _eligible = [];
  Map<String, dynamic>? _summary;
  String? _quoteError;

  @override
  void initState() {
    super.initState();
    _voucher = widget.voucher;
    if ((widget.initialPhone ?? '').isNotEmpty) _phoneCtrl.text = widget.initialPhone!;
    _load();
  }

  bool _allowed(dynamic p) {
    final v = _voucher;
    if (v == null) return true;
    final nets = ((v['networks'] as List?) ?? []).map((e) => '$e'.toUpperCase()).toList();
    if (nets.isNotEmpty && !nets.contains('${p['network']}'.toUpperCase())) return false;
    final ids = ((v['plan_ids'] as List?) ?? []).map((e) => (e as num).toInt()).toList();
    if (ids.isNotEmpty && !ids.contains((p['id'] as num).toInt())) return false;
    final min = (v['min_purchase'] as num?)?.toDouble() ?? 0;
    if (min > 0 && ((p['price'] as num?)?.toDouble() ?? 0) < min) return false;
    return true;
  }

  List<dynamic> get _scoped => _voucher == null ? _plans : _plans.where(_allowed).toList();

  Future<void> _refreshQuote() async {
    final plan = _plan;
    if (plan == null) return;
    setState(() { _quoteError = null; });
    try {
      final res = await _api.voucherQuote(service: 'data', planId: (plan['id'] as num).toInt(), voucherId: _voucher == null ? null : (_voucher!['id'] as num).toInt());
      if (!mounted || _plan?['id'] != plan['id']) return;
      setState(() {
        _eligible = (res['eligible'] as List?) ?? [];
        if (res['success'] == true && res['summary'] is Map) {
          _summary = Map<String, dynamic>.from(res['summary']);
        } else {
          _summary = null;
          if (_voucher != null) _quoteError = '${res['message'] ?? 'This reward cannot be used for this plan.'}';
        }
      });
    } catch (_) {}
  }

  void _selectPlan(dynamic p) {
    setState(() { _plan = Map<String, dynamic>.from(p); _summary = null; _quoteError = null; });
    _refreshQuote();
  }

  void _pickVoucher(int? id) {
    setState(() {
      _voucher = id == null ? null : Map<String, dynamic>.from(_eligible.firstWhere((v) => (v['id'] as num).toInt() == id));
      _summary = null;
    });
    _refreshQuote();
  }

  Future<void> _load() async {
    final res = await _api.dataPlans();
    if (!mounted) return;
    setState(() {
      _plans = res['success'] == true ? res['data_plans'] : [];
      _loading = false;
    });
    // Opened from a reward: if it is for ONE network, start on that network.
    if (_voucher != null && _networks.length == 1) _pickNetwork(_networks.first);
  }

  List<String> get _networks {
    final seen = <String>[];
    for (final p in _scoped) {
      final n = '${p['network']}';
      if (!seen.contains(n)) seen.add(n);
    }
    return seen;
  }

  List<String> get _types {
    final seen = <String>[];
    for (final p in _scoped) {
      if ('${p['network']}' != _network) continue;
      final t = '${p['type']}';
      if (!seen.contains(t)) seen.add(t);
    }
    return seen;
  }

  // A network with only one plan type ("General") skips the type step.
  bool get _skipTypeStep {
    final t = _types;
    return t.length == 1 && t.first == 'General';
  }

  List<dynamic> get _visiblePlans =>
      _scoped.where((p) => '${p['network']}' == _network && '${p['type']}' == _type).toList();

  void _pickNetwork(String n) {
    setState(() {
      _network = n;
      _plan = null;
      _summary = null;
      _type = _skipTypeStep ? 'General' : null;
    });
  }

  Future<void> _buy({bool confirmedMismatch = false}) async {
    final plan = _plan;
    if (plan == null) return;
    setState(() => _busy = true);
    Map<String, dynamic> res;
    try {
      res = await _api.buyData(
        planId: plan['id'],
        phone: _phoneCtrl.text.trim(),
        transactionPin: _pinCtrl.text,
        confirmedMismatch: confirmedMismatch,
        voucherId: _summary != null && _voucher != null ? (_voucher!['id'] as num).toInt() : null,
      );
    } catch (e) {
      res = {'success': false, 'message': 'Could not reach the server. Please check your connection.'};
    }
    if (!mounted) return;
    setState(() => _busy = false);

    // The server replies with confirm_required=true when the phone number
    // looks like it belongs to a different network than the one selected
    // (e.g. a ported number) — same as the website: show the warning and let
    // the customer confirm to continue, or cancel and change the network.
    if (res['confirm_required'] == true) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 44),
          title: const Text('Network mismatch'),
          content: Text('${res['message'] ?? ''}', textAlign: TextAlign.center),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text("Yes, it's $_network")),
          ],
        ),
      );
      if (confirm == true && mounted) await _buy(confirmedMismatch: true);
      return;
    }

    if (res['success'] == true && _saveBen.value) saveBeneficiary(type: 'phone', value: _phoneCtrl.text, name: _benName.text.trim());
    await showPurchaseResult(context, res);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Buy Data')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _scoped.isEmpty
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_voucher != null ? 'No data plan matches this reward right now.' : 'No plans have been set up yet. Ask the admin to add some.', textAlign: TextAlign.center)))
              : ListView(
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
                    ServiceGrid(names: _networks, selected: _network, onPick: _pickNetwork),
                    if (_network != null && !_skipTypeStep) ...[
                      const SizedBox(height: 22),
                      const StepLabel('Plan Type'),
                      TypeChips(items: _types, selected: _type, onPick: (t) => setState(() { _type = t; _plan = null; })),
                    ],
                    if (_network != null && _type != null) ...[
                      const SizedBox(height: 22),
                      const StepLabel('Select Data Plan'),
                      for (final p in _visiblePlans)
                        PlanCard(
                          title: '${p['plan_name']} ${p['validity']}',
                          price: '₦${nairaAmount(p['price'])}',
                          selected: _plan != null && _plan!['id'] == p['id'],
                          onTap: () => _selectPlan(p),
                        ),
                    ],
                    if (_plan != null) ...[
                      const SizedBox(height: 14),
                      PhoneField(controller: _phoneCtrl, labelText: tr('Phone Number'), hintText: tr('08012345678')),
          PhoneSuggestions(controller: _phoneCtrl),
                      BeneficiaryPicker(type: 'phone', controller: _phoneCtrl, saveFlag: _saveBen, nameCtrl: _benName),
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
                        item: '${_plan!['network']} ${_plan!['plan_name']} ${_plan!['validity'] ?? ''}'.trim(),
                        price: ((_summary?['price'] ?? _plan!['price']) as num).toDouble(),
                        discount: ((_summary?['discount'] ?? 0) as num).toDouble(),
                        method: _summary?['method'] as String?,
                        toPay: ((_summary?['to_pay'] ?? _plan!['price']) as num).toDouble(),
                      ),
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: _busy ? null : _buy,
                        child: _busy
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('Buy Data'),
                      ),
                    ],
                  ],
                ),
    );
  }
}
