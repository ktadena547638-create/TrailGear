// Custom-painted Davao City hub map used when running offline or in local emulator mode.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import '../models/hub.dart';
import '../theme/app_colors.dart';

// Draws stylized map roads, coastline, and tappable hub pins without network tiles.
class OfflineHubMap extends StatelessWidget {
  const OfflineHubMap({
    required this.hubs,
    required this.selectedHubId,
    required this.onSelect,
    this.onTapCoordinate,
    super.key,
  });

  final List<Hub> hubs;
  final String selectedHubId;
  final ValueChanged<Hub> onSelect;
  final void Function(double latitude, double longitude)? onTapCoordinate;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: SizedBox(
      height: 190,
      child: LayoutBuilder(
        builder: (context, constraints) => GestureDetector(
          onTapDown: onTapCoordinate == null
              ? null
              : (details) {
                  final dx = details.localPosition.dx;
                  final dy = details.localPosition.dy;
                  final lng =
                      125.45 +
                      (((dx / constraints.maxWidth) - 0.12) / 0.76).clamp(
                            0.0,
                            1.0,
                          ) *
                          0.32;
                  final lat =
                      6.98 +
                      (1 -
                              (((dy / constraints.maxHeight) - 0.18) / 0.68)
                                  .clamp(0.0, 1.0)) *
                          0.28;
                  onTapCoordinate!(lat, lng);
                },
          child: Stack(
            children: [
              const Positioned.fill(
                child: CustomPaint(painter: _OfflineMapPainter()),
              ),
              for (final hub in hubs)
                Positioned(
                  left: _x(hub.longitude, constraints.maxWidth) - 48,
                  top: _y(hub.latitude, constraints.maxHeight) - 31,
                  width: 96,
                  height: 62,
                  child: GestureDetector(
                    onTap: () => onSelect(hub),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.location_on,
                          color: !hub.isActive
                              ? kAlertRed
                              : hub.id == selectedHubId
                              ? kSafetyOrange
                              : kPineGreen,
                          size: 32,
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: kPureWhite,
                            borderRadius: BorderRadius.circular(5),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x22000000),
                                blurRadius: 3,
                              ),
                            ],
                          ),
                          child: Text(
                            hub.isActive
                                ? hub.name
                                : '${hub.name} (${hub.statusLabel})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9,
                              color: hub.isActive ? kTrailCharcoal : kAlertRed,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const Positioned(
                bottom: 8,
                right: 9,
                child: Text(
                  'Davao City · Offline hub map',
                  style: TextStyle(
                    color: kSlateMoss,
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  double _x(double longitude, double width) =>
      (0.12 + ((longitude - 125.45) / 0.32).clamp(0, 1) * 0.76) * width;

  double _y(double latitude, double height) {
    final normalized = ((latitude - 6.98) / 0.28).clamp(0, 1);
    return (0.18 + (1 - normalized) * 0.68) * height;
  }
}

class _OfflineMapPainter extends CustomPainter {
  const _OfflineMapPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE7EFE6), Color(0xFFD8E5D7), Color(0xFFE9E6D8)],
        ).createShader(Offset.zero & size),
    );
    final terrain = Paint()
      ..color = const Color(0xFFABC7A8).withValues(alpha: 0.48)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var index = 0; index < 7; index++) {
      final path = Path()..moveTo(-20, size.height * (0.15 + index * 0.13));
      path.cubicTo(
        size.width * 0.28,
        size.height * (index * 0.1),
        size.width * 0.55,
        size.height * (0.36 + index * 0.08),
        size.width + 20,
        size.height * (0.12 + index * 0.12),
      );
      canvas.drawPath(path, terrain);
    }
    final river = Paint()
      ..color = const Color(0xFF9CCBC8)
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final riverPath = Path()
      ..moveTo(size.width * 0.03, size.height * 0.74)
      ..cubicTo(
        size.width * 0.32,
        size.height * 0.60,
        size.width * 0.49,
        size.height * 0.90,
        size.width * 0.98,
        size.height * 0.66,
      );
    canvas.drawPath(riverPath, river);
    final road = Paint()
      ..color = const Color(0xFFFAF8EF)
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final roadPath = Path()
      ..moveTo(size.width * 0.02, size.height * 0.32)
      ..cubicTo(
        size.width * 0.35,
        size.height * 0.52,
        size.width * 0.48,
        size.height * 0.12,
        size.width * 0.96,
        size.height * 0.29,
      );
    canvas.drawPath(roadPath, road);
    final thinRoad = Paint()
      ..color = const Color(0xFFD1C8AA)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    canvas.drawPath(roadPath, thinRoad);
  }

  @override
  bool shouldRepaint(covariant _OfflineMapPainter oldDelegate) => false;
}
