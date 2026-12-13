// Tappable summary card displaying a single fleet count on vendor and admin dashboards.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import '../theme/app_colors.dart';

// Renders a metric number and label, with a chevron when a drilldown sheet is wired up.
class VendorMetricCard extends StatelessWidget {
  const VendorMetricCard({
    required this.label,
    required this.value,
    this.onTap,
    super.key,
  });

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Material(
      color: kPureWhite,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: onTap != null
                  ? kPineGreen.withValues(alpha: 0.25)
                  : kStoneBorder,
            ),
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
              const SizedBox(height: 2),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10.5, color: kSlateMoss),
                    ),
                  ),
                  if (onTap != null) ...[
                    const SizedBox(width: 2),
                    const Icon(
                      Icons.chevron_right,
                      size: 13,
                      color: kPineGreen,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
