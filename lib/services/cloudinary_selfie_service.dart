import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:image/image.dart' as img;

class UploadedSelfie {
  const UploadedSelfie({required this.url});

  final String url;
}

class CloudinarySelfieService {
  CloudinarySelfieService({FirebaseAuth? auth})
    : _auth = auth ?? FirebaseAuth.instance;

  static const _maxBytes = 460 * 1024;
  static const _targetDimension = 480;

  final FirebaseAuth _auth;

  /// Center-crops [file] to a 1:1 square, resizes to max 480px, and compresses
  /// to a lightweight JPEG under 460 KB.
  static Future<Uint8List> compressToSquareJpeg(XFile file) async {
    final rawBytes = await file.readAsBytes();
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) {
      throw const FormatException('The image must be a supported format.');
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
    if (square.width > _targetDimension) {
      square = img.copyResize(
        square,
        width: _targetDimension,
        height: _targetDimension,
      );
    }

    for (final quality in [82, 70, 58, 45]) {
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

    throw StateError(
      'The image could not be compressed under 460 KB for local profile storage.',
    );
  }

  Future<UploadedSelfie> uploadSelfie(String uid, XFile selfie) async {
    if (_auth.currentUser?.uid != uid) {
      throw StateError('Sign in as the account that owns this selfie.');
    }
    final bytes = await compressToSquareJpeg(selfie);
    return UploadedSelfie(
      url: 'data:image/jpeg;base64,${base64Encode(bytes)}',
    );
  }
}
