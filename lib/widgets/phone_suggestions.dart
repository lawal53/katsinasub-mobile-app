import 'package:flutter/material.dart' hide Text;
import '../l10n.dart';
import '../services/api_service.dart';

/// Suggests every number the customer has bought Data or Airtime for before, while they type
/// (like the airtime page of PalmPay). Tap a row to fill the number, X hides one, "Delete All" clears the list.
/// It disappears once a full 11-digit number is in the field.
class PhoneSuggestions extends StatefulWidget {
  final TextEditingController controller;
  const PhoneSuggestions({super.key, required this.controller});
  @override
  State<PhoneSuggestions> createState() => _PhoneSuggestionsState();
}

class _PhoneSuggestionsState extends State<PhoneSuggestions> {
  final _api = ApiService();
  List<Map<String, dynamic>> _all = [];
  bool _picked = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
    _load();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    super.dispose();
  }

  void _onText() { if (mounted) setState(() { if (_digits(widget.controller.text).length < 11) _picked = false; }); }

  String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

  Future<void> _load() async {
    try {
      final res = await _api.phoneHistory();
      if (!mounted) return;
      setState(() => _all = ((res['numbers'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList());
    } catch (_) {}
  }

  List<Map<String, dynamic>> get _matches {
    final typed = _digits(widget.controller.text);
    if (typed.isEmpty || typed.length >= 11 || _picked) return [];
    final hits = _all.where((n) => '${n['phone']}'.contains(typed)).toList();
    // numbers that START with what was typed first, then the ones that only contain it (newest first inside each group)
    hits.sort((a, b) {
      final as = '${a['phone']}'.startsWith(typed) ? 0 : 1;
      final bs = '${b['phone']}'.startsWith(typed) ? 0 : 1;
      return as.compareTo(bs);
    });
    return hits.take(6).toList();
  }

  String _fmt(String p) => p.length == 11 ? '${p.substring(0, 3)} ${p.substring(3, 7)} ${p.substring(7)}' : p;

  String _date(dynamic v) {
    final d = DateTime.tryParse('$v');
    if (d == null) return '';
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '${m[d.month - 1]} ${d.day}, $h:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'PM' : 'AM'}';
  }

  Color _netColor(String n) {
    final u = n.toUpperCase();
    if (u.contains('MTN')) return const Color(0xFFFFC107);
    if (u.contains('AIRTEL')) return const Color(0xFFE53935);
    if (u.contains('GLO')) return const Color(0xFF43A047);
    return const Color(0xFF2E7D32);
  }

  Future<void> _hide(Map<String, dynamic> n) async {
    setState(() => _all.removeWhere((x) => x['phone'] == n['phone']));
    try { await _api.hidePhoneHistory(phone: '${n['phone']}'); } catch (_) {}
  }

  Future<void> _hideAll() async {
    setState(() => _all = []);
    try { await _api.hidePhoneHistory(all: true); } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final list = _matches;
    if (list.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.black12), boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, 4))]),
      child: Column(
        children: [
          for (final n in list)
            InkWell(
              onTap: () {
                widget.controller.text = '${n['phone']}';
                widget.controller.selection = TextSelection.collapsed(offset: widget.controller.text.length);
                setState(() => _picked = true);
                FocusScope.of(context).unfocus();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    CircleAvatar(radius: 14, backgroundColor: _netColor('${n['network']}'), child: Text('${n['network']}'.isEmpty ? '?' : '${n['network']}'.substring(0, 1).toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Colors.white))),
                    const SizedBox(width: 10),
                    Text(_fmt('${n['phone']}'), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
                    if (n['is_me'] == true) ...[
                      const SizedBox(width: 6),
                      Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1), decoration: BoxDecoration(color: const Color(0xFFE8F5E9), borderRadius: BorderRadius.circular(6)), child: const Text('Me', style: TextStyle(fontSize: 11, color: Color(0xFF2E7D32), fontWeight: FontWeight.w700))),
                    ],
                    const Spacer(),
                    Text(_date(n['last_used']), style: const TextStyle(fontSize: 11.5, color: Colors.black45)),
                    const SizedBox(width: 6),
                    InkWell(onTap: () => _hide(n), child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.close, size: 18, color: Colors.black38))),
                  ],
                ),
              ),
            ),
          const Divider(height: 1),
          TextButton.icon(onPressed: _hideAll, icon: const Icon(Icons.delete_outline, size: 18), label: const Text('Delete All')),
        ],
      ),
    );
  }
}
