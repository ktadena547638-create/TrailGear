import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/env.dart';
import '../models/gear_item.dart';
import '../providers/hubs_provider.dart';
import '../providers/rental_cart_provider.dart';
import '../theme/app_colors.dart';
import 'local_image_provider.dart';
import 'topo_painter.dart';

class GearCard extends ConsumerWidget {
  const GearCard({required this.gear, super.key});

  final GearItem gear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final image = localImageProvider(gear.photoUrl);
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
        : '${gear.stockCount} units';
    final statusMessage = !hubActive
        ? '${hub!.name} is currently ${hub.statusLabel.toLowerCase()}'
        : gear.availabilityMessage;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        decoration: BoxDecoration(
          color: kPureWhite,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: kStoneBorder, width: 1.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 72,
              height: 96,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF1A4A30), kPineGreen],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.horizontal(
                  left: Radius.circular(13),
                ),
              ),
              child: Stack(
                children: [
                  const Positioned.fill(
                    child: CustomPaint(painter: TopoPainter()),
                  ),
                  Center(
                    child: image == null
                        ? Icon(gear.icon, color: kPureWhite, size: 32)
                        : ClipRRect(
                            borderRadius: const BorderRadius.horizontal(
                              left: Radius.circular(13),
                            ),
                            child: Image(
                              image: image,
                              width: 72,
                              height: 96,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  Icon(gear.icon, color: kPureWhite, size: 32),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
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
                              fontSize: 14,
                              color: kTrailCharcoal,
                            ),
                          ),
                        ),
                        Text(
                          statusBadgeText,
                          style: TextStyle(
                            color: canReserve ? kPineGreen : kAlertRed,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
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
                      style: const TextStyle(fontSize: 11, color: kSlateMoss),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      gear.reviewCount == 0
                          ? 'No reviews yet'
                          : '★ ${gear.averageRating.toStringAsFixed(1)} (${gear.reviewCount} reviews)',
                      style: const TextStyle(fontSize: 11, color: kSlateMoss),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      statusMessage,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: canReserve ? kSuccessGreen : kAlertRed,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        const Text(
                          'Choose hourly or daily to view the matching rate',
                          style: TextStyle(fontSize: 10, color: kSlateMoss),
                        ),
                        if (Env.useSimulatedPayments)
                          IconButton(
                            tooltip: 'Add ${gear.name} to rental cart',
                            visualDensity: VisualDensity.compact,
                            onPressed: canReserve
                                ? () {
                                    final error = ref
                                        .read(rentalCartProvider.notifier)
                                        .addGear(gear);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          error ??
                                              '${gear.name} added to cart.',
                                        ),
                                      ),
                                    );
                                  }
                                : null,
                            icon: const Icon(Icons.add_shopping_cart),
                          ),
                        ElevatedButton(
                          onPressed: canReserve
                              ? () => context.push('/booking', extra: gear)
                              : null,
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            textStyle: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          child: const Text('Reserve'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
