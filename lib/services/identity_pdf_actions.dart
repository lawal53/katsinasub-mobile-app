import 'dart:io';
import 'dart:typed_data';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:share_plus/share_plus.dart';
import '../l10n.dart';
import 'api_service.dart';

/// "Generate PDF" for a successful NIN / BVN verification: the server builds the PDF in our own format, and the
/// customer can download it to the phone or share it.
Future<void> showIdentityPdfSheet(BuildContext context, String reference, String type) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => _IdentityPdfSheet(reference: reference, type: type),
  );
}

class _IdentityPdfSheet extends StatefulWidget {
  final String reference;
  final String type;
  const _IdentityPdfSheet({required this.reference, required this.type});
  @override
  State<_IdentityPdfSheet> createState() => _IdentityPdfSheetState();
}

class _IdentityPdfSheetState extends State<_IdentityPdfSheet> {
  bool _busy = false;

  Future<void> _run(bool share) async {
    setState(() => _busy = true);
    final name = '${widget.type.toUpperCase()}-Verification-${widget.reference}';
    try {
      final Uint8List? bytes = await ApiService().identitySlipPdf(widget.reference);
      if (bytes == null) throw Exception('no pdf');
      if (share) {
        final f = File('${Directory.systemTemp.path}/$name.pdf');
        await f.writeAsBytes(bytes);
        await Share.shareXFiles([XFile(f.path)], text: 'Verification result');
      } else {
        final path = await FileSaver.instance.saveAs(name: name, bytes: bytes, ext: 'pdf', mimeType: MimeType.pdf);
        if (mounted && path != null) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('PDF saved to your phone.')));
        }
      }
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not create the PDF. Please try again.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Verification PDF', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text('Your result is made into a PDF right now.', style: TextStyle(color: Colors.black54)),
            const SizedBox(height: 18),
            if (_busy)
              const Padding(padding: EdgeInsets.symmetric(vertical: 18), child: Center(child: CircularProgressIndicator()))
            else ...[
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: () => _run(false),
                icon: const Icon(Icons.download),
                label: const Text('Download to phone'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                onPressed: () => _run(true),
                icon: const Icon(Icons.share),
                label: const Text('Share'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
