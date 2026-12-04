import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/booking.dart';
import '../models/gear_item.dart';
import '../providers/gear_provider.dart';
import '../providers/renter_bookings_provider.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import '../utils/error_mapper.dart';
import '../widgets/booking_manage_button.dart';
import '../widgets/gear_thumbnail.dart';
import '../widgets/review_action_button.dart';
import '../widgets/status_badge.dart';

class RenterBookingsScreen extends ConsumerWidget {
  const RenterBookingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookings = ref.watch(renterBookingsProvider);
    final gearList = ref.watch(gearProvider).asData?.value ?? const <GearItem>[];
    final gearById = {for (final g in gearList) g.id: g};

    return bookings.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Text('Could not load bookings: ${ErrorMapper.message(error)}'),
      ),
      data: (items) {
        items = items.toList()
          ..sort((a, b) {
            final aDate = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            final bDate = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            return bDate.compareTo(aDate);
          });
        if (items.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('No bookings yet. Your rentals will appear here.'),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'My Bookings',
              style: TextStyle(
                color: kTrailCharcoal,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            ...items.map((booking) {
              final gear = gearById[booking.gearId];
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      color: kPureWhite,
                      margin: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: kStoneBorder),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            GearThumbnail(
                              photoUrl: gear?.photoUrl,
                              fallbackIcon: gear?.icon ?? Icons.terrain,
                              size: 84,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          booking.gearName.trim().isEmpty
                                              ? 'Unnamed Gear'
                                              : booking.gearName,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 15,
                                            color: kTrailCharcoal,
                                          ),
                                        ),
                                      ),
                                      if (booking.status ==
                                              BookingStatus.paid ||
                                          booking.status ==
                                              BookingStatus.active)
                                        IconButton(
                                          tooltip: 'Open QR pass',
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 32,
                                            minHeight: 32,
                                          ),
                                          icon: const Icon(
                                            Icons.qr_code_2,
                                            color: kPineGreen,
                                          ),
                                          onPressed: () => context.push(
                                            '/pass',
                                            extra: booking,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    booking.hubName,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: kSlateMoss,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${booking.rentalUnits} ${booking.billingUnit == 'daily' ? 'days' : 'hours'} · ${formatPhp(booking.agreedRate)} per ${booking.billingUnit == 'daily' ? 'day' : 'hour'} · ${formatPhp(booking.totalAmount)} total',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: kTrailCharcoal,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    formatReadableDateRange(
                                      booking.startAt,
                                      booking.endAt,
                                    ),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: kSlateMoss,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  StatusBadge(status: booking.status),
                                  if (booking.status ==
                                      BookingStatus.returned) ...[
                                    const SizedBox(height: 10),
                                    ReviewActionButton(booking: booking),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (booking.status == BookingStatus.pending ||
                        booking.status == BookingStatus.paid ||
                        booking.status == BookingStatus.active)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: BookingManageButton(booking: booking),
                      ),
                  ],
                ),
              );
            }),
          ],
        );
      },
    );
  }
}
