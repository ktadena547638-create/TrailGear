import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import '../theme/app_colors.dart';

class VendorMetricCard extends StatelessWidget {
  const VendorMetricCard({required this.label, required this.value, super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
      decoration: BoxDecoration(
        color: kPureWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kStoneBorder),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(
              color: kPineGreen,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 10, color: kSlateMoss),
          ),
        ],
      ),
    ),
  );
}
