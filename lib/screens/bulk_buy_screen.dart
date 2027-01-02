import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;

import '../currency.dart';
import '../l10n.dart';
import '../phone_utils.dart';
import '../services/api_service.dart';
import '../services/pin_guard.dart';
import '../services/service_flags.dart';
import '../widgets/pin_field.dart';
import '../widgets/service_off.dart';
import '../widgets/service_picker.dart';
import 'receipt_screen.dart';
import '../widgets/history_list.dart';

/// The same reading of the numbers box as the server: lines / commas first, spaces inside one number are fine.
class BulkNumbers {
  final List<String> valid;
  final int invalid;
  final int repeated;
  const BulkNumbers(this.valid, this.invalid, this.repeated);

  static String? _clean(String raw) {
    var s = raw.replaceAll(RegExp(r'[\s\-().]+'), '');
    final intl = RegExp(r'^\+?234(\d{10})$').firstMatch(s);
    if (intl != null) {
      s = '0${intl.group(1)}';
    } else if (RegExp(r'^[789][01]\d{8}$').hasMatch(s)) {
      s = '0$s';
    }
    return RegExp(r'^0[789][01]\d{8}$').hasMatch(s) ? s : null;
  }

  static BulkNumbers parse(String text) {
    final seen = <String>{};
    var invalid = 0, repeated = 0;
    for (var chunk in text.replaceAll('\uFEFF', '').split(RegExp(r'[\r\n,;|]+'))) {
      chunk = chunk.trim();
      if (chunk.isEmpty) continue;
      final parts = _clean(chunk) != null ? [chunk] : chunk.split(RegExp(r'\s+'));
      for (final p in parts) {
        final n = _clean(p);
        if (n == null) {
          invalid++;
        } else if (!seen.add(n)) {
          repeated++;
        }
      }
    }
    return BulkNumbers(seen.toList(), invalid, repeated);
  }
}

Color bulkStatusColor(String s) => s == 'successful'
    ? Colors.green
    : (s == 'processing' ? Colors.orange : (s == 'refunded' ? const Color(0xFF2F6FED) : Colors.red));

String bulkStatusText(String s) => s.isEmpty ? '' : '${s[0].toUpperCase()}${s.substring(1)}';

class BulkBuyScreen extends StatefulWidget {
  const BulkBuyScreen({super.key});
  @override
  State<BulkBuyScreen> createState() => _BulkBuyScreenState();
}

class _BulkBuyScreenState extends State<BulkBuyScreen> {
  final _api = ApiService();
  final _numbersCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();

  Map<String, dynamic>? _data;
  String _kind = 'data';
  String? _network;
  String? _type;
  int? _planId;
  bool _busy = false;
  String? _requestId; // kept until the server gives a clear answer, so a retry can never charge twice

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _numbersCtrl.dispose();
    _amountCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final res = await _api.bulkBuyOptions();
    if (!mounted) return;
    setState(() {
      _data = res;
      if (_plans.isEmpty && _airNetworks.isNotEmpty) _kind = 'airtime';
    });
  }

  List<Map<String, dynamic>> _list(String key) =>
      [for (final x in (_data?[key] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];

  List<Map<String, dynamic>> get _plans => _list('plans');
  List<Map<String, dynamic>> get _airNetworks => _list('airtime_networks');
  List<Map<String, dynamic>> get _recent => _list('recent');
  int get _max => int.tryParse('${_data?['max_numbers'] ?? 100}') ?? 100;

  List<String> get _networks => _kind == 'data'
      ? {for (final p in _plans) '${p['network']}'}.toList()
      : [for (final n in _airNetworks) '${n['name']}'];

  List<String> get _types => {for (final p in _plans) if (p['network'] == _network) '${p['type']}'}.toList();

  List<Map<String, dynamic>> get _typePlans =>
      [for (final p in _plans) if (p['network'] == _network && p['type'] == _type) p];

  Map<String, dynamic>? get _plan {
    for (final p in _plans) {
      if (p['id'] == _planId) return p;
    }
    return null;
  }

  /// Price for ONE number, or 0 while nothing is chosen yet.
  double get _each {
    if (_kind == 'data') return double.tryParse('${_plan?['price'] ?? 0}') ?? 0;
    final amount = double.tryParse(_amountCtrl.text) ?? 0;
    for (final n in _airNetworks) {
      if (n['name'] == _network) {
        return (amount * (double.tryParse('${n['price_per_100']}') ?? 100)).roundToDouble() / 100;
      }
    }
    return 0;
  }

  String get _item {
    if (_network == null) return '-';
    if (_kind == 'data') return _plan == null ? '-' : '$_network ${_plan!['name']}';
    return _amountCtrl.text.isEmpty ? '-' : '$_network airtime ₦${_amountCtrl.text}';
  }

  // Adds one number from the phone's contacts to the list; tap again for the next one.
  Future<void> _pickContact() async {
    final n = await pickContactNumber(context);
    if (n == null || !mounted) return;
    final current = _numbersCtrl.text.trim();
    setState(() => _numbersCtrl.text = current.isEmpty ? n : '$current\n$n');
  }

  Future<void> _pickTxt() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['txt', 'csv']);
    final path = result?.files.single.path;
    if (path == null) return;
    try {
      final file = File(path);
      if (await file.length() > 200000) return _say('This file is too big.');
      final text = normalizePhoneList((await file.readAsString()).replaceAll('\uFEFF', '').trim());
      final current = _numbersCtrl.text.trim();
      setState(() => _numbersCtrl.text = current.isEmpty ? text : '$current\n$text');
    } catch (_) {
      _say('Could not read this file. Use a plain TXT file.');
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _ask(String title, String message, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
          ],
        ),
      ) ??
      false;

  Future<void> _submit() async {
    final numbers = BulkNumbers.parse(_numbersCtrl.text);
    final each = _each;
    if (each <= 0) return _say('Choose what to buy first.');
    if (numbers.valid.isEmpty) return _say('Enter at least one phone number.');
    if (numbers.invalid > 0) return _say('Some numbers are not correct. Correct or remove them.');
    if (numbers.valid.length > _max) return _say('You can send to at most $_max numbers in one order.');
    if (_pinCtrl.text.isEmpty) return _say('Enter your transaction PIN.');
    final total = each * numbers.valid.length;
    if (!await _ask('Confirm order', 'Send $_item to ${numbers.valid.length} number(s) for ₦${nairaAmount(total)}?', 'Yes, send')) return;

    setState(() => _busy = true);
    _requestId ??= 'APP${DateTime.now().millisecondsSinceEpoch}${Random().nextInt(9000) + 1000}';
    final body = <String, dynamic>{
      'kind': _kind,
      if (_kind == 'data') 'plan_id': _planId,
      if (_kind == 'airtime') 'network': _network,
      if (_kind == 'airtime') 'amount': double.tryParse(_amountCtrl.text) ?? 0,
      'numbers': numbers.valid,
      'transaction_pin': _pinCtrl.text,
      'request_id': _requestId,
    };
    var res = await _api.bulkBuy(body);
    if (mounted && res['mismatch'] == true) {
      if (await _ask('Network check', '${res['message']}', 'Yes, send')) {
        res = await _api.bulkBuy({...body, 'confirmed_mismatch': true});
      } else {
        if (mounted) setState(() => _busy = false);
        return;
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    var message = '${res['message'] ?? 'Something went wrong.'}';
    if (res['success'] == true) {
      PinGuard.reset();
      _requestId = null;
      _pinCtrl.clear();
      _numbersCtrl.clear();
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => BulkBuyOrderScreen(reference: '${res['reference']}')));
      _load();
      return;
    }
    if (message.toLowerCase().contains('incorrect transaction pin')) message = await PinGuard.recordWrong();
    if (message.contains('already used')) {
      message = 'This order was already received. Check your Transaction History.';
      _requestId = null;
    } else if (res['unknown'] != true) {
      _requestId = null;
    }
    _say(message);
  }

  Widget _summaryLine(String label, String value) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label),
            const SizedBox(width: 12),
            Expanded(child: Text(value, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w800))),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (!ServiceFlags.on('bulk_buy') || _data?['service_off'] == true) return const ServiceOffScreen(title: 'Bulk Buy');
    final data = _data;
    if (data == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Bulk Buy')),
      body: data['success'] != true
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('${data['message'] ?? 'Could not load Bulk Buy.'}', textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: () { setState(() => _data = null); _load(); }, child: const Text('Try again')),
                ]),
              ),
            )
          : ListView(padding: const EdgeInsets.all(20), children: _form(cs)),
    );
  }

  List<Widget> _form(ColorScheme cs) {
    if (_plans.isEmpty && _airNetworks.isEmpty) {
      return [const Text('Nothing is open for Bulk Buy yet. Please check again later.', textAlign: TextAlign.center)];
    }
    final numbers = BulkNumbers.parse(_numbersCtrl.text);
    final each = _each;
    final over = numbers.valid.length > _max;
    return [
      SegmentedButton<String>(
        segments: [
          if (_plans.isNotEmpty) const ButtonSegment(value: 'data', label: Text('Data'), icon: Icon(Icons.wifi)),
          if (_airNetworks.isNotEmpty) const ButtonSegment(value: 'airtime', label: Text('Airtime'), icon: Icon(Icons.phone_android)),
        ],
        selected: {_kind},
        onSelectionChanged: (s) => setState(() {
          _kind = s.first;
          _network = null;
          _type = null;
          _planId = null;
        }),
      ),
      const SizedBox(height: 18),
      const StepLabel('Select Network'),
      ServiceGrid(
        names: _networks,
        selected: _network,
        onPick: (n) => setState(() {
          _network = n;
          _type = null;
          _planId = null;
          if (_types.length == 1) _type = _types.first;
        }),
      ),
      if (_network != null && _kind == 'data') ...[
        const SizedBox(height: 18),
        const StepLabel('Network type'),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final t in _types)
            ChoiceChip(label: Text(t), selected: _type == t, onSelected: (_) => setState(() { _type = t; _planId = null; })),
        ]),
        if (_type != null) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            key: ValueKey('$_network-$_type'),
            value: _planId,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Plan'), border: const OutlineInputBorder()),
            items: [
              for (final p in _typePlans)
                DropdownMenuItem(value: p['id'] as int, child: Text('${p['name']} (${p['validity']}) - ₦${nairaAmount(p['price'])}', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() => _planId = v),
          ),
        ],
      ],
      if (_network != null && _kind == 'airtime') ...[
        const SizedBox(height: 18),
        TextField(
          controller: _amountCtrl,
          keyboardType: TextInputType.number,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: tr('Airtime amount for EACH number (₦)'), border: const OutlineInputBorder()),
        ),
      ],
      const SizedBox(height: 18),
      TextField(
        controller: _numbersCtrl,
        minLines: 5,
        maxLines: 10,
        keyboardType: TextInputType.multiline,
        inputFormatters: [PhoneListFormatter()],
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: tr('Phone numbers'),
          hintText: tr('One number per line, or separated by commas'),
          alignLabelWithHint: true,
          border: const OutlineInputBorder(),
          suffixIcon: Padding(
            padding: const EdgeInsets.all(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: _pickContact,
              child: Container(width: 40, height: 40, decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.person_outline, color: Colors.white, size: 22)),
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Row(children: [
        OutlinedButton.icon(onPressed: _pickTxt, icon: const Icon(Icons.upload_file), label: const Text('Upload TXT file')),
        const Spacer(),
        Text('${numbers.valid.length} / $_max', style: TextStyle(fontWeight: FontWeight.w800, color: over ? cs.error : null)),
      ]),
      if (numbers.invalid > 0)
        Text('${numbers.invalid} number(s) are not correct. Correct or remove them.', style: TextStyle(color: cs.error, fontSize: 12.5)),
      if (numbers.repeated > 0)
        Text('${numbers.repeated} repeated number(s) will be sent once.', style: const TextStyle(fontSize: 12.5)),
      const SizedBox(height: 14),
      PinField(controller: _pinCtrl),
      const SizedBox(height: 14),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('🧾 Order summary', style: TextStyle(fontWeight: FontWeight.w800)),
            _summaryLine('Item', _item),
            _summaryLine('Numbers', '${numbers.valid.length}'),
            _summaryLine('Price each', '₦${nairaAmount(each)}'),
            _summaryLine('Total', '₦${nairaAmount(each * numbers.valid.length)}'),
          ]),
        ),
      ),
      const SizedBox(height: 14),
      FilledButton(
        onPressed: _busy ? null : _submit,
        child: _busy ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Buy'),
      ),
      if (_recent.isNotEmpty) ...[
        const SizedBox(height: 24),
        const Text('My bulk orders', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        HistoryList(items: _recent, builder: (r) => ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${r['network']} ${r['plan_name']} x${r['number_count']}'),
            subtitle: Text('${r['created_at']}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => BulkBuyOrderScreen(reference: '${r['reference']}'))),
          )),
      ],
    ];
  }
}

/// One order with every number; refreshes itself while numbers are still processing.
class BulkBuyOrderScreen extends StatefulWidget {
  final String reference;
  const BulkBuyOrderScreen({super.key, required this.reference});
  @override
  State<BulkBuyOrderScreen> createState() => _BulkBuyOrderScreenState();
}

class _BulkBuyOrderScreenState extends State<BulkBuyOrderScreen> {
  final _api = ApiService();
  Map<String, dynamic>? _order;
  Timer? _timer;
  int _tries = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    _timer?.cancel();
    final res = await _api.bulkBuyOrder(widget.reference);
    if (!mounted) return;
    setState(() {
      if (res['success'] == true || _order == null) _order = res;
    });
    if ((res['success'] != true || res['status'] == 'processing') && ++_tries < 120) {
      _timer = Timer(const Duration(seconds: 5), _load);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _order;
    return Scaffold(
      appBar: AppBar(title: const Text('Bulk Buy order')),
      body: o == null
          ? const Center(child: CircularProgressIndicator())
          : o['success'] != true
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('${o['message']}', textAlign: TextAlign.center)))
              : RefreshIndicator(onRefresh: _load, child: _list(o)),
    );
  }

  Widget _list(Map<String, dynamic> o) {
    final numbers = o['numbers'] as List? ?? const [];
    final counts = Map<String, dynamic>.from(o['counts'] as Map? ?? {});
    final status = '${o['status']}';
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('${o['network']} ${o['item']} x${o['count']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Text(bulkStatusText(status), style: TextStyle(fontWeight: FontWeight.w800, color: bulkStatusColor(status))),
      Text('Total: ₦${nairaAmount(o['total'])} · Refunded: ₦${nairaAmount(o['refunded_amount'])}'),
      Text([for (final e in counts.entries) if (e.value != 0) '${e.value} ${e.key}'].join(' · '), style: const TextStyle(fontSize: 12.5)),
      const SizedBox(height: 10),
      FilledButton.tonalIcon(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptScreen(reference: widget.reference))),
        icon: const Icon(Icons.receipt_long),
        label: const Text('View Receipt'),
      ),
      const SizedBox(height: 10),
      for (var i = 0; i < numbers.length; i++)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Text('${i + 1}.'),
          title: Text('${numbers[i]['phone']}', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: '${numbers[i]['message']}'.isEmpty ? null : Text('${numbers[i]['message']}'),
          trailing: Text(bulkStatusText('${numbers[i]['status']}'), style: TextStyle(fontWeight: FontWeight.w800, color: bulkStatusColor('${numbers[i]['status']}'))),
        ),
    ]);
  }
}
