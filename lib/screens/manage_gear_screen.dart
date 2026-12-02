import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/gear_item.dart';
import '../providers/gear_service_provider.dart';
import '../providers/gear_provider.dart';
import '../providers/user_profile_provider.dart';
import '../theme/app_colors.dart';
import '../utils/error_mapper.dart';
import '../widgets/admin_return_banner.dart';
import '../widgets/dialogs/delete_gear_dialog.dart';
import '../widgets/dialogs/gear_editor_dialog.dart';
import '../widgets/gear_reviews_panel.dart';

class ManageGearScreen extends ConsumerWidget {
  const ManageGearScreen({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final gear = await showDialog<GearItem>(
      context: context,
      builder: (_) => const GearEditorDialog(),
    );
    if (gear == null) return;
    try {
      await ref.read(gearServiceProvider).save(gear);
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

  Future<void> _edit(BuildContext context, WidgetRef ref, GearItem gear) async {
    final updated = await showDialog<GearItem>(
      context: context,
      builder: (_) => GearEditorDialog(gear: gear),
    );
    if (updated == null) return;
    try {
      await ref
          .read(gearServiceProvider)
          .save(updated, id: gear.id, expectedStockCount: gear.stockCount);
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
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(
      title: const Text('Manage gear'),
      actions: [
        IconButton(
          tooltip: 'Vendor dashboard',
          onPressed: () => context.go('/vendor'),
          icon: const Icon(Icons.home_outlined),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _add(context, ref),
      backgroundColor: kSafetyOrange,
      foregroundColor: kPureWhite,
      icon: const Icon(Icons.add),
      label: const Text('Add gear'),
    ),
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
                  final uid = FirebaseAuth.instance.currentUser?.uid;
                  final isAdmin =
                      ref.watch(userProfileProvider).asData?.value['role'] ==
                      'admin';
                  final ownItems = isAdmin
                      ? items
                      : items.where((gear) => gear.vendorUid == uid).toList();
                  if (ownItems.isEmpty) {
                    return Center(
                      child: Text(
                        isAdmin
                            ? 'No gear listings yet across any hub.'
                            : 'No gear is listed for this vendor account.',
                      ),
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
                    itemCount: ownItems.length,
                    itemBuilder: (context, index) {
                      final gear = ownItems[index];
                      return Card(
                        color: kPureWhite,
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          children: [
                            ListTile(
                              leading: CircleAvatar(
                                backgroundColor: kLightGreen,
                                child: Icon(gear.icon, color: kPineGreen),
                              ),
                              title: Text(
                                gear.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                '${gear.hubName} · ${gear.stockCount} units · ${gear.condition} · ${gear.paused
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
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Edit'),
                                  ),
                                  PopupMenuItem(
                                    value: 'retire',
                                    child: Text('Retire'),
                                  ),
                                ],
                              ),
                            ),
                            ExpansionTile(
                              title: const Text('Customer reviews'),
                              children: [
                                Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: GearReviewsPanel(gearId: gear.id),
                                ),
                              ],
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
