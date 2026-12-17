import 'package:flutter/material.dart' hide Text;
import '../l10n.dart';
import 'package:url_launcher/url_launcher.dart';

/// The dark "JOIN & FOLLOW US" block (Facebook, Instagram, TikTok, X). The links are set by the admin in Settings;
/// a tile with no link yet is dimmed. Used on the Support tab and on the Support Tickets page.
class SocialFollowCard extends StatelessWidget {
  final List<dynamic> social;
  const SocialFollowCard({super.key, required this.social});

  Widget _tile(BuildContext context, String key, String label, String url) {
    const colors = {'facebook': Color(0xFF1877F2), 'instagram': Color(0xFFE1306C), 'tiktok': Colors.white, 'x': Colors.white};
    const icons = {'facebook': Icons.facebook, 'instagram': Icons.camera_alt_outlined, 'tiktok': Icons.music_note_rounded};
    final c = colors[key] ?? Colors.white;
    final on = url.isNotEmpty;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: on
          ? () async { try { await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication); } catch (_) {} }
          : () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('This link will be added soon.'))),
      child: Opacity(
        opacity: on ? 1 : 0.45,
        child: SizedBox(
          width: 70,
          child: Column(
            children: [
              Container(
                width: 58, height: 58,
                decoration: BoxDecoration(color: c.withOpacity(0.16), borderRadius: BorderRadius.circular(18)),
                child: key == 'x'
                    ? const Center(child: Text('X', style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900)))
                    : Icon(icons[key] ?? Icons.link, color: c, size: 28),
              ),
              const SizedBox(height: 7),
              Text(label, style: const TextStyle(color: Color(0xFF9AA0AA), fontWeight: FontWeight.w700, fontSize: 12.5)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (social.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
      decoration: BoxDecoration(color: const Color(0xFF1C1C1E), borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(width: 5, height: 20, decoration: BoxDecoration(color: const Color(0xFFF5B82E), borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 10),
            const Text('JOIN & FOLLOW US', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, letterSpacing: 2, fontSize: 14)),
          ]),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
            decoration: BoxDecoration(border: Border.all(color: const Color(0xFF2B2B2E)), borderRadius: BorderRadius.circular(18)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [for (final s in social) _tile(context, '${s['key']}', '${s['label']}', '${s['url']}')],
            ),
          ),
        ],
      ),
    );
  }
}
