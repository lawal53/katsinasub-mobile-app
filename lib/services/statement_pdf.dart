import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Builds the customer's transaction statement as a PDF.
/// [data] is the reply of wallet-statement.php?format=json (customer, period, totals, rows).
/// The built-in PDF fonts have no Naira sign, so amounts are written as "NGN 1,000.00".
class StatementPdf {
  static String _money(num v) {
    final fixed = v.toStringAsFixed(2);
    final parts = fixed.split('.');
    final whole = parts[0];
    final b = StringBuffer();
    for (var i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) b.write(',');
      b.write(whole[i]);
    }
    return '${b.toString()}.${parts[1]}';
  }

  /// Keeps only characters the built-in PDF font can draw.
  static String _safe(dynamic v) {
    var t = '${v ?? ''}'.replaceAll('₦', 'NGN ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.replaceAll(RegExp(r'[^\x20-\x7E]'), '');
  }

  static String _day(String s) {
    // "2026-12-09 14:05:11" -> "09 Dec 2026, 14:05"
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2}))?').firstMatch(s);
    if (m == null) return s;
    const mon = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final mi = int.parse(m.group(2)!) - 1;
    final time = m.group(4) != null ? ', ${m.group(4)}:${m.group(5)}' : '';
    return '${m.group(3)} ${mon[mi.clamp(0, 11)]} ${m.group(1)}$time';
  }

  static Future<Uint8List> build(Map<String, dynamic> data) async {
    final doc = pw.Document(title: 'KATSINASUB statement', author: 'KATSINASUB DIGITAL SOLUTIONS LIMITED');
    pw.MemoryImage? logo;
    try {
      final bytes = await rootBundle.load('assets/logo.png');
      logo = pw.MemoryImage(bytes.buffer.asUint8List());
    } catch (_) {}

    final green = PdfColor.fromHex('#0B7D55');
    final navy = PdfColor.fromHex('#0A1B36');
    final grey = PdfColor.fromHex('#6B7C74');
    final customer = (data['customer'] as Map?) ?? {};
    final period = (data['period'] as Map?) ?? {};
    final totals = (data['totals'] as Map?) ?? {};
    final rows = (data['rows'] as List?) ?? [];

    pw.Widget stat(String label, String value, PdfColor color) => pw.Expanded(
          child: pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(color: PdfColor.fromHex('#F1F8F4'), borderRadius: pw.BorderRadius.circular(8)),
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(label, style: pw.TextStyle(fontSize: 8.5, color: grey)),
              pw.SizedBox(height: 3),
              pw.Text(value, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: color)),
            ]),
          ),
        );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 34),
        header: (ctx) => ctx.pageNumber == 1
            ? pw.Container()
            : pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 8),
                child: pw.Text('KATSINASUB - Transaction statement', style: pw.TextStyle(fontSize: 9, color: grey)),
              ),
        footer: (ctx) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('Computer generated statement. KATSINASUB DIGITAL SOLUTIONS LIMITED, RC 9716377.', style: pw.TextStyle(fontSize: 7.5, color: grey)),
            pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: pw.TextStyle(fontSize: 7.5, color: grey)),
          ],
        ),
        build: (ctx) => [
          pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
            if (logo != null) pw.Container(width: 46, height: 46, child: pw.Image(logo)),
            if (logo != null) pw.SizedBox(width: 10),
            pw.Expanded(
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text('KATSINASUB', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: navy)),
                pw.Text('DIGITAL SOLUTIONS LIMITED  |  RC 9716377', style: pw.TextStyle(fontSize: 8.5, color: grey)),
              ]),
            ),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: pw.BoxDecoration(color: green, borderRadius: pw.BorderRadius.circular(6)),
              child: pw.Text('TRANSACTION STATEMENT', style: pw.TextStyle(fontSize: 9.5, color: PdfColors.white, fontWeight: pw.FontWeight.bold)),
            ),
          ]),
          pw.SizedBox(height: 14),
          pw.Container(height: 2, color: green),
          pw.SizedBox(height: 12),
          pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Expanded(
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text('Customer', style: pw.TextStyle(fontSize: 8.5, color: grey)),
                pw.Text(_safe(customer['name']), style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                pw.Text('@${_safe(customer['username'])}', style: pw.TextStyle(fontSize: 9, color: grey)),
              ]),
            ),
            pw.Expanded(
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text('Period', style: pw.TextStyle(fontSize: 8.5, color: grey)),
                pw.Text('${_day('${period['from'] ?? ''}')} to ${_day('${period['to'] ?? ''}')}', style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
                pw.Text('Generated: ${_day('${data['generated_at'] ?? ''}')}', style: pw.TextStyle(fontSize: 9, color: grey)),
              ]),
            ),
          ]),
          pw.SizedBox(height: 14),
          pw.Row(children: [
            stat('Money in', 'NGN ${_money((totals['credit'] as num?) ?? 0)}', green),
            pw.SizedBox(width: 8),
            stat('Money out', 'NGN ${_money((totals['debit'] as num?) ?? 0)}', PdfColor.fromHex('#C0262B')),
            pw.SizedBox(width: 8),
            stat('Transactions', '${totals['count'] ?? rows.length}', navy),
          ]),
          pw.SizedBox(height: 16),
          if (rows.isEmpty)
            pw.Center(child: pw.Padding(padding: const pw.EdgeInsets.all(30), child: pw.Text('No transactions for this period.', style: pw.TextStyle(color: grey))))
          else
            pw.TableHelper.fromTextArray(
              headers: ['Date', 'Description', 'Type', 'Amount (NGN)', 'Status', 'Balance (NGN)', 'Reference'],
              data: [
                for (final r in rows)
                  [
                    _day('${r['date']}'),
                    _safe(r['description']),
                    _safe(r['type']),
                    _money((r['amount'] as num?) ?? 0),
                    _safe(r['status']),
                    _money((r['balance_after'] as num?) ?? 0),
                    _safe(r['reference']),
                  ],
              ],
              headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
              headerDecoration: pw.BoxDecoration(color: navy),
              cellStyle: const pw.TextStyle(fontSize: 7.5),
              cellAlignments: {
                0: pw.Alignment.centerLeft, 1: pw.Alignment.centerLeft, 2: pw.Alignment.center,
                3: pw.Alignment.centerRight, 4: pw.Alignment.center, 5: pw.Alignment.centerRight, 6: pw.Alignment.centerLeft,
              },
              columnWidths: {
                0: const pw.FixedColumnWidth(70), 1: const pw.FlexColumnWidth(2.6), 2: const pw.FixedColumnWidth(36),
                3: const pw.FixedColumnWidth(58), 4: const pw.FixedColumnWidth(48), 5: const pw.FixedColumnWidth(58), 6: const pw.FlexColumnWidth(1.6),
              },
              cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              oddRowDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#F6FAF8')),
              border: pw.TableBorder(bottom: pw.BorderSide(color: PdfColor.fromHex('#DCE8E1'), width: 0.5), horizontalInside: pw.BorderSide(color: PdfColor.fromHex('#EEF3F0'), width: 0.4)),
            ),
        ],
      ),
    );
    return Uint8List.fromList(await doc.save());
  }
}
