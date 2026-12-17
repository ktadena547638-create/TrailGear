// Lets admins add, edit, or retire gear, and lets vendors/staff update gear condition and availability.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/gear_item.dart';
import '../providers/gear_service_provider.dart';
import '../providers/gear_provider.dart';
import '../providers/notification_service_provider.dart';
import '../providers/user_profile_provider.dart';
import '../theme/app_colors.dart';
import '../utils/error_mapper.dart';
import '../widgets/admin_return_banner.dart';
import '../widgets/dialogs/delete_gear_dialog.dart';
import '../widgets/dialogs/gear_editor_dialog.dart';
import '../widgets/gear_reviews_panel.dart';

// Displays the managed gear inventory filtered by the signed-in user's role and hub.
class ManageGearScreen extends ConsumerWidget {
  const ManageGearScreen({super.key});

  // Opens the gear editor dialog for admins to create a new listing.
  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final gear = await showDialog<GearItem>(
      context: context,
      builder: (_) => const GearEditorDialog(),
    );
    if (gear == null) return;
    try {
      await ref.read(gearServiceProvider).save(gear);
      await ref.read(notificationServiceProvider).logSystemNotification(
        title: 'New gear added',
        message: '${gear.name} added to ${gear.hubName}.',
        type: 'gear_added',
        targetRole: 'admin_staff',
        hubId: gear.hubId,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Added ${gear.name}.')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not add gear: ${ErrorMapper.message(error)}'),
          ),
        );
      }
    }
  }

  // Saves full gear details if admin, or only condition and pause flags if vendor/staff.
  Future<void> _edit(BuildContext context, WidgetRef ref, GearItem gear) async {
    final updated = await showDialog<GearItem>(
      context: context,
      builder: (_) => GearEditorDialog(gear: gear),
    );
    if (updated == null) return;
    final profile = ref.read(userProfileProvider).asData?.value ?? const {};
    final isAdmin = (profile['role'] as String? ?? '') == 'admin';
    try {
      if (isAdmin) {
        await ref
            .read(gearServiceProvider)
            .save(updated, id: gear.id, expectedStockCount: gear.stockCount);
      } else {
        await ref.read(gearServiceProvider).updateConditionAndAvailability(
              id: gear.id,
              condition: updated.condition,
              conditionNotes: updated.conditionNotes,
              underRepair: updated.underRepair,
              paused: updated.paused,
              rentable: updated.rentable,
            );
      }
      final statusSummary = updated.paused
          ? 'Paused'
          : updated.underRepair
          ? 'Under repair'
          : updated.condition;
      await ref.read(notificationServiceProvider).logSystemNotification(
        title: 'Gear updated',
        message: '${updated.name} marked as $statusSummary.',
        type: 'gear_updated',
        targetRole: 'admin_staff',
        hubId: updated.hubId,
        relatedId: gear.id,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Updated ${updated.name}.')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not update gear: ${ErrorMapper.message(error)}',
            ),
          ),
        );
      }
    }
  }

  // Confirms and retires a gear listing when no open bookings exist.
  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    GearItem gear,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => DeleteGearDialog(gearName: gear.name),
    );
    if (confirmed != true) return;
    try {
      await ref.read(gearServiceProvider).delete(gear.id);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not retire gear: ${ErrorMapper.message(error)}',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider).asData?.value ?? const {};
    final isAdmin = (profile['role'] as String? ?? '') == 'admin';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Manage gear'),
        actions: [
          IconButton(
            tooltip: 'Staff Operations',
            onPressed: () => context.go('/vendor'),
            icon: const Icon(Icons.home_outlined),
          ),
        ],
      ),
      floatingActionButton: isAdmin
          ? FloatingActionButton.extended(
              onPressed: () => _add(context, ref),
              backgroundColor: kPineGreen,
              foregroundColor: kPureWhite,
              icon: const Icon(Icons.add),
              label: const Text('Add gear'),
            )
          : null,
    body: Column(
      children: [
        const AdminReturnBanner(),
        Expanded(
          child: ref
              .watch(gearProvider)
              .when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => Center(
                  child: Text(
                    'Could not load gear: ${ErrorMapper.message(error)}',
                  ),
                ),
                data: (items) {
                  if (items.isEmpty) {
                    return const Center(
                      child: Text('No gear listings yet across any hub.'),
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final gear = items[index];
                      return Card(
                        color: kPureWhite,
                        margin: const EdgeInsets.only(bottom: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: const BorderSide(color: kStoneBorder),
                        ),
                        child: Column(
                          children: [
                            ListTile(
                              leading: CircleAvatar(
                                backgroundColor: kLightGreen,
                                child: Icon(gear.icon, color: kPineGreen),
                              ),
                              title: Text(
                                gear.name.trim().isEmpty
                                    ? 'Unnamed Gear'
                                    : gear.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                '${gear.hubName} · ${gear.stockCount} ${gear.stockCount == 1 ? 'unit' : 'units'} · ${gear.condition} · ${gear.paused
                                    ? 'paused'
                                    : gear.rentable
                                    ? 'rentable'
                                    : 'not rentable'} · ${gear.reviewCount == 0 ? 'No reviews' : '★ ${gear.averageRating.toStringAsFixed(1)} (${gear.reviewCount})'}',
                              ),
                              trailing: PopupMenuButton<String>(
                                onSelected: (action) {
                                  if (action == 'edit') _edit(context, ref, gear);
                                  if (action == 'retire') {
                                    _delete(context, ref, gear);
                                  }
                                },
                                itemBuilder: (_) => [
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text(
                                      isAdmin ? 'Edit' : 'Update condition',
                                    ),
                                  ),
                                  if (isAdmin)
                                    const PopupMenuItem(
                                      value: 'retire',
                                      child: Text('Retire'),
                                    ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                              child: CustomerReviewsCard(
                                gearId: gear.id,
                                gearName: gear.name,
                                averageRating: gear.averageRating,
                                reviewCount: gear.reviewCount,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
        ),
      ],
    ),
  );
  }
}
