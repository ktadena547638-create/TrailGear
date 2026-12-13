// First-time onboarding screen for setting a username and profile details.
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_service_provider.dart';
import '../providers/user_profile_provider.dart';
import '../providers/user_profile_service_provider.dart';
import '../theme/app_colors.dart';
import '../utils/error_mapper.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/profile_photo_picker.dart';

// Prompts new users to finish their profile before entering the app.
class CompleteProfileScreen extends ConsumerStatefulWidget {
  const CompleteProfileScreen({super.key});

  @override
  ConsumerState<CompleteProfileScreen> createState() =>
      _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends ConsumerState<CompleteProfileScreen> {
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _phone = TextEditingController();
  final _bio = TextEditingController();
  bool _initialized = false;
  bool _busy = false;
  XFile? _newSelfie;
  Uint8List? _newSelfieBytes;
  bool _photoRemoved = false;

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _phone.dispose();
    _bio.dispose();
    super.dispose();
  }

  // Pre-fills form fields once from the loaded profile or auth account.
  void _seedFields(Map<String, dynamic> data, User? user) {
    if (_initialized) return;
    _initialized = true;
    _name.text =
        (data['displayName'] as String?)?.trim().isNotEmpty == true
            ? data['displayName'] as String
            : (user?.displayName ?? '');
    // Default the username from the email prefix when none is saved yet.
    final existingUsername = data['username'] as String? ?? '';
    if (existingUsername.isNotEmpty) {
      _username.text = existingUsername;
    } else if (user?.email != null && user!.email!.contains('@')) {
      _username.text = user.email!.split('@').first.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '');
    }
    _phone.text = data['phone'] as String? ?? '';
    _bio.text = data['bio'] as String? ?? '';
  }

  // Opens the photo picker sheet to capture, choose, or remove a selfie.
  Future<void> _pickPhoto(bool hasAnyPhoto) async {
    try {
      final result = await showProfilePhotoSheet(
        context,
        hasPhoto: hasAnyPhoto,
      );
      if (result == null || !mounted) return;
      if (result.removed) {
        _removePhoto();
        return;
      }
      setState(() {
        _newSelfie = result.file;
        _newSelfieBytes = result.previewBytes;
        _photoRemoved = false;
      });
    } catch (error) {
      _showMessage('Could not load photo: ${ErrorMapper.message(error)}');
    }
  }

  void _removePhoto() {
    setState(() {
      _newSelfie = null;
      _newSelfieBytes = null;
      _photoRemoved = true;
    });
  }

  // Validates required fields, updates the photo, and saves the profile.
  Future<void> _save() async {
    if (_busy) return;
    if (_name.text.trim().isEmpty) {
      _showMessage('Enter your full name.');
      return;
    }
    final cleanUsername = _username.text.trim().replaceFirst(RegExp(r'^@+'), '');
    if (cleanUsername.isEmpty) {
      _showMessage('Choose a username to continue.');
      return;
    }

    setState(() => _busy = true);
    try {
      final profileService = ref.read(userProfileServiceProvider);
      if (_photoRemoved) {
        await profileService.deletePhoto();
      } else if (_newSelfie != null) {
        await profileService.updatePhoto(_newSelfie!);
      }
      await profileService.updateProfile(
        displayName: _name.text,
        username: cleanUsername,
        phone: _phone.text,
        bio: _bio.text,
      );
    } catch (error) {
      _showMessage('Could not save profile: ${ErrorMapper.message(error)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: kPineGreen),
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
        _newSelfieBytes != null || (existingPhoto != null && existingPhoto.isNotEmpty);

    return Scaffold(
      backgroundColor: kChalkWhite,
      appBar: AppBar(
        title: const Text('Complete Your Profile'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            onPressed: _busy
                ? null
                : () => ref.read(authServiceProvider).signOut(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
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
                const Text(
                  'Almost there!',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: kTrailCharcoal,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Set your username and review your profile before entering TrailGear.',
                  style: TextStyle(color: kSlateMoss),
                ),
                const SizedBox(height: 20),
                Center(
                  child: _newSelfieBytes != null
                      ? CircleAvatar(
                          radius: 46,
                          backgroundColor: kLightGreen,
                          backgroundImage: MemoryImage(_newSelfieBytes!),
                        )
                      : ProfileAvatar(
                          name: _name.text.trim().isEmpty
                              ? (user?.email ?? 'T')
                              : _name.text,
                          photoUrl: existingPhoto,
                          radius: 46,
                        ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _pickPhoto(hasAnyPhoto),
                      icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                      label: Text(
                        hasAnyPhoto ? 'Retake / Change' : 'Add Photo',
                      ),
                    ),
                    if (hasAnyPhoto)
                      TextButton.icon(
                        onPressed: _busy ? null : _removePhoto,
                        style: TextButton.styleFrom(
                          foregroundColor: kAlertRed,
                        ),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Remove'),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Full name',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _username,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    hintText: 'e.g. trail_explorer',
                    prefixIcon: Icon(Icons.alternate_email),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone number (optional)',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _bio,
                  minLines: 1,
                  maxLines: 2,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Bio (optional)',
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
                      : const Icon(Icons.check_circle_outline),
                  label: const Text('Save & Continue'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
