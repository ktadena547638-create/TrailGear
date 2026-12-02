import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/booking.dart';
import '../providers/user_profile_provider.dart';
import '../providers/vendor_bookings_provider.dart';
import '../utils/error_mapper.dart';
import 'vendor_queue_card.dart';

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
        final uid = FirebaseAuth.instance.currentUser?.uid;
        final isAdmin =
            ref.watch(userProfileProvider).asData?.value['role'] == 'admin';
        final queue =
            items
                .where(
                  (booking) =>
                      (isAdmin || booking.vendorUid == uid) &&
                      (booking.status == BookingStatus.paid ||
                          booking.status == BookingStatus.active),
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
