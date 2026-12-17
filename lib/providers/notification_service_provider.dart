// Provides the shared NotificationService instance and scoped notification stream.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/notification_service.dart';
import 'auth_state_provider.dart';
import 'user_profile_provider.dart';

// Exposes NotificationService to Riverpod consumers.
final notificationServiceProvider = Provider<NotificationService>(
  (ref) => NotificationService(),
);

// Streams system notifications scoped to the active user and cleared timestamp.
final systemNotificationsProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
      final user = ref.watch(authStateProvider).asData?.value;
      if (user == null) {
        return Stream.value(const <Map<String, dynamic>>[]);
      }
      final profile = ref.watch(userProfileProvider).asData?.value;
      if (profile == null || profile.isEmpty) {
        return Stream.value(const <Map<String, dynamic>>[]);
      }
      final role = profile['role'] as String? ?? 'renter';
      final assignedHubId = profile['assignedHubId'] as String?;
      final clearedRaw =
          profile['notificationsClearedAt'] ??
          profile['profileCreatedAt'] ??
          profile['createdAt'];
      final clearedAt = clearedRaw is Timestamp ? clearedRaw.toDate() : null;

      return ref
          .read(notificationServiceProvider)
          .watchSystemNotifications(
            role: role,
            uid: user.uid,
            assignedHubId: assignedHubId,
            notificationsClearedAt: clearedAt,
          );
    });
