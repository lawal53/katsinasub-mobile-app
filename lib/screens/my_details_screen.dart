import 'package:flutter/material.dart' hide Text;
import '../l10n.dart';
import '../services/api_service.dart';
import 'identity_verification_screen.dart';
import 'verify_contact_screen.dart';

/// The customer's own details, read only: name, username, phone number and email address,
/// plus the account level (Level 0 / 1 / 2). Opened by tapping the app logo on the Home screen.
class MyDetailsScreen extends StatefulWidget {
  const MyDetailsScreen({super.key});
  @override
  State<MyDetailsScreen> createState() => _MyDetailsScreenState();
}

class _MyDetailsScreenState extends State<MyDetailsScreen> {
  final _api = ApiService();
  Map<String, dynamic> _user = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final cached = _api.peekMe();
    if (cached != null && cached['user'] is Map) { _user = Map<String, dynamic>.from(cached['user']); _loading = false; }
    _load();
  }

  Future<void> _load() async {
    try {
      final me = await _api.me();
      if (!mounted) return;
      setState(() { if (me['user'] is Map) _user = Map<String, dynamic>.from(me['user']); _loading = false; });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _row(IconData icon, String label, String value) {
    return ListTile(
      leading: Icon(icon),
      title: Text(label, style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
      subtitle: Text(value.isEmpty ? '-' : value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.black87)),
    );
  }

  int get _level => (_user['kyc_level'] as num?)?.toInt() ?? (_user['email_verified'] == true ? 1 : 0);

  Widget _levelCard() {
    final level = _level;
    final color = level >= 2 ? Colors.green.shade700 : (level == 1 ? Colors.orange.shade800 : Colors.red.shade600);
    final text = level >= 2 ? 'Email and identity (BVN) verified' : (level == 1 ? 'Email verified. Verify your BVN to reach Level 2.' : 'Email not verified yet.');
    return Card(
      elevation: 0,
      color: color.withOpacity(0.10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () async {
          if (level == 0) {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const VerifyContactScreen(type: 'email')));
          } else {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const IdentityVerificationScreen()));
          }
          await _api.me();
          _load();
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(level >= 2 ? Icons.verified : Icons.shield_outlined, color: color, size: 34),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Account Level: Level $level', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: color)),
                    const SizedBox(height: 3),
                    Text(text, style: const TextStyle(fontSize: 12.5, color: Colors.black87)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = '${_user['full_name'] ?? ''}';
    final color = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(title: const Text('My Details')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: CircleAvatar(
                    radius: 38,
                    backgroundColor: color.withOpacity(0.12),
                    child: Text(name.isEmpty ? '?' : name.trim()[0].toUpperCase(), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: color)),
                  ),
                ),
                const SizedBox(height: 10),
                Center(child: Text(name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800))),
                const SizedBox(height: 16),
                _levelCard(),
                const SizedBox(height: 12),
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  child: Column(children: [
                    _row(Icons.person_outline, 'Full name', name),
                    const Divider(height: 1),
                    _row(Icons.alternate_email, 'Username', '${_user['username'] ?? ''}'),
                    const Divider(height: 1),
                    _row(Icons.phone_outlined, 'Phone number', '${_user['phone'] ?? ''}'),
                    const Divider(height: 1),
                    _row(Icons.mail_outline, 'Email address', '${_user['email'] ?? ''}'),
                    const Divider(height: 1),
                    _row(Icons.verified_user_outlined, 'Account level', 'Level $_level'),
                    const Divider(height: 1),
                    _row(Icons.badge_outlined, 'BVN', _level >= 2 ? '${_user['bvn_masked'] ?? 'Verified'}' : 'Not verified'),
                  ]),
                ),
                const Padding(
                  padding: EdgeInsets.all(14),
                  child: Text('Each email address, phone number and username belongs to one account only. To change any of these details, please contact support.', style: TextStyle(fontSize: 12.5, color: Colors.black54, height: 1.5)),
                ),
              ],
            ),
    );
  }
}
