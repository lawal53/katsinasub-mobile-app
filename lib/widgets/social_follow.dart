import 'package:flutter/material.dart' hide Text;
import '../l10n.dart';
import 'package:url_launcher/url_launcher.dart';

/// The light "JOIN & FOLLOW US" block (same look as the rest of the Support page) (Facebook, Instagram, TikTok, X). The links are set by the admin in Settings;
/// a tile with no link yet is dimmed. Used on the Support tab and on the Support Tickets page.
class SocialFollowCard extends StatelessWidget {
  final List<dynamic> social;
  const SocialFollowCard({super.key, required this.social});

  Widget _tile(BuildContext context, String key, String label, String url) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final plain = dark ? Colors.white : Colors.black87;   // TikTok and X are black/white brands
    final colors = {'facebook': const Color(0xFF1877F2), 'instagram': const Color(0xFFE1306C), 'tiktok': plain, 'x': plain};
    const icons = {'facebook': Icons.facebook, 'instagram': Icons.camera_alt_outlined, 'tiktok': Icons.music_note_rounded};
    final c = colors[key] ?? plain;
    final on = url.isNotEmpty;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: on
          ? () async { try { await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication); } catch (_) {} }
          : () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('This link will be added soon.'))),
      child: Opacity(
        opacity: on ? 1 : 0.45,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            children: [
              Container(
                width: 56, height: 56,
                decoration: BoxDecoration(color: c.withOpacity(0.12), borderRadius: BorderRadius.circular(18)),
                child: key == 'x'
                    ? Center(child: Text('X', style: TextStyle(color: c, fontSize: 28, fontWeight: FontWeight.w900)))
                    : Icon(icons[key] ?? Icons.link, color: c, size: 28),
              ),
              const SizedBox(height: 7),
              // a long name shrinks a little instead of leaving its column (small phones, large font settings)
              FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: TextStyle(color: dark ? Colors.white70 : Colors.black54, fontWeight: FontWeight.w700, fontSize: 12.5))),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (social.isEmpty) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: dark ? Colors.white12 : Colors.black12.withOpacity(0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(width: 5, height: 20, decoration: BoxDecoration(color: const Color(0xFFF5B82E), borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 10),
            Text('JOIN & FOLLOW US', style: TextStyle(color: dark ? Colors.white : Colors.black87, fontWeight: FontWeight.w800, letterSpacing: 2, fontSize: 14)),
          ]),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
            decoration: BoxDecoration(border: Border.all(color: dark ? Colors.white12 : Colors.black12), borderRadius: BorderRadius.circular(18)),
            child: Row(
              // every link gets an equal share of the box, so none can stick out of it
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [for (final s in social) Expanded(child: _tile(context, '${s['key']}', '${s['label']}', '${s['url']}'))],
            ),
          ),
        ],
      ),
    );
  }
}
