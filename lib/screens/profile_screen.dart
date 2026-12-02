import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/auth_service_provider.dart';
import '../providers/user_profile_provider.dart';
import '../theme/app_colors.dart';
import '../utils/error_mapper.dart';
import '../widgets/profile_avatar.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = FirebaseAuth.instance.currentUser;
    final profile = ref.watch(userProfileProvider);
    final data = profile.asData?.value ?? const <String, dynamic>{};
    final name =
        data['displayName'] as String? ?? user?.displayName ?? 'Renter';
    final photo = data['selfieUrl'] as String? ?? user?.photoURL;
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
          child: ProfileAvatar(name: name, photoUrl: photo, radius: 48),
        ),
        const SizedBox(height: 14),
        Center(
          child: Text(
            name,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),
        ),
        Center(
          child: Text(
            user?.email ?? '',
            style: const TextStyle(color: kSlateMoss),
          ),
        ),
        const SizedBox(height: 24),
        Card(
          color: kPureWhite,
          child: ListTile(
            leading: const Icon(
              Icons.verified_user_outlined,
              color: kPineGreen,
            ),
            title: const Text('Renter account'),
            subtitle: const Text('Vendor access is managed by TrailGear.'),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          color: kPureWhite,
          child: ListTile(
            leading: const Icon(Icons.receipt_long, color: kPineGreen),
            title: const Text('Receipt inbox'),
            subtitle: const Text('Local itemized payment and return receipts'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/inbox'),
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () async {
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
      ],
    );
  }
}
