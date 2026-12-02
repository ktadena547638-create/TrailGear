import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/booking.dart';
import 'auth_state_provider.dart';
import 'booking_service_provider.dart';
import 'user_profile_provider.dart';

final vendorBookingsProvider = StreamProvider<List<Booking>>((ref) {
  final auth = ref.watch(authStateProvider);
  final profile = ref.watch(userProfileProvider).asData?.value;
  final isAdmin = profile?['role'] == 'admin';
  return auth.when(
    data: (user) {
      if (user == null) return Stream.value(const []);
      final service = ref.read(bookingServiceProvider);
      return isAdmin
          ? service.watchAllBookings()
          : service.watchVendorBookings(user.uid);
    },
    loading: () => Stream.value(const []),
    error: (error, stackTrace) => Stream.error(error, stackTrace),
  );
});
