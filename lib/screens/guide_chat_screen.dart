import 'package:flutter/material.dart' hide Text;
import '../l10n.dart';
import '../services/api_service.dart';

/// Small "Help" button for the screens people see BEFORE they log in (and any other screen that wants it).
class GuideFab extends StatelessWidget {
  const GuideFab({super.key});
  @override
  Widget build(BuildContext context) {
    return FloatingActionButton.extended(
      heroTag: 'guide_fab',
      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GuideChatScreen())),
      icon: const Icon(Icons.support_agent),
      label: const Text('Help'),
    );
  }
}

/// The KATSINASUB Guide robot: explains how the platform works (register, login, password, funding, buying, prices, levels,
/// contact...). It works WITHOUT login and never shows anything about a customer's account.
class GuideChatScreen extends StatefulWidget {
  const GuideChatScreen({super.key});
  @override
  State<GuideChatScreen> createState() => _GuideChatScreenState();
}

class _Msg {
  final String text;
  final bool me;
  _Msg(this.text, this.me);
}

class _GuideChatScreenState extends State<GuideChatScreen> {
  final _api = ApiService();
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final List<_Msg> _msgs = [];
  List<String> _chips = [];
  String _lang = 'en';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _ask('menu', show: false);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _ask(String text, {bool show = true}) async {
    text = text.trim();
    if (text.isEmpty || _busy) return;
    setState(() { if (show) _msgs.add(_Msg(text, true)); _busy = true; });
    _ctrl.clear();
    _toBottom();
    Map<String, dynamic> res;
    try {
      res = await _api.guide(text, _lang);
    } catch (_) {
      res = {'success': false, 'message': 'Could not reach the server. Please check your connection.'};
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (res['reply'] != null) {
        _lang = '${res['lang'] ?? _lang}';
        _msgs.add(_Msg('${res['reply']}', false));
        _chips = ((res['chips'] as List?) ?? []).map((e) => '$e').toList();
      } else {
        _msgs.add(_Msg('${res['message'] ?? 'Sorry, something went wrong.'}', false));
      }
    });
    _toBottom();
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent + 120, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7F5),
      appBar: AppBar(
        backgroundColor: cs.primary,
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('KATSINASUB Guide', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            Text('Ask how things work · no login needed', style: TextStyle(fontSize: 11.5, color: Colors.white70)),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(14),
              itemCount: _msgs.length + (_busy ? 1 : 0),
              itemBuilder: (ctx, i) {
                if (i >= _msgs.length) {
                  return const Align(alignment: Alignment.centerLeft, child: Padding(padding: EdgeInsets.all(8), child: SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))));
                }
                final m = _msgs[i];
                return Align(
                  alignment: m.me ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                    decoration: BoxDecoration(
                      color: m.me ? cs.primary : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: m.me ? null : Border.all(color: Colors.black12),
                    ),
                    child: Text(m.text, style: TextStyle(color: m.me ? Colors.white : Colors.black87, fontSize: 14, height: 1.45)),
                  ),
                );
              },
            ),
          ),
          if (_chips.isNotEmpty)
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                children: [
                  for (final c in _chips)
                    Padding(padding: const EdgeInsets.only(right: 8), child: ActionChip(label: Text(c), onPressed: () => _ask(c))),
                ],
              ),
            ),
          SafeArea(
            top: false,
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      maxLength: 300,
                      textInputAction: TextInputAction.send,
                      onSubmitted: _ask,
                      decoration: InputDecoration(counterText: '', hintText: 'Type your question…', border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)), contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(onPressed: _busy ? null : () => _ask(_ctrl.text), icon: const Icon(Icons.send)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
