import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/gear_provider.dart';
import '../providers/vendor_bookings_provider.dart';
import '../utils/fleet_metrics.dart';
import '../widgets/vendor_metric_card.dart';

class VendorOverview extends ConsumerWidget {
  const VendorOverview({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookings =
        ref.watch(vendorBookingsProvider).asData?.value ?? const [];
    final gears = ref.watch(gearProvider).asData?.value ?? const [];
    final metrics = FleetMetrics.compute(gears: gears, bookings: bookings);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              VendorMetricCard(
                label: 'Ready to Rent',
                value: '${metrics.readyToRent}',
              ),
              const SizedBox(width: 8),
              VendorMetricCard(
                label: 'For Pickup',
                value: '${metrics.forPickup}',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              VendorMetricCard(
                label: 'In Use',
                value: '${metrics.inUse}',
              ),
              const SizedBox(width: 8),
              VendorMetricCard(
                label: 'Inactive / In Repair',
                value: '${metrics.inactiveOrInRepair}',
              ),
            ],
          ),
        ],
      ),
    );
  }
}
