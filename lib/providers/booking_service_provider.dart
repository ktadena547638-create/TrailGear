import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/booking_service.dart';

final bookingServiceProvider = Provider<BookingService>(
  (ref) => BookingService(),
);
