import 'package:flutter/material.dart' hide Text;
import '../currency.dart';
import '../l10n.dart';
import '../services/api_service.dart';
import 'receipt_screen.dart';
import '../widgets/history_list.dart';

/// The customer's orders of the services the admin created, with the status and the result.
class CustomServiceOrdersScreen extends StatefulWidget {
  const CustomServiceOrdersScreen({super.key});
  @override
  State<CustomServiceOrdersScreen> createState() => _CustomServiceOrdersScreenState();
}

class _CustomServiceOrdersScreenState extends State<CustomServiceOrdersScreen> {
  final _api = ApiService();
  List<Map<String, dynamic>> _orders = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await _api.customServiceOrders();
    if (!mounted) return;
    setState(() {
      if (r['success'] == true) _orders = [for (final o in (r['orders'] as List? ?? [])) Map<String, dynamic>.from(o)];
      _loading = false;
    });
  }

  Color _color(String s) => s == 'successful' ? Colors.green.shade700 : (s == 'failed' ? Colors.red.shade700 : Colors.orange.shade800);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My Orders')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: _orders.isEmpty
                  ? ListView(children: const [Padding(padding: EdgeInsets.all(32), child: Center(child: Text('You have not ordered any of these services yet.')))])
                  : ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(14),
                  children: [
                    HistoryList(
                      items: _orders,
                      builder: (o) {
                        final status = '${o['status']}';
                        final result = '${o['result'] ?? ''}';
                        return Card(
                          child: InkWell(
                            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptScreen(reference: '${o['reference']}'))),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(child: Text('${o['icon']} ${o['service']}', style: const TextStyle(fontWeight: FontWeight.bold))),
                                      Text('${o['status_label']}', style: TextStyle(color: _color(status), fontWeight: FontWeight.w600)),
                                    ],
                                  ),
                                  for (final d in (o['details'] as List? ?? [])) Text('${d['label']}: ${d['value']}', style: const TextStyle(fontSize: 12.5)),
                                  const SizedBox(height: 4),
                                  Text('₦${nairaAmount(o['amount'])} · ${o['created_at']}', style: const TextStyle(fontSize: 12)),
                                  if (result.isNotEmpty && status == 'successful') ...[
                                    const SizedBox(height: 8),
                                    const Text('Result', style: TextStyle(fontWeight: FontWeight.bold)),
                                    SelectableText(result),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
            ),
    );
  }
}
