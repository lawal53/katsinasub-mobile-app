import 'package:flutter/material.dart' hide Text;
import '../l10n.dart';
import '../currency.dart';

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
  const OrderSummaryCard({super.key, required this.item, required this.price, this.discount = 0, this.method, required this.toPay});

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
          _row('Price', '₦${nairaAmount(price)}'),
          if (discount > 0) ...[
            _row('Reward discount', '-₦${nairaAmount(discount)}', color: Colors.green.shade700),
            if (method != null) _row('Discount method', method!),
          ],
          const Divider(height: 18),
          _row(discount > 0 ? 'You pay' : 'Amount to be deducted', '₦${nairaAmount(toPay)}', bold: true, size: 16, color: cs.primary),
        ],
      ),
    );
  }
}
