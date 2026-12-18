import 'package:flutter/material.dart' hide Text;
import '../l10n.dart';
import 'dart:async';
import '../currency.dart';
import '../services/api_service.dart';

/// "Use a reward" picker: the customer's reward vouchers that work for THIS purchase
/// (the server already filtered them by the admin's rules). Tap one to apply it, tap it again to remove it.
class VoucherPicker extends StatelessWidget {
  final List<dynamic> eligible;
  final int? selectedId;
  final ValueChanged<int?> onChanged;
  const VoucherPicker({super.key, required this.eligible, required this.selectedId, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    if (eligible.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: cs.tertiaryContainer.withOpacity(0.35), borderRadius: BorderRadius.circular(18), border: Border.all(color: cs.tertiary.withOpacity(0.25))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [Icon(Icons.card_giftcard, size: 18, color: cs.tertiary), const SizedBox(width: 8), const Text('You have a reward for this purchase', style: TextStyle(fontWeight: FontWeight.w800))]),
          const SizedBox(height: 8),
          for (final v in eligible)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onChanged(selectedId == (v['id'] as num).toInt() ? null : (v['id'] as num).toInt()),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(selectedId == (v['id'] as num).toInt() ? Icons.check_circle : Icons.radio_button_unchecked, color: selectedId == (v['id'] as num).toInt() ? cs.primary : Colors.black38),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${v['title']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('${v['rules']}', style: const TextStyle(fontSize: 11.5, color: Colors.black54)),
                    ])),
                    Text('₦${nairaAmount(v['amount'])}', style: TextStyle(fontWeight: FontWeight.w800, color: cs.primary)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Order summary shown BEFORE the customer pays: price, reward discount, how the discount is given, and what they pay.
class OrderSummaryCard extends StatelessWidget {
  final String item;
  final double price;
  final double discount;
  final String? method;
  final double toPay;
  /// Optional wording / extra lines for screens that are not purchases (Transfer, Airtime to Cash, Bonus transfer, Fund wallet).
  final String priceLabel;
  final String? payLabel;
  final List<List<String>> extra;
  /// Lines shown BEFORE the price (e.g. card value and the network discount on a recharge card).
  final List<List<String>> before;
  const OrderSummaryCard({super.key, required this.item, required this.price, this.discount = 0, this.method, required this.toPay, this.priceLabel = 'Price', this.payLabel, this.extra = const [], this.before = const []});

  Widget _row(String l, String v, {bool bold = false, Color? color, double size = 14}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(flex: 4, child: Text(l, style: TextStyle(fontSize: size, color: Colors.black54))),
            Expanded(flex: 6, child: Text(v, textAlign: TextAlign.right, style: TextStyle(fontSize: size, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: color))),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: cs.secondaryContainer.withOpacity(0.6), borderRadius: BorderRadius.circular(18)),
      child: Column(
        children: [
          Row(children: [Icon(Icons.receipt_long_outlined, size: 18, color: cs.primary), const SizedBox(width: 8), const Text('Order summary', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15))]),
          const SizedBox(height: 8),
          _row('Item', item),
          for (final b in before) _row(b[0], b[1], color: b[0].startsWith('Network discount') ? Colors.green.shade700 : null),
          _row(priceLabel, '₦${nairaAmount(price)}'),
          for (final e in extra) _row(e[0], e[1]),
          if (discount > 0) ...[
            _row('Reward discount', '-₦${nairaAmount(discount)}', color: Colors.green.shade700),
            if (method != null) _row('Discount method', method!),
          ],
          const Divider(height: 18),
          _row(payLabel ?? (discount > 0 ? 'You pay' : 'Amount to be deducted'), '₦${nairaAmount(toPay)}', bold: true, size: 16, color: cs.primary),
        ],
      ),
    );
  }
}


/// Drop-in "reward + order summary" block for the purchase screens that have no plan list of their own (Cable, Electricity,
/// Exam Pins, Bulk SMS, Card Printing, NIN, BVN). It shows the customer's rewards that fit THIS purchase, and the order
/// summary (price, reward discount, discount method, amount to pay). The server re-checks everything when the customer pays.
class VoucherSummary extends StatefulWidget {
  final String service; // cable | electricity | exam_pin | bulk_sms | card | nin | bvn
  final String? network;
  final double price;
  final String item;
  final List<List<String>> before;
  const VoucherSummary({super.key, required this.service, this.network, required this.price, required this.item, this.before = const []});
  @override
  State<VoucherSummary> createState() => _VoucherSummaryState();
}

class _VoucherSummaryState extends State<VoucherSummary> {
  final _api = ApiService();
  List<dynamic> _eligible = [];
  int? _selected;
  Map<String, dynamic>? _summary;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    ApiService.pendingVoucher.addListener(_onPending);
    _schedule();
  }

  @override
  void didUpdateWidget(covariant VoucherSummary old) {
    super.didUpdateWidget(old);
    if (old.price != widget.price || old.network != widget.network || old.service != widget.service) _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    ApiService.pendingVoucher.removeListener(_onPending);
    if (_selected != null) ApiService.pendingVoucher.value = null; // leaving the screen: forget the voucher
    super.dispose();
  }

  // The purchase went through (or failed): the voucher is forgotten, so the screen must stop showing it as applied.
  void _onPending() {
    if (ApiService.pendingVoucher.value == null && _selected != null && mounted) {
      setState(() { _selected = null; _summary = null; });
      _schedule();
    }
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 450), _refresh);
  }

  Future<void> _refresh() async {
    if (widget.price <= 0) { if (mounted) setState(() { _eligible = []; _summary = null; }); return; }
    final price = widget.price;
    try {
      final res = await _api.voucherQuote(service: widget.service, network: widget.network, price: price, voucherId: _selected);
      if (!mounted || price != widget.price) return;
      setState(() {
        _eligible = (res['eligible'] as List?) ?? [];
        _error = null;
        if (res['success'] == true && res['summary'] is Map) {
          _summary = Map<String, dynamic>.from(res['summary']);
        } else {
          _summary = null;
          if (_selected != null) { _error = '${res['message'] ?? 'This reward cannot be used for this purchase.'}'; _selected = null; ApiService.pendingVoucher.value = null; }
        }
      });
    } catch (_) {}
  }

  void _pick(int? id) {
    setState(() { _selected = id; _summary = null; _error = null; });
    ApiService.pendingVoucher.value = id;
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VoucherPicker(eligible: _eligible, selectedId: _summary != null ? _selected : null, onChanged: _pick),
        if (_error != null)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFFDECEC), borderRadius: BorderRadius.circular(12)),
            child: Text(_error!, style: const TextStyle(color: Color(0xFFB3261E), fontSize: 13)),
          ),
        OrderSummaryCard(
          item: widget.item,
          before: widget.before,
          price: ((_summary?['price'] ?? widget.price) as num).toDouble(),
          discount: ((_summary?['discount'] ?? 0) as num).toDouble(),
          method: _summary?['method'] as String?,
          toPay: ((_summary?['to_pay'] ?? widget.price) as num).toDouble(),
        ),
      ],
    );
  }
}
