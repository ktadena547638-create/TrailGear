// Catalog card displaying a gear listing's photo, rates, stock status, and quick actions.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/gear_item.dart';
import '../providers/hubs_provider.dart';
import '../providers/rental_cart_provider.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import 'gear_details_sheet.dart';
import 'gear_thumbnail.dart';

// Renders a tappable gear summary card with Details and Add-to-Cart buttons.
class GearCard extends ConsumerWidget {
  const GearCard({required this.gear, super.key});

  final GearItem gear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hubs = ref.watch(hubsProvider).asData?.value ?? const [];
    final hub = hubs.where((h) => h.id == gear.hubId).firstOrNull;
    final hubActive = hub?.isActive ?? true;
    final canReserve = gear.canBeRented && hubActive;

    final statusBadgeText = !hubActive
        ? hub!.statusLabel.toUpperCase()
        : gear.condition == 'damaged'
        ? 'NEEDS REPAIR'
        : gear.condition == 'retired'
        ? 'RETIRED'
        : gear.paused || !gear.rentable
        ? 'PAUSED'
        : gear.stockCount == 0
        ? 'OUT OF STOCK'
        : '${gear.stockCount} ${gear.stockCount == 1 ? 'unit' : 'units'}';

    final statusColor = canReserve
        ? kPineGreen
        : (gear.paused || !gear.rentable || gear.condition == 'damaged')
        ? kWarningAmber
        : kAlertRed;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Material(
        color: kPureWhite,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => showGearDetailsSheet(context, gear),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kStoneBorder, width: 1.25),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GearThumbnail(
                      photoUrl: gear.photoUrl,
                      fallbackIcon: gear.icon,
                      size: 84,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  gear.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                    color: kTrailCharcoal,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: canReserve
                                      ? kLightGreen
                                      : statusColor.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  statusBadgeText,
                                  style: TextStyle(
                                    color: statusColor,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [
                              gear.category,
                              if (gear.specifications.trim().isNotEmpty)
                                gear.specifications.trim(),
                              gear.hubName,
                            ].join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: kSlateMoss,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(
                                Icons.star_rounded,
                                size: 15,
                                color: gear.reviewCount > 0
                                    ? kWarningAmber
                                    : kSlateMoss,
                              ),
                              const SizedBox(width: 3),
                              Expanded(
                                child: Text(
                                  gear.reviewCount == 0
                                      ? 'No reviews yet'
                                      : '${gear.averageRating.toStringAsFixed(1)} (${gear.reviewCount})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: kSlateMoss,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${formatPhp(gear.hourlyRate)}/hr · ${formatPhp(gear.dailyRate)}/day',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: kPineGreen,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: OutlinedButton.icon(
                          onPressed: () => showGearDetailsSheet(context, gear),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.info_outline, size: 16),
                          label: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('Details', maxLines: 1),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: FilledButton.icon(
                          onPressed: canReserve
                              ? () {
                                  final error = ref
                                      .read(rentalCartProvider.notifier)
                                      .addGear(gear);
                                  final router = GoRouter.maybeOf(context);
                                  final messenger = ScaffoldMessenger.of(
                                    context,
                                  );
                                  messenger.hideCurrentSnackBar();
                                  messenger.showSnackBar(
                                    SnackBar(
                                      duration: const Duration(seconds: 3),
                                      content: Text(
                                        error ?? '${gear.name} added to cart.',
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
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(
                            Icons.add_shopping_cart_outlined,
                            size: 16,
                          ),
                          label: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('Add to Cart', maxLines: 1),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
