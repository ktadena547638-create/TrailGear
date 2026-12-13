// Streams bookings belonging to the currently signed-in renter.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/booking.dart';
import 'auth_state_provider.dart';
import 'booking_service_provider.dart';

// Watches the signed-in renter's bookings, or returns an empty list when signed out.
final renterBookingsProvider = StreamProvider<List<Booking>>((ref) {
  final auth = ref.watch(authStateProvider);
  return auth.when(
    data: (user) => user == null
        ? Stream.value(const [])
        : ref.read(bookingServiceProvider).watchRenterBookings(user.uid),
    loading: () => Stream.value(const []),
    error: (error, stackTrace) => Stream.error(error, stackTrace),
  );
});
