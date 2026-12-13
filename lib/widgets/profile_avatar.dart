// Circular avatar widget showing a user's selfie photo or fallback initials.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import '../theme/app_colors.dart';
import 'local_image_provider.dart';

// Displays a user's profile image or up to two uppercase initials if no photo is set.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    this.photoUrl,
    required this.name,
    this.radius = 22,
    super.key,
  });

  final String? photoUrl;
  final String name;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final image = localImageProvider(photoUrl);
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part[0].toUpperCase())
        .join();
    Widget initialsWidget() => Text(
      initials.isEmpty ? '?' : initials,
      style: const TextStyle(color: kPineGreen, fontWeight: FontWeight.bold),
    );

    return CircleAvatar(
      radius: radius,
      backgroundColor: kLightGreen,
      child: image == null
          ? initialsWidget()
          : ClipOval(
              child: Image(
                image: image,
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => initialsWidget(),
              ),
            ),
    );
  }
}
