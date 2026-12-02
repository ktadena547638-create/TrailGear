import 'package:flutter_test/flutter_test.dart';
import 'package:trailgear_project/models/booking.dart';
import 'package:trailgear_project/models/booking_slot.dart';
import 'package:trailgear_project/models/gear_item.dart';

void main() {
  test(
    'booking capacity uses simultaneous overlaps, not all future rentals',
    () {
      final start = DateTime.utc(2026, 12, 10, 8);
      final end = DateTime.utc(2026, 12, 10, 12);
      final slots = [
        _slot(
          'first',
          DateTime.utc(2026, 12, 10, 8),
          DateTime.utc(2026, 12, 10, 10),
        ),
        _slot(
          'second',
          DateTime.utc(2026, 12, 10, 10),
          DateTime.utc(2026, 12, 10, 12),
        ),
      ];

      expect(
        hasAvailableBookingCapacity(
          startAt: start,
          endAt: end,
          slots: slots,
          capacity: 1,
        ),
        isFalse,
      );
      expect(
        hasAvailableBookingCapacity(
          startAt: start,
          endAt: end,
          slots: slots,
          capacity: 2,
        ),
        isTrue,
      );
    },
  );

  test('legacy gear defaults to rent-ready and shows no-review state', () {
    final gear = GearItem(
      id: 'legacy',
      name: 'Old listing',
      category: 'Legacy type',
      description: '',
      size: 'Medium',
      hourlyRate: 10,
      dailyRate: 50,
      stockCount: 2,
      hubId: 'hub',
      hubName: 'Hub',
      vendorUid: 'vendor',
    );

    expect(gear.specifications, 'Medium');
    expect(gear.canBeRented, isTrue);
    expect(gear.reviewCount, 0);
    expect(gear.averageRating, 0);
  });

  test('daily booking terms remain distinct from compatible hour totals', () {
    final booking = Booking(
      id: 'daily-booking',
      gearId: 'gear',
      gearName: 'Pack',
      hubId: 'hub',
      hubName: 'Hub',
      vendorUid: 'vendor',
      renterUid: 'renter',
      renterName: 'Renter',
      rentalHours: 48,
      rentalUnits: 2,
      billingUnit: 'daily',
      agreedRate: 350,
      totalAmount: 700,
      status: BookingStatus.paid,
      createdAt: DateTime.utc(2026),
      serverTimestamp: DateTime.utc(2026),
      startAt: DateTime.utc(2026, 12, 10),
      endAt: DateTime.utc(2026, 12, 12),
    );

    expect(booking.rentalUnits, 2);
    expect(booking.billingUnit, 'daily');
    expect(booking.agreedRate * booking.rentalUnits, booking.totalAmount);
    expect(booking.rentalHours, 48);
  });
}

BookingSlot _slot(String id, DateTime start, DateTime end) => BookingSlot(
  bookingId: id,
  startAt: start,
  endAt: end,
  status: BookingStatus.paid,
);
