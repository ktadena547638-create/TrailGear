// Provides the shared LiveLocationService instance for streaming active rental GPS.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/live_location_service.dart';

final liveLocationServiceProvider = Provider<LiveLocationService>((ref) {
  final service = LiveLocationService();
  ref.onDispose(service.stop);
  return service;
});
