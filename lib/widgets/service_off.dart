import 'package:flutter/material.dart' hide Text;
import '../l10n.dart';

/// Shown instead of a screen the admin has locked (Admin > Service Switches),
/// however the customer got there.
class ServiceOffScreen extends StatelessWidget {
  final String title;
  const ServiceOffScreen({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline, size: 48),
              SizedBox(height: 16),
              Text('This service is not available right now. Please check again later.', textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}
