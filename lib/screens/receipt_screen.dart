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
    default:
      return Colors.orange;
  }
}

String statusLabel(String status) {
  switch (status) {
    case 'successful':
      return 'Successful';
    case 'failed':
      return 'Failed';
    case 'refunded':
      return 'Refunded';
    case 'processing':
      return 'Processing';
    case 'approved':
      return 'Approved';
    case 'rejected':
      return 'Rejected';
    default:
      return 'Pending';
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
  bool _forCapture = false; // true only while the picture is taken (hides the little copy icons)

  @override
  void initState() {
    super.initState();
    _api.receipt(widget.reference).then((res) {
      if (!mounted) return;
      setState(() {
        _data = res;
        _loading = false;
      });
    }).catchError((_) {
      if (!mounted) return;
      setState(() {
        _data = {'success': false, 'message': 'Could not load the receipt.'};
        _loading = false;
      });
    });
  }

  void _copy(String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
  }

  // Draws the receipt card (the RepaintBoundary around it) as a crisp PNG image.
  Future<Uint8List> _receiptPng() async {
    setState(() => _forCapture = true);
    await WidgetsBinding.instance.endOfFrame; // wait until the receipt is redrawn without the copy icons
    try {
      final boundary = _captureKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData!.buffer.asUint8List();
    } finally {
      if (mounted) setState(() => _forCapture = false);
    }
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
      try {
        await file.delete();
      } catch (_) {}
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

  String? _rowValueByLabels(List<dynamic> rows, List<String> labels) {
    for (final label in labels) {
      final val = _rowValue(rows, label);
      if (val != null && val.trim().isNotEmpty) return val.trim();
    }
    return null;
  }

  String? _extractFullAirtimeAmount(String? responseText, String? fallbackAmount) {
    if (responseText != null && responseText.trim().isNotEmpty) {
      // Matches currency amounts like ₦500.00, ₦500, NGN 500.00, or 500.00 inside Response text
      final match = RegExp(r'(?:₦|NGN\s*)?\d[\d,]*(?:\.\d+)?', caseSensitive: false).firstMatch(responseText);
      if (match != null) {
        final raw = match.group(0)!.trim();
        if (raw.startsWith('₦') || raw.toUpperCase().startsWith('NGN')) {
          return raw;
        }
        return '₦$raw';
      }
    }
    return fallbackAmount;
  }

  String? _extractExamName(List<dynamic> rows, String? description, String? response) {
    // 1. Check explicit exam/network/provider rows first
    final rowExam = _rowValueByLabels(rows, [
      'Exam',
      'Exam Type',
      'Exam Name',
      'Network / Provider',
      'Provider',
      'Network',
    ]);
    if (rowExam != null && rowExam.isNotEmpty) {
      return rowExam.toUpperCase();
    }

    // 2. Check known Nigerian exam boards inside Description or Response
    final combined = '${description ?? ''} ${response ?? ''}'.toUpperCase();
    for (final exam in ['WAEC', 'NECO', 'NABTEB', 'NBAIS', 'JAMB']) {
      if (RegExp(r'' + exam + r'').hasMatch(combined)) {
        return exam;
      }
    }

    // 3. Fallback to first word of description if available
    if (description != null && description.trim().isNotEmpty) {
      return description.trim().split(RegExp(r'\s+')).first.toUpperCase();
    }
    return null;
  }

  // The dashed line with the two half-circle notches. Kept thin so the receipt stays short.
  Widget _dashedDivider(Color notch) {
    return SizedBox(
      height: 16,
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
          Positioned(left: -24, child: Container(width: 16, height: 16, decoration: BoxDecoration(color: notch, shape: BoxShape.circle))),
          Positioned(right: -24, child: Container(width: 16, height: 16, decoration: BoxDecoration(color: notch, shape: BoxShape.circle))),
        ],
      ),
    );
  }

  Widget _row(dynamic r) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 4, child: Text('${r['label']}', style: const TextStyle(color: Colors.black54, fontSize: 11.5))),
          Expanded(
            flex: 6,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(child: SelectableText('${r['value']}', textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11.5))),
                if (r['copy'] == true && !_forCapture)
                  InkWell(
                    onTap: () => _copy('${r['value']}'),
                    child: const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.copy, size: 15)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReceipt() {
    final status = '${_data!['status']}';
    final rows = (_data!['rows'] as List<dynamic>);
    final cs = Theme.of(context).colorScheme;
    final bg = Theme.of(context).scaffoldBackgroundColor;

    final title = '${_data!['title']}';
    final upperTitle = title.trim().toUpperCase();
    final bool isAirtime = upperTitle == 'AIRTIME';
    final bool isExam = upperTitle.contains('EXAM');
    final bool isTransferOrWithdraw = upperTitle.contains('TRANSFER') || upperTitle.contains('WITHDRAW');

    final amount = _rowValue(rows, 'Amount');
    final description = _rowValue(rows, 'Description');
    final response = _rowValue(rows, 'Response');

    final String fullAirtimeAmount = _extractFullAirtimeAmount(response, amount) ?? (amount ?? '');
    final String? examName = isExam ? _extractExamName(rows, description, response) : null;

    final String? topHighlight = isTransferOrWithdraw
        ? amount
        : isAirtime
            ? (fullAirtimeAmount.isNotEmpty ? fullAirtimeAmount : amount)
            : isExam
                ? (examName ?? description ?? amount)
                : ((description != null && description.trim().isNotEmpty && description.trim().toLowerCase() != 'airtime')
                    ? description
                    : amount);

    final Color sc = status == 'refunded' ? const Color(0xFF2F6FED) : statusColor(status);
    final IconData sIcon = status == 'successful' || status == 'approved'
        ? Icons.check_circle
        : (status == 'failed' || status == 'rejected' ? Icons.cancel : (status == 'refunded' ? Icons.undo_rounded : Icons.hourglass_top_rounded));

    final List<dynamic> shown = [];
    for (final r in rows) {
      if (r is! Map) continue;
      final label = '${r['label']}';
      if (['Balance Before', 'Balance After'].contains(label)) continue;
      if (label == 'Transaction Type' && '${r['value']}'.toLowerCase() == title.toLowerCase()) continue;

      if (isTransferOrWithdraw) {
        // Original behavior: Amount is shown big at the top, so omit it from the rows list, keep Description in the list.
        if (label == 'Amount') continue;
        shown.add(r);
      } else if (isAirtime) {
        if (label == 'Description') continue;
        shown.add(r);
      } else if (isExam) {
        // Keep Description, Amount, PIN, etc. visible in the list while showing Exam Name at the top.
        shown.add(r);
      } else {
        final bool hasDescription = description != null && description.trim().isNotEmpty;
        if (hasDescription) {
          if (label == 'Description') continue;
          if (label == 'Amount') {
            shown.add({
              ...r,
              'label': 'Amount',
              'value': amount ?? '${r['value']}',
            });
            continue;
          }
        } else {
          if (label == 'Amount') continue;
        }
        shown.add(r);
      }
    }

    // EVERY receipt has this same shape and size, whatever was bought (the same proportions as a bank receipt).
    // If a receipt has a lot of lines, the lines are shrunk a little to fit; the receipt itself never grows.
    const double receiptRatio = 656 / 952;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 330),
                  child: RepaintBoundary(
                    key: _captureKey,
                    child: Container(
                      // A plain, solid background is required for the capture.
                      color: bg,
                      padding: const EdgeInsets.all(4),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: AspectRatio(
                          aspectRatio: receiptRatio,
                          child: Container(
                            color: cs.surface,
                            child: Column(
                              children: [
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                                  decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF0A1B36), Color(0xFF0B7D55), Color(0xFF12A06B)])),
                                  child: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(4),
                                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
                                        child: Image.asset('assets/logo.png', width: 26, height: 26, fit: BoxFit.contain),
                                      ),
                                      const SizedBox(width: 8),
                                      const Text('KATSINASUB', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: Colors.white, letterSpacing: 0.8)),
                                      const Spacer(),
                                      const Text('Transaction Receipt', style: TextStyle(fontSize: 11, color: Colors.white70)),
                                    ],
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                                  child: Column(
                                    children: [
                                      Text(title.toUpperCase(), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.4)),
                                      if (topHighlight != null) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          topHighlight,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
                                        ),
                                      ],
                                      const SizedBox(height: 2),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(sIcon, size: 16, color: sc),
                                          const SizedBox(width: 4),
                                          Text(statusLabel(status), style: TextStyle(color: sc, fontWeight: FontWeight.w800, fontSize: 12.5)),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                _dashedDivider(bg),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                                    child: LayoutBuilder(
                                      builder: (context, c) => FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.topCenter,
                                        child: SizedBox(
                                          width: c.maxWidth,
                                          child: Column(children: [for (final r in shown) _row(r)]),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const Padding(
                                  padding: EdgeInsets.fromLTRB(0, 4, 0, 10),
                                  child: Column(
                                    children: [
                                      Text('Thank you for using KATSINASUB', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600)),
                                      Text('katsinasub.com', style: TextStyle(fontSize: 9.5, color: Colors.black45)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        // Share + Download sit at the bottom of the screen, always in reach of the thumb.
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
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
            ),
          ),
        ),
      ],
    );
  }
}
