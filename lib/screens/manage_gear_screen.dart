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
class ManageGearScreen extends ConsumerStatefulWidget {
  const ManageGearScreen({super.key});

  @override
  ConsumerState<ManageGearScreen> createState() => _ManageGearScreenState();
}

class _ManageGearScreenState extends ConsumerState<ManageGearScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // Opens the gear editor dialog for admins to create a new listing.
  Future<void> _add() async {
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
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Added ${gear.name}.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not add gear: ${ErrorMapper.message(error)}'),
          ),
        );
      }
    }
  }

  // Saves full gear details if admin, or only condition and pause flags if vendor/staff.
  Future<void> _edit(GearItem gear) async {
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
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Updated ${updated.name}.')),
        );
      }
    } catch (error) {
      if (mounted) {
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
  Future<void> _delete(GearItem gear) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => DeleteGearDialog(gearName: gear.name),
    );
    if (confirmed != true) return;
    try {
      await ref.read(gearServiceProvider).delete(gear.id);
    } catch (error) {
      if (mounted) {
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

  bool _matchesSearch(GearItem gear, String query) {
    if (query.isEmpty) return true;
    final conditionKeywords = <String>[
      gear.condition.toLowerCase(),
      if (gear.condition == 'damaged') 'needs repair',
      if (gear.underRepair) 'under repair',
      if (gear.paused) 'paused',
      if (!gear.paused && gear.rentable) 'rentable',
      if (!gear.rentable) 'not rentable',
    ].join(' ');
    return gear.name.toLowerCase().contains(query) ||
        gear.category.toLowerCase().contains(query) ||
        gear.hubName.toLowerCase().contains(query) ||
        conditionKeywords.contains(query);
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider).asData?.value ?? const {};
    final isAdmin = (profile['role'] as String? ?? '') == 'admin';
    final query = _searchQuery.trim().toLowerCase();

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
              onPressed: _add,
              backgroundColor: kPineGreen,
              foregroundColor: kPureWhite,
              icon: const Icon(Icons.add),
              label: const Text('Add gear'),
            )
          : null,
      body: Column(
        children: [
          const AdminReturnBanner(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              controller: _searchController,
              onChanged: (value) => setState(() => _searchQuery = value),
              decoration: InputDecoration(
                hintText: 'Search gear by name, category, hub, or condition',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                        icon: const Icon(Icons.close),
                      )
                    : null,
                filled: true,
                fillColor: kPureWhite,
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: kStoneBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: kStoneBorder),
                ),
              ),
            ),
          ),
          Expanded(
            child: ref
                .watch(gearProvider)
                .when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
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
                    final filtered = items
                        .where((gear) => _matchesSearch(gear, query))
                        .toList();
                    if (filtered.isEmpty) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'No gear matches your search.',
                            style: TextStyle(color: kSlateMoss),
                          ),
                        ),
                      );
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final gear = filtered[index];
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
                                    if (action == 'edit') _edit(gear);
                                    if (action == 'retire') {
                                      _delete(gear);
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
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  0,
                                  14,
                                  14,
                                ),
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
