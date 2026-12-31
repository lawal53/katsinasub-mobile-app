import 'package:flutter/material.dart' hide Text;
import '../l10n.dart';
import '../currency.dart';
import '../services/api_service.dart';
import '../services/identity_pdf_actions.dart';
import 'receipt_screen.dart';
import '../widgets/history_list.dart';

class IdentityHistoryScreen extends StatefulWidget {
  const IdentityHistoryScreen({super.key});
  @override
  State<IdentityHistoryScreen> createState() => _IdentityHistoryScreenState();
}

class _IdentityHistoryScreenState extends State<IdentityHistoryScreen> {
  final _api = ApiService();
  List<dynamic>? _history;

  @override
  void initState() {
    super.initState();
    _api.identityHistory().then((res) => setState(() => _history = res['success'] == true ? res['history'] : []));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Verification History')),
      body: _history == null
          ? const Center(child: CircularProgressIndicator())
          : _history!.isEmpty
              ? const Center(child: Text("You haven't run any NIN or BVN verifications yet."))
              : ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(14),
                  children: [
                    HistoryList(
                      items: _history!,
                      divided: true,
                      builder: (h) {
                    final ok = h['status'] == 'successful';
                    return ListTile(
                      leading: Icon(ok ? Icons.check_circle : Icons.error, color: ok ? Colors.green : Colors.red),
                      title: Text('${h['type'].toString().toUpperCase()} — ${h['input_number']}'),
                      subtitle: Text(h['purged'] == true ? 'Returned details & slip deleted for privacy • ₦${nairaAmount(h['amount'])} • ${h['created_at']}' : '${h['full_name'] ?? '-'} • ₦${nairaAmount(h['amount'])} • ${h['created_at']}'),
                      // tapping a verification opens its receipt (which has the Download PDF button)
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptScreen(reference: '${h['reference']}'))),
                      trailing: ok
                          ? IconButton(
                              tooltip: 'Generate PDF',
                              icon: const Icon(Icons.picture_as_pdf_outlined),
                              onPressed: () => showIdentityPdfSheet(context, '${h['reference']}', '${h['type']}'),
                            )
                          : null,
                    );
                  },
                    ),
                  ],
                ),
    );
  }
}
