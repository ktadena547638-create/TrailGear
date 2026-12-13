// Captures a front-camera selfie and crops it to a square JPEG for profile storage.
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;

import '../theme/app_colors.dart';

// Camera screen that returns a cropped square selfie XFile when popped.
class SelfieCaptureScreen extends StatefulWidget {
  const SelfieCaptureScreen({super.key});

  @override
  State<SelfieCaptureScreen> createState() => _SelfieCaptureScreenState();
}

class _SelfieCaptureScreenState extends State<SelfieCaptureScreen> {
  CameraController? _controller;
  Object? _error;
  bool _capturing = false;

  @override
  void initState() {
    super.initState();
    _initializeCamera();
  }

  // Finds the front-facing camera (or falls back to the first camera) and starts previewing.
  Future<void> _initializeCamera() async {
    try {
      final cameras = await availableCameras();
      final front = cameras.where(
        (camera) => camera.lensDirection == CameraLensDirection.front,
      );
      if (cameras.isEmpty) throw StateError('No camera is available.');
      final controller = CameraController(
        front.firstOrNull ?? cameras.first,
        ResolutionPreset.low,
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  // Takes a photo, crops it to a 1:1 square JPEG, and returns it to the caller.
  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || _capturing) return;
    setState(() => _capturing = true);
    try {
      final photo = await controller.takePicture();
      final croppedPhoto = await _cropToSquareJpeg(photo);
      if (mounted) context.pop(croppedPhoto);
    } catch (error) {
      if (mounted) {
        setState(() => _error = error);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not capture selfie: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  // Center-crops and scales the captured image to at most 480x480 pixels.
  Future<XFile> _cropToSquareJpeg(XFile photo) async {
    final rawBytes = await photo.readAsBytes();
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) return photo;

    final oriented = img.bakeOrientation(decoded);
    final size = math.min(oriented.width, oriented.height);
    final cropped = img.copyCrop(
      oriented,
      x: (oriented.width - size) ~/ 2,
      y: (oriented.height - size) ~/ 2,
      width: size,
      height: size,
    );
    final resized = size > 480
        ? img.copyResize(cropped, width: 480, height: 480)
        : cropped;

    final jpgBytes = Uint8List.fromList(img.encodeJpg(resized, quality: 82));
    if (!kIsWeb && photo.path.isNotEmpty) {
      await File(photo.path).writeAsBytes(jpgBytes, flush: true);
      return XFile(photo.path, mimeType: 'image/jpeg', name: 'selfie.jpg');
    }
    return XFile.fromData(jpgBytes, mimeType: 'image/jpeg', name: 'selfie.jpg');
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(title: const Text('Front-camera selfie')),
      body: Center(
        child: _error != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Camera unavailable: $_error'),
              )
            : controller == null || !controller.value.isInitialized
            ? const CircularProgressIndicator()
            : Column(
                children: [
                  Expanded(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: FittedBox(
                              fit: BoxFit.cover,
                              clipBehavior: Clip.hardEdge,
                              child: SizedBox(
                                width: 320,
                                height:
                                    320 /
                                    (controller.value.aspectRatio > 0
                                        ? 1 / controller.value.aspectRatio
                                        : 0.75),
                                child: CameraPreview(controller),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'A low-resolution JPEG is stored locally with your profile.',
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
                    child: SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _capturing ? null : _capture,
                        icon: const Icon(Icons.camera_alt),
                        label: Text(_capturing ? 'Capturing…' : 'Take selfie'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kPineGreen,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
