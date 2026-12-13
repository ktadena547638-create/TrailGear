// CustomPainter that draws subtle sine-wave topographic contour lines on headers.
import 'dart:math' as math;

import 'package:flutter/material.dart'; // ignore: deprecated_member_use

// Paints decorative contour lines across headers and gear placeholder cards.
class TopoPainter extends CustomPainter {
  const TopoPainter({this.lineColor = const Color(0x18FFFFFF)});

  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    for (var index = 0; index < 8; index++) {
      final path = Path();
      final y0 = size.height * (0.1 + index * 0.12);
      path.moveTo(0, y0);
      for (double x = 0; x <= size.width; x += size.width / 10) {
        final wave = math.sin((x / size.width) * math.pi * 2 + index) * 10;
        path.lineTo(x, y0 + wave);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant TopoPainter oldDelegate) =>
      oldDelegate.lineColor != lineColor;
}
