import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/booking.dart';
import '../providers/renter_bookings_provider.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import '../utils/error_mapper.dart';
import '../widgets/booking_manage_button.dart';
import '../widgets/review_action_button.dart';
import '../widgets/status_badge.dart';

class RenterBookingsScreen extends ConsumerWidget {
  const RenterBookingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookings = ref.watch(renterBookingsProvider);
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
            ...items.map(
              (booking) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  children: [
                    Card(
                      color: kPureWhite,
                      margin: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: kStoneBorder),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.all(14),
                        leading: const CircleAvatar(
                          backgroundColor: kLightGreen,
                          child: Icon(Icons.terrain, color: kPineGreen),
                        ),
                        title: Text(
                          booking.gearName.trim().isEmpty
                              ? 'Unnamed Gear'
                              : booking.gearName,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(booking.hubName),
                              Text(
                                '${booking.rentalUnits} ${booking.billingUnit == 'daily' ? 'days' : 'hours'} · ${formatPhp(booking.agreedRate)} per ${booking.billingUnit == 'daily' ? 'day' : 'hour'} · ${formatPhp(booking.totalAmount)} total',
                                style: const TextStyle(fontSize: 12),
                              ),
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
                              const SizedBox(height: 7),
                              StatusBadge(status: booking.status),
                            ],
                          ),
                        ),
                        trailing:
                            booking.status == BookingStatus.paid ||
                                booking.status == BookingStatus.active
                            ? IconButton(
                                tooltip: 'Open QR pass',
                                icon: const Icon(
                                  Icons.qr_code_2,
                                  color: kPineGreen,
                                ),
                                onPressed: () =>
                                    context.push('/pass', extra: booking),
                              )
                            : null,
                      ),
                    ),
                    if (booking.status == BookingStatus.pending ||
                        booking.status == BookingStatus.paid ||
                        booking.status == BookingStatus.active)
                      BookingManageButton(booking: booking),
                    if (booking.status == BookingStatus.returned)
                      ReviewActionButton(booking: booking),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
