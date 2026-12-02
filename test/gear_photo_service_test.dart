import 'dart:convert';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:trailgear_project/services/gear_photo_service.dart';

void main() {
  const service = GearPhotoService();

  test('selected photos are stored as bounded-size JPEG data URIs', () async {
    final source = img.Image(width: 1800, height: 1200);
    final file = XFile.fromData(img.encodeJpg(source));

    final result = await service.compressToDataUri(file);
    final bytes = base64Decode(result.split(',').last);
    final decoded = img.decodeImage(bytes);

    expect(result, startsWith('data:image/jpeg;base64,'));
    expect(bytes.length, lessThanOrEqualTo(460 * 1024));
    expect(decoded!.width, lessThanOrEqualTo(1280));
    expect(decoded.height, lessThanOrEqualTo(1280));
  });

  test('unsupported photo data is rejected instead of saved', () async {
    await expectLater(
      service.compressToDataUri(XFile.fromData(Uint8List.fromList([1, 2, 3]))),
      throwsA(isA<FormatException>()),
    );
  });
}
