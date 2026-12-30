import 'package:flutter/material.dart' hide Text;
import '../currency.dart';
import '../l10n.dart';
import '../purchase_result.dart';
import '../services/api_service.dart';
import '../services/live_refresh.dart';
import '../services/service_flags.dart';
import '../widgets/phone_field.dart';
import '../widgets/phone_suggestions.dart';
import '../widgets/pin_field.dart';
import '../widgets/service_off.dart';
import '../widgets/service_picker.dart';
import '../widgets/voucher_widgets.dart';
import 'custom_service_orders_screen.dart';

/// Smile / Alpha / Kirani: built like Buy Airtime. When the admin made types, the customer taps a type
/// to see its plans; without types the plans are shown at once.
class SpecialServiceScreen extends StatefulWidget {
  final String slug;
  final String title;
  const SpecialServiceScreen({super.key, required this.slug, required this.title});
  @override
  State<SpecialServiceScreen> createState() => _SpecialServiceScreenState();
}

class _SpecialServiceScreenState extends State<SpecialServiceScreen> with LiveRefresh {
  final _api = ApiService();
  final _targetCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  Map<String, dynamic>? _svc;
  String? _loadError;
  bool _loading = true;
  bool _busy = false;
  String? _typeKey;
  String? _itemKey;
  String _accountType = 'PhoneNumber'; // Smile only

  @override
  void initState() {
    super.initState();
    // The saved copy opens the page at once; a fresh one is fetched quietly.
    final c = _api.peekKey('cs:${widget.slug}');
    if (c != null && c['service'] is Map) {
      _svc = Map<String, dynamic>.from(c['service']);
      _loading = false;
    }
    _load();
  }

  @override
  void onLiveRefresh() => _load();

  @override
  void dispose() {
    _targetCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final r = await _api.customService(widget.slug);
    if (!mounted) return;
    setState(() {
      if (r['success'] == true && r['service'] is Map) {
        _svc = Map<String, dynamic>.from(r['service']);
        _loadError = null;
        if (!_types.any((t) => t['key'] == _typeKey)) _typeKey = null;
        if (!_visibleItems.any((i) => '${i['key']}' == _itemKey)) _itemKey = null;
      } else {
        _svc = null;
        _loadError = '${r['message'] ?? 'This service is not available right now.'}';
      }
      _loading = false;
    });
  }

  List<Map<String, dynamic>> get _items => [for (final i in (_svc?['items'] as List? ?? [])) Map<String, dynamic>.from(i)];

  List<Map<String, dynamic>> get _types {
    final t = [for (final x in (_svc?['types'] as List? ?? [])) Map<String, dynamic>.from(x)];
    if (t.isNotEmpty && _items.any((i) => '${i['type'] ?? ''}'.isEmpty)) t.add({'key': '__general', 'name': 'General'});
    return t;
  }

  List<Map<String, dynamic>> get _visibleItems {
    if (_types.isEmpty) return _items;
    return _items.where((i) {
      final k = '${i['type'] ?? ''}';
      return (k.isEmpty ? '__general' : k) == _typeKey;
    }).toList();
  }

  Map<String, dynamic>? get _item {
    for (final i in _visibleItems) {
      if ('${i['key']}' == _itemKey) return i;
    }
    return null;
  }

  bool get _hasAccountType => (_svc?['fields'] as List? ?? []).any((f) => '${f['key']}' == 'account-type');
  bool get _byPhone => !_hasAccountType || _accountType == 'PhoneNumber';
  bool get _targetOptional => _svc?['target'] is Map && _svc!['target']['optional'] == true;
  bool get _targetOk => _targetOptional || _targetCtrl.text.trim().isNotEmpty;

  Future<void> _submit() async {
    final item = _item;
    if (item == null) return;
    final price = (item['price'] as num).toDouble();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Please confirm'),
        content: Text('₦${nairaAmount(price)} will be deducted from your wallet for ${_svc!['name']} - ${item['name']}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Yes, continue')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    final res = await _api.orderCustomService({
      'slug': widget.slug,
      'transaction_pin': _pinCtrl.text,
      'target': _targetCtrl.text.replaceAll(' ', '').trim(),
      'item': '${item['key']}',
      'expected_price': price.toStringAsFixed(2), // the server refuses the order if the price changed meanwhile
      if (_hasAccountType) 'f_account-type': _accountType,
    });
    if (!mounted) return;
    setState(() => _busy = false);

    final order = res['order'];
    await showPurchaseResult(
      context,
      order is Map
          ? {'success': order['status'] != 'failed', 'status': '${order['status']}', 'message': res['message'], 'reference': order['reference']}
          : res,
    );
    if (mounted && order is! Map) _load(); // e.g. the price changed: show the new one
  }

  @override
  Widget build(BuildContext context) {
    if (!ServiceFlags.on('cs_${widget.slug}')) return ServiceOffScreen(title: widget.title);
    final s = _svc;
    final item = s == null ? null : _item;
    final types = s == null ? <Map<String, dynamic>>[] : _types;
    final label = _byPhone ? 'Phone Number' : 'Account Number';

    return Scaffold(
      appBar: AppBar(title: Text(widget.title), actions: [
        IconButton(
          icon: const Icon(Icons.history),
          tooltip: tr('My Orders'),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CustomServiceOrdersScreen())),
        ),
      ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : s == null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_loadError ?? 'This service is not available right now.')))
              : ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    if ('${s['notice'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 16), child: Text('${s['notice']}')),
                    if (_hasAccountType) ...[
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'PhoneNumber', label: Text('Phone Number')),
                          ButtonSegment(value: 'AccountNumber', label: Text('Account Number')),
                        ],
                        selected: {_accountType},
                        onSelectionChanged: (v) => setState(() {
                          _accountType = v.first;
                          _targetCtrl.clear();
                        }),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (_byPhone) ...[
                      PhoneField(controller: _targetCtrl, labelText: _targetOptional ? '${tr(label)} (${tr('optional')})' : tr(label), onChanged: (_) => setState(() {})),
                      PhoneSuggestions(controller: _targetCtrl),
                    ] else
                      TextField(
                        controller: _targetCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(labelText: tr(label), border: const OutlineInputBorder()),
                      ),
                    const SizedBox(height: 20),
                    if (types.isNotEmpty) ...[
                      const StepLabel('Plan Type'),
                      TypeChips(
                        items: [for (final t in types) '${t['name']}'],
                        selected: _typeKey == null ? null : '${types.firstWhere((t) => t['key'] == _typeKey)['name']}',
                        onPick: (name) => setState(() {
                          _typeKey = '${types.firstWhere((t) => t['name'] == name)['key']}';
                          _itemKey = null;
                        }),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (_visibleItems.isNotEmpty) const StepLabel('Select Plan'),
                    for (final i in _visibleItems)
                      PlanCard(
                        title: '${i['name']}',
                        price: '₦${nairaAmount(i['price'])}',
                        selected: '${i['key']}' == _itemKey,
                        onTap: () => setState(() => _itemKey = '${i['key']}'),
                      ),
                    if (item != null) ...[
                      const SizedBox(height: 8),
                      PinField(controller: _pinCtrl),
                      const SizedBox(height: 16),
                      OrderSummaryCard(item: '${s['name']} - ${item['name']}', price: (item['price'] as num).toDouble(), toPay: (item['price'] as num).toDouble()),
                      const SizedBox(height: 20),
                      FilledButton(
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                        onPressed: _busy || !_targetOk ? null : _submit,
                        child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : Text('Buy ${widget.title}'),
                      ),
                    ],
                  ],
                ),
    );
  }
}
