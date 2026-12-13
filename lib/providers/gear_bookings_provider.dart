// Streams active reserved time slots for a specific gear item.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/booking_slot.dart';
import 'booking_service_provider.dart';

// Watches occupied booking slots for a given gear ID to prevent double-booking.
final gearBookingsProvider = StreamProvider.family<List<BookingSlot>, String>((
  ref,
  gearId,
) {
  return ref.read(bookingServiceProvider).watchGearBookings(gearId);
});
