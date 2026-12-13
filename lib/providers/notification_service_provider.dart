// Provides the shared NotificationService instance for push and local alerts.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/notification_service.dart';

// Exposes NotificationService to Riverpod consumers.
final notificationServiceProvider = Provider<NotificationService>(
  (ref) => NotificationService(),
);
