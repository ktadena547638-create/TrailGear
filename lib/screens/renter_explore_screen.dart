// Renter catalog screen with hub map, section/category filters, and rentable gear cards.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_state_provider.dart';
import '../providers/gear_provider.dart';
import '../providers/hubs_provider.dart';
import '../theme/app_colors.dart';
import '../utils/error_mapper.dart';
import '../widgets/gear_card.dart';
import '../widgets/hub_chip.dart';
import '../widgets/hub_map.dart';
import '../widgets/topo_header.dart';

// Displays the interactive hub map and filtered gear list for renters.
class RenterExploreScreen extends ConsumerWidget {
  const RenterExploreScreen({super.key});

  static const _categories = [
    'All',
    'Mountain Bikes',
    'Road Bikes',
    'Roller Skates',
    'Skateboards',
    'Hiking Packs',
    'Camping Tents',
    'Climbing Gear',
    'Water Sports',
    'Other',
  ];
  static const _sections = ['All', 'Trail', 'Camp', 'Water', 'Climb', 'Other'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appStateProvider);
    final hubs = ref.watch(hubsProvider);
    final gear = ref.watch(gearProvider);
    return ListView(
      children: [
        const TopoHeader(
          title: 'Find Your Trail Gear',
          subtitle: 'Davao City • Local rental hubs',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: kPureWhite,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kStoneBorder, width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 0, 4, 10),
                  child: Text(
                    'Trail Hub Map',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: kTrailCharcoal,
                    ),
                  ),
                ),
                hubs.when(
                  loading: () => const SizedBox(
                    height: 180,
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (error, _) => Text(
                    'Could not load hubs: ${ErrorMapper.message(error)}',
                  ),
                  data: (items) => items.isEmpty
                      ? const SizedBox(
                          height: 140,
                          child: Center(
                            child: Text('No rental hubs yet. Check back soon.'),
                          ),
                        )
                      : HubMap(
                          hubs: items,
                          selectedHubId: state.selectedHubId,
                          onSelect: (hub) => ref
                              .read(appStateProvider.notifier)
                              .selectHub(hub.id),
                        ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 36,
                  child: hubs.when(
                    loading: () => const SizedBox.shrink(),
                    error: (_, _) => const SizedBox.shrink(),
                    data: (items) => ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        HubChip(
                          label: 'All hubs',
                          selected: state.selectedHubId.isEmpty,
                          onTap: () =>
                              ref.read(appStateProvider.notifier).selectHub(''),
                        ),
                        ...items.map(
                          (hub) => HubChip(
                            label: hub.isActive
                                ? hub.name
                                : '${hub.name} (${hub.statusLabel})',
                            selected: hub.id == state.selectedHubId,
                            onTap: () => ref
                                .read(appStateProvider.notifier)
                                .selectHub(hub.id),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 36,
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            children: _sections.map((section) {
              final selected = state.selectedSection == section;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text('Section: $section'),
                  selected: selected,
                  onSelected: (_) => ref
                      .read(appStateProvider.notifier)
                      .selectSection(section),
                  selectedColor: kPineGreen,
                  backgroundColor: kPureWhite,
                  showCheckmark: false,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  side: BorderSide(
                    color: selected ? kPineGreen : kStoneBorder,
                  ),
                  labelStyle: TextStyle(
                    color: selected ? kPureWhite : kTrailCharcoal,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 36,
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            children: _categories.map((category) {
              final selected = state.selectedCategory == category;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(category),
                  selected: selected,
                  onSelected: (_) => ref
                      .read(appStateProvider.notifier)
                      .selectCategory(category),
                  selectedColor: kPineGreen,
                  backgroundColor: kPureWhite,
                  showCheckmark: false,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  side: BorderSide(
                    color: selected ? kPineGreen : kStoneBorder,
                  ),
                  labelStyle: TextStyle(
                    color: selected ? kPureWhite : kTrailCharcoal,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        if (state.selectedHubId.isNotEmpty)
          hubs.maybeWhen(
            data: (items) {
              final selected = items
                  .where((h) => h.id == state.selectedHubId)
                  .firstOrNull;
              if (selected == null || selected.isActive) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: kAlertRed.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: kAlertRed),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline, color: kAlertRed),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${selected.name} is currently ${selected.statusLabel.toLowerCase()}. Reservations at this hub are paused.',
                          style: const TextStyle(
                            color: kAlertRed,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
            orElse: () => const SizedBox.shrink(),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
          child: Text(
            state.selectedHubId.isEmpty ? 'Available Gear' : 'Gear at this hub',
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: kTrailCharcoal,
            ),
          ),
        ),
        gear.when(
          loading: () => const Center(
            child: Padding(
              padding: EdgeInsets.all(28),
              child: CircularProgressIndicator(),
            ),
          ),
          error: (error, _) => Padding(
            padding: const EdgeInsets.all(16),
            child: Text('Could not load gear: ${ErrorMapper.message(error)}'),
          ),
          data: (items) {
            // Hide paused, unavailable, damaged, under-repair, retired, or out-of-stock gear from renters.
            final filtered = items.where((item) {
              if (!item.canBeRented) return false;
              final hubMatches =
                  state.selectedHubId.isEmpty ||
                  state.selectedHubId == item.hubId;
              final categoryMatches =
                  state.selectedCategory == 'All' ||
                  item.category == state.selectedCategory;
              final sectionMatches =
                  state.selectedSection == 'All' ||
                  item.catalogSection == state.selectedSection;
              return hubMatches && categoryMatches && sectionMatches;
            }).toList();
            if (filtered.isEmpty) {
              if (items.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(
                          Icons.inventory_2_outlined,
                          size: 36,
                          color: kSlateMoss,
                        ),
                        SizedBox(height: 8),
                        Text(
                          'No gear listings yet',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: kTrailCharcoal,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Check back when local shops add rental gear.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: kSlateMoss),
                        ),
                      ],
                    ),
                  ),
                );
              }
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: Column(
                    children: [
                      const Text(
                        'No listings match these filters.',
                        style: TextStyle(
                          color: kSlateMoss,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () =>
                            ref.read(appStateProvider.notifier).resetFilters(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: kPineGreen,
                          side: const BorderSide(color: kPineGreen),
                        ),
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('Reset Filters'),
                      ),
                    ],
                  ),
                ),
              );
            }
            return Column(
              children: filtered.map((item) => GearCard(gear: item)).toList(),
            );
          },
        ),
        const SizedBox(height: 20),
      ],
    );
  }
}
