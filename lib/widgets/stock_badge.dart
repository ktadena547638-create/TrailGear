// Compact pill badge showing remaining stock count for low-inventory alerts.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import '../theme/app_colors.dart';

// Highlights single-unit stock in red and higher counts in orange.
class StockBadge extends StatelessWidget {
  const StockBadge({required this.count, super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    final color = count <= 1 ? kAlertRed : kSafetyOrange;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        '$count left',
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
