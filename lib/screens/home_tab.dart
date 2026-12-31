import '../services/service_flags.dart';
import 'package:flutter/material.dart' hide Text;
import '../l10n.dart';
import '../currency.dart';
import '../theme.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../services/api_service.dart';
import '../widgets/one_time_promo_dialog.dart';
import 'bulk_buy_screen.dart';
import 'wallet_summary_screen.dart';
import 'buy_data_screen.dart';
import 'buy_airtime_screen.dart';
import 'buy_cable_screen.dart';
import 'buy_electricity_screen.dart';
import 'buy_exam_pin_screen.dart';
import 'bulk_sms_screen.dart';
import 'nin_verification_screen.dart';
import 'bvn_verification_screen.dart';
import 'custom_service_screen.dart';
import 'special_service_screen.dart';
import 'custom_service_orders_screen.dart';
import 'card_printing_screen.dart';
import 'airtime_to_cash_screen.dart';
import 'bonus_transfer_screen.dart';
import 'account_settings_screen.dart';
import 'referral_screen.dart';
import 'notifications_screen.dart';
import 'verify_contact_screen.dart';
import 'fund_wallet_screen.dart';
import 'transfer_screen.dart';
import 'checkout_webview_screen.dart';
import 'fund_wallet_screen.dart';
import 'support_menu.dart';
import 'my_details_screen.dart';
import 'identity_verification_screen.dart';

import 'rewards_screen.dart';
import '../widgets/marquee_banner.dart';
import '../services/live_refresh.dart';

class HomeTab extends StatefulWidget {
  final void Function(int) onSelectTab;
  const HomeTab({super.key, required this.onSelectTab});
  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab>  with LiveRefresh, WidgetsBindingObserver {
  DateTime? _leftAt;

  /// The admin's repeating popup: on app open, when coming back to the app, and on pull-to-refresh.
  Future<void> _showRepeatPopup() async {
    try {
      final res = await _api.me(forceRefresh: true);
      final popup = res['repeat_popup'];
      if (!mounted || res['success'] != true || popup is! Map) return;
      await OneTimePromoManager.maybeShow(context, Map<String, dynamic>.from(popup), repeat: true);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _leftAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed && _leftAt != null) {
      // A quick trip away (file picker, copying a number) is not "opening the app" again.
      final away = DateTime.now().difference(_leftAt!);
      _leftAt = null;
      if (away > const Duration(seconds: 30) && (ModalRoute.of(context)?.isCurrent ?? false)) _showRepeatPopup();
    }
  }

  @override
  void onLiveRefresh() { _load(); }

  final _api = ApiService();
  Map<String, dynamic>? _user;
  String _notice = '';
  String _goodNews = '';
  Map<String, dynamic> _dataUsage = {};
  List<Map<String, dynamic>> _special = []; // Smile / Alpha / Kirani
  bool _loading = true;
  bool _balanceHidden = false;
  static const _hideKey = 'balance_hidden';
  static const _secure = FlutterSecureStorage();

  @override
  void initState() {
    super.initState();
    _restoreBalanceHidden();
    final c = _api.peekMe();
    if (c != null && c['success'] == true) {
      _user = c['user'];
      ServiceFlags.update(c);
      _notice = '${c['home_notice'] ?? c['home_notice_text'] ?? ''}'.trim();
      _goodNews = _extractGoodNews(c['good_news'] ?? c['home_good_news']);
      _dataUsage = c['data_usage'] is Map ? Map<String, dynamic>.from(c['data_usage']) : {};
      _loading = false;
    }
    _load();
    WidgetsBinding.instance.addObserver(this);
    _showRepeatPopup();
  }

  String _extractGoodNews(dynamic raw) {
    if (raw == null) return '';
    if (raw is Map) {
      final m = '${raw['message'] ?? raw['text'] ?? raw['title'] ?? ''}'.trim();
      return m;
    }
    return '$raw'.trim();
  }

  Future<void> _restoreBalanceHidden() async {
    try {
      final v = await _secure.read(key: _hideKey);
      if (mounted && v == '1') setState(() => _balanceHidden = true);
    } catch (_) {}
  }

  // Hides the wallet balance AND the bonus balance together.
  Future<void> _toggleBalanceHidden() async {
    setState(() => _balanceHidden = !_balanceHidden);
    try { await _secure.write(key: _hideKey, value: _balanceHidden ? '1' : '0'); } catch (_) {}
  }

  Future<void> _loadSpecial() async {
    final r = await _api.customServices();
    if (!mounted || r['success'] != true) return;
    setState(() => _special = [for (final x in (r['services'] as List? ?? [])) if (x['kind'] == 'special') Map<String, dynamic>.from(x)]);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    _loadSpecial();
    if (forceRefresh) {
      await _api.refreshAll();
    }
    final meRes = await _api.me(forceRefresh: forceRefresh);
    if (!mounted) return;
    if (meRes['success'] == true) ServiceFlags.update(meRes);
    setState(() {
      _user = meRes['success'] == true ? meRes['user'] : _user;
      _notice = meRes['success'] == true ? '${meRes['home_notice'] ?? meRes['home_notice_text'] ?? ''}'.trim() : _notice;
      _goodNews = meRes['success'] == true ? _extractGoodNews(meRes['good_news'] ?? meRes['home_good_news']) : _goodNews;
      _dataUsage = meRes['data_usage'] is Map ? Map<String, dynamic>.from(meRes['data_usage']) : {};
      _loading = false;
    });
    // Nothing could be loaded yet (e.g. a weak network right after login): try again shortly, quietly.
    if (meRes['success'] != true && _user == null) {
      Future.delayed(const Duration(seconds: 3), () { if (mounted && _user == null) _load(); });
    }
  }

  Future<void> _openAndRefresh(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    _load();
  }

  void _comingSoon(String title) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: const Text('This feature is coming soon.'),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
  }

  void _chooser(String title, List<(IconData, String, VoidCallback)> options) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(padding: const EdgeInsets.all(16), child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
            for (final o in options)
              ListTile(
                leading: Icon(o.$1),
                title: Text(o.$2),
                onTap: () { Navigator.pop(ctx); o.$3(); },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final cs = Theme.of(context).colorScheme;
    final unread = (_user?['unread_notifications'] ?? 0) as int;
    final balanceText = _balanceHidden ? '****' : '\u20a6${nairaAmount(_user?['wallet_balance'])}';
    final bonus = double.tryParse('${_user?['bonus_balance'] ?? 0}') ?? 0;
    final bonusText = _balanceHidden ? 'Bonus: ****' : 'Bonus: ₦${nairaAmount(_user?['bonus_balance'])}';

    return Scaffold(
      appBar: AppBar(
        // The three-line menu is gone (everything in it lives in Profile). A circle with the customer's first
        // initial (same as the Profile page) takes its place; tapping it opens My Details, where the customer
        // sees all their details and their account level.
        automaticallyImplyLeading: false,
        leadingWidth: 60,
        leading: Padding(
          padding: const EdgeInsets.only(left: 12, top: 8, bottom: 8),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => _openAndRefresh(const MyDetailsScreen()),
            child: CircleAvatar(
              radius: 20,
              backgroundColor: cs.primary,
              child: Text(
                (('${_user?['full_name'] ?? ''}').trim().isNotEmpty ? ('${_user?['full_name']}').trim()[0].toUpperCase() : '?'),
                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
        title: Text('Hi, ${_user?['full_name']?.split(' ')?.first ?? ''}'),
        actions: [
          ValueListenableBuilder<ThemeMode>(
            valueListenable: AppTheme.notifier,
            builder: (context, mode, __) => IconButton(
              icon: Icon(mode == ThemeMode.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
              tooltip: 'Dark mode',
              onPressed: AppTheme.toggle,
            ),
          ),
          Stack(
            alignment: Alignment.center,
            children: [
              IconButton(icon: const Icon(Icons.notifications_outlined), onPressed: () => _openAndRefresh(const NotificationsScreen())),
              if (unread > 0)
                Positioned(
                  right: 2, top: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                    constraints: const BoxConstraints(minWidth: 18),
                    decoration: BoxDecoration(color: const Color(0xFFFF4D4F), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white, width: 1.5)),
                    child: Text(unread > 99 ? '99+' : '$unread', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async { final ok = await _api.refreshAll(); await _load(); if (mounted) showRefreshResult(context, ok); _showRepeatPopup(); },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_notice.isNotEmpty) ...[MarqueeBanner(text: _notice, kind: BannerKind.notice), const SizedBox(height: 10)],
            if (_goodNews.isNotEmpty) ...[MarqueeBanner(text: _goodNews, kind: BannerKind.goodNews), const SizedBox(height: 12)],
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [cs.primaryContainer, cs.primaryContainer.withOpacity(0.55)]),
                boxShadow: [BoxShadow(color: cs.primary.withOpacity(0.18), blurRadius: 16, offset: const Offset(0, 6))],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text('Wallet Balance', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      const SizedBox(width: 8),
                      InkWell(onTap: _toggleBalanceHidden, child: Icon(_balanceHidden ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(balanceText, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900)),
                  if (bonus > 0 && ServiceFlags.on('bonus_transfer')) ...[
                    const SizedBox(height: 4),
                    InkWell(
                      onTap: () => _openAndRefresh(const BonusTransferScreen()),
                      child: Text('$bonusText – tap to move to wallet', style: TextStyle(fontSize: 13, color: cs.primary, fontWeight: FontWeight.w700)),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
                          onPressed: () => _openAndRefresh(const FundWalletScreen()),
                          child: const Text('Fund Wallet'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
                          onPressed: () => _openAndRefresh(const WalletSummaryScreen()),
                          child: const Text('Summary'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(height: 1, color: cs.primary.withOpacity(0.25)),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Data Today ${_dataUsage['today'] ?? '0MB'}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                      Text('All Time ${_dataUsage['all_time'] ?? '0MB'}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (_user?['email_verified'] == false)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFFDF1D6), borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    children: [
                      Expanded(child: Text('Your email is not verified yet.', style: TextStyle(color: Colors.brown.shade800))),
                      TextButton(onPressed: () => _openAndRefresh(const VerifyContactScreen(type: 'email')), child: const Text('Verify now')),
                    ],
                  ),
                ),
              ),
            Row(
              children: [
                if (ServiceFlags.on('transfer')) Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _openAndRefresh(const TransferScreen()),
                    icon: const Icon(Icons.person_outline, size: 20),
                    label: const Text('Transfer', textAlign: TextAlign.center),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                  ),
                ),
                if (ServiceFlags.on('transfer')) const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _comingSoon('Withdraw'),
                    icon: const Icon(Icons.account_balance, size: 20),
                    label: const Text('Withdraw'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Services', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                TextButton(
                  onPressed: () => _openAndRefresh(AllServicesScreen(onOpen: _openAndRefresh)),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [Text('View All', style: TextStyle(fontWeight: FontWeight.w800)), Icon(Icons.chevron_right)]),
                ),
              ],
            ),
            const SizedBox(height: 6),
            LayoutBuilder(builder: (context, constraints) {
              final width = constraints.maxWidth;
              final crossAxisCount = width >= 900 ? 6 : (width >= 600 ? 5 : 3);
              return GridView.count(
                crossAxisCount: crossAxisCount,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.98,
                children: [
                  if (ServiceFlags.on('data')) ServiceTile(emoji: '📶', label: 'Data', onTap: () => _openAndRefresh(const BuyDataScreen())),
                  if (ServiceFlags.on('airtime')) ServiceTile(emoji: '📱', label: 'Airtime', onTap: () => _openAndRefresh(const BuyAirtimeScreen())),
                  if (ServiceFlags.on('bulk_buy')) ServiceTile(emoji: '📦', label: 'Bulk Buy', onTap: () => _openAndRefresh(const BulkBuyScreen())),
                  if (ServiceFlags.on('exam_pin')) ServiceTile(emoji: '🎓', label: 'Exam Pins', onTap: () => _openAndRefresh(const BuyExamPinScreen())),
                  if (ServiceFlags.on('electricity')) ServiceTile(emoji: '💡', label: 'Electricity', onTap: () => _openAndRefresh(const BuyElectricityScreen())),
                  if (ServiceFlags.on('cable')) ServiceTile(emoji: '📺', label: 'Cable TV', onTap: () => _openAndRefresh(const BuyCableScreen())),
                  if (ServiceFlags.on('bulk_sms')) ServiceTile(emoji: '💬', label: 'Bulk SMS', onTap: () => _openAndRefresh(const BulkSmsScreen())),
                  for (final c in _special)
                    if (ServiceFlags.on('cs_${c['slug']}')) ServiceTile(emoji: '${c['icon']}', label: '${c['name']}', onTap: () => _openAndRefresh(SpecialServiceScreen(slug: '${c['slug']}', title: '${c['name']}'))),
                  ServiceTile(emoji: '👥', label: 'Referral', onTap: () => _openAndRefresh(const ReferralScreen())),
                  if (ServiceFlags.on('cable') || ServiceFlags.on('electricity')) ServiceTile(
                    icon: Icons.verified_user, iconColor: const Color(0xFF1B9E55), label: 'Bill Payment',
                    onTap: () => _chooser('Bill Payment', [
                      if (ServiceFlags.on('cable')) (Icons.tv, 'Cable TV', () => _openAndRefresh(const BuyCableScreen())),
                      if (ServiceFlags.on('electricity')) (Icons.bolt, 'Electricity', () => _openAndRefresh(const BuyElectricityScreen())),
                    ]),
                  ),
                  if (ServiceFlags.on('transfer')) ServiceTile(
                    icon: Icons.sync_alt, iconColor: const Color(0xFF1E6FD9), label: 'Money Transfer',
                    onTap: () => _chooser('Money Transfer', [
                      (Icons.person_outline, 'Transfer', () => _openAndRefresh(const TransferScreen())),
                      (Icons.account_balance, 'Withdraw to Bank (coming soon)', () => _comingSoon('Withdraw')),
                    ]),
                  ),
                ],
              );
            }),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _packageCard() {
    final tier = '${_user?['account_type'] ?? 'regular'}';
    final level = (_user?['kyc_level'] as num?)?.toInt() ?? ((_user?['email_verified'] == true) ? 1 : 0);
    final levelColor = level >= 2 ? Colors.green.shade700 : (level == 1 ? Colors.orange.shade800 : Colors.red.shade600);
    final levelHint = level >= 2 ? 'Verified' : (level == 1 ? 'Verify BVN to reach Level 2' : 'Verify your email');
    final tierDesc = tier == 'api'
        ? "You're on the API tier – you get the best pricing across the platform."
        : tier == 'agent'
            ? "You're on the Agent tier – you enjoy discounted pricing compared to regular users."
            : "You're on the Regular tier. Upgrade your account to enjoy more discounts.";
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Current Package: ${tier.toUpperCase()}'),
          content: Text('$tierDesc\n\nAccount level: Level $level - $levelHint.'),
          actions: [
            if (level == 0 || (level < 2 && ServiceFlags.on('level2_verify'))) TextButton(onPressed: () { Navigator.pop(ctx); _openAndRefresh(level == 0 ? const VerifyContactScreen(type: 'email') : const IdentityVerificationScreen()); }, child: Text(level == 0 ? 'Verify email' : 'Verify BVN')),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      ),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.45), borderRadius: BorderRadius.circular(18)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(child: Text('Current Package: ${tier.toUpperCase()}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(color: levelColor.withOpacity(0.14), borderRadius: BorderRadius.circular(20), border: Border.all(color: levelColor.withOpacity(0.5))),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(level >= 2 ? Icons.verified : Icons.shield_outlined, size: 13, color: levelColor),
                            const SizedBox(width: 4),
                            Text('Level $level', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: levelColor)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(tierDesc, style: const TextStyle(fontSize: 12.5)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}

/// One rounded service tile (emoji or icon + label).
class ServiceTile extends StatelessWidget {
  final String? emoji;
  final IconData? icon;
  final Color? iconColor;
  final String label;
  final VoidCallback onTap;
  const ServiceTile({super.key, this.emoji, this.icon, this.iconColor, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surface,
      borderRadius: BorderRadius.circular(20),
      elevation: 1.5,
      shadowColor: Colors.black26,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              emoji != null ? Text(emoji!, style: const TextStyle(fontSize: 34)) : Icon(icon, size: 36, color: iconColor ?? cs.primary),
              const SizedBox(height: 8),
              Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

/// "View All": every service the app has.
class AllServicesScreen extends StatefulWidget {
  final Future<void> Function(Widget) onOpen;
  const AllServicesScreen({super.key, required this.onOpen});

  @override
  State<AllServicesScreen> createState() => _AllServicesScreenState();
}

class _AllServicesScreenState extends State<AllServicesScreen> {
  List<Map<String, dynamic>> _custom = [];   // services the admin created

  @override
  void initState() {
    super.initState();
    ApiService().customServices().then((r) {
      if (!mounted || r['success'] != true) return;
      setState(() => _custom = [for (final x in (r['services'] as List? ?? [])) Map<String, dynamic>.from(x)]);
    });
  }

  @override
  Widget build(BuildContext context) {
    Future<void> go(Widget w) async {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    }
    final tiles = <ServiceTile>[
      if (ServiceFlags.on('data')) ServiceTile(emoji: '📶', label: 'Data', onTap: () => go(const BuyDataScreen())),
      if (ServiceFlags.on('airtime')) ServiceTile(emoji: '📱', label: 'Airtime', onTap: () => go(const BuyAirtimeScreen())),
      if (ServiceFlags.on('bulk_buy')) ServiceTile(emoji: '📦', label: 'Bulk Buy', onTap: () => go(const BulkBuyScreen())),
      if (ServiceFlags.on('exam_pin')) ServiceTile(emoji: '🎓', label: 'Exam Pins', onTap: () => go(const BuyExamPinScreen())),
      if (ServiceFlags.on('electricity')) ServiceTile(emoji: '💡', label: 'Electricity', onTap: () => go(const BuyElectricityScreen())),
      if (ServiceFlags.on('cable')) ServiceTile(emoji: '📺', label: 'Cable TV', onTap: () => go(const BuyCableScreen())),
      if (ServiceFlags.on('bulk_sms')) ServiceTile(emoji: '💬', label: 'Bulk SMS', onTap: () => go(const BulkSmsScreen())),
      if (ServiceFlags.on('nin')) ServiceTile(emoji: '🆔', label: 'NIN Verify', onTap: () => go(const NinVerificationScreen())),
      if (ServiceFlags.on('bvn')) ServiceTile(emoji: '🏦', label: 'BVN Verify', onTap: () => go(const BvnVerificationScreen())),
      if (ServiceFlags.on('recharge_card')) ServiceTile(emoji: '🖨️', label: 'Recharge Card', onTap: () => go(const CardPrintingScreen(cardType: 'recharge'))),
      if (ServiceFlags.on('data_card')) ServiceTile(emoji: '🖨️', label: 'Data Card', onTap: () => go(const CardPrintingScreen(cardType: 'data'))),
      if (ServiceFlags.on('airtime_to_cash')) ServiceTile(emoji: '💵', label: 'Airtime2Cash', onTap: () => go(const AirtimeToCashScreen())),
      if (ServiceFlags.on('bonus_transfer')) ServiceTile(emoji: '🎁', label: 'Bonus Transfer', onTap: () => go(const BonusTransferScreen())),
      ServiceTile(emoji: '👥', label: 'Referral', onTap: () => go(const ReferralScreen())),
      ServiceTile(emoji: '🧾', label: 'History', onTap: () => go(const WalletSummaryScreen())),
      for (final c in _custom)
        if (ServiceFlags.on('cs_${c['slug']}'))
          ServiceTile(
            emoji: '${c['icon']}',
            label: '${c['name']}',
            onTap: () => go(c['kind'] == 'special' ? SpecialServiceScreen(slug: '${c['slug']}', title: '${c['name']}') : CustomServiceScreen(slug: '${c['slug']}', title: '${c['name']}')),
          ),
      if (_custom.isNotEmpty) ServiceTile(emoji: '📋', label: 'My Orders', onTap: () => go(const CustomServiceOrdersScreen())),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('All Services')),
      body: GridView.count(
        padding: const EdgeInsets.all(16),
        crossAxisCount: 3,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.98,
        children: tiles,
      ),
    );
  }
}
