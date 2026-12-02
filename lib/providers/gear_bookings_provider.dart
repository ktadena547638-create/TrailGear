import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/booking_slot.dart';
import 'booking_service_provider.dart';

final gearBookingsProvider = StreamProvider.family<List<BookingSlot>, String>((
  ref,
  gearId,
) {
  return ref.read(bookingServiceProvider).watchGearBookings(gearId);
});
