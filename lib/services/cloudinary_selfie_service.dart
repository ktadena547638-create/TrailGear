// Uploads compressed 1:1 user profile selfies to Cloudinary via CloudinaryService.
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'cloudinary_service.dart';

// Holds the resulting Cloudinary secure URL for an uploaded profile selfie.
class UploadedSelfie {
  const UploadedSelfie({required this.url});

  final String url;
}

// Verifies the caller and uploads a 1:1 square JPEG profile photo to Cloudinary.
class CloudinarySelfieService {
  CloudinarySelfieService({
    FirebaseAuth? auth,
    CloudinaryService? cloudinary,
  }) : _auth = auth ?? FirebaseAuth.instance,
       _cloudinary = cloudinary ?? CloudinaryService();

  final FirebaseAuth _auth;
  final CloudinaryService _cloudinary;

  // Center-crops and compresses the image to a 1:1 square JPEG under 460 KB.
  static Future<Uint8List> compressToSquareJpeg(XFile file) {
    return CloudinaryService.compressToSquareJpeg(file, targetDimension: 480);
  }

  // Verifies account ownership and uploads the compressed selfie to Cloudinary.
  Future<UploadedSelfie> uploadSelfie(String uid, XFile selfie) async {
    if (_auth.currentUser?.uid != uid) {
      throw StateError('Sign in as the account that owns this selfie.');
    }
    final secureUrl = await _cloudinary.uploadProfilePhoto(uid, selfie);
    return UploadedSelfie(url: secureUrl);
  }
}
