// Streams all bookings visible to vendors, staff, and admins.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/booking.dart';
import 'auth_state_provider.dart';
import 'booking_service_provider.dart';

// Watches all bookings when a user is signed in, or returns an empty list otherwise.
final vendorBookingsProvider = StreamProvider<List<Booking>>((ref) {
  final auth = ref.watch(authStateProvider);
  return auth.when(
    data: (user) {
      if (user == null) return Stream.value(const []);
      return ref.read(bookingServiceProvider).watchAllBookings();
    },
    loading: () => Stream.value(const []),
    error: (error, stackTrace) => Stream.error(error, stackTrace),
  );
});
