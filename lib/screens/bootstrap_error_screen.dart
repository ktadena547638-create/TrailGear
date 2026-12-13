// Fallback screen shown when Firebase fails to initialize on startup.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import '../theme/app_colors.dart';

// Displays the startup connection error message to the user.
class BootstrapErrorScreen extends StatelessWidget {
  const BootstrapErrorScreen({required this.error, super.key});

  final Object error;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 52, color: kPineGreen),
            const SizedBox(height: 16),
            const Text(
              'TrailGear could not connect to Firebase.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            SelectableText('$error', textAlign: TextAlign.center),
          ],
        ),
      ),
    ),
  );
}
