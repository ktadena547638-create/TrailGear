import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/booking.dart';
import 'auth_state_provider.dart';
import 'booking_service_provider.dart';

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
