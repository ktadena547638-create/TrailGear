import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/booking.dart';
import '../providers/gear_provider.dart';
import '../providers/user_profile_provider.dart';
import '../providers/vendor_bookings_provider.dart';
import '../widgets/vendor_metric_card.dart';

class VendorOverview extends ConsumerWidget {
  const VendorOverview({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookings =
        ref.watch(vendorBookingsProvider).asData?.value ?? const [];
    final gears = ref.watch(gearProvider).asData?.value ?? const [];
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final isAdmin =
        ref.watch(userProfileProvider).asData?.value['role'] == 'admin';
    final ownBookings = isAdmin
        ? bookings
        : bookings.where((b) => b.vendorUid == uid).toList();
    final ownGear = isAdmin
        ? gears
        : gears.where((g) => g.vendorUid == uid).toList();
    final active = ownBookings
        .where((b) => b.status == BookingStatus.active)
        .length;
    final pending = ownBookings
        .where((b) => b.status == BookingStatus.paid)
        .length;
    final stock = ownGear
        .where((gear) => gear.canBeRented)
        .fold<int>(0, (sum, gear) => sum + gear.stockCount);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          VendorMetricCard(label: 'Active rentals', value: '$active'),
          const SizedBox(width: 8),
          VendorMetricCard(label: 'Pickups', value: '$pending'),
          const SizedBox(width: 8),
          VendorMetricCard(label: 'Rentable units', value: '$stock'),
        ],
      ),
    );
  }
}
