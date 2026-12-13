import 'dart:convert';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:trailgear_project/services/cloudinary_service.dart';
import 'package:trailgear_project/services/gear_photo_service.dart';

void main() {
  test('selected photos are compressed and uploaded via CloudinaryService', () async {
    final source = img.Image(width: 1800, height: 1200);
    final file = XFile.fromData(img.encodeJpg(source));
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, endsWith('/image/upload'));
      return http.Response(
        jsonEncode({'secure_url': 'https://res.cloudinary.com/demo/image/upload/gear.jpg'}),
        200,
      );
    });
    final service = GearPhotoService(
      cloudinary: CloudinaryService(client: client),
    );

    final result = await service.uploadGearPhoto(file);

    expect(result, 'https://res.cloudinary.com/demo/image/upload/gear.jpg');
  });

  test('unsupported photo data is rejected instead of uploaded', () async {
    final service = GearPhotoService();
    await expectLater(
      service.uploadGearPhoto(XFile.fromData(Uint8List.fromList([1, 2, 3]))),
      throwsA(isA<FormatException>()),
    );
  });
}
