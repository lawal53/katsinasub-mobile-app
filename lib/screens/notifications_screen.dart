import 'package:flutter/material.dart' hide Text;
import '../l10n.dart';
import '../services/api_service.dart';
import '../widgets/linkified_text.dart';
import 'receipt_screen.dart';
import '../services/live_refresh.dart';
import '../widgets/history_list.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen>  with LiveRefresh {
  @override
  void onLiveRefresh() { _api.notifications().then((res) { if (mounted && res['success'] == true) setState(() => _notes = res['notifications']); }, onError: (_) {}); }

  final _api = ApiService();
  List<dynamic>? _notes;

  @override
  void initState() {
    super.initState();
    final cached = _api.peekNotifications();
    if (cached != null && cached['success'] == true) _notes = cached['notifications'];
    _api.notifications().then((res) {
      if (mounted) setState(() => _notes = res['success'] == true ? res['notifications'] : (_notes ?? []));
    });
    // Now that the customer is looking at them, mark them as read (the bell badge then clears).
    _api.markNotificationsRead();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: _notes == null
          ? const Center(child: CircularProgressIndicator())
          : _notes!.isEmpty
              ? const Center(child: Text('No notifications yet.'))
              : ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(14),
                  children: [
                    HistoryList(
                      items: _notes!,
                      builder: (n) {
                    final reference = n['reference'] as String?;
                    final title = '${n['title']}';
                    final low = title.toLowerCase();
                    final Color color = low.contains('refund') ? const Color(0xFF1B9E55) : (low.contains('fail') ? const Color(0xFFD64545) : (low.contains('reward') || low.contains('bonus') ? const Color(0xFFE67E22) : const Color(0xFF2F6FED)));
                    final IconData icon = low.contains('refund') ? Icons.undo_rounded : (low.contains('fail') ? Icons.error_outline : (low.contains('reward') || low.contains('bonus') ? Icons.card_giftcard : Icons.notifications_none_rounded));
                    final tappable = !(reference == null || reference.isEmpty);
                    return Card(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        // Tapping a notification about a specific transaction (a refund,
                        // a status change, etc.) opens that transaction's receipt directly.
                        onTap: tappable ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptScreen(reference: reference))) : null,
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 44, height: 44,
                                decoration: BoxDecoration(color: color.withOpacity(0.13), borderRadius: BorderRadius.circular(14)),
                                child: Icon(icon, color: color),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                                    const SizedBox(height: 3),
                                    LinkifiedText('${n['message']}', style: Theme.of(context).textTheme.bodyMedium),
                                    if ((n['image_url'] ?? '').toString().isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(12),
                                          child: ConstrainedBox(
                                            // Fits the card on any phone or tablet: never wider than the card, never taller than 240.
                                            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 240),
                                            child: Image.network(
                                              n['image_url'].toString(),
                                              fit: BoxFit.contain,
                                              cacheWidth: 900,
                                              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 6),
                                    Text(n['created_at'].toString().substring(5, 16), style: const TextStyle(fontSize: 11, color: Colors.grey)),
                                  ],
                                ),
                              ),
                              if (tappable) const Icon(Icons.chevron_right, size: 20, color: Colors.black38),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                    ),
                  ],
                ),
    );
  }
}
