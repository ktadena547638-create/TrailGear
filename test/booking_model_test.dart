import 'package:flutter_test/flutter_test.dart';
import 'package:trailgear_project/models/booking.dart';

void main() {
  test('booking statuses parse current and legacy pending values', () {
    expect(bookingStatusFromString('pending'), BookingStatus.pending);
    expect(bookingStatusFromString('pending_payment'), BookingStatus.pending);
    expect(bookingStatusFromString('active'), BookingStatus.active);
    expect(
      bookingStatusFromString('payment_failed'),
      BookingStatus.paymentFailed,
    );
  });

  test('equivalent booking snapshots have value equality', () {
    final first = _booking();
    final unchangedSnapshot = _booking();
    final changedStatus = _booking(status: BookingStatus.active);

    expect(first, unchangedSnapshot);
    expect(first, isNot(changedStatus));
  });
}

Booking _booking({BookingStatus status = BookingStatus.pending}) => Booking(
  id: 'booking-1',
  gearId: 'gear-1',
  gearName: 'Trail bike',
  hubId: 'hub-1',
  hubName: 'Eden Ridge',
  vendorUid: 'vendor-1',
  renterUid: 'renter-1',
  renterName: 'Renter',
  rentalHours: 2,
  totalAmount: 120,
  status: status,
  createdAt: DateTime.utc(2025),
  serverTimestamp: DateTime.utc(2025),
  startAt: DateTime.utc(2025, 1, 1, 10),
  endAt: DateTime.utc(2025, 1, 1, 12),
);
