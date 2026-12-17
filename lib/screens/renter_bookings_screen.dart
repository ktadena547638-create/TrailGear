// Lists the signed-in renter's past and current bookings with QR pass and review actions.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/booking.dart';
import '../models/gear_item.dart';
import '../providers/gear_provider.dart';
import '../providers/live_location_service_provider.dart';
import '../providers/renter_bookings_provider.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import '../utils/error_mapper.dart';
import '../widgets/booking_manage_button.dart';
import '../widgets/cancel_booking_dialog.dart';
import '../widgets/gear_thumbnail.dart';
import '../widgets/rental_countdown.dart';
import '../widgets/review_action_button.dart';
import '../widgets/status_badge.dart';

// Renders the renter's booking history sorted newest first.
class RenterBookingsScreen extends ConsumerWidget {
  const RenterBookingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookings = ref.watch(renterBookingsProvider);
    final gearList = ref.watch(gearProvider).asData?.value ?? const <GearItem>[];
    final gearById = {for (final g in gearList) g.id: g};

    // Keep foreground phone GPS streaming in sync with active rentals.
    ref.listen<AsyncValue<List<Booking>>>(renterBookingsProvider, (_, next) {
      final activeIds = (next.asData?.value ?? const <Booking>[])
          .where((b) => b.status == BookingStatus.active)
          .map((b) => b.id)
          .toList();
      ref.read(liveLocationServiceProvider).syncActiveBookings(activeIds);
    });

    return bookings.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Text('Could not load bookings: ${ErrorMapper.message(error)}'),
      ),
      data: (items) {
        // Sort bookings newest first using creation time.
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
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: kStoneBorder),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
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
                                                  BookingStatus.pending ||
                                              booking.status ==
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
                                              onPressed: () {
                                                final groupId =
                                                    booking.checkoutGroupId;
                                                if (groupId != null &&
                                                    groupId.isNotEmpty) {
                                                  final grouped = items
                                                      .where(
                                                        (b) =>
                                                            b.checkoutGroupId ==
                                                            groupId,
                                                      )
                                                      .toList();
                                                  if (grouped.length > 1) {
                                                    context.push(
                                                      '/pass',
                                                      extra: grouped,
                                                    );
                                                    return;
                                                  }
                                                }
                                                context.push(
                                                  '/pass',
                                                  extra: booking,
                                                );
                                              },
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
                                      if (booking.status == BookingStatus.active)
                                        OverdueTimerBadge(booking: booking),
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
                            if (isCancellableBooking(booking)) ...[
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: SizedBox(
                                      height: 44,
                                      child: BookingManageButton(
                                        booking: booking,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: SizedBox(
                                      height: 44,
                                      child: OutlinedButton.icon(
                                        onPressed: () => showCancelBookingFlow(
                                          context,
                                          ref,
                                          bookings: [booking],
                                        ),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: kAlertRed,
                                          side: const BorderSide(
                                            color: kAlertRed,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                        ),
                                        icon: const Icon(
                                          Icons.cancel_outlined,
                                          size: 18,
                                        ),
                                        label: const FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            'Cancel Booking',
                                            maxLines: 1,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ] else if (booking.status ==
                                BookingStatus.active) ...[
                              const SizedBox(height: 12),
                              SizedBox(
                                height: 44,
                                width: double.infinity,
                                child: BookingManageButton(booking: booking),
                              ),
                            ],
                          ],
                        ),
                      ),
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
