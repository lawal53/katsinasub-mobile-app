import '../services/service_flags.dart';
import 'package:flutter/material.dart' hide Text;
import '../l10n.dart';
import '../services/api_service.dart';
import 'identity_verification_screen.dart';
import 'verify_contact_screen.dart';

/// The customer's own details (read only) and their account level (Level 0 / 1 / 2).
/// Opened by tapping the circle with the customer's initial on the Home screen.
/// The BVN is only ever shown masked (e.g. 228****4527).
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

  int get _level => (_user['kyc_level'] as num?)?.toInt() ?? (_user['email_verified'] == true ? 1 : 0);

  Color get _levelColor => _level >= 2 ? const Color(0xFF1B7F4B) : (_level == 1 ? const Color(0xFFD97706) : const Color(0xFFDC2626));

  Future<void> _openLevel() async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => _level == 0 ? const VerifyContactScreen(type: 'email') : const IdentityVerificationScreen()));
    await _api.me();
    _load();
  }

  Widget _header(ColorScheme cs, String name) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [cs.primary, cs.primary.withOpacity(0.78)]),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            child: CircleAvatar(
              radius: 38,
              backgroundColor: cs.primaryContainer,
              child: Text(name.isEmpty ? '?' : name.trim()[0].toUpperCase(), style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: cs.primary)),
            ),
          ),
          const SizedBox(height: 12),
          Text(name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white)),
          const SizedBox(height: 2),
          Text('@${_user['username'] ?? ''}', style: const TextStyle(fontSize: 13, color: Colors.white70)),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(color: Colors.white.withOpacity(0.18), borderRadius: BorderRadius.circular(20)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(_level >= 2 ? Icons.verified : Icons.shield_outlined, size: 15, color: Colors.white),
              const SizedBox(width: 6),
              Text('Level $_level  ·  ${'${_user['account_type'] ?? 'regular'}'.toUpperCase()}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5)),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _levelCard() {
    final c = _levelColor;
    final text = _level >= 2 ? 'Email and identity verified. You can transfer and convert airtime to cash.' : (_level == 1 ? 'Verify your BVN to reach Level 2 and unlock Transfer and Airtime to Cash.' : 'Verify your email to reach Level 1, then your BVN for Level 2.');
    return Material(
      color: c.withOpacity(0.08),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: _level >= 2 ? null : _openLevel,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  width: 44, height: 44,
                  decoration: BoxDecoration(color: c.withOpacity(0.14), shape: BoxShape.circle),
                  child: Icon(_level >= 2 ? Icons.verified : Icons.shield_outlined, color: c),
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Account Level', style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
                  Text('Level $_level', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c)),
                ])),
                if (_level < 2) Icon(Icons.chevron_right, color: c),
              ]),
              const SizedBox(height: 12),
              // three-step progress
              Row(children: [
                for (var i = 0; i < 3; i++) ...[
                  Expanded(child: Container(height: 6, decoration: BoxDecoration(color: i <= _level ? c : Colors.black12, borderRadius: BorderRadius.circular(6)))),
                  if (i < 2) const SizedBox(width: 6),
                ],
              ]),
              const SizedBox(height: 10),
              Text(text, style: const TextStyle(fontSize: 12.5, color: Colors.black87, height: 1.45)),
              if (_level == 0 || (_level < 2 && ServiceFlags.on('level2_verify'))) ...[
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: c, minimumSize: const Size.fromHeight(44)),
                  onPressed: _openLevel,
                  child: Text(_level == 0 ? 'Verify email' : 'Verify BVN'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(String title, List<Widget> rows) {
    return Container(
      margin: const EdgeInsets.only(top: 14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.black12.withOpacity(0.08))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(18, 14, 18, 4), child: Text(title.toUpperCase(), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: Colors.black45))),
          ...rows,
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  Widget _row(IconData icon, String label, String value, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      child: Row(
        children: [
          Icon(icon, size: 20, color: Colors.black45),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 12, color: Colors.black54)),
            const SizedBox(height: 1),
            Text(value.isEmpty ? '-' : value, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: Colors.black87)),
          ])),
          if (trailing != null) trailing,
        ],
      ),
    );
  }

  Widget _tick(bool ok) => Icon(ok ? Icons.check_circle : Icons.cancel_outlined, size: 20, color: ok ? const Color(0xFF1B7F4B) : Colors.black38);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final name = '${_user['full_name'] ?? ''}';
    final emailOk = _user['email_verified'] == true;
    final bvnOk = _level >= 2;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7F5),
      appBar: AppBar(title: const Text('My Details'), backgroundColor: const Color(0xFFF4F7F5), surfaceTintColor: Colors.transparent),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                children: [
                  _header(cs, name),
                  const SizedBox(height: 14),
                  _levelCard(),
                  _section('Personal details', [
                    _row(Icons.person_outline, 'Full name', name),
                    _row(Icons.alternate_email, 'Username', '${_user['username'] ?? ''}'),
                    _row(Icons.phone_outlined, 'Phone number', '${_user['phone'] ?? ''}'),
                    _row(Icons.mail_outline, 'Email address', '${_user['email'] ?? ''}'),
                  ]),
                  _section('Verification', [
                    _row(Icons.mark_email_read_outlined, 'Email', emailOk ? 'Verified' : 'Not verified', trailing: _tick(emailOk)),
                    _row(Icons.badge_outlined, 'BVN', bvnOk ? '${_user['bvn_masked'] ?? 'Verified'}' : (_user['kyc_pending'] == true ? 'Pending review' : 'Not verified'), trailing: _tick(bvnOk)),
                  ]),
                  const Padding(
                    padding: EdgeInsets.all(14),
                    child: Text('Each email address, phone number and username belongs to one account only. To change any of these details, please contact support.', style: TextStyle(fontSize: 12.5, color: Colors.black54, height: 1.5)),
                  ),
                ],
              ),
            ),
    );
  }
}
