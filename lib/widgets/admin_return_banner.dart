// Banner shown when an admin previews vendor or renter screens, offering a quick return to Admin.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/user_profile_provider.dart';
import '../theme/app_colors.dart';

// Renders a dark preview bar for admin users and hides itself for all other roles.
class AdminReturnBanner extends ConsumerWidget {
  const AdminReturnBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(userProfileProvider).asData?.value['role'];
    if (role != 'admin') return const SizedBox.shrink();
    return Material(
      color: kTrailCharcoal,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            children: [
              const Icon(
                Icons.admin_panel_settings,
                color: kLightGreen,
                size: 18,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Admin Preview Mode',
                  style: TextStyle(
                    color: kPureWhite,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () => context.go('/admin'),
                style: TextButton.styleFrom(
                  foregroundColor: kLightGreen,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.arrow_back, size: 16),
                label: const Text(
                  'Return to Admin',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
