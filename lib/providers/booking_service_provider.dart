// Provides the shared BookingService instance for creating and updating bookings.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/booking_service.dart';

// Exposes BookingService to Riverpod consumers.
final bookingServiceProvider = Provider<BookingService>(
  (ref) => BookingService(),
);
