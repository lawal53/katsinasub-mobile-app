import 'package:flutter/material.dart' hide Text;
import '../l10n.dart';
import '../screens/checkout_webview_screen.dart';

/// Opens a ticket / chat attachment INSIDE the app (not in the phone's browser).
/// Images open full screen (pinch to zoom). PDFs open in the in-app browser.
Future<void> openAttachment(BuildContext context, String url, {String? name, bool image = true}) async {
  if (image) {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text(name ?? 'Photo', style: const TextStyle(fontSize: 15))),
        body: Center(
          child: InteractiveViewer(
            minScale: 0.8,
            maxScale: 5,
            child: Image.network(
              url,
              fit: BoxFit.contain,
              loadingBuilder: (c, child, p) => p == null ? child : const Center(child: CircularProgressIndicator()),
              errorBuilder: (c, e, s) => const Padding(padding: EdgeInsets.all(24), child: Text('This photo could not be loaded.', style: TextStyle(color: Colors.white))),
            ),
          ),
        ),
      ),
    ));
    return;
  }
  await Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => CheckoutWebViewScreen(url: 'https://docs.google.com/gview?embedded=1&url=${Uri.encodeComponent(url)}', title: name ?? 'Document'),
  ));
}
