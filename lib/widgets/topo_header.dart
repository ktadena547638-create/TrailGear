// Green gradient header banner with subtle topographic contour lines.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import '../theme/app_colors.dart';
import 'topo_painter.dart';

// Renders a branded section header with a title and optional subtitle.
class TopoHeader extends StatelessWidget {
  const TopoHeader({
    required this.title,
    this.subtitle,
    this.height = 110,
    super.key,
  });

  final String title;
  final String? subtitle;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    height: height,
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        colors: [Color(0xFF1A4A30), kPineGreen],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: Stack(
      children: [
        const Positioned.fill(child: CustomPaint(painter: TopoPainter())),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: kPureWhite,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  style: const TextStyle(
                    color: Color(0xBBFFFFFF),
                    fontSize: 13,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}
