// Renders a gear photo or a topographic gradient placeholder with a category icon.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import '../theme/app_colors.dart';
import 'local_image_provider.dart';
import 'topo_painter.dart';

// Displays a square card thumbnail or a 16:10 detail-sheet banner for a gear item.
class GearThumbnail extends StatelessWidget {
  const GearThumbnail({
    required this.photoUrl,
    required this.fallbackIcon,
    this.size = 84,
    this.isDetailView = false,
    super.key,
  });

  final String? photoUrl;
  final IconData fallbackIcon;
  final double size;
  final bool isDetailView;

  @override
  Widget build(BuildContext context) {
    final image = localImageProvider(photoUrl);
    final placeholder = Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF143627), kPineGreen],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const CustomPaint(painter: TopoPainter()),
          Center(
            child: Icon(
              fallbackIcon,
              color: kPureWhite,
              size: isDetailView ? 54 : 32,
            ),
          ),
        ],
      ),
    );

    final content = image == null
        ? placeholder
        : Image(
            image: image,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            errorBuilder: (_, _, _) => placeholder,
          );

    if (isDetailView) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 16 / 10,
          child: content,
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: size,
        height: size,
        child: content,
      ),
    );
  }
}
