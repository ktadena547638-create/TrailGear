import 'dart:convert';

import 'package:camera/camera.dart';
import 'package:firebase_auth/firebase_auth.dart';

class UploadedSelfie {
  const UploadedSelfie({required this.url});

  final String url;
}

class CloudinarySelfieService {
  CloudinarySelfieService({FirebaseAuth? auth})
    : _auth = auth ?? FirebaseAuth.instance;

  static const _maxBytes = 700 * 1024;

  final FirebaseAuth _auth;

  Future<UploadedSelfie> uploadSelfie(String uid, XFile selfie) async {
    if (_auth.currentUser?.uid != uid) {
      throw StateError('Sign in as the account that owns this selfie.');
    }
    final bytes = await selfie.readAsBytes();
    if (bytes.length > _maxBytes) {
      throw StateError(
        'The selfie must be 700 KB or smaller for local profile storage.',
      );
    }
    if (bytes.length < 3 ||
        bytes[0] != 0xff ||
        bytes[1] != 0xd8 ||
        bytes[2] != 0xff) {
      throw FormatException('The selfie must be a JPEG image.');
    }

    return UploadedSelfie(url: 'data:image/jpeg;base64,${base64Encode(bytes)}');
  }
}
