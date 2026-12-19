import 'dart:async';
import 'package:flutter/material.dart' hide Text;
import '../widgets/voucher_widgets.dart';
import '../l10n.dart';
import '../currency.dart';
import '../widgets/pin_field.dart';
import '../widgets/service_picker.dart';
import '../purchase_result.dart';
import '../services/api_service.dart';

class CardPrintingScreen extends StatefulWidget {
  final String cardType; // 'recharge' or 'data'
  const CardPrintingScreen({super.key, required this.cardType});

  @override
  State<CardPrintingScreen> createState() => _CardPrintingScreenState();
}

class _CardPrintingScreenState extends State<CardPrintingScreen> {
  final _api = ApiService();
  final _qtyCtrl = TextEditingController(text: '1');
  final _pinCtrl = TextEditingController();

  List<dynamic> _plans = [];
  Map<String, dynamic>? _selectedPlan;
  String? _network;
  bool _loading = true;
  bool _busy = false;

  Timer? _poll;
  static const int _maxPerOrder = 5;   // a customer can buy 1 to 5 recharge cards in one order

  @override
  void initState() {
    super.initState();
    _load();
    // Recharge cards: refresh the REAL stock in the background every 5 seconds, so the customer never sees stock that is already sold.
    if (widget.cardType == 'recharge') _poll = Timer.periodic(const Duration(seconds: 5), (_) => _refreshStock());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _qtyCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshStock() async {
    if (!mounted || _busy || _loading) return;
    try {
      final res = await _api.cardPlansLive(cardType: widget.cardType);
      if (!mounted || res['success'] != true) return;
      final fresh = List<dynamic>.from(res['card_plans'] as List);
      setState(() {
        _plans = fresh;
        final cur = _selectedPlan;
        if (cur != null) {
          final match = fresh.where((p) => p['id'] == cur['id']).toList();
          if (match.isNotEmpty) {
            _selectedPlan = Map<String, dynamic>.from(match.first);
            if (((_selectedPlan!['in_stock'] ?? 0) as num) <= 0) {
              final alt = fresh.where((p) => p['network'] == _selectedPlan!['network'] && ((p['in_stock'] ?? 0) as num) > 0).toList();
              if (alt.isNotEmpty) _selectedPlan = Map<String, dynamic>.from(alt.first);
            }
          }
        }
      });
    } catch (_) {}
  }

  Future<void> _load() async {
    final res = widget.cardType == 'recharge' ? await _api.cardPlansLive(cardType: widget.cardType) : await _api.cardPlans(cardType: widget.cardType);
    setState(() {
      _plans = res['success'] == true ? res['card_plans'] : [];
      _selectedPlan = _plans.isNotEmpty ? _plans.first : null;
      if (widget.cardType == 'recharge' && _plans.isNotEmpty) {
        _network = '${_plans.first['network']}';
        final firstInStock = _plans.firstWhere((p) => p['network'] == _network && ((p['in_stock'] ?? 1) as num) > 0, orElse: () => _plans.first);
        _selectedPlan = Map<String, dynamic>.from(firstInStock);
      }
      _loading = false;
    });
  }

  double get _total {
    if (_selectedPlan == null) return 0;
    return (_selectedPlan!['price'] as num).toDouble() * (int.tryParse(_qtyCtrl.text) ?? 1);
  }

  Future<void> _submit() async {
    setState(() => _busy = true);
    final res = await _api.buyCard(
      cardType: widget.cardType,
      planId: _selectedPlan!['id'],
      quantity: int.tryParse(_qtyCtrl.text) ?? 1,
      transactionPin: _pinCtrl.text,
    );
    setState(() => _busy = false);
    if (!mounted) return;

    final pin = res['pin'];
    final shown = Map<String, dynamic>.from(res);
    if (pin is String && pin.isNotEmpty) {
      shown['message'] = '${res['message'] ?? 'Successful'}\nPIN(s): $pin';
    }
    await showPurchaseResult(context, shown);
    if (widget.cardType == 'recharge') _refreshStock();   // the stock changed: show the new numbers at once
  }

  // ---------- Recharge cards from OUR stock: network -> one of the fixed amounts, with the network's discount ----------
  List<String> get _networks {
    final seen = <String>[];
    for (final p in _plans) { final n = '${p['network']}'; if (!seen.contains(n)) seen.add(n); }
    return seen;
  }

  List<dynamic> get _netPlans {
    final l = _plans.where((p) => '${p['network']}' == _network).toList();
    l.sort((a, b) => ((a['face_amount'] ?? a['price']) as num).compareTo((b['face_amount'] ?? b['price']) as num));
    return l;
  }

  Widget _buildRecharge(String title) {
    final cs = Theme.of(context).colorScheme;
    final qty = int.tryParse(_qtyCtrl.text) ?? 1;
    final plan = _selectedPlan;
    final inStock = plan == null ? 0 : ((plan['in_stock'] ?? 0) as num).toInt();
    final maxQty = inStock < _maxPerOrder ? inStock : _maxPerOrder;
    final disc = plan == null ? 0.0 : ((plan['discount_percent'] ?? 0) as num).toDouble();
    final faceTotal = plan == null ? 0.0 : ((plan['face_amount'] ?? 0) as num).toDouble() * qty;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_plans.isEmpty)
            const Text('Recharge cards are not available right now. Please check again later.')
          else ...[
            const StepLabel('Select Network'),
            ServiceGrid(
              names: _networks,
              selected: _network,
              onPick: (n) => setState(() {
                _network = n;
                final l = _netPlans;
                final ok = l.firstWhere((p) => ((p['in_stock'] ?? 0) as num) > 0, orElse: () => l.first);
                _selectedPlan = Map<String, dynamic>.from(ok);
              }),
            ),
            const SizedBox(height: 18),
            const StepLabel('Select Amount'),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final p in _netPlans)
                  ChoiceChip(
                    selected: plan != null && plan['id'] == p['id'],
                    onSelected: ((p['in_stock'] ?? 0) as num) > 0 ? (_) => setState(() => _selectedPlan = Map<String, dynamic>.from(p)) : null,
                    label: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('₦${nairaAmount(p['face_amount'] ?? p['price'])}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                          Text(((p['in_stock'] ?? 0) as num) > 0 ? 'You pay ₦${nairaAmount(p['price'])}' : 'Out of stock', style: const TextStyle(fontSize: 11)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (disc > 0) ...[
              const SizedBox(height: 10),
              Text('${disc % 1 == 0 ? disc.toStringAsFixed(0) : disc.toStringAsFixed(2)}% discount on every ${_network ?? ''} card', style: TextStyle(color: Colors.green.shade700, fontWeight: FontWeight.w700)),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _qtyCtrl,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: tr('Quantity (how many cards)'), helperText: inStock > 0 ? 'Buy 1 to $_maxPerOrder cards per order · $inStock in stock' : null, border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            PinField(controller: _pinCtrl),
            const SizedBox(height: 16),
            VoucherSummary(
              service: 'card',
              network: _network,
              price: _total,
              item: plan == null ? 'Recharge card' : '${plan['network']} ₦${nairaAmount(plan['face_amount'] ?? plan['price'])} x$qty',
              before: plan == null || faceTotal <= 0 ? const [] : [
                ['Card value', '₦${nairaAmount(faceTotal)}'],
                if (disc > 0) ['Network discount (${disc % 1 == 0 ? disc.toStringAsFixed(0) : disc.toStringAsFixed(2)}%)', '-₦${nairaAmount(faceTotal - _total)}'],
              ],
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: (_busy || plan == null || inStock <= 0 || qty < 1 || qty > maxQty) ? null : _submit,
              child: _busy ? const CircularProgressIndicator() : const Text('Buy Recharge Card(s)'),
            ),
            if (plan != null && inStock > 0 && qty > maxQty)
              Padding(padding: const EdgeInsets.only(top: 8), child: Text(qty > _maxPerOrder ? 'You can buy 1 to $_maxPerOrder cards in one order.' : 'Only $inStock card(s) left in stock.', style: TextStyle(color: cs.error, fontSize: 12.5))),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.cardType == 'data' ? 'Data Card Printing' : 'Recharge Card Printing';
    if (_loading) return Scaffold(appBar: AppBar(title: Text(title)), body: const Center(child: CircularProgressIndicator()));
    if (widget.cardType == 'recharge') return _buildRecharge(title);

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_plans.isEmpty)
            const Text('No plans have been set up yet. Ask the admin to add some.')
          else ...[
            const Text('Plan', style: TextStyle(fontWeight: FontWeight.bold)),
            DropdownButtonFormField<Map<String, dynamic>>(
              initialValue: _selectedPlan,
              isExpanded: true,
              items: _plans.map<DropdownMenuItem<Map<String, dynamic>>>((p) => DropdownMenuItem(
                    value: p,
                    child: Text('${p['network']} - ${p['denomination']} (₦${nairaAmount(p['price'])})'),
                  )).toList(),
              onChanged: (v) => setState(() => _selectedPlan = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _qtyCtrl,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: tr('Quantity (how many cards)'), border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            PinField(controller: _pinCtrl),
            const SizedBox(height: 16),
            VoucherSummary(
              service: 'card',
              network: _selectedPlan == null ? null : '${_selectedPlan!['network']}',
              price: _total,
              item: _selectedPlan == null ? 'Card' : '${_selectedPlan!['network']} ${_selectedPlan!['denomination']} x${int.tryParse(_qtyCtrl.text) ?? 1}',
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy ? const CircularProgressIndicator() : Text('Print ${widget.cardType == 'data' ? 'Data' : 'Recharge'} Card(s)'),
            ),
          ],
        ],
      ),
    );
  }
}
