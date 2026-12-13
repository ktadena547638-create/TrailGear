// Allows signed-in users to edit their name, username, phone, bio, and profile photo.
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/user_profile_provider.dart';
import '../providers/user_profile_service_provider.dart';
import '../theme/app_colors.dart';
import '../utils/error_mapper.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/profile_photo_picker.dart';

// Form screen for updating an existing user's profile fields and photo.
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _phone = TextEditingController();
  final _bio = TextEditingController();
  bool _initialized = false;
  bool _busy = false;
  XFile? _newPhoto;
  Uint8List? _newPhotoBytes;
  bool _photoRemoved = false;

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _phone.dispose();
    _bio.dispose();
    super.dispose();
  }

  // Populates text controllers once when the user profile stream first loads.
  void _seedFields(Map<String, dynamic> data, User? user) {
    if (_initialized) return;
    _initialized = true;
    _name.text = data['displayName'] as String? ?? user?.displayName ?? '';
    _username.text = data['username'] as String? ?? '';
    _phone.text = data['phone'] as String? ?? '';
    _bio.text = data['bio'] as String? ?? '';
  }

  Future<void> _pickPhoto(bool hasPhoto) async {
    try {
      final result = await showProfilePhotoSheet(context, hasPhoto: hasPhoto);
      if (result == null || !mounted) return;
      if (result.removed) {
        setState(() {
          _newPhoto = null;
          _newPhotoBytes = null;
          _photoRemoved = true;
        });
        return;
      }
      setState(() {
        _newPhoto = result.file;
        _newPhotoBytes = result.previewBytes;
        _photoRemoved = false;
      });
    } catch (error) {
      _showMessage('Could not load photo: ${ErrorMapper.message(error)}');
    }
  }

  // Validates inputs, applies any photo change, and saves profile fields to Firestore.
  Future<void> _save() async {
    if (_busy) return;
    if (_name.text.trim().isEmpty) {
      _showMessage('Full name cannot be empty.');
      return;
    }
    if (_username.text.trim().replaceFirst(RegExp(r'^@+'), '').isEmpty) {
      _showMessage('Username cannot be empty.');
      return;
    }

    setState(() => _busy = true);
    try {
      final profileService = ref.read(userProfileServiceProvider);
      if (_photoRemoved) {
        await profileService.deletePhoto();
      } else if (_newPhoto != null) {
        await profileService.updatePhoto(_newPhoto!);
      }
      await profileService.updateProfile(
        displayName: _name.text,
        username: _username.text,
        phone: _phone.text,
        bio: _bio.text,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Profile updated.'),
            backgroundColor: kPineGreen,
          ),
        );
        context.pop();
      }
    } catch (error) {
      _showMessage('Could not update profile: ${ErrorMapper.message(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: kAlertRed),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final data = ref.watch(userProfileProvider).asData?.value ?? const {};
    _seedFields(data, user);

    final existingPhoto = _photoRemoved
        ? null
        : (data.containsKey('selfieUrl')
              ? data['selfieUrl'] as String?
              : user?.photoURL);
    final hasAnyPhoto =
        _newPhotoBytes != null ||
        (existingPhoto != null && existingPhoto.isNotEmpty);

    return Scaffold(
      backgroundColor: kChalkWhite,
      appBar: AppBar(title: const Text('Edit Profile')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: kPureWhite,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: kStoneBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: _newPhotoBytes != null
                      ? CircleAvatar(
                          radius: 42,
                          backgroundColor: kLightGreen,
                          backgroundImage: MemoryImage(_newPhotoBytes!),
                        )
                      : ProfileAvatar(
                          name: _name.text.trim().isEmpty
                              ? (user?.email ?? 'T')
                              : _name.text,
                          photoUrl: existingPhoto,
                          radius: 42,
                        ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _pickPhoto(hasAnyPhoto),
                      icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                      label: Text(
                        hasAnyPhoto ? 'Change Photo' : 'Add Photo',
                      ),
                    ),
                    if (hasAnyPhoto)
                      TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                  _newPhoto = null;
                                  _newPhotoBytes = null;
                                  _photoRemoved = true;
                                }),
                        style: TextButton.styleFrom(
                          foregroundColor: kAlertRed,
                        ),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Remove'),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Full name',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _username,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    prefixIcon: Icon(Icons.alternate_email),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone number',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _bio,
                  minLines: 1,
                  maxLines: 2,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Bio',
                    prefixIcon: Icon(Icons.notes_outlined),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: _busy ? null : _save,
                  icon: _busy
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_outlined),
                  label: const Text('Save changes'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
