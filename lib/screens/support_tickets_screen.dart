import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:url_launcher/url_launcher.dart';
import '../widgets/attachment_viewer.dart';
import '../widgets/social_follow.dart';
import '../l10n.dart';
import '../services/api_service.dart';

Color _statusColor(String s) {
  switch (s) {
    case 'open': return const Color(0xFFB45309);
    case 'in_progress': return const Color(0xFF2F6FED);
    case 'answered': return const Color(0xFF0B7D55);
    default: return const Color(0xFF6B7C74);
  }
}

Widget _pill(String label, Color c) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: c.withOpacity(0.12), borderRadius: BorderRadius.circular(99)),
      child: Text(label, style: TextStyle(color: c, fontSize: 11.5, fontWeight: FontWeight.w800)),
    );

const _faq = [
  ['My data or airtime was not delivered. What should I do?', 'Open the transaction in History and read the Response line on its receipt. If the order failed, your wallet is refunded automatically. If it is still processing after 15 minutes, open a ticket and include the reference number.'],
  ['I funded my wallet but my balance did not change.', 'Automatic funding usually shows within a minute. If it does not, wait 10 minutes, then open a ticket with the amount, the time, and a screenshot of your payment receipt.'],
  ['Did my transfer reach the right person?', 'Transfers between KATSINASUB users are instant. Open the transfer in History to see the receipt with the recipient name.'],
  ['I forgot my transaction PIN or password.', 'Use "Forgot password" on the login page for your password. For your transaction PIN, open Security PIN in your account and reset it.'],
  ['How long does a refund take?', 'A failed order is refunded to your wallet automatically. Refund requests we review by hand are answered within 24 hours.'],
];

/// "Contact & Support": ways to reach us, the customer's tickets, and quick answers.
class SupportTicketsScreen extends StatefulWidget {
  const SupportTicketsScreen({super.key});
  @override
  State<SupportTicketsScreen> createState() => _SupportTicketsScreenState();
}

class _SupportTicketsScreenState extends State<SupportTicketsScreen> {
  final _api = ApiService();
  bool _loading = true;
  bool _failed = false;
  List<dynamic> _tickets = [];
  List<dynamic> _categories = [];
  Map<String, dynamic> _contact = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _api.supportTickets();
      if (!mounted) return;
      setState(() {
        if (r['success'] == true) {
          _tickets = (r['tickets'] as List?) ?? [];
          _categories = (r['categories'] as List?) ?? [];
          _contact = Map<String, dynamic>.from((r['contact'] as Map?) ?? {});
          _social = (r['social'] as List?) ?? [];
          _failed = false;
        } else {
          _failed = true;
        }
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() { _failed = true; _loading = false; });
    }
  }

  String _c(String k) => ('${_contact[k] ?? ''}').trim();

  List<dynamic> _social = [];

  Widget _socialTile(String key, String label, String url) {
    const colors = {'facebook': Color(0xFF1877F2), 'instagram': Color(0xFFE1306C), 'tiktok': Colors.white, 'x': Colors.white};
    const icons = {'facebook': Icons.facebook, 'instagram': Icons.camera_alt_outlined, 'tiktok': Icons.music_note_rounded};
    final c = colors[key] ?? Colors.white;
    final on = url.isNotEmpty;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: on ? () => _open(url) : () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('This link will be added soon.'))),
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

  Future<void> _open(String url) async {
    try { await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication); } catch (_) {}
  }

  Widget _channel(IconData icon, Color color, String title, String sub, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFE3EBE6))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(width: 40, height: 40, decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(12)), child: Icon(icon, color: color, size: 22)),
            const SizedBox(height: 10),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
            const SizedBox(height: 2),
            Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.black54)),
          ],
        ),
      ),
    );
  }

  Future<void> _newTicket() async {
    final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => NewTicketScreen(categories: _categories)));
    if (sent == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final wa = _c('whatsapp').replaceAll(RegExp(r'[^0-9]'), '');
    final phone = _c('phone');
    final email = _c('email');
    final channels = <Widget>[
      if (wa.isNotEmpty) _channel(Icons.chat_rounded, const Color(0xFF25D366), 'WhatsApp', 'Chat with us now', () => _open('https://wa.me/$wa')),
      if (phone.isNotEmpty) _channel(Icons.call_rounded, const Color(0xFF2F6FED), 'Call us', phone, () => _open('tel:$phone')),
      if (email.isNotEmpty) _channel(Icons.mail_rounded, const Color(0xFFE67E22), 'Email', email, () => _open('mailto:$email')),
      if (_c('address').isNotEmpty) _channel(Icons.place_rounded, const Color(0xFF8E5BD0), 'Visit us', _c('address'), () => _open('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(_c('address'))}')),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFF3F6F4),
      appBar: AppBar(title: const Text('Contact & Support'), backgroundColor: Colors.white, surfaceTintColor: Colors.white),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      gradient: const LinearGradient(colors: [Color(0xFF0A1B36), Color(0xFF0B7D55)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('How can we help you today?', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 6),
                        const Text('Reach us the way that suits you, or send a support ticket and we will follow it up until it is solved.', style: TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.45)),
                        if (_c('hours').isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Row(children: [const Icon(Icons.schedule, size: 16, color: Colors.white70), const SizedBox(width: 6), Text(_c('hours'), style: const TextStyle(color: Colors.white70, fontSize: 12.5))]),
                        ],
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF0A1B36), minimumSize: const Size.fromHeight(48)),
                            onPressed: _newTicket,
                            icon: const Icon(Icons.confirmation_number_outlined),
                            label: const Text('Open a support ticket', style: TextStyle(fontWeight: FontWeight.w800)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_failed)
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Text('Could not load everything. Pull down to try again.', style: TextStyle(color: Colors.red.shade700)),
                    ),
                  if (channels.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    const Text('Reach us', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    GridView.count(
                      crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.45,
                      children: channels,
                    ),
                  ],
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      const Expanded(child: Text('My tickets', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
                      TextButton.icon(onPressed: _newTicket, icon: const Icon(Icons.add, size: 18), label: const Text('New')),
                    ],
                  ),
                  if (_tickets.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                      child: const Center(child: Text('You have not opened a ticket yet.', style: TextStyle(color: Colors.black54))),
                    )
                  else
                    for (final t in _tickets)
                      Card(
                        elevation: 0, margin: const EdgeInsets.only(bottom: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        child: ListTile(
                          onTap: () async {
                            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => TicketDetailScreen(ticketId: int.parse('${t['id']}'))));
                            _load();
                          },
                          title: Row(children: [
                            Expanded(child: Text('${t['subject']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
                            if (t['unread'] == true) Container(width: 9, height: 9, decoration: const BoxDecoration(color: Color(0xFFE5484D), shape: BoxShape.circle)),
                          ]),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Row(children: [
                              Text('${t['ticket_no']}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                              const SizedBox(width: 8),
                              _pill('${t['status_label']}', _statusColor('${t['status']}')),
                            ]),
                          ),
                          trailing: const Icon(Icons.chevron_right),
                        ),
                      ),
                  const SizedBox(height: 18),
                  const Text('Quick answers', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                    child: Column(
                      children: [
                        for (final q in _faq)
                          Theme(
                            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                            child: ExpansionTile(
                              tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                              iconColor: color,
                              title: Text(q[0], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                              children: [Align(alignment: Alignment.centerLeft, child: Text(q[1], style: const TextStyle(color: Colors.black54, height: 1.5, fontSize: 13.5)))],
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_social.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    Container(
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
                              children: [for (final s in _social) _socialTile('${s['key']}', '${s['label']}', '${s['url']}')],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

/// The form for a new ticket.
class NewTicketScreen extends StatefulWidget {
  final List<dynamic> categories;
  final String initialReference;
  const NewTicketScreen({super.key, required this.categories, this.initialReference = ''});
  @override
  State<NewTicketScreen> createState() => _NewTicketScreenState();
}

class _NewTicketScreenState extends State<NewTicketScreen> {
  static const int _maxAttachmentBytes = 5 * 1024 * 1024;
  final _api = ApiService();
  final _subject = TextEditingController();
  final _message = TextEditingController();
  late final TextEditingController _reference = TextEditingController(text: widget.initialReference);
  String? _category;
  bool _busy = false;
  File? _attachment;

  Future<void> _pickAttachment() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'gif', 'webp', 'pdf']);
    if (result == null || result.files.single.path == null) return;
    final file = File(result.files.single.path!);
    if (await file.length() > _maxAttachmentBytes) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('File is too large. Maximum size is 5MB.')));
      return;
    }
    setState(() => _attachment = file);
  }

  @override
  void dispose() {
    _subject.dispose();
    _message.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_category == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please choose what your ticket is about.')));
      return;
    }
    setState(() => _busy = true);
    final r = await _api.createSupportTicket(category: _category!, subject: _subject.text.trim(), message: _message.text.trim(), reference: _reference.text.trim(), attachment: _attachment);
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${r['message'] ?? ''}')));
    if (r['success'] == true) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New support ticket')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text('Tell us what happened. Every ticket gets a number so you can follow the answer here.', style: TextStyle(color: Colors.black54, height: 1.45)),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            value: _category,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'What is it about?', border: OutlineInputBorder()),
            items: [for (final c in widget.categories) DropdownMenuItem(value: '${c['key']}', child: Text('${c['label']}', overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setState(() => _category = v),
          ),
          const SizedBox(height: 14),
          TextField(controller: _subject, maxLength: 120, decoration: const InputDecoration(labelText: 'Subject', hintText: 'e.g. MTN 1GB not received', border: OutlineInputBorder())),
          const SizedBox(height: 6),
          TextField(controller: _reference, decoration: const InputDecoration(labelText: 'Transaction reference (optional)', border: OutlineInputBorder())),
          const SizedBox(height: 14),
          TextField(controller: _message, maxLength: 4000, minLines: 6, maxLines: 10, decoration: const InputDecoration(labelText: 'Describe the problem', alignLabelWithHint: true, border: OutlineInputBorder())),
          const SizedBox(height: 6),
          const Text('Never send your password or transaction PIN. We will never ask for them.', style: TextStyle(fontSize: 12, color: Colors.black45)),
          const SizedBox(height: 14),
          if (_attachment != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: Colors.black.withOpacity(0.05), borderRadius: BorderRadius.circular(10)),
              child: Row(children: [
                Icon(_attachment!.path.toLowerCase().endsWith('.pdf') ? Icons.picture_as_pdf_outlined : Icons.image_outlined, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(_attachment!.path.split('/').last, overflow: TextOverflow.ellipsis)),
                IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => _attachment = null)),
              ]),
            )
          else
            OutlinedButton.icon(onPressed: _pickAttachment, icon: const Icon(Icons.attach_file), label: const Text('Attach a screenshot or PDF')),
          const SizedBox(height: 18),
          SizedBox(
            height: 54,
            child: FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Text('Submit ticket', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }
}

/// One ticket: the conversation, a reply box, and "problem solved".
class TicketDetailScreen extends StatefulWidget {
  final int ticketId;
  const TicketDetailScreen({super.key, required this.ticketId});
  @override
  State<TicketDetailScreen> createState() => _TicketDetailScreenState();
}

class _TicketDetailScreenState extends State<TicketDetailScreen> {
  static const int _maxAttachmentBytes = 5 * 1024 * 1024;
  final _api = ApiService();
  final _reply = TextEditingController();
  final _scroll = ScrollController();
  Map<String, dynamic>? _ticket;
  List<dynamic> _replies = [];
  bool _loading = true;
  bool _busy = false;
  File? _attachment;

  Future<void> _pickAttachment() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'gif', 'webp', 'pdf']);
    if (result == null || result.files.single.path == null) return;
    final file = File(result.files.single.path!);
    if (await file.length() > _maxAttachmentBytes) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('File is too large. Maximum size is 5MB.')));
      return;
    }
    setState(() => _attachment = file);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reply.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await _api.supportTicket(widget.ticketId);
      if (!mounted) return;
      setState(() {
        if (r['success'] == true) {
          _ticket = Map<String, dynamic>.from(r['ticket']);
          _replies = (r['replies'] as List?) ?? [];
        }
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    final text = _reply.text.trim();
    if (text.isEmpty && _attachment == null) return;
    setState(() => _busy = true);
    final attachment = _attachment;
    final r = await _api.replySupportTicket(widget.ticketId, text, attachment: attachment);
    if (!mounted) return;
    setState(() => _busy = false);
    if (r['success'] == true) {
      _reply.clear();
      setState(() => _attachment = null);
      await _load();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${r['message'] ?? 'Could not send.'}')));
    }
  }

  Future<void> _close() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Close this ticket?'),
        content: const Text('You can open a new ticket any time.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Close ticket')),
        ],
      ),
    );
    if (ok == true) {
      await _api.closeSupportTicket(widget.ticketId);
      _load();
    }
  }

  Widget _bubble(String text, bool mine, String when, [Map<String, dynamic>? attachment]) {
    final url = attachment == null ? null : '${attachment['url'] ?? ''}';
    final isImage = (attachment?['type'] ?? '') == 'image';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        decoration: BoxDecoration(
          color: mine ? const Color(0xFFE3F7EC) : Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16), topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(mine ? 16 : 4), bottomRight: Radius.circular(mine ? 4 : 16),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (text.isNotEmpty) Text(text, style: const TextStyle(height: 1.45)),
            if (url != null && url.isNotEmpty) ...[
              if (text.isNotEmpty) const SizedBox(height: 8),
              GestureDetector(
                onTap: () => openAttachment(context, url, name: '${attachment?['name'] ?? ''}', image: isImage),
                child: isImage
                    ? ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.network(url, width: 180, height: 180, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined)))
                    : Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(color: Colors.black.withOpacity(0.06), borderRadius: BorderRadius.circular(10)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.picture_as_pdf_outlined, size: 18),
                          const SizedBox(width: 6),
                          Flexible(child: Text('${attachment?['name'] ?? 'Attachment'}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
                        ]),
                      ),
              ),
            ],
            const SizedBox(height: 4),
            Text('${mine ? 'You' : 'KATSINASUB Support'}  ·  $when', style: const TextStyle(fontSize: 10.5, color: Colors.black45)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _ticket;
    final closed = t != null && t['status'] == 'closed';
    return Scaffold(
      backgroundColor: const Color(0xFFF3F6F4),
      appBar: AppBar(
        title: Text(t == null ? 'Ticket' : '${t['ticket_no']}'),
        actions: [if (t != null && !closed) TextButton(onPressed: _close, child: const Text('Solved'))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : t == null
              ? const Center(child: Text('Ticket not found.'))
              : Column(
                  children: [
                    Expanded(
                      child: ListView(
                        controller: _scroll,
                        padding: const EdgeInsets.all(14),
                        children: [
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [Expanded(child: Text('${t['subject']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))), _pill('${t['status_label']}', _statusColor('${t['status']}'))]),
                                const SizedBox(height: 4),
                                Text('${t['category_label']}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                                if ('${t['reference'] ?? ''}'.isNotEmpty) Text('Reference: ${t['reference']}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          _bubble('${t['message']}', true, '${t['created_at']}'.split('.').first, (t['attachment'] is Map) ? Map<String, dynamic>.from(t['attachment']) : null),
                          for (final r in _replies) _bubble('${r['message']}', r['from'] == 'me', '${r['created_at']}'.split('.').first, (r['attachment'] is Map) ? Map<String, dynamic>.from(r['attachment']) : null),
                        ],
                      ),
                    ),
                    if (closed)
                      const Padding(padding: EdgeInsets.all(16), child: Text('This ticket is closed. Open a new ticket if you still need help.', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)))
                    else
                      SafeArea(
                        top: false,
                        child: Container(
                          color: Colors.white,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_attachment != null)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                                  child: Row(children: [
                                    Icon(_attachment!.path.toLowerCase().endsWith('.pdf') ? Icons.picture_as_pdf_outlined : Icons.image_outlined, size: 18),
                                    const SizedBox(width: 6),
                                    Expanded(child: Text(_attachment!.path.split('/').last, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))),
                                    IconButton(icon: const Icon(Icons.close, size: 16), onPressed: () => setState(() => _attachment = null)),
                                  ]),
                                ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(4, 4, 8, 8),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    IconButton(onPressed: _pickAttachment, icon: const Icon(Icons.attach_file)),
                                    Expanded(child: TextField(controller: _reply, minLines: 1, maxLines: 5, maxLength: 4000, decoration: const InputDecoration(hintText: 'Write a reply...', counterText: '', border: InputBorder.none))),
                                    IconButton.filled(onPressed: _busy ? null : _send, icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send_rounded)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
    );
  }
}
