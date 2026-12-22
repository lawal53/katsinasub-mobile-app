import 'package:flutter/material.dart' hide Text;
import '../currency.dart';
import '../l10n.dart';
import '../services/api_service.dart';
import '../widgets/pin_field.dart';
import 'receipt_screen.dart';

/// A service the admin created (Admin > Custom Services). The whole form is drawn from what the server sends:
/// an optional number field, a list to choose from or an amount, extra fields, consent, PIN, and the price.
class CustomServiceScreen extends StatefulWidget {
  final String slug;
  final String title;
  const CustomServiceScreen({super.key, required this.slug, required this.title});
  @override
  State<CustomServiceScreen> createState() => _CustomServiceScreenState();
}

class _CustomServiceScreenState extends State<CustomServiceScreen> {
  final _api = ApiService();
  final _targetCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final Map<String, TextEditingController> _textCtrls = {};
  final Map<String, String> _selects = {};
  Map<String, dynamic>? _svc;
  bool _loading = true;
  bool _busy = false;
  bool _consent = false;
  String? _itemKey;
  String? _typeKey;   // the type (like SME / Gifting) picked before the plan
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _targetCtrl.dispose();
    _amountCtrl.dispose();
    _pinCtrl.dispose();
    for (final c in _textCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final r = await _api.customService(widget.slug);
    if (!mounted) return;
    setState(() {
      if (r['success'] == true && r['service'] is Map) {
        _svc = Map<String, dynamic>.from(r['service']);
        for (final f in (_svc!['fields'] as List? ?? [])) {
          final key = '${f['key']}';
          if (f['type'] != 'select') _textCtrls[key] = TextEditingController();
        }
      } else {
        _loadError = '${r['message'] ?? 'This service is not available right now.'}';
      }
      _loading = false;
    });
  }

  List get _items => (_svc?['items'] as List?) ?? const [];

  /// Types to pick from (plus "General" for plans that have no type). Empty when the service has no types.
  List get _types {
    final t = <dynamic>[...((_svc?['types'] as List?) ?? const [])];
    if (t.isNotEmpty && _items.any((i) => '${i['type'] ?? ''}'.isEmpty)) t.add({'key': '__general', 'name': 'General'});
    return t;
  }

  /// The plans of the chosen type (all plans when the service has no types).
  List get _visibleItems {
    if (_types.isEmpty) return _items;
    return _items.where((i) {
      final k = '${i['type'] ?? ''}';
      return (k.isEmpty ? '__general' : k) == _typeKey;
    }).toList();
  }

  /// What the customer will pay, or null while it is not known yet.
  double? get _price {
    final s = _svc;
    if (s == null) return null;
    if (_items.isNotEmpty) {
      for (final i in _items) {
        if ('${i['key']}' == _itemKey) return ((i['price'] as num?) ?? 0).toDouble();
      }
      return null;
    }
    final a = s['amount'];
    if (a is Map) {
      final v = double.tryParse(_amountCtrl.text.trim());
      if (v == null || v <= 0) return null;
      final pct = ((a['percent'] as num?) ?? 100).toDouble();
      return double.parse((v * pct / 100).toStringAsFixed(2));
    }
    final f = s['fixed_price'];
    return f is num ? f.toDouble() : null;
  }

  Future<void> _confirmAndSubmit() async {
    final p = _price;
    if (p == null) {
      _toast('Please complete the form first.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Please confirm'),
        content: Text('₦${nairaAmount(p)} will be deducted from your wallet for ${_svc!['name']}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Yes, continue')),
        ],
      ),
    );
    if (ok == true) await _submit();
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _submit() async {
    final body = <String, dynamic>{
      'slug': widget.slug,
      'transaction_pin': _pinCtrl.text,
      'consent': _consent,
      'target': _targetCtrl.text.trim(),
      'item': _itemKey ?? '',
      'amount': _amountCtrl.text.trim(),
      'expected_price': (_price ?? 0).toStringAsFixed(2),   // the server refuses the order if the price changed meanwhile
    };
    for (final f in (_svc!['fields'] as List? ?? [])) {
      final key = '${f['key']}';
      body['f_$key'] = f['type'] == 'select' ? (_selects[key] ?? '') : (_textCtrls[key]?.text.trim() ?? '');
    }
    setState(() => _busy = true);
    final res = await _api.orderCustomService(body);
    if (!mounted) return;
    setState(() => _busy = false);

    final order = res['order'];
    if (order is Map) {
      final status = '${order['status']}';
      final ref = '${order['reference']}';
      final details = [for (final d in (order['details'] as List? ?? [])) '${d['label']}: ${d['value']}'];
      final result = '${order['result'] ?? ''}';
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(status == 'successful' ? 'Order completed' : (status == 'failed' ? 'Order failed' : 'Order received')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${res['message'] ?? ''}'),
                const SizedBox(height: 10),
                for (final d in details) Text(d),
                Text('Paid: ₦${nairaAmount(order['amount'])}'),
                if (result.isNotEmpty && status == 'successful') ...[
                  const SizedBox(height: 10),
                  const Text('Result', style: TextStyle(fontWeight: FontWeight.bold)),
                  SelectableText(result),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptScreen(reference: ref)));
              },
              child: const Text('View receipt'),
            ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      );
      if (mounted && status != 'failed') Navigator.pop(context);
    } else {
      _toast('${res['message'] ?? 'Something went wrong. No funds were deducted.'}');
    }
  }

  Widget _targetField() {
    final t = _svc!['target'];
    if (t is! Map) return const SizedBox.shrink();
    final kind = '${t['kind']}';
    final max = kind == 'phone' ? 11 : ((t['max'] as num?) ?? 0).toInt();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: _targetCtrl,
        keyboardType: kind == 'phone' ? TextInputType.phone : (kind == 'number' ? TextInputType.number : TextInputType.text),
        maxLength: max > 0 ? max : null,
        decoration: InputDecoration(labelText: '${t['label']}', border: const OutlineInputBorder()),
      ),
    );
  }

  /// Smile / Alpha / Kirani: the page is simply the list of plans (under their type headings, if the admin made any).
  Widget _planList() {
    final types = <String, String>{for (final t in ((_svc?['types'] as List?) ?? const [])) '${t['key']}': '${t['name']}'};
    final groups = <String, List>{};
    for (final i in _items) {
      groups.putIfAbsent(types['${i['type'] ?? ''}'] ?? '', () => []).add(i);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Choose a plan', style: TextStyle(fontWeight: FontWeight.bold)),
          for (final g in groups.entries) ...[
            if (g.key.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12, bottom: 4), child: Text(g.key, style: const TextStyle(fontWeight: FontWeight.w700))),
            for (final i in g.value)
              Card(
                margin: const EdgeInsets.only(top: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: '${i['key']}' == _itemKey ? Colors.green.shade700 : Colors.grey.shade300, width: '${i['key']}' == _itemKey ? 2 : 1),
                ),
                child: ListTile(
                  title: Text('${i['name']}'),
                  trailing: Text('₦${nairaAmount(i['price'])}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  leading: Icon('${i['key']}' == _itemKey ? Icons.radio_button_checked : Icons.radio_button_off, color: Colors.green.shade700),
                  onTap: () => setState(() => _itemKey = '${i['key']}'),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _itemsField() {
    if (_items.isEmpty) return const SizedBox.shrink();
    if (_svc?['kind'] == 'special') return _planList();
    final hasTypes = _types.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasTypes)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DropdownButtonFormField<String>(
              value: _typeKey,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Type', border: OutlineInputBorder()),
              items: [for (final t in _types) DropdownMenuItem(value: '${t['key']}', child: Text('${t['name']}'))],
              onChanged: (v) => setState(() {
                _typeKey = v;
                _itemKey = null;
              }),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DropdownButtonFormField<String>(
            key: ValueKey('plan-${_typeKey ?? ''}'),
            value: _itemKey,
            isExpanded: true,
            decoration: InputDecoration(labelText: hasTypes ? 'Plan' : 'Choose one', border: const OutlineInputBorder()),
            items: [
              for (final i in _visibleItems)
                DropdownMenuItem(value: '${i['key']}', child: Text('${i['name']} — ₦${nairaAmount(i['price'])}', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() => _itemKey = v),
          ),
        ),
      ],
    );
  }

  Widget _amountField() {
    final a = _svc!['amount'];
    if (a is! Map || _items.isNotEmpty) return const SizedBox.shrink();
    final min = ((a['min'] as num?) ?? 0).toDouble();
    final max = ((a['max'] as num?) ?? 0).toDouble();
    final hint = [if (min > 0) 'min ₦${nairaAmount(min)}', if (max > 0) 'max ₦${nairaAmount(max)}'].join(', ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: _amountCtrl,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: hint.isEmpty ? 'Amount (₦)' : 'Amount (₦) — $hint', border: const OutlineInputBorder()),
      ),
    );
  }

  Widget _extraField(Map f) {
    final key = '${f['key']}';
    final label = '${f['label']}${f['required'] == true ? '' : ' (optional)'}';
    if (f['type'] == 'select') {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          value: _selects[key],
          isExpanded: true,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
          items: [for (final o in (f['options'] as List? ?? [])) DropdownMenuItem(value: '$o', child: Text('$o'))],
          onChanged: (v) => setState(() => _selects[key] = v ?? ''),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: _textCtrls[key],
        keyboardType: f['type'] == 'number' ? const TextInputType.numberWithOptions(decimal: true) : (f['type'] == 'textarea' ? TextInputType.multiline : TextInputType.text),
        minLines: f['type'] == 'textarea' ? 3 : 1,
        maxLines: f['type'] == 'textarea' ? 5 : 1,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _svc;
    final p = _price;
    final needConsent = s != null && s['consent'] == true;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : (s == null)
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_loadError ?? 'This service is not available right now.')))
              : ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    if ('${s['description'] ?? ''}'.isNotEmpty || '${s['notice'] ?? ''}'.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(8)),
                        child: Text(
                          [if ('${s['description'] ?? ''}'.isNotEmpty) '${s['description']}', if ('${s['notice'] ?? ''}'.isNotEmpty) '${s['notice']}'].join('\n\n'),
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                    _targetField(),
                    _itemsField(),
                    _amountField(),
                    for (final f in (s['fields'] as List? ?? [])) _extraField(Map<String, dynamic>.from(f)),
                    PinField(controller: _pinCtrl),
                    const SizedBox(height: 12),
                    if (p != null)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: Colors.green.shade50, borderRadius: BorderRadius.circular(10)),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [const Text('Amount to be deducted'), Text('₦${nairaAmount(p)}', style: const TextStyle(fontWeight: FontWeight.bold))],
                        ),
                      ),
                    if (needConsent)
                      CheckboxListTile(
                        value: _consent,
                        onChanged: (v) => setState(() => _consent = v ?? false),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${s['consent_text']}', style: const TextStyle(fontSize: 13.5, height: 1.4)),
                      ),
                    const SizedBox(height: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                      onPressed: (_busy || (needConsent && !_consent)) ? null : _confirmAndSubmit,
                      child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Text('Pay & continue'),
                    ),
                  ],
                ),
    );
  }
}
