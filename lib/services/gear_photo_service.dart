// Uploads compressed 1:1 gear listing photos to Cloudinary via CloudinaryService.
import 'package:camera/camera.dart';

import 'cloudinary_service.dart';

// Handles gear listing photo compression and Cloudinary upload.
class GearPhotoService {
  GearPhotoService({CloudinaryService? cloudinary})
    : _cloudinary = cloudinary ?? CloudinaryService();

  final CloudinaryService _cloudinary;

  // Compresses the picked image to a 1:1 square JPEG and returns its Cloudinary secure URL.
  Future<String> uploadGearPhoto(XFile file) {
    return _cloudinary.uploadGearPhoto(file);
  }
}
