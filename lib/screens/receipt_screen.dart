import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';
import '../l10n.dart';
import '../services/identity_pdf_actions.dart';
import 'buy_airtime_screen.dart';
import 'buy_data_screen.dart';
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
    _load();
  }

  // Right after a purchase the phone's network can drop one request: try a few times before giving up.
  Future<void> _load() async {
    setState(() => _loading = true);
    Map<String, dynamic>? res;
    for (var attempt = 0; attempt < 3 && res == null; attempt++) {
      if (attempt > 0) await Future.delayed(Duration(seconds: attempt * 2));
      if (!mounted) return;
      try {
        res = await _api.receipt(widget.reference);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _data = res ?? {'success': false, 'message': 'Could not load the receipt.'};
      _loading = false;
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
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${_data!['message'] ?? 'Transaction not found.'}', textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton(onPressed: _load, child: const Text('Try again')),
                      ],
                    ),
                  ),
                )
              : _buildReceipt(),
    );
  }

  String? _rowValue(List<dynamic> rows, String label) {
    for (final r in rows) {
      if (r is Map && r['label'] == label) return '${r['value']}';
    }
    return null;
  }

  /// The small line under a row's value (bank name, or "KATSINASUB"), when the server sent one.
  String? _rowSubtitle(List<dynamic> rows, String label) {
    for (final r in rows) {
      if (r is Map && r['label'] == label && r['subtitle'] != null) {
        final v = '${r['subtitle']}'.trim();
        if (v.isNotEmpty) return v;
      }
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

  /// Extracts both parties (sender & recipient) when a description or string
  /// contains a separator like "from ... to ...", "-> ", " - ", or " / ".
  Map<String, String>? _splitTwoParties(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    final t = text.trim();

    // Pattern 1: "from <Sender> to <Recipient>" or "Transfer from <Sender> to <Recipient>"
    final fromTo = RegExp(
      r'^(?:Transfer\s+|Payment\s+|Wallet\s+|Admin\s+)?from\s+(.+?)\s+to\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(t);
    if (fromTo != null) {
      return {
        'sender': fromTo.group(1)!.trim(),
        'recipient': fromTo.group(2)!.trim(),
      };
    }

    // Pattern 2: "<Sender> -> <Recipient>" or "<Sender> => <Recipient>"
    final arrow = RegExp(r'^(.+?)\s*(?:->|=>|→)\s*(.+)$').firstMatch(t);
    if (arrow != null) {
      return {
        'sender': arrow.group(1)!.trim(),
        'recipient': arrow.group(2)!.trim(),
      };
    }

    return null;
  }

  String? _extractFullAirtimeAmount(String? responseText, String? fallbackAmount) {
    if (responseText != null && responseText.trim().isNotEmpty) {
      // Matches currency amounts like ₦500.00, ₦500, NGN 500.00, or 500.00 inside Response text
      final match = RegExp(r'(?:₦|NGN\s*)\d[\d,]*(?:\.\d+)?', caseSensitive: false).firstMatch(responseText);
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

  /// Every receipt has the same shape; only a Bulk Buy receipt grows so that all its numbers stay readable.
  Widget _ticketShape({required bool grow, required double ratio, required Widget child}) =>
      grow ? child : AspectRatio(aspectRatio: ratio, child: child);

  Widget _row(dynamic r) {
    if ('${r['label']}'.startsWith('Phone Numbers')) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(child: Text('${r['label']}', style: const TextStyle(color: Colors.black54, fontSize: 11.5))),
              if (!_forCapture)
                InkWell(onTap: () => _copy('${r['value']}'), child: const Icon(Icons.copy, size: 15)),
            ]),
            const SizedBox(height: 3),
            SelectableText('${r['value']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11.5, height: 1.6)),
          ],
        ),
      );
    }
    final String? subtitle = r['subtitle'] != null ? '${r['subtitle']}' : null;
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
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SelectableText(
                        '${r['value']}',
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11.5),
                      ),
                      if (subtitle != null && subtitle.trim().isNotEmpty) ...[
                        const SizedBox(height: 1.5),
                        SelectableText(
                          subtitle,
                          textAlign: TextAlign.right,
                          style: const TextStyle(color: Colors.black45, fontSize: 10, fontWeight: FontWeight.w500),
                        ),
                      ],
                    ],
                  ),
                ),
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
    // "Buy again" (data and airtime): opens the buy page with the same phone number filled in.
    final String buyAgainPhone = (_rowValue(rows, 'Phone Number') ?? '').trim();
    // NIN / BVN receipt: the photo the provider returned, and the "Download PDF" button.
    final Map<String, dynamic> idInfo = (_data!['identity'] is Map) ? Map<String, dynamic>.from(_data!['identity']) : {};
    final String idPhoto = '${idInfo['photo'] ?? ''}';
    Uint8List? idPhotoBytes;
    if (idPhoto.contains('base64,')) {
      try { idPhotoBytes = base64Decode(idPhoto.split('base64,').last); } catch (_) {}
    } else if (idPhoto.length > 100 && !idPhoto.startsWith('http')) {
      try { idPhotoBytes = base64Decode(idPhoto); } catch (_) {}
    }
    final bool idPdf = idInfo['pdf'] == true;
    final bool canBuyAgain = (upperTitle == 'DATA' || isAirtime) && RegExp(r'^[0-9+]{7,15}$').hasMatch(buyAgainPhone);
    final bool isExam = upperTitle.contains('EXAM');
    final bool isWithdraw = upperTitle.contains('WITHDRAW');
    final bool isAdminCredit = upperTitle.contains('ADMIN') && upperTitle.contains('CREDIT');
    final bool isAdminDebit = upperTitle.contains('ADMIN') && upperTitle.contains('DEBIT');
    final bool isWalletCredit = upperTitle.contains('WALLET') || upperTitle.contains('FUND') || (upperTitle.contains('CREDIT') && !isAdminCredit);
    final bool isTransferOrWithdraw = upperTitle.contains('TRANSFER') || isWithdraw || isWalletCredit || isAdminCredit || isAdminDebit;

    final amount = _rowValue(rows, 'Amount');
    final description = _rowValue(rows, 'Description');
    final response = _rowValue(rows, 'Response');

    // Airtime: the big number is the EXACT airtime that was sent (the server sends it as airtime_amount).
    // The "Amount" line below keeps showing what was taken from the wallet.
    // Signed link behind the QR code (a public page that confirms the receipt is genuine).
    final String verifyUrl = '${_data!['verify_url'] ?? ''}'.trim();
    final String serverAirtime = '${_data!['airtime_amount'] ?? ''}'.trim();
    final String fullAirtimeAmount = serverAirtime.isNotEmpty
        ? serverAirtime
        : (_extractFullAirtimeAmount(response, amount) ?? (amount ?? ''));
    final String? examName = isExam ? _extractExamName(rows, description, response) : null;

    // Bulk Buy: the normal receipt, with every number listed, so the ticket grows with the list.
    final bool isBulk = upperTitle == 'BULK BUY';

    final String? topHighlight = isTransferOrWithdraw
        ? amount
        : isAirtime || (isBulk && serverAirtime.isNotEmpty)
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

    if (isTransferOrWithdraw) {
      // Extract both parties directly from rows / description / response without substituting KATSINASUB for a missing customer.
      String? recipientName = _rowValueByLabels(rows, [
        'Recipient',
        'Recipient Name',
        'Receiver',
        'Receiver Name',
        'Beneficiary',
        'Beneficiary Name',
        'To',
        'To Customer',
        'To User',
        'Customer To',
        'Account Name',
      ]);
      String? recipientBank = _rowValueByLabels(rows, ['Bank', 'Bank Name', 'Recipient Bank', 'Destination Bank']);
      String? recipientAcct = _rowValueByLabels(rows, ['Account Number', 'Virtual Account', 'Account No', 'Recipient Account']);

      String? senderName = _rowValueByLabels(rows, [
        'Sender',
        'Sender Name',
        'Payer',
        'Payer Name',
        'From',
        'From Customer',
        'From User',
        'Customer From',
        'Paid By',
      ]);
      String? senderBank = _rowValueByLabels(rows, ['Sender Bank', 'Source Bank', 'Channel', 'Gateway', 'Provider', 'Method']);
      String? senderAcct = _rowValueByLabels(rows, ['Sender Account', 'Source Account', 'Payer Account']);

      // Check if both sender and recipient appear together in description or response
      final splitParties = _splitTwoParties(description) ?? _splitTwoParties(response);
      if (splitParties != null) {
        senderName ??= splitParties['sender'];
        recipientName ??= splitParties['recipient'];
      }

      // Check dedicated two-customer labels if backend provides them separately
      final firstCustomer = _rowValueByLabels(rows, ['Sender Customer', 'Source Customer', 'From Account', 'Sender Wallet']);
      final secondCustomer = _rowValueByLabels(rows, ['Recipient Customer', 'Destination Customer', 'To Account', 'Recipient Wallet']);
      senderName ??= firstCustomer;
      recipientName ??= secondCustomer;

      // Single customer/user label fallback based on direction
      final singleCustomer = _rowValueByLabels(rows, ['Customer', 'Customer Name', 'User', 'User Name']);
      if (isAdminCredit) {
        recipientName ??= singleCustomer;
        if (recipientName == null && description != null && description.trim().isNotEmpty) {
          final m = RegExp(r'^(?:Admin\s+credit\s+(?:to|for)|Credit\s+(?:to|for)|To)\s+(.+)$', caseSensitive: false).firstMatch(description.trim());
          recipientName = (m != null) ? m.group(1)!.trim() : description.trim();
        }
      } else if (isAdminDebit) {
        senderName ??= singleCustomer;
        if (senderName == null && description != null && description.trim().isNotEmpty) {
          final m = RegExp(r'^(?:Admin\s+debit\s+(?:from|on)|Debit\s+(?:from|on)|From)\s+(.+)$', caseSensitive: false).firstMatch(description.trim());
          senderName = (m != null) ? m.group(1)!.trim() : description.trim();
        }
      } else if (isWithdraw) {
        if (recipientName == null && description != null && description.trim().isNotEmpty) {
          final m = RegExp(r'^(?:Withdraw(?:al)?\s+to|Transfer\s+to|To)\s+(.+)$', caseSensitive: false).firstMatch(description.trim());
          recipientName = (m != null) ? m.group(1)!.trim() : description.trim();
        }
        senderName ??= singleCustomer;
      } else {
        if (description != null && description.trim().isNotEmpty) {
          final desc = description.trim();
          final fromMatch = RegExp(r'^(?:Transfer\s+from|Payment\s+from|Received\s+from|From)\s+(.+)$', caseSensitive: false).firstMatch(desc);
          final toMatch = RegExp(r'^(?:Transfer\s+to|Sent\s+to|To)\s+(.+)$', caseSensitive: false).firstMatch(desc);
          if (fromMatch != null) {
            senderName ??= fromMatch.group(1)!.trim();
            recipientName ??= singleCustomer;
          } else if (toMatch != null) {
            recipientName ??= toMatch.group(1)!.trim();
            senderName ??= singleCustomer;
          } else {
            senderName ??= desc;
            recipientName ??= singleCustomer;
          }
        } else {
          recipientName ??= singleCustomer;
        }
      }

      // Admin credit: the customer is the Recipient and KATSINASUB is the Sender.
      // Admin debit: the customer is the Sender and KATSINASUB is the Recipient.

      String? recipientSub;
      if (recipientBank != null && recipientAcct != null) {
        recipientSub = '$recipientBank | $recipientAcct';
      } else if (recipientBank != null) {
        recipientSub = recipientBank;
      } else if (recipientAcct != null) {
        recipientSub = recipientAcct;
      }

      String? senderSub;
      if (senderBank != null && senderAcct != null) {
        senderSub = '$senderBank | $senderAcct';
      } else if (senderBank != null) {
        senderSub = senderBank;
      } else if (senderAcct != null) {
        senderSub = senderAcct;
      }

      // The line under each name, like the bank line on a bank receipt: the bank for a withdrawal,
      // nothing for money that stays inside the platform: KATSINASUB is never shown as a party.
      recipientSub ??= _rowSubtitle(rows, 'Recipient');
      senderSub ??= _rowSubtitle(rows, 'Sender');

      if (recipientName != null && recipientName.isNotEmpty) {
        shown.add({
          'label': 'Recipient',
          'value': recipientName,
          if (recipientSub != null) 'subtitle': recipientSub,
        });
      }

      if (senderName != null && senderName.isNotEmpty) {
        shown.add({
          'label': 'Sender',
          'value': senderName,
          if (senderSub != null) 'subtitle': senderSub,
        });
      }

      const handledLabels = {
        'Amount',
        'Type',
        'Transaction Type',
        'Description',
        'Reference',
        'Time',
        'Balance Before',
        'Balance After',
        'Recipient',
        'Recipient Name',
        'Receiver',
        'Receiver Name',
        'Beneficiary',
        'Beneficiary Name',
        'Account Name',
        'Customer',
        'Customer Name',
        'User',
        'User Name',
        'Sender Customer',
        'Source Customer',
        'From Account',
        'Sender Wallet',
        'Recipient Customer',
        'Destination Customer',
        'To Account',
        'Recipient Wallet',
        'To',
        'To Customer',
        'To User',
        'Customer To',
        'Bank',
        'Bank Name',
        'Recipient Bank',
        'Destination Bank',
        'Account Number',
        'Virtual Account',
        'Account No',
        'Recipient Account',
        'Sender',
        'Sender Name',
        'Payer',
        'Payer Name',
        'From',
        'From Customer',
        'From User',
        'Customer From',
        'Paid By',
        'Sender Bank',
        'Source Bank',
        'Channel',
        'Gateway',
        'Provider',
        'Method',
        'Sender Account',
        'Source Account',
        'Payer Account',
      };

      for (final r in rows) {
        if (r is! Map) continue;
        final label = '${r['label']}';
        if (handledLabels.contains(label)) continue;
        shown.add(r);
      }

      // Reference at the bottom (the time is shown under the status at the top, like a bank receipt)
      for (final r in rows) {
        if (r is! Map) continue;
        if ('${r['label']}' == 'Reference') shown.add(r);
      }
    } else {
      for (final r in rows) {
        if (r is! Map) continue;
        final label = '${r['label']}';
        if (['Balance Before', 'Balance After'].contains(label)) continue;
        if (label == 'Transaction Type' && '${r['value']}'.toLowerCase() == title.toLowerCase()) continue;

        if (isAirtime) {
          if (label == 'Description') continue;
          shown.add(r);
        } else if (isExam) {
          // Keep Description, Amount, PIN, etc. visible in the list while showing Exam Name at the top.
          // An exam PIN receipt never shows a phone number.
          if (label == 'Phone Number' || label == 'Phone') continue;
          shown.add(r);
        } else {
          final bool hasDescription = description != null && description.trim().isNotEmpty;
          if (upperTitle == 'DATA' && label == 'Amount') continue; // a data receipt shows no price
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
                        child: _ticketShape(
                          grow: isBulk,
                          ratio: receiptRatio,
                          child: Container(
                            color: cs.surface,
                            child: Column(
                              mainAxisSize: isBulk ? MainAxisSize.min : MainAxisSize.max,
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
                                      if (isTransferOrWithdraw && _rowValue(rows, 'Time') != null) ...[
                                        const SizedBox(height: 2),
                                        Text('${_rowValue(rows, 'Time')}', style: const TextStyle(fontSize: 10.5, color: Colors.black45)),
                                      ],
                                      if (idPhotoBytes != null) ...[
                                        const SizedBox(height: 8),
                                        ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(idPhotoBytes, width: 84, height: 104, fit: BoxFit.cover)),
                                      ],
                                    ],
                                  ),
                                ),
                                _dashedDivider(bg),
                                if (isBulk)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
                                    child: Column(children: [for (final r in shown) _row(r)]),
                                  )
                                else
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
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(0, 4, 0, 10),
                                  child: Column(
                                    children: [
                                      if (verifyUrl.isNotEmpty) ...[
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.all(4),
                                              decoration: BoxDecoration(color: Colors.white, border: Border.all(color: Colors.black12), borderRadius: BorderRadius.circular(8)),
                                              child: QrImageView(data: verifyUrl, version: QrVersions.auto, size: 70, padding: EdgeInsets.zero, backgroundColor: Colors.white),
                                            ),
                                            const SizedBox(width: 10),
                                            const Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text('Verify this receipt', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                                                Text('Scan the code to confirm\nit is genuine.', style: TextStyle(fontSize: 9.5, color: Colors.black54)),
                                              ],
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                      ],
                                      const Text('Thank you for using KATSINASUB', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600)),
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
                if (idPdf) ...[
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: () => showIdentityPdfSheet(context, widget.reference, '${idInfo['type'] ?? ''}'),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('Download PDF'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  ),
                ],
                if (canBuyAgain) ...[
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => isAirtime ? BuyAirtimeScreen(initialPhone: buyAgainPhone) : BuyDataScreen(initialPhone: buyAgainPhone),
                    )),
                    icon: const Icon(Icons.replay),
                    label: const Text('Buy again'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  ),
                ],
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
