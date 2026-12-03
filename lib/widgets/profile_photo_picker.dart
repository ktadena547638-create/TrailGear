import 'dart:typed_data';

import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../services/cloudinary_selfie_service.dart';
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

/// Shows a bottom sheet allowing the user to take a selfie, choose from the
/// gallery (center-cropped to 1:1 square JPEG), or remove the current photo.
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

  if (picked == null) return null;
  final compressedBytes =
      await CloudinarySelfieService.compressToSquareJpeg(picked);
  return ProfilePhotoPickResult(
    file: picked,
    previewBytes: compressedBytes,
  );
}
