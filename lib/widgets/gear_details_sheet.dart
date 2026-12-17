// Expandable bottom sheet showing full gear specs, add-ons, reviews, and reserve/manage actions.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/booking_slot.dart';
import '../models/gear_item.dart';
import '../providers/gear_bookings_provider.dart';
import '../providers/gear_service_provider.dart';
import '../providers/hubs_provider.dart';
import '../providers/rental_cart_provider.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/error_mapper.dart';
import 'dialogs/gear_editor_dialog.dart';
import 'gear_reviews_panel.dart';
import 'gear_thumbnail.dart';

// Opens the gear details modal sheet for either renter booking or vendor/admin management.
Future<void> showGearDetailsSheet(
  BuildContext context,
  GearItem gear, {
  bool isManageView = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kPureWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => GearDetailsSheet(gear: gear, isManageView: isManageView),
  );
}

class GearDetailsSheet extends ConsumerWidget {
  const GearDetailsSheet({
    required this.gear,
    this.isManageView = false,
    super.key,
  });

  final GearItem gear;
  final bool isManageView;

  bool _isSafetyGearCategory(String category) {
    final c = category.toLowerCase();
    return c.contains('bike') || c.contains('skate');
  }

  String _conditionLabel(String raw) => switch (raw.trim().toLowerCase()) {
    'good' => 'Good',
    'fair_worn' => 'Fair / Worn',
    'damaged' => 'Needs Repair',
    'retired' => 'Retired',
    _ => raw.isEmpty ? 'Good' : raw,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hubs = ref.watch(hubsProvider).asData?.value ?? const [];
    final hub = hubs.where((h) => h.id == gear.hubId).firstOrNull;
    final hubActive = hub?.isActive ?? true;
    final canReserve = gear.canBeRented && hubActive;
    final slots = ref.watch(gearBookingsProvider(gear.id)).asData?.value;
    final now = DateTime.now();
    final canUseNow =
        canReserve &&
        slots != null &&
        hasAvailableBookingCapacity(
          startAt: now,
          endAt: now.add(const Duration(hours: 1)),
          slots: slots,
          capacity: gear.stockCapacity ?? gear.stockCount,
        );

    final ratingLabel = gear.reviewCount == 0
        ? 'No reviews yet'
        : '★ ${gear.averageRating.toStringAsFixed(1)} (${gear.reviewCount} ${gear.reviewCount == 1 ? 'review' : 'reviews'})';

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.55,
      maxChildSize: 0.95,
      builder: (sheetContext, scrollController) => SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: kStoneBorder,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Expanded(
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                children: [
                  GearThumbnail(
                    photoUrl: gear.photoUrl,
                    fallbackIcon: gear.icon,
                    isDetailView: true,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          gear.name,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: kTrailCharcoal,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: canReserve
                              ? kLightGreen
                              : kAlertRed.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: canReserve ? kPineGreen : kAlertRed,
                          ),
                        ),
                        child: Text(
                          canReserve
                              ? '${gear.stockCount} in stock'
                              : !hubActive
                              ? hub!.statusLabel
                              : gear.condition == 'damaged'
                              ? 'Needs repair'
                              : gear.condition == 'retired'
                              ? 'Retired'
                              : 'Unavailable',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: canReserve ? kPineGreen : kAlertRed,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${gear.category} · ${gear.hubName.isEmpty ? 'TrailGear Hub' : gear.hubName}',
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: kSlateMoss,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(
                        Icons.star_rounded,
                        size: 18,
                        color: kWarningAmber,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        ratingLabel,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: kTrailCharcoal,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: kLightGreen,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: kStoneBorder),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Hourly Rate',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: kSlateMoss,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${formatPhp(gear.hourlyRate)} / hr',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: kPineGreen,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 30,
                          color: kStoneBorder,
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(left: 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Daily Rate',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: kSlateMoss,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${formatPhp(gear.dailyRate)} / day',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: kPineGreen,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  _InfoRow(
                    label: 'Condition',
                    value: _conditionLabel(gear.condition),
                  ),
                  if (gear.specifications.trim().isNotEmpty)
                    _InfoRow(
                      label: 'Fit & Specifications',
                      value: gear.specifications.trim(),
                    ),
                  _InfoRow(
                    label: 'Hub Location',
                    value: gear.hubName.isEmpty ? 'Davao City Hub' : gear.hubName,
                  ),
                  if (gear.description.trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Text(
                      'Description',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: kTrailCharcoal,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      gear.description.trim(),
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: kSlateMoss,
                        height: 1.4,
                      ),
                    ),
                  ],
                  if (gear.addOns.isNotEmpty ||
                      _isSafetyGearCategory(gear.category)) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: kChalkWhite,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: kStoneBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.health_and_safety_outlined,
                                size: 18,
                                color: kPineGreen,
                              ),
                              SizedBox(width: 6),
                              Text(
                                'Safety Gear & Add-Ons',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                  color: kTrailCharcoal,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          if (gear.addOns.isEmpty)
                            const Text(
                              'Safety gear option (helmet / pads) can be selected during reservation.',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: kSlateMoss,
                              ),
                            )
                          else
                            ...gear.addOns.map(
                              (addOn) => Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        addOn.name,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: kTrailCharcoal,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '+${formatPhp(addOn.hourlyRate)}/hr · +${formatPhp(addOn.dailyRate)}/day',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: kPineGreen,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  CustomerReviewsCard(
                    gearId: gear.id,
                    gearName: gear.name,
                    averageRating: gear.averageRating,
                    reviewCount: gear.reviewCount,
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              decoration: const BoxDecoration(
                color: kPureWhite,
                border: Border(top: BorderSide(color: kStoneBorder)),
              ),
              child: isManageView
                  ? Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 44,
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(sheetContext),
                              child: const Text('Close'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: SizedBox(
                            height: 44,
                            child: FilledButton.icon(
                              onPressed: () async {
                                final updated = await showDialog<GearItem>(
                                  context: sheetContext,
                                  builder: (_) => GearEditorDialog(gear: gear),
                                );
                                if (updated == null) return;
                                try {
                                  await ref
                                      .read(gearServiceProvider)
                                      .save(
                                        updated,
                                        id: gear.id,
                                        expectedStockCount: gear.stockCount,
                                      );
                                  if (sheetContext.mounted) {
                                    Navigator.pop(sheetContext);
                                  }
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          '${updated.name} updated.',
                                        ),
                                        backgroundColor: kPineGreen,
                                      ),
                                    );
                                  }
                                } catch (error) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Could not update gear: ${ErrorMapper.message(error)}',
                                        ),
                                        backgroundColor: kAlertRed,
                                      ),
                                    );
                                  }
                                }
                              },
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              label: const Text('Edit Gear'),
                            ),
                          ),
                        ),
                      ],
                    )
                  : SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: FilledButton.icon(
                        onPressed: canReserve
                            ? () {
                                final mode = canUseNow ? 'use_now' : 'reserve';
                                final error = ref
                                    .read(rentalCartProvider.notifier)
                                    .addGear(gear, initialScheduleMode: mode);
                                final router = GoRouter.maybeOf(context);
                                final messenger = ScaffoldMessenger.of(context);
                                Navigator.pop(sheetContext);
                                messenger.hideCurrentSnackBar();
                                messenger.showSnackBar(
                                  SnackBar(
                                    duration: const Duration(seconds: 3),
                                    content: Text(
                                      error ??
                                          (canUseNow
                                              ? '${gear.name} added to cart.'
                                              : '${gear.name} added to cart (Reserve — unavailable right now).'),
                                    ),
                                    action: SnackBarAction(
                                      label: 'View Cart',
                                      onPressed: () {
                                        if (router != null) {
                                          router.push('/cart');
                                        } else if (context.mounted) {
                                          context.push('/cart');
                                        }
                                      },
                                    ),
                                  ),
                                );
                              }
                            : null,
                        icon: const Icon(
                          Icons.add_shopping_cart_outlined,
                          size: 18,
                        ),
                        label: const Text('Add to Cart'),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 130,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              color: kSlateMoss,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              color: kTrailCharcoal,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}
