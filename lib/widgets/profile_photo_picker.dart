// Bottom sheet and interactive crop/reposition dialog for profile photos.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter/rendering.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../theme/app_colors.dart';

class ProfilePhotoPickResult {
  const ProfilePhotoPickResult({
    this.file,
    this.previewBytes,
    this.removed = false,
  });

  final XFile? file;
  final Uint8List? previewBytes;
  final bool removed;
}

/// Shows a bottom sheet to take a selfie, choose from gallery, or remove the photo,
/// followed by an interactive circular crop & reposition dialog.
Future<ProfilePhotoPickResult?> showProfilePhotoSheet(
  BuildContext context, {
  required bool hasPhoto,
}) async {
  final action = await showModalBottomSheet<String>(
    context: context,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: kStoneBorder,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.camera_front, color: kPineGreen),
            title: const Text('Take Selfie (Camera)'),
            onTap: () => Navigator.pop(sheetContext, 'camera'),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined, color: kPineGreen),
            title: const Text('Choose from Gallery'),
            onTap: () => Navigator.pop(sheetContext, 'gallery'),
          ),
          if (hasPhoto)
            ListTile(
              leading: const Icon(Icons.delete_outline, color: kAlertRed),
              title: const Text(
                'Remove Photo',
                style: TextStyle(color: kAlertRed),
              ),
              onTap: () => Navigator.pop(sheetContext, 'remove'),
            ),
          ListTile(
            leading: const Icon(Icons.close),
            title: const Text('Cancel'),
            onTap: () => Navigator.pop(sheetContext),
          ),
        ],
      ),
    ),
  );

  if (action == null || !context.mounted) return null;

  if (action == 'remove') {
    return const ProfilePhotoPickResult(removed: true);
  }

  XFile? picked;
  if (action == 'camera') {
    picked = await context.push<XFile?>('/selfie');
  } else if (action == 'gallery') {
    picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 90,
    );
  }

  if (picked == null || !context.mounted) return null;
  final rawBytes = await picked.readAsBytes();
  if (!context.mounted) return null;

  final croppedBytes = await showDialog<Uint8List>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _AdjustProfilePhotoDialog(imageBytes: rawBytes),
  );
  if (croppedBytes == null) return null;

  final croppedFile = XFile.fromData(
    croppedBytes,
    mimeType: 'image/jpeg',
    name: 'profile_cropped.jpg',
  );
  return ProfilePhotoPickResult(
    file: croppedFile,
    previewBytes: croppedBytes,
  );
}

// Interactive dialog with pan/drag, pinch/slider zoom, and circular frame preview.
class _AdjustProfilePhotoDialog extends StatefulWidget {
  const _AdjustProfilePhotoDialog({required this.imageBytes});

  final Uint8List imageBytes;

  @override
  State<_AdjustProfilePhotoDialog> createState() =>
      _AdjustProfilePhotoDialogState();
}

class _AdjustProfilePhotoDialogState extends State<_AdjustProfilePhotoDialog> {
  final GlobalKey _cropKey = GlobalKey();
  final TransformationController _controller = TransformationController();
  double _zoom = 1.0;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setZoom(double nextZoom) {
    final currentMatrix = _controller.value.clone();
    final currentScale = currentMatrix.getMaxScaleOnAxis();
    final factor = currentScale == 0 ? 1.0 : nextZoom / currentScale;
    final translation = currentMatrix.getTranslation();
    final scaled = Matrix4.identity()
      ..translateByDouble(translation.x, translation.y, 0.0, 1.0)
      ..scaleByDouble(nextZoom, nextZoom, 1.0, 1.0);
    // Keep focal center stable when adjusting via slider.
    const center = 130.0;
    final dx = center - (center - translation.x) * factor;
    final dy = center - (center - translation.y) * factor;
    scaled.setTranslationRaw(dx, dy, 0.0);
    setState(() {
      _zoom = nextZoom;
      _controller.value = scaled;
    });
  }

  Future<void> _captureAndReturn() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final boundary =
          _cropKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        Navigator.pop(context);
        return;
      }
      final uiImage = await boundary.toImage(pixelRatio: 1.5);
      final byteData = await uiImage.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        if (mounted) Navigator.pop(context);
        return;
      }
      final decoded = img.decodePng(byteData.buffer.asUint8List());
      if (decoded == null) {
        if (mounted) Navigator.pop(context);
        return;
      }
      final square = img.copyResize(decoded, width: 320, height: 320);
      final jpegBytes = Uint8List.fromList(img.encodeJpg(square, quality: 78));
      if (mounted) Navigator.pop(context, jpegBytes);
    } catch (_) {
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const double frameSize = 260;

    return AlertDialog(
      title: const Text('Adjust Profile Photo'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Drag to reposition and pinch or slide to zoom.',
            style: TextStyle(fontSize: 12.5, color: kSlateMoss),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: frameSize,
            height: frameSize,
            child: Stack(
              alignment: Alignment.center,
              children: [
                RepaintBoundary(
                  key: _cropKey,
                  child: ClipRect(
                    child: Container(
                      width: frameSize,
                      height: frameSize,
                      color: kTrailCharcoal,
                      child: InteractiveViewer(
                        transformationController: _controller,
                        minScale: 1.0,
                        maxScale: 4.0,
                        boundaryMargin: const EdgeInsets.all(140),
                        onInteractionUpdate: (_) {
                          final scale = _controller.value.getMaxScaleOnAxis();
                          if ((scale - _zoom).abs() > 0.02) {
                            setState(() => _zoom = scale.clamp(1.0, 4.0));
                          }
                        },
                        child: Image.memory(
                          widget.imageBytes,
                          width: frameSize,
                          height: frameSize,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: CustomPaint(
                    size: const Size(frameSize, frameSize),
                    painter: _CircleCropOverlayPainter(),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(Icons.zoom_out, size: 18, color: kSlateMoss),
              Expanded(
                child: Slider(
                  value: _zoom.clamp(1.0, 4.0),
                  min: 1.0,
                  max: 4.0,
                  activeColor: kPineGreen,
                  onChanged: _saving ? null : _setZoom,
                ),
              ),
              const Icon(Icons.zoom_in, size: 18, color: kSlateMoss),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _captureAndReturn,
          child: Text(_saving ? 'Saving…' : 'Use Photo'),
        ),
      ],
    );
  }
}

class _CircleCropOverlayPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addOval(
        Rect.fromCircle(
          center: Offset(size.width / 2, size.height / 2),
          radius: size.width / 2 - 2,
        ),
      )
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      path,
      Paint()..color = Colors.black.withValues(alpha: 0.45),
    );
    canvas.drawCircle(
      Offset(size.width / 2, size.height / 2),
      size.width / 2 - 2,
      Paint()
        ..color = kPureWhite
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
