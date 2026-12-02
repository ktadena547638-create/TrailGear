import 'dart:convert';

import 'package:camera/camera.dart';
import 'package:image/image.dart' as img;

class GearPhotoService {
  const GearPhotoService();

  static const _maxJpegBytes = 460 * 1024;
  static const _maxDimension = 1280;

  Future<String> compressToDataUri(XFile file) async {
    final source = img.decodeImage(await file.readAsBytes());
    if (source == null) {
      throw const FormatException('Choose a supported image file.');
    }

    final oriented = img.bakeOrientation(source);
    final scale = oriented.width > oriented.height
        ? _maxDimension / oriented.width
        : _maxDimension / oriented.height;
    final resized = scale < 1
        ? img.copyResize(
            oriented,
            width: (oriented.width * scale).round(),
            height: (oriented.height * scale).round(),
          )
        : oriented;

    var candidate = resized;
    for (final quality in [82, 72, 62, 52]) {
      final bytes = img.encodeJpg(candidate, quality: quality);
      if (bytes.length <= _maxJpegBytes) {
        return 'data:image/jpeg;base64,${base64Encode(bytes)}';
      }
      if (candidate.width > 800 || candidate.height > 800) {
        candidate = img.copyResize(
          candidate,
          width: (candidate.width * 0.8).round(),
          height: (candidate.height * 0.8).round(),
        );
      }
    }
    final bytes = img.encodeJpg(candidate, quality: 42);
    if (bytes.length > _maxJpegBytes) {
      throw StateError('This image could not be compressed for local storage.');
    }
    return 'data:image/jpeg;base64,${base64Encode(bytes)}';
  }
}
