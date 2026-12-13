// Streams paid and active bookings waiting for vendor pickup or return confirmation.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/booking.dart';
import '../providers/vendor_bookings_provider.dart';
import '../utils/error_mapper.dart';
import 'vendor_queue_card.dart';

// Filters bookings to paid or active status and renders a card for each.
class VendorQueue extends ConsumerWidget {
  const VendorQueue({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(vendorBookingsProvider);
    return data.when(
      loading: () => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: CircularProgressIndicator(),
        ),
      ),
      error: (error, _) => Padding(
        padding: const EdgeInsets.all(16),
        child: Text('Could not load bookings: ${ErrorMapper.message(error)}'),
      ),
      data: (items) {
        final queue =
            items
                .where(
                  (booking) =>
                      booking.status == BookingStatus.paid ||
                      booking.status == BookingStatus.active,
                )
                .toList()
              ..sort(
                (a, b) => (b.createdAt ?? DateTime(0)).compareTo(
                  a.createdAt ?? DateTime(0),
                ),
              );
        if (queue.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(26),
            child: Center(child: Text('There are no bookings in the queue.')),
          );
        }
        return Column(
          children: queue
              .map((booking) => VendorQueueCard(booking: booking))
              .toList(),
        );
      },
    );
  }
}
