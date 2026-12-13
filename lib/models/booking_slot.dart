// Models reserved time windows on a gear item and checks overlapping capacity.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import 'booking.dart';

// Represents a single booked time range stored in a gear document's occupiedSlots list.
class BookingSlot extends Equatable {
  const BookingSlot({
    required this.bookingId,
    required this.startAt,
    required this.endAt,
    required this.status,
  });

  final String bookingId;
  final DateTime startAt;
  final DateTime endAt;
  final BookingStatus status;

  // Parses a slot entry from the gear document's occupiedSlots array.
  factory BookingSlot.fromMap(Map<String, dynamic> data) => BookingSlot(
    bookingId: data['bookingId'] as String? ?? '',
    startAt: (data['startAt'] as Timestamp?)?.toDate() ?? DateTime(0),
    endAt: (data['endAt'] as Timestamp?)?.toDate() ?? DateTime(0),
    status: bookingStatusFromString(data['status'] as String?),
  );

  @override
  List<Object?> get props => [bookingId, startAt, endAt, status];
}

// Returns true if at least one unit of the gear is free across the requested window.
bool hasAvailableBookingCapacity({
  required DateTime startAt,
  required DateTime endAt,
  required List<BookingSlot> slots,
  required int capacity,
}) {
  if (capacity < 1) return false;
  final events = <(DateTime time, int delta)>[];
  for (final slot in slots) {
    // Only pending, paid, and active bookings hold inventory.
    if (!const {
      BookingStatus.pending,
      BookingStatus.paid,
      BookingStatus.active,
    }.contains(slot.status)) {
      continue;
    }
    // Skip slots that do not overlap the requested rental window.
    if (!startAt.isBefore(slot.endAt) || !endAt.isAfter(slot.startAt)) continue;
    events
      ..add((slot.startAt.isAfter(startAt) ? slot.startAt : startAt, 1))
      ..add((slot.endAt.isBefore(endAt) ? slot.endAt : endAt, -1));
  }
  // Sweep chronologically (processing endings before starts at the same timestamp) to find peak overlap.
  events.sort((left, right) {
    final timeOrder = left.$1.compareTo(right.$1);
    return timeOrder != 0 ? timeOrder : left.$2.compareTo(right.$2);
  });
  var concurrent = 1;
  var maximum = concurrent;
  for (final event in events) {
    concurrent += event.$2;
    if (concurrent > maximum) maximum = concurrent;
  }
  return maximum <= capacity;
}
