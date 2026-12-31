import 'package:flutter/material.dart' hide Text;
import '../l10n.dart';

/// A history list: the 5 latest, with a search box on top and "View all" below.
class HistoryList extends StatefulWidget {
  final List<dynamic> items;
  final Widget Function(dynamic item) builder;
  final bool divided;
  const HistoryList({super.key, required this.items, required this.builder, this.divided = false});

  @override
  State<HistoryList> createState() => _HistoryListState();
}

class _HistoryListState extends State<HistoryList> {
  static const _limit = 5;
  final _ctrl = TextEditingController();
  bool _all = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _ctrl.text.trim().toLowerCase();
    final List<dynamic> shown = q.isNotEmpty
        ? widget.items.where((e) => (e is Map ? e.values.join(' ') : '$e').toLowerCase().contains(q)).toList()
        : (_all ? widget.items : widget.items.take(_limit).toList());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            controller: _ctrl,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: tr('Search'),
              isDense: true,
              prefixIcon: const Icon(Icons.search),
              suffixIcon: q.isEmpty ? null : IconButton(icon: const Icon(Icons.close), onPressed: () => setState(_ctrl.clear)),
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        for (var i = 0; i < shown.length; i++) ...[
          if (widget.divided && i > 0) const Divider(),
          widget.builder(shown[i]),
        ],
        if (q.isNotEmpty && shown.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Center(child: Text('No match found.'))),
        if (q.isEmpty && widget.items.length > _limit)
          Center(
            child: TextButton.icon(
              onPressed: () => setState(() => _all = !_all),
              icon: Icon(_all ? Icons.expand_less : Icons.expand_more),
              label: Text(_all ? 'Show recent only' : 'View all (${widget.items.length})'),
            ),
          ),
      ],
    );
  }
}
