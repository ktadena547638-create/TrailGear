// Compresses 1:1 square JPEG images and uploads them to Cloudinary via unsigned preset.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import '../config/env.dart';

// Uploads compressed square JPEG images to Cloudinary and returns the secure URL.
class CloudinaryService {
  CloudinaryService({http.Client? client}) : _client = client ?? http.Client();

  static const _maxBytes = 460 * 1024;
  static const _uploadTimeout = Duration(seconds: 25);

  final http.Client _client;

  Uri get _uploadUri => Uri.parse(
    'https://api.cloudinary.com/v1_1/${Env.cloudinaryCloudName}/image/upload',
  );

  // Center-crops and compresses an image into a 1:1 square JPEG under 460 KB.
  static Future<Uint8List> compressToSquareJpeg(
    XFile file, {
    int targetDimension = 480,
  }) async {
    final rawBytes = await file.readAsBytes();
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) {
      throw const FormatException('Choose a supported image file.');
    }

    final oriented = img.bakeOrientation(decoded);
    final size = math.min(oriented.width, oriented.height);
    var square = (oriented.width == oriented.height)
        ? oriented
        : img.copyCrop(
            oriented,
            x: (oriented.width - size) ~/ 2,
            y: (oriented.height - size) ~/ 2,
            width: size,
            height: size,
          );

    if (square.width > targetDimension) {
      square = img.copyResize(
        square,
        width: targetDimension,
        height: targetDimension,
      );
    }

    for (final quality in [84, 72, 60, 48]) {
      final bytes = img.encodeJpg(square, quality: quality);
      if (bytes.length <= _maxBytes) {
        return Uint8List.fromList(bytes);
      }
      if (square.width > 240) {
        square = img.copyResize(
          square,
          width: (square.width * 0.75).round(),
          height: (square.height * 0.75).round(),
        );
      }
    }

    throw StateError('The image could not be compressed under 460 KB.');
  }

  // Uploads a compressed 1:1 profile photo for the given user and returns its secure URL.
  Future<String> uploadProfilePhoto(String uid, XFile file) async {
    final bytes = await compressToSquareJpeg(file, targetDimension: 480);
    return _uploadBytes(
      bytes: bytes,
      folder: 'trailgear/profiles/$uid',
      filename: 'profile_${DateTime.now().millisecondsSinceEpoch}.jpg',
    );
  }

  // Uploads a compressed 1:1 gear listing photo and returns its secure URL.
  Future<String> uploadGearPhoto(XFile file) async {
    final bytes = await compressToSquareJpeg(file, targetDimension: 720);
    return _uploadBytes(
      bytes: bytes,
      folder: 'trailgear/gear',
      filename: 'gear_${DateTime.now().millisecondsSinceEpoch}.jpg',
    );
  }

  // Sends the multipart upload request to Cloudinary and validates the response.
  Future<String> _uploadBytes({
    required Uint8List bytes,
    required String folder,
    required String filename,
  }) async {
    final preset = Env.cloudinaryUploadPreset.trim();
    if (preset.isEmpty) {
      throw StateError('Cloudinary upload preset is not configured.');
    }

    final request = http.MultipartRequest('POST', _uploadUri)
      ..fields['upload_preset'] = preset
      ..fields['folder'] = folder
      ..files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: filename),
      );

    try {
      final streamed = await _client.send(request).timeout(_uploadTimeout);
      final response = await http.Response.fromStream(
        streamed,
      ).timeout(_uploadTimeout);
      final decoded = _tryDecodeJson(response.body);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final secureUrl = decoded?['secure_url'] as String?;
        if (secureUrl != null && secureUrl.isNotEmpty) {
          return secureUrl;
        }
        throw StateError('Cloudinary did not return a photo URL.');
      }

      final apiError = _extractErrorMessage(decoded);
      if (apiError != null &&
          apiError.toLowerCase().contains('upload preset')) {
        throw StateError(
          'Cloudinary rejected preset "$preset". Verify unsigned preset settings.',
        );
      }
      throw StateError(
        apiError ?? 'Photo upload failed (HTTP ${response.statusCode}).',
      );
    } on TimeoutException {
      throw StateError(
        'Photo upload timed out. Check your connection and try again.',
      );
    } on http.ClientException {
      throw StateError(
        'Could not reach Cloudinary. Check your internet connection and try again.',
      );
    }
  }

  Map<String, dynamic>? _tryDecodeJson(String body) {
    try {
      final parsed = jsonDecode(body);
      return parsed is Map<String, dynamic> ? parsed : null;
    } catch (_) {
      return null;
    }
  }

  String? _extractErrorMessage(Map<String, dynamic>? decoded) {
    final error = decoded?['error'];
    if (error is Map<String, dynamic>) {
      final message = error['message'] as String?;
      if (message != null && message.trim().isNotEmpty) {
        return message.trim();
      }
    }
    return null;
  }
}
