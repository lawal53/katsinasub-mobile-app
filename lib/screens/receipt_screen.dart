import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';
import '../l10n.dart';
import '../services/api_service.dart';
import 'support_menu.dart';

/// Colour + label for a transaction status, shared by history and receipt.
Color statusColor(String status) {
  switch (status) {
    case 'successful':
    case 'approved':
      return Colors.green;
    case 'failed':
    case 'rejected':
      return Colors.red;
    default: return Colors.orange;
  }
}

String statusLabel(String status) {
  switch (status) {
    case 'successful': return 'Successful';
    case 'failed': return 'Failed';
    case 'refunded': return 'Refunded';
    case 'processing': return 'Processing';
    case 'approved': return 'Approved';
    case 'rejected': return 'Rejected';
    default: return 'Pending';
  }
}

/// Same information as the website's receipt page for one transaction.
class ReceiptScreen extends StatefulWidget {
  final String reference;
  const ReceiptScreen({super.key, required this.reference});
  @override
  State<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends State<ReceiptScreen> {
  final _api = ApiService();
  // Wraps just the printable receipt card so the download button itself
  // (and the app bar) never end up captured in the saved image.
  final GlobalKey _captureKey = GlobalKey();
  Map<String, dynamic>? _data;
  bool _loading = true;
  bool _downloading = false;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _api.receipt(widget.reference).then((res) {
      if (!mounted) return;
      setState(() { _data = res; _loading = false; });
    }).catchError((_) {
      if (!mounted) return;
      setState(() { _data = {'success': false, 'message': 'Could not load the receipt.'}; _loading = false; });
    });
  }

  void _copy(String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
  }

  // Draws the receipt card (the RepaintBoundary around it) as a crisp PNG image.
  Future<Uint8List> _receiptPng() async {
    final boundary = _captureKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  String get _safeRef => widget.reference.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');

  // SHARE: opens the phone's share sheet (WhatsApp, Telegram, Files...).
  Future<void> _shareReceipt() async {
    setState(() => _sharing = true);
    try {
      final bytes = await _receiptPng();
      await Share.shareXFiles(
        [XFile.fromData(bytes, name: 'katsinasub-receipt-$_safeRef.png', mimeType: 'image/png')],
        text: 'KATSINASUB Receipt - $_safeRef',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not share the receipt. Please try again.')));
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  // DOWNLOAD: saves the receipt straight into the phone's gallery (album "KATSINASUB") at once.
  Future<void> _downloadReceipt() async {
    setState(() => _downloading = true);
    try {
      if (!await Gal.hasAccess()) {
        final ok = await Gal.requestAccess();
        if (!ok) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Allow photo access in your phone settings to save the receipt.')));
          return;
        }
      }
      final bytes = await _receiptPng();
      final file = File('${Directory.systemTemp.path}/katsinasub-receipt-$_safeRef.png');
      await file.writeAsBytes(bytes, flush: true);
      await Gal.putImage(file.path, album: 'KATSINASUB');
      try { await file.delete(); } catch (_) {}
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Receipt saved to your gallery.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not save the receipt. Please try again.')));
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Receipt')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : (_data!['success'] != true)
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('${_data!['message'] ?? 'Transaction not found.'}')))
              : _buildReceipt(),
    );
  }

  String? _rowValue(List<dynamic> rows, String label) {
    for (final r in rows) {
      if (r is Map && r['label'] == label) return '${r['value']}';
    }
    return null;
  }

  Widget _dashedDivider(Color notch) {
    return SizedBox(
      height: 22,
      child: Stack(
        alignment: Alignment.center,
        children: [
          LayoutBuilder(builder: (context, c) {
            final n = (c.maxWidth / 9).floor();
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(n, (_) => Container(width: 5, height: 1.5, color: Colors.black26)),
            );
          }),
          Positioned(left: -11, child: Container(width: 22, height: 22, decoration: BoxDecoration(color: notch, shape: BoxShape.circle))),
          Positioned(right: -11, child: Container(width: 22, height: 22, decoration: BoxDecoration(color: notch, shape: BoxShape.circle))),
        ],
      ),
    );
  }

  Widget _buildReceipt() {
    final status = '${_data!['status']}';
    final rows = (_data!['rows'] as List<dynamic>);
    final cs = Theme.of(context).colorScheme;
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final amount = _rowValue(rows, 'Amount');
    final Color sc = status == 'refunded' ? const Color(0xFF2F6FED) : statusColor(status);
    final IconData sIcon = status == 'successful' || status == 'approved'
        ? Icons.check_circle
        : (status == 'failed' || status == 'rejected' ? Icons.cancel : (status == 'refunded' ? Icons.undo_rounded : Icons.hourglass_top_rounded));
    final shown = rows.where((r) => r is Map && !['Amount', 'Balance Before', 'Balance After'].contains(r['label'])).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 330), // compact, OPay-style receipt width
          child: RepaintBoundary(
          key: _captureKey,
          child: Container(
            // A plain, solid background is required for the capture.
            color: bg,
            padding: const EdgeInsets.all(4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: Container(
                color: cs.surface,
                child: Column(
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 37),
                      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF0A1B36), Color(0xFF0B7D55), Color(0xFF12A06B)])),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                            child: Image.asset('assets/logo.png', width: 32, height: 32, fit: BoxFit.contain),
                          ),
                          const SizedBox(height: 5),
                          const Text('KATSINASUB', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: Colors.white, letterSpacing: 1)),
                          const Text('RC 9716377', style: TextStyle(fontSize: 10, color: Colors.white70)),
                        ],
                      ),
                    ),
                    Transform.translate(
                      offset: const Offset(0, -27),
                      child: Column(
                        children: [
                          Container(
                            width: 54, height: 54,
                            decoration: BoxDecoration(color: cs.surface, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.15), blurRadius: 12, offset: const Offset(0, 4))]),
                            child: Icon(sIcon, size: 36, color: sc),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                            decoration: BoxDecoration(color: sc.withOpacity(0.13), borderRadius: BorderRadius.circular(20)),
                            child: Text(statusLabel(status).toUpperCase(), style: TextStyle(color: sc, fontWeight: FontWeight.w900, letterSpacing: 0.5, fontSize: 11)),
                          ),
                          const SizedBox(height: 6),
                          Text('${_data!['title']}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                          if (amount != null) ...[
                            const SizedBox(height: 4),
                            Text(amount, style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w900)),
                          ],
                        ],
                      ),
                    ),
                    Transform.translate(offset: const Offset(0, -22), child: _dashedDivider(bg)),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
                      child: Column(
                        children: [
                          for (final r in shown)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 4, child: Text('${r['label']}', style: const TextStyle(color: Colors.black54, fontSize: 12))),
                                  Expanded(
                                    flex: 6,
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Flexible(child: SelectableText('${r['value']}', textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
                                        if (r['copy'] == true)
                                          InkWell(
                                            onTap: () => _copy('${r['value']}'),
                                            child: const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.copy, size: 16)),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text('Thank you for using KATSINASUB', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                    const Padding(padding: EdgeInsets.fromLTRB(0, 2, 0, 12), child: Text('katsinasub.com', style: TextStyle(fontSize: 10, color: Colors.black45))),
                  ],
                ),
              ),
            ),
          ),
        ))),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: (_sharing || _downloading) ? null : _shareReceipt,
                icon: _sharing ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.share),
                label: const Text('Share'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: (_sharing || _downloading) ? null : _downloadReceipt,
                icon: _downloading ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.download),
                label: Text(_downloading ? 'Saving...' : 'Download'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: () => showSupportMenu(context),
          icon: const Icon(Icons.support_agent),
          label: const Text('Need help with this transaction?'),
        ),
      ],
    );
  }
}
