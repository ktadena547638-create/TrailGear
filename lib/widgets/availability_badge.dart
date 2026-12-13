// Pill badge indicating whether a gear item is available or sold out.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import '../theme/app_colors.dart';

// Displays AVAILABLE or SOLD OUT styled with green or muted moss colors.
class AvailabilityBadge extends StatelessWidget {
  const AvailabilityBadge({required this.available, super.key});

  final bool available;

  @override
  Widget build(BuildContext context) {
    final background = available ? const Color(0xFFE8F5E9) : kLightGreen;
    final foreground = available ? kSuccessGreen : kSlateMoss;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: foreground.withValues(alpha: 0.4)),
      ),
      child: Text(
        available ? 'AVAILABLE' : 'SOLD OUT',
        style: TextStyle(
          color: foreground,
          fontSize: 10,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}
