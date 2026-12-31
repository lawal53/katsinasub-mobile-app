import 'package:flutter/material.dart' hide Text;
import 'package:share_plus/share_plus.dart';
import '../l10n.dart';
import '../currency.dart';
import 'package:flutter/services.dart';
import '../services/api_service.dart';
import '../services/live_refresh.dart';
import '../widgets/history_list.dart';

class ReferralScreen extends StatefulWidget {
  const ReferralScreen({super.key});
  @override
  State<ReferralScreen> createState() => _ReferralScreenState();
}

class _ReferralScreenState extends State<ReferralScreen>  with LiveRefresh {
  @override
  void onLiveRefresh() { _api.referral().then((res) { if (mounted) setState(() => _data = res); }, onError: (_) {}); }

  final _api = ApiService();
  Map<String, dynamic>? _data;

  @override
  void initState() {
    super.initState();
    _api.referral().then((res) => setState(() => _data = res));
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied to clipboard')));
  }

  @override
  Widget build(BuildContext context) {
    if (_data == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final referred = _data!['referred'] as List<dynamic>;

    return Scaffold(
      appBar: AppBar(title: const Text('Referral')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF0B7D55), Color(0xFF3FD39A)])),
                  child: Row(
                    children: [
                      Expanded(child: Text('Invite friends and earn', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800))),
                      IconButton(
                        style: IconButton.styleFrom(backgroundColor: Colors.white24),
                        icon: const Icon(Icons.share, color: Colors.white),
                        tooltip: 'Share my referral link',
                        onPressed: () {
                          final link = '${_data?['referral_link'] ?? ''}';
                          if (link.isNotEmpty && link != 'null') Share.share('Join me on KATSINASUB for fast airtime, data and bill payments. Register with my link: $link');
                        },
                      ),
                    ],
                  ),
                ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Your Referral Code', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(child: Text(_data!['referral_code'], style: const TextStyle(fontSize: 18))),
                      IconButton(icon: const Icon(Icons.copy), onPressed: () => _copy(_data!['referral_code'])),
                    ],
                  ),
                  const Divider(),
                  const Text('Referral Link', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(child: Text(_data!['referral_link'], style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis)),
                      IconButton(icon: const Icon(Icons.copy), onPressed: () => _copy(_data!['referral_link'])),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Builder(builder: (context) {
                    // bonus_amount is EITHER a flat naira amount OR a
                    // percentage, depending on admin's bonus_type setting
                    // — formatting it as ₦ unconditionally (the old bug)
                    // showed "₦5" for a 5% setting instead of "5%".
                    // transaction_commission_percent is a SEPARATE,
                    // ongoing per-purchase commission and wasn't shown at
                    // all before.
                    final bonusAmount = (_data!['bonus_amount'] as num?) ?? 0;
                    final bonusType = _data!['bonus_type'] as String? ?? 'flat';
                    final txnPercent = (_data!['transaction_commission_percent'] as num?) ?? 0;
                    String trimPercent(num v) {
                      var s = v.toStringAsFixed(2);
                      s = s.replaceFirst(RegExp(r'0+$'), '');
                      s = s.replaceFirst(RegExp(r'\.$'), '');
                      return s;
                    }
                    if (bonusAmount <= 0 && txnPercent <= 0) {
                      return const Text('Admin has not enabled the referral bonus yet.', style: TextStyle(fontSize: 12.5, color: Colors.grey));
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (bonusAmount > 0)
                          Text(
                            bonusType == 'percent'
                                ? 'You earn ${trimPercent(bonusAmount)}% of their funded amount the first time someone you refer funds their wallet.'
                                : 'You earn ₦${nairaAmount(bonusAmount)} every time someone you refer funds their wallet for the first time.',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        if (txnPercent > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'You also earn ${trimPercent(txnPercent)}% commission on every purchase your referrals make, for as long as they use the platform.',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ),
                      ],
                    );
                  }),
                ],
              ),
            ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text('People You\'ve Referred (${_data!['referred_count']})', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          if (referred.isEmpty)
            const Padding(padding: EdgeInsets.only(top: 8), child: Text('No referrals yet.'))
          else
            HistoryList(items: referred, builder: (r) => Card(
                  child: ListTile(
                    leading: CircleAvatar(child: Text(r['full_name'].toString().isNotEmpty ? r['full_name'].toString()[0].toUpperCase() : '?')),
                    title: Text(r['full_name']),
                    subtitle: Text(r['email']),
                    trailing: Text(r['created_at'].toString().split(' ').first),
                  ),
                )),
        ],
      ),
    );
  }
}
