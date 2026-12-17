import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trailgear_project/models/booking.dart';
import 'package:trailgear_project/utils/error_mapper.dart';
import 'package:trailgear_project/utils/fleet_metrics.dart';

void main() {
  test('booking statuses parse current and legacy pending values', () {
    expect(bookingStatusFromString('pending'), BookingStatus.pending);
    expect(bookingStatusFromString('pending_payment'), BookingStatus.pending);
    expect(bookingStatusFromString('awaiting_qr'), BookingStatus.pending);
    expect(bookingStatusFromString('Awaiting_QR_Scan'), BookingStatus.pending);
    expect(bookingStatusFromString('paid'), BookingStatus.paid);
    expect(bookingStatusFromString('ready_for_pickup'), BookingStatus.paid);
    expect(bookingStatusFromString('approved'), BookingStatus.paid);
    expect(bookingStatusFromString('active'), BookingStatus.active);
    expect(
      bookingStatusFromString('payment_failed'),
      BookingStatus.paymentFailed,
    );
  });

  test('unified booking helpers classify For Pickup and In Use consistently', () {
    final pending = _booking(status: BookingStatus.pending);
    final paid = _booking(status: BookingStatus.paid);
    final active = _booking(status: BookingStatus.active);
    final returned = _booking(status: BookingStatus.returned);

    expect(isForPickupBooking(pending), isTrue);
    expect(isForPickupBooking(paid), isTrue);
    expect(isForPickupBooking(active), isFalse);
    expect(isForPickupBooking(returned), isFalse);

    expect(isInUseBooking(active), isTrue);
    expect(isInUseBooking(pending), isFalse);

    expect(isActiveQueueBooking(pending), isTrue);
    expect(isActiveQueueBooking(paid), isTrue);
    expect(isActiveQueueBooking(active), isTrue);
    expect(isActiveQueueBooking(returned), isFalse);

    final metrics = FleetMetrics.compute(
      gears: const [],
      bookings: [pending, paid, active, returned],
    );
    expect(metrics.forPickup, 2);
    expect(metrics.inUse, 1);
  });

  test('email-already-in-use error mapper guides users instead of dead-ending', () {
    final genericError = FirebaseAuthException(
      code: 'email-already-in-use',
      message: 'The email address is already in use by another account.',
    );
    expect(
      ErrorMapper.message(genericError),
      contains('Sign in instead to continue'),
    );

    final customError = FirebaseAuthException(
      code: 'email-already-in-use',
      message: 'Custom guidance message.',
    );
    expect(ErrorMapper.message(customError), 'Custom guidance message.');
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
