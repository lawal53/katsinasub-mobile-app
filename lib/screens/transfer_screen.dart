import '../services/service_flags.dart';
import '../widgets/service_off.dart';
import 'dart:async';
import 'package:flutter/material.dart' hide Text;
import '../widgets/beneficiary_picker.dart';
import '../widgets/voucher_widgets.dart';
import '../l10n.dart';
import '../currency.dart';
import '../widgets/pin_field.dart';
import '../purchase_result.dart';
import '../services/api_service.dart';
import 'verify_contact_screen.dart';
import 'identity_verification_screen.dart';
import 'transfer_limit_request_screen.dart';
import 'receipt_screen.dart';
import '../widgets/history_list.dart';

/// "Transfer" — send wallet money to another customer by their email, phone number, or username.
/// Same rules as the website: the sender must have a verified email, and is capped at their own transfer limit.
///
/// Layout (like a bank app): a recipient box, then "Recents" (the people you last sent money to or received from)
/// and "Favourites" (saved people). Tap any person to send to them again.
class TransferScreen extends StatefulWidget {
  const TransferScreen({super.key});
  @override
  State<TransferScreen> createState() => _TransferScreenState();
}

class _TransferScreenState extends State<TransferScreen> {
  final _api = ApiService();
  final _identifierCtrl = TextEditingController();
  final _saveBen = ValueNotifier<bool>(false);
  final _amountCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();

  bool _loading = true;
  bool _busy = false;
  int _kycLevel = 2; // transfers need Level 2 (email + BVN); the server checks it too
  bool get _emailVerified => _kycLevel >= 2; // name kept: "allowed to transfer"
  double _limit = 50000;
  List<dynamic> _history = [];
  List<dynamic> _recents = [];
  List<dynamic> _favourites = [];
  String? _recipientPreview;
  bool? _recipientFound;
  Timer? _lookupDebounce;

  int _step = 0; // 0 = choose recipient, 1 = amount + PIN
  int _tab = 0; // 0 = Recents, 1 = Favourites
  bool _showAllRecents = false;
  bool _autoNext = false; // set when a person is tapped in the lists: jump to the amount step once verified

  @override
  void initState() {
    super.initState();
    _amountCtrl.addListener(() { if (mounted) setState(() {}); });
    _load();
    _identifierCtrl.addListener(_onIdentifierChanged);
  }

  @override
  void dispose() {
    _lookupDebounce?.cancel();
    _identifierCtrl.removeListener(_onIdentifierChanged);
    _identifierCtrl.dispose();
    _amountCtrl.dispose();
    _pinCtrl.dispose();
    _saveBen.dispose();
    super.dispose();
  }

  // Live "who am I sending to" preview — looks up the matching user's name as the sender types.
  void _onIdentifierChanged() {
    final q = _identifierCtrl.text.trim();
    _lookupDebounce?.cancel();
    if (q.length < 3) {
      setState(() { _recipientPreview = null; _recipientFound = null; });
      return;
    }
    _lookupDebounce = Timer(const Duration(milliseconds: 350), () async {
      final res = await _api.lookupTransferRecipient(q);
      if (!mounted || _identifierCtrl.text.trim() != q) return;
      setState(() {
        if (res['found'] == true) {
          _recipientFound = true;
          _recipientPreview = res['name'];
          if (_autoNext) { _step = 1; _autoNext = false; }
        } else {
          _recipientFound = false;
          _recipientPreview = 'No user found with that email, phone number, or username.';
          _autoNext = false;
        }
      });
    });
  }

  void _applyHistory(Map<String, dynamic>? hist) {
    if (hist == null || hist['success'] != true) return;
    _history = (hist['transfers'] as List<dynamic>?) ?? [];
    _recents = (hist['recents'] as List<dynamic>?) ?? [];
  }

  Future<void> _load() async {
    // Show what we already have straight away (no spinner), then update quietly.
    final cMe = _api.peekMe();
    final cHist = _api.peekKey('transfer_history');
    if (cMe != null && cMe['success'] == true && mounted) {
      setState(() {
        _kycLevel = (cMe['user']['kyc_level'] as num?)?.toInt() ?? (cMe['user']['email_verified'] == true ? 1 : 0);
        _limit = ((cMe['user']['transfer_limit'] as num?)?.toDouble()) ?? 50000;
        _applyHistory(cHist);
        _loading = false;
      });
    }
    final results = await Future.wait([_api.me(), _api.transferHistory(), _api.beneficiaries('transfer')]);
    final me = results[0] as Map<String, dynamic>;
    final hist = results[1] as Map<String, dynamic>;
    final favs = results[2] as List<dynamic>;
    if (!mounted) return;
    setState(() {
      if (me['success'] == true) {
        _kycLevel = (me['user']['kyc_level'] as num?)?.toInt() ?? (me['user']['email_verified'] == true ? 1 : 0);
        _limit = ((me['user']['transfer_limit'] as num?)?.toDouble()) ?? 50000;
      }
      if (hist['success'] == true) {
        _applyHistory(hist);
      } else {
        _history = [];
        _recents = [];
      }
      _favourites = favs;
      _loading = false;
    });
  }

  // A person was tapped in Recents / Favourites: put them in the box and go straight to the amount.
  void _pick(String identifier) {
    if (!_emailVerified || identifier.trim().isEmpty) return;
    setState(() {
      _autoNext = true;
      _step = 0;
      _recipientPreview = null;
      _recipientFound = null;
    });
    if (_identifierCtrl.text.trim() == identifier.trim()) {
      // same text: the listener will not fire, so look up directly
      _identifierCtrl.text = '';
    }
    _identifierCtrl.text = identifier.trim();
  }

  Future<void> _submit() async {
    final amount = parseAmount(_amountCtrl.text);
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter the amount to send.')));
      return;
    }
    setState(() => _busy = true);
    Map<String, dynamic> res;
    try {
      res = await _api.transfer(
        identifier: _identifierCtrl.text.trim(),
        amount: amount,
        transactionPin: _pinCtrl.text,
      );
    } catch (e) {
      res = {'success': false, 'message': 'Could not reach the server. Please check your connection.'};
    }
    setState(() => _busy = false);
    if (!mounted) return;
    if (res['success'] == true && _saveBen.value) {
      var nm = '';
      if (_recipientFound == true && _recipientPreview != null) nm = _recipientPreview!;
      saveBeneficiary(type: 'transfer', value: _identifierCtrl.text.trim(), name: nm);
    }
    await showPurchaseResult(context, res);
    if (res['success'] == true) {
      _identifierCtrl.clear();
      _amountCtrl.clear();
      _pinCtrl.clear();
      _saveBen.value = false;
      setState(() { _step = 0; _recipientPreview = null; _recipientFound = null; });
      _load();
    }
  }

  Future<void> _removeFavourite(dynamic f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Remove favourite?'),
        content: Text('${f['name'] ?? f['value']}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok == true) {
      await _api.deleteBeneficiary(int.tryParse('${f['id']}') ?? 0);
      _load();
    }
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts[0].substring(0, 1).toUpperCase();
    return (parts[0].substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
  }

  Widget _avatar(String name, Color color) {
    return CircleAvatar(
      radius: 24,
      backgroundColor: color.withOpacity(0.14),
      child: Text(_initials(name), style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 15)),
    );
  }

  Widget _personTile({required String name, required String subtitle, required VoidCallback onTap, Widget? trailing, required Color color}) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            _avatar(name, color),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
                ],
              ),
            ),
            if (trailing != null) trailing,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!ServiceFlags.on('transfer')) return const ServiceOffScreen(title: 'Transfer');
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final color = Theme.of(context).colorScheme.primary;

    return Scaffold(
      backgroundColor: const Color(0xFFF0F1F3),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        title: const Text('Transfer'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _TransferHistoryPage(history: _history))),
            child: Text('History', style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 16)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          if (!_emailVerified)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(color: const Color(0xFFFDECEC), borderRadius: BorderRadius.circular(14)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_kycLevel == 0
                      ? 'To transfer you need a Level 2 account. Verify your email first, then verify your identity with your BVN.'
                      : 'To transfer you need a Level 2 account. Verify your identity with your BVN.', style: const TextStyle(color: Color(0xFFB3261E))),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () async {
                      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _kycLevel == 0 ? const VerifyContactScreen(type: 'email') : const IdentityVerificationScreen()));
                      await _api.me();
                      _load();
                    },
                    child: Text(_kycLevel == 0 ? 'Verify email' : 'Verify BVN'),
                  ),
                ],
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: color.withOpacity(0.10), borderRadius: BorderRadius.circular(16)),
            child: Row(
              children: [
                Icon(Icons.bolt_rounded, color: color, size: 22),
                const SizedBox(width: 10),
                Expanded(child: Text('Instant, free transfers to other KATSINASUB users', style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 14.5))),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
            child: Row(
              children: [
                Expanded(child: Text('Your daily limit: ₦${nairaAmount(_limit)}', style: const TextStyle(fontSize: 12.5, color: Colors.black54))),
                TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 30)),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TransferLimitRequestScreen())),
                  child: const Text('Request a higher limit', style: TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
          ),

          // ---------- main card ----------
          Container(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
            child: AbsorbPointer(
              absorbing: !_emailVerified,
              child: Opacity(
                opacity: _emailVerified ? 1 : 0.5,
                child: _step == 0 ? _recipientStep(color) : _amountStep(color),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // ---------- recents / favourites ----------
          Container(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _tabButton('Recents', 0, color),
                    const SizedBox(width: 26),
                    _tabButton('Favourites', 1, color),
                  ],
                ),
                const Divider(height: 1),
                if (_tab == 0) ..._recentsList(color) else ..._favouritesList(color),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabButton(String label, int index, Color color) {
    final on = _tab == index;
    return InkWell(
      onTap: () => setState(() => _tab = index),
      child: Container(
        padding: const EdgeInsets.fromLTRB(0, 14, 0, 10),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: on ? color : Colors.transparent, width: 3))),
        child: Text(label, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: on ? color : Colors.black54)),
      ),
    );
  }

  // Step 1: who are you sending to?
  Widget _recipientStep(Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Recipient Account', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        TextField(
          controller: _identifierCtrl,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            hintText: tr('Email, phone number, or username'),
            hintStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w400),
            enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: color, width: 1.5)),
            focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: color, width: 2)),
            suffixIcon: _identifierCtrl.text.isEmpty ? null : IconButton(icon: const Icon(Icons.cancel, size: 20, color: Colors.black26), onPressed: () => _identifierCtrl.clear()),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Image.asset('assets/logo.png', width: 38, height: 38, fit: BoxFit.contain),
            const SizedBox(width: 14),
            const Expanded(child: Text('KATSINASUB Wallet', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500))),
          ],
        ),
        const Divider(height: 22),
        if (_recipientPreview != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(color: (_recipientFound == true ? color : Colors.red).withOpacity(0.08), borderRadius: BorderRadius.circular(10)),
            child: Row(
              children: [
                Icon(_recipientFound == true ? Icons.check_circle : Icons.error_outline, color: _recipientFound == true ? color : Colors.red, size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _recipientFound == true ? _recipientPreview!.toUpperCase() : _recipientPreview!,
                    style: TextStyle(fontSize: _recipientFound == true ? 17 : 13.5, fontWeight: FontWeight.w700, color: _recipientFound == true ? color : Colors.red),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          height: 56,
          child: FilledButton(
            style: FilledButton.styleFrom(shape: const StadiumBorder()),
            onPressed: _recipientFound == true ? () => setState(() => _step = 1) : null,
            child: const Text('Next', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
          ),
        ),
      ],
    );
  }

  // Step 2: how much? (recipient is shown on top and can be changed)
  Widget _amountStep(Color color) {
    final name = _recipientPreview ?? _identifierCtrl.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _avatar(name, color),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name.toUpperCase(), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  Text(_identifierCtrl.text.trim(), style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
                ],
              ),
            ),
            TextButton(onPressed: () => setState(() => _step = 0), child: const Text('Change')),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _amountCtrl,
          keyboardType: TextInputType.number,
          inputFormatters: [ThousandsInputFormatter()],
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          decoration: InputDecoration(labelText: tr('Amount (₦)'), prefixText: '₦ ', border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final a in [500, 1000, 2000, 5000, 10000, 20000])
              ActionChip(label: Text('₦${nairaAmount(a).replaceAll('.00', '')}'), onPressed: () => setState(() => _amountCtrl.text = nairaAmount(a).replaceAll('.00', ''))),
          ],
        ),
        PinField(controller: _pinCtrl),
        if (parseAmount(_amountCtrl.text) > 0) ...[
          const SizedBox(height: 12),
          OrderSummaryCard(
            item: 'Transfer to ${_recipientPreview ?? 'KATSINASUB user'}',
            priceLabel: 'Amount to send',
            price: parseAmount(_amountCtrl.text),
            toPay: parseAmount(_amountCtrl.text),
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            ValueListenableBuilder<bool>(
              valueListenable: _saveBen,
              builder: (_, v, __) => Checkbox(value: v, onChanged: (x) => _saveBen.value = x ?? false),
            ),
            const Expanded(child: Text('Add to favourites')),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          height: 56,
          child: FilledButton(
            style: FilledButton.styleFrom(shape: const StadiumBorder()),
            onPressed: _busy ? null : _submit,
            child: _busy ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Text('Send Transfer', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
          ),
        ),
      ],
    );
  }

  List<Widget> _recentsList(Color color) {
    if (_recents.isEmpty) {
      return [const Padding(padding: EdgeInsets.symmetric(vertical: 26), child: Center(child: Text('No recent transfers yet.', style: TextStyle(color: Colors.black54))))];
    }
    final list = _showAllRecents ? _recents : _recents.take(3).toList();
    return [
      for (final r in list)
        _personTile(
          name: '${r['name']}',
          subtitle: [if ('${r['phone'] ?? ''}'.isNotEmpty) '${r['phone']}', 'KATSINASUB'].join('  ·  '),
          color: color,
          onTap: () => _pick('${r['identifier']}'),
          trailing: const Icon(Icons.chevron_right, color: Colors.black26),
        ),
      if (_recents.length > 3)
        Center(
          child: TextButton.icon(
            onPressed: () => setState(() => _showAllRecents = !_showAllRecents),
            icon: Icon(_showAllRecents ? Icons.expand_less : Icons.chevron_right),
            label: Text(_showAllRecents ? 'Show less' : 'View All'),
          ),
        ),
    ];
  }

  List<Widget> _favouritesList(Color color) {
    if (_favourites.isEmpty) {
      return [const Padding(padding: EdgeInsets.symmetric(vertical: 26), child: Center(child: Text('No favourites yet. Tick "Add to favourites" when you send.', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54))))];
    }
    return [
      for (final f in _favourites)
        _personTile(
          name: ('${f['name'] ?? ''}'.trim().isEmpty) ? '${f['value']}' : '${f['name']}',
          subtitle: '${f['value']}',
          color: color,
          onTap: () => _pick('${f['value']}'),
          trailing: IconButton(icon: const Icon(Icons.star, color: Color(0xFFF5A623)), onPressed: () => _removeFavourite(f)),
        ),
    ];
  }
}

/// Full list of past transfers. Tapping a payment you sent offers to send to that person again.
class _TransferHistoryPage extends StatelessWidget {
  final List<dynamic> history;
  const _TransferHistoryPage({required this.history});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F1F3),
      appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.white, title: const Text('Transfer History')),
      body: history.isEmpty
          ? const Center(child: Text('No transfers yet.'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                HistoryList(items: history, builder: (t) => Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: ListTile(
                      // Tapping a transfer opens its receipt.
                      onTap: ('${t['reference'] ?? ''}'.isEmpty) ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptScreen(reference: '${t['reference']}'))),
                      title: Text(t['direction'] == 'out' ? 'To ${t['other_party']}' : 'From ${t['other_party']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('${t['created_at']}', style: const TextStyle(fontSize: 12)),
                      trailing: Text(
                        '${t['direction'] == 'out' ? '-' : '+'}₦${nairaAmount(t['amount'])}',
                        style: TextStyle(fontWeight: FontWeight.bold, color: t['direction'] == 'out' ? Colors.red : Colors.green),
                      ),
                    ),
                  )),
              ],
            ),
    );
  }
}
