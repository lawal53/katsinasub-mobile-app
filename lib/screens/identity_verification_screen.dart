import '../purchase_result.dart';
import '../services/service_flags.dart';
import '../widgets/service_off.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import '../l10n.dart';
import '../currency.dart';
import '../services/api_service.dart';
import 'verify_contact_screen.dart';

/// Account level screen: Level 0 (email not verified), Level 1 (email verified),
/// Level 2 (BVN + date of birth verified through Monnify).
/// Level only matters for Transfer and Airtime to Cash; every other service works at any level.
class IdentityVerificationScreen extends StatefulWidget {
  const IdentityVerificationScreen({super.key});
  @override
  State<IdentityVerificationScreen> createState() => _IdentityVerificationScreenState();
}

class _IdentityVerificationScreenState extends State<IdentityVerificationScreen> {
  final _api = ApiService();
  final _bvnCtrl = TextEditingController();
  final _dobCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  DateTime? _dob;
  bool _consent = false;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _pendingMsg;
  Map<String, dynamic> _s = {};

  int get _level => (_s['kyc_level'] as num?)?.toInt() ?? 0;

  @override
  void initState() {
    super.initState();
    final cached = _api.peekMe();
    if (cached != null && cached['user'] is Map) {
      _s = Map<String, dynamic>.from(cached['user']);
      _phoneCtrl.text = '${_s['phone'] ?? ''}';
      _loading = false;
    }
    _load();
  }

  @override
  void dispose() {
    _bvnCtrl.dispose();
    _dobCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await _api.kycStatus();
      if (!mounted) return;
      setState(() {
        if (res['success'] == true) _s = res;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickDob() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(now.year - 25, 1, 1),
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'Date of birth on your BVN',
    );
    if (picked == null) return;
    setState(() {
      _dob = picked;
      _dobCtrl.text = _fmtDob(picked);
    });
  }

  String _fmtDob(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _submit() async {
    final bvn = _bvnCtrl.text.trim();
    if (bvn.length != 11) { setState(() => _error = 'Enter your 11-digit BVN.'); return; }
    if (_dob == null) { setState(() => _error = 'Choose your date of birth.'); return; }
    final phone = _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (phone.length < 11) { setState(() => _error = 'Enter the phone number registered with your BVN (11 digits).'); return; }
    if (!_consent) { setState(() => _error = 'Please tick the box to allow us to check your BVN.'); return; }
    setState(() { _busy = true; _error = null; });
    Map<String, dynamic> res;
    try {
      res = await _api.verifyBvnKyc(bvn: bvn, dob: _fmtDob(_dob!), phone: phone, consent: _consent);
    } catch (_) {
      res = {'success': false, 'message': 'Could not reach the server. Please check your connection.'};
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (res['kyc_level'] != null) _s = res;
    });
    if (res['success'] == true) {
      _bvnCtrl.clear();
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.verified, color: Colors.green, size: 48),
          title: const Text('Verification successful'),
          content: Text('${res['message'] ?? 'Your account is now Level 2.'}'),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
    } else if (res['pending'] == true) {
      // A wrong BVN gets ONE answer; the request now waits for the admin and cannot be sent again.
      setState(() { _pendingMsg = '${res['message'] ?? ''}'; _s = {..._s, 'kyc_pending': true}; });
      await showPurchaseResult(context, {'success': true, 'status': 'pending', 'message': _pendingMsg});
    } else {
      await showPurchaseResult(context, {'success': false, 'message': res['message'] ?? 'Verification failed. Please try again.'});
    }
  }

  Widget _stepDot(int lvl, String label) {
    final done = _level >= lvl;
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: done ? cs.primary : Colors.grey.shade300,
            child: done ? const Icon(Icons.check, size: 18, color: Colors.white) : Text('$lvl', style: const TextStyle(color: Colors.black54, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 4),
          Text('Level $lvl', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: done ? cs.primary : Colors.black54)),
          Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10.5, color: Colors.black54)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!ServiceFlags.on('level2_verify')) return const ServiceOffScreen(title: 'Account Verification');
    final cs = Theme.of(context).colorScheme;
    final limit2 = (_s['level2_transfer_limit'] as num?)?.toDouble() ?? 500000;
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7F5),
      appBar: AppBar(title: const Text('Account Level'), backgroundColor: const Color(0xFFF4F7F5), surfaceTintColor: Colors.transparent),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24), border: Border.all(color: Colors.black12.withOpacity(0.08))),
                    child: Column(
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [_stepDot(0, 'Email not verified'), _stepDot(1, 'Email verified'), _stepDot(2, 'BVN verified')],
                        ),
                        const SizedBox(height: 14),
                        Text('You are on Level $_level', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Text('Your level never stops you from using Data, Airtime, Cable, Electricity and our other services. Only Transfer and Airtime to Cash need Level 2.', style: TextStyle(fontSize: 12.5, color: Colors.black54, height: 1.5)),
                  ),
                  const SizedBox(height: 14),
                  if (_level >= 2) _doneCard(cs) else if (_level == 0) _emailCard() else if (_s['kyc_pending'] == true) _pendingCard() else _bvnForm(cs, limit2),
                ],
              ),
            ),
    );
  }

  Widget _doneCard(ColorScheme cs) {
    final masked = '${_s['bvn_masked'] ?? ''}';
    final limit = (_s['transfer_limit'] as num?)?.toDouble() ?? 500000;
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: Colors.black12.withOpacity(0.08))),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(children: [Icon(Icons.verified, color: Colors.green), SizedBox(width: 8), Text('Identity verified', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))]),
            const SizedBox(height: 10),
            if (masked.isNotEmpty) Text('BVN: $masked'),
            const SizedBox(height: 4),
            Text('Daily transfer limit: ₦${nairaAmount(limit)}'),
          ],
        ),
      ),
    );
  }

  Widget _pendingCard() {
    return Card(
      elevation: 0,
      color: const Color(0xFFFFF7E6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: Color(0xFFF5B82E))),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(children: [Icon(Icons.hourglass_top, color: Color(0xFFD97706)), SizedBox(width: 8), Expanded(child: Text('Your BVN request is pending review', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)))]),
            const SizedBox(height: 10),
            Text(_pendingMsg ?? 'Your request is now PENDING review. Our team will check it and you will be notified. Please do not submit again - you cannot send another request until it has been reviewed.', style: const TextStyle(fontSize: 13.5, height: 1.5)),
          ],
        ),
      ),
    );
  }

  Widget _emailCard() {
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: Colors.black12.withOpacity(0.08))),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Verify your email first', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            const Text('Reach Level 1 by verifying your email. After that you can verify your BVN for Level 2.', style: TextStyle(fontSize: 13, height: 1.5)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const VerifyContactScreen(type: 'email')));
                await _api.me();
                _load();
              },
              child: const Text('Verify email'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bvnForm(ColorScheme cs, double limit2) {
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: Colors.black12.withOpacity(0.08))),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Verify with your BVN', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text('Reach Level 2 to unlock Transfer and Airtime to Cash, and a daily transfer limit of ₦${nairaAmount(limit2)}. Enter your BVN, your date of birth and the phone number registered with your BVN, exactly as they are on your BVN record. Your BVN is kept private and is never shown in full. Dial *565*0# on your registered phone number to see your BVN.', style: const TextStyle(fontSize: 12.5, color: Colors.black54, height: 1.5)),
            const SizedBox(height: 14),
            TextField(
              controller: _bvnCtrl,
              keyboardType: TextInputType.number,
              maxLength: 11,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'BVN (11 digits)', border: OutlineInputBorder(), counterText: ''),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _dobCtrl,
              readOnly: true,
              onTap: _pickDob,
              decoration: const InputDecoration(labelText: 'Date of birth', hintText: 'Tap to choose', border: OutlineInputBorder(), suffixIcon: Icon(Icons.calendar_today_outlined)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              maxLength: 14,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+]'))],
              decoration: const InputDecoration(labelText: 'Phone number registered with your BVN', hintText: '08012345678', border: OutlineInputBorder(), counterText: ''),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _consent,
              onChanged: (v) => setState(() => _consent = v == true),
              title: const Text('I agree that KATSINASUB may check my BVN and date of birth with Monnify to verify my identity.', style: TextStyle(fontSize: 12.5)),
            ),
            const Text('The name on your KATSINASUB account must match the name on your BVN.', style: TextStyle(fontSize: 12, color: Colors.black54)),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFFDECEC), borderRadius: BorderRadius.circular(12)),
                child: Text(_error!, style: const TextStyle(color: Color(0xFFB3261E), fontSize: 13)),
              ),
            ],
            const SizedBox(height: 14),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: _busy ? null : _submit,
              child: _busy ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Verify'),
            ),
          ],
        ),
      ),
    );
  }
}
