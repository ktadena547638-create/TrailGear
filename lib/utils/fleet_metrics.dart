// Computes live inventory counts for vendor and admin fleet dashboards.
import '../models/booking.dart';
import '../models/gear_item.dart';

// Holds unit counts split into ready-to-rent, awaiting pickup, in-use, and inactive/repair.
class FleetMetrics {
  const FleetMetrics({
    required this.readyToRent,
    required this.forPickup,
    required this.inUse,
    required this.inactiveOrInRepair,
  });

  final int readyToRent;
  final int forPickup;
  final int inUse;
  final int inactiveOrInRepair;

  // Totals gear stock and subtracts active or paid bookings to show available units.
  factory FleetMetrics.compute({
    required List<GearItem> gears,
    required List<Booking> bookings,
  }) {
    final activeGearIds = <String>{};
    var totalActiveStock = 0;
    var inactiveOrInRepair = 0;

    for (final gear in gears) {
      final units = gear.stockCapacity ?? gear.stockCount;
      final normalizedCondition = gear.condition.trim().toLowerCase();
      // Group paused, damaged, retired, and under-repair gear into the inactive bucket.
      final isInactiveOrRepair =
          !gear.canBeRented ||
          gear.underRepair ||
          gear.paused ||
          gear.pausedByHub ||
          !gear.rentable ||
          normalizedCondition == 'damaged' ||
          normalizedCondition == 'retired';

      if (isInactiveOrRepair) {
        inactiveOrInRepair += units > 0 ? units : 1;
      } else {
        activeGearIds.add(gear.id);
        totalActiveStock += units > 0 ? units : 0;
      }
    }

    var forPickup = 0;
    var inUse = 0;
    var reservedActiveUnits = 0;

    // Count paid and active bookings so they are subtracted from ready-to-rent stock.
    for (final booking in bookings) {
      if (booking.status == BookingStatus.paid) {
        forPickup++;
        if (activeGearIds.contains(booking.gearId)) {
          reservedActiveUnits++;
        }
      } else if (booking.status == BookingStatus.active) {
        inUse++;
        if (activeGearIds.contains(booking.gearId)) {
          reservedActiveUnits++;
        }
      }
    }

    final rawReady = totalActiveStock - reservedActiveUnits;
    final readyToRent = rawReady < 0 ? 0 : rawReady;

    return FleetMetrics(
      readyToRent: readyToRent,
      forPickup: forPickup,
      inUse: inUse,
      inactiveOrInRepair: inactiveOrInRepair,
    );
  }
}
