import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_test/flutter_test.dart';
import 'package:trailgear_project/widgets/local_image_provider.dart';

void main() {
  test('local JPEG data URIs use an in-memory image provider', () {
    expect(
      localImageProvider('data:image/jpeg;base64,/9j/'),
      isA<MemoryImage>(),
    );
  });

  test('invalid local JPEG data URIs fall back safely', () {
    expect(localImageProvider('data:image/jpeg;base64,not-base64!'), isNull);
  });
}
