// Displays the user's profile, role badge, admin workspace shortcuts, receipt inbox, and sign-out action.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/auth_service_provider.dart';
import '../providers/rental_cart_provider.dart';
import '../providers/user_profile_provider.dart';
import '../providers/user_profile_service_provider.dart';
import '../theme/app_colors.dart';
import '../utils/error_mapper.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/profile_photo_picker.dart';

// Shows account details and quick links for profile editing and workspace switching.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _photoBusy = false;
  bool _deleteBusy = false;

  Future<void> _confirmDeleteAccount() async {
    if (_deleteBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete my account?'),
        content: const Text(
          'This permanently deletes your TrailGear profile, notifications, and Firebase Auth login. This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kAlertRed),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete My Account'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleteBusy = true);
    try {
      ref.read(rentalCartProvider.notifier).clear();
      await ref.read(authServiceProvider).deleteCurrentAccount();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ErrorMapper.message(error)),
            backgroundColor: kAlertRed,
            duration: const Duration(seconds: 6),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _deleteBusy = false);
    }
  }

  // Opens the photo sheet and immediately uploads or deletes the profile photo.
  Future<void> _openPhotoOptions(BuildContext context, bool hasPhoto) async {
    if (_photoBusy) return;
    final result = await showProfilePhotoSheet(context, hasPhoto: hasPhoto);
    if (result == null || !mounted) return;
    if (result.file != null) {
      setState(() => _photoBusy = true);
      try {
        await ref.read(userProfileServiceProvider).updatePhoto(result.file!);
        if (mounted) {
          ScaffoldMessenger.of(this.context).showSnackBar(
            const SnackBar(
              content: Text('Profile photo updated.'),
              backgroundColor: kPineGreen,
            ),
          );
        }
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(this.context).showSnackBar(
            SnackBar(
              content: Text('Could not update photo: ${ErrorMapper.message(error)}'),
              backgroundColor: kAlertRed,
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _photoBusy = false);
      }
    } else if (result.removed) {
      setState(() => _photoBusy = true);
      try {
        await ref.read(userProfileServiceProvider).deletePhoto();
        if (mounted) {
          ScaffoldMessenger.of(this.context).showSnackBar(
            const SnackBar(
              content: Text('Profile photo removed.'),
              backgroundColor: kPineGreen,
            ),
          );
        }
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(this.context).showSnackBar(
            SnackBar(
              content: Text('Could not remove photo: ${ErrorMapper.message(error)}'),
              backgroundColor: kAlertRed,
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _photoBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final profile = ref.watch(userProfileProvider);
    final data = profile.asData?.value ?? const <String, dynamic>{};
    final name =
        data['displayName'] as String? ?? user?.displayName ?? 'TrailGear user';
    final username = data['username'] as String? ?? '';
    final publicId = data['publicId'] as String? ?? '';
    final phone = data['phone'] as String? ?? '';
    final bio = data['bio'] as String? ?? '';
    final rawRole = (data['role'] as String? ?? 'renter').toLowerCase();
    final role = rawRole == 'vendor' ? 'staff' : rawRole;
    final hasSelfieField = data.containsKey('selfieUrl');
    final photo = hasSelfieField ? (data['selfieUrl'] as String?) : user?.photoURL;
    final hasPhoto = photo != null && photo.isNotEmpty;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Profile',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: kTrailCharcoal,
          ),
        ),
        const SizedBox(height: 24),
        Center(
          child: InkWell(
            onTap: _photoBusy ? null : () => _openPhotoOptions(context, hasPhoto),
            borderRadius: BorderRadius.circular(56),
            child: Stack(
              alignment: Alignment.bottomRight,
              children: [
                _photoBusy
                    ? const CircleAvatar(
                        radius: 48,
                        backgroundColor: kLightGreen,
                        child: CircularProgressIndicator(),
                      )
                    : ProfileAvatar(name: name, photoUrl: photo, radius: 48),
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: kPineGreen,
                    shape: BoxShape.circle,
                    border: Border.all(color: kPureWhite, width: 2),
                  ),
                  child: const Icon(
                    Icons.camera_alt,
                    size: 16,
                    color: kPureWhite,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
              ),
              if (publicId.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: kLightGreen,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kStoneBorder),
                  ),
                  child: Text(
                    '#$publicId',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: kPineGreen,
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (username.isNotEmpty)
          Center(
            child: Text(
              '@$username',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: kPineGreen,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        Center(
          child: Text(
            user?.email ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: kSlateMoss),
          ),
        ),
        if (phone.isNotEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(phone, style: const TextStyle(color: kSlateMoss)),
            ),
          ),
        if (bio.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              bio,
              textAlign: TextAlign.center,
              style: const TextStyle(color: kTrailCharcoal),
            ),
          ),
        const SizedBox(height: 22),
        Card(
          color: kPureWhite,
          child: ListTile(
            leading: const Icon(Icons.edit_outlined, color: kPineGreen),
            title: const Text('Edit Profile'),
            subtitle: const Text('Update name, username, phone, and bio'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/edit-profile'),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          color: kPureWhite,
          child: ListTile(
            leading: const Icon(
              Icons.verified_user_outlined,
              color: kPineGreen,
            ),
            title: Text(
              'Account role: ${role[0].toUpperCase()}${role.substring(1)}',
            ),
            subtitle: Text(
              role == 'admin'
                  ? 'Full access to Admin, Staff, and Renter views.'
                  : role == 'staff'
                      ? 'Assigned to manage hub gear and pickups.'
                      : 'Staff access is managed by TrailGear admins.',
            ),
          ),
        ),
        if (role == 'admin') ...[
          const SizedBox(height: 8),
          Card(
            color: kPureWhite,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Admin Workspace Switcher',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: kTrailCharcoal,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () => context.go('/admin'),
                        icon: const Icon(Icons.admin_panel_settings, size: 18),
                        label: const Text('Admin Dashboard'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => context.go('/vendor'),
                        icon: const Icon(Icons.storefront_outlined, size: 18),
                        label: const Text('Staff Operations'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => context.push('/vendor/manage'),
                        icon: const Icon(Icons.inventory_2_outlined, size: 18),
                        label: const Text('Manage Gear'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => context.go('/renter'),
                        icon: const Icon(Icons.explore_outlined, size: 18),
                        label: const Text('Renter Explore'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Card(
          color: kPureWhite,
          child: ListTile(
            leading: const Icon(Icons.receipt_long, color: kPineGreen),
            title: const Text('Receipt inbox'),
            subtitle: const Text('Itemized payment and return receipts'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/inbox'),
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: _deleteBusy
              ? null
              : () async {
                  try {
                    await ref.read(authServiceProvider).signOut();
                  } catch (error) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Could not sign out: ${ErrorMapper.message(error)}',
                          ),
                        ),
                      );
                    }
                  }
                },
          icon: const Icon(Icons.logout),
          label: const Text('Sign out'),
        ),
        const SizedBox(height: 10),
        TextButton.icon(
          onPressed: _deleteBusy ? null : _confirmDeleteAccount,
          style: TextButton.styleFrom(foregroundColor: kAlertRed),
          icon: _deleteBusy
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: kAlertRed,
                  ),
                )
              : const Icon(Icons.delete_forever_outlined),
          label: Text(
            _deleteBusy ? 'Deleting account...' : 'Delete My Account',
          ),
        ),
      ],
    );
  }
}
