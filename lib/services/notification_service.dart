// Manages push notifications, scheduled local rental reminders, and in-app alert feeds.
import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../config/env.dart';

// Entry point required by Firebase Messaging when a push arrives while the app is closed.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {}

// Coordinates local reminder timers, FCM device tokens, and Firestore system alerts.
class NotificationService {
  NotificationService()
    : _local = FlutterLocalNotificationsPlugin(),
      _messaging = FirebaseMessaging.instance;

  final FlutterLocalNotificationsPlugin _local;
  final FirebaseMessaging _messaging;
  bool _initialized = false;
  static final Set<String> _notifiedOverdueIds = <String>{};
  static final Map<String, Set<String>> _seenIdsByUid =
      <String, Set<String>>{};
  static final Set<String> _primedUids = <String>{};

  /// Records a notification ID as already shown so stream listeners do not re-pop it.
  static void markPopupShown(String uid, String notificationId) {
    if (uid.isEmpty || notificationId.isEmpty) return;
    _seenIdsByUid.putIfAbsent(uid, () => <String>{}).add(notificationId);
  }

  /// Clears popup deduplication state for a specific user (e.g. sign-out or account removal).
  static void clearPopupTrackingForUser(String uid) {
    if (uid.isEmpty) return;
    _seenIdsByUid.remove(uid);
    _primedUids.remove(uid);
  }

  /// Deletes all per-user notification documents targeted at [uid].
  Future<void> purgeUserNotifications(String uid) async {
    if (uid.isEmpty) return;
    try {
      final firestore = FirebaseFirestore.instance;
      final collection = firestore.collection('notifications');
      final byUserId = await collection
          .where('targetUserId', isEqualTo: uid)
          .get();
      final byUid = await collection.where('targetUid', isEqualTo: uid).get();
      final refs = <String, DocumentReference<Map<String, dynamic>>>{
        for (final doc in byUserId.docs) doc.id: doc.reference,
        for (final doc in byUid.docs) doc.id: doc.reference,
      };
      if (refs.isEmpty) return;
      final allRefs = refs.values.toList();
      for (var i = 0; i < allRefs.length; i += 400) {
        final batch = firestore.batch();
        final chunk = allRefs.skip(i).take(400);
        for (final ref in chunk) {
          batch.delete(ref);
        }
        await batch.commit();
      }
    } catch (_) {
      // Never block auth or account-removal flows if cleanup fails.
    }
  }

  /// Clears popup deduplication state; intended for unit tests only.
  @visibleForTesting
  static void resetPopupTrackingForTests() {
    _seenIdsByUid.clear();
    _primedUids.clear();
  }

  /// Returns only newly arrived unread notifications after the initial stream snapshot.
  static List<Map<String, dynamic>> collectNewUnreadPopups(
    String uid,
    List<Map<String, dynamic>> items,
  ) {
    if (uid.isEmpty) return const [];
    final seen = _seenIdsByUid.putIfAbsent(uid, () => <String>{});
    if (!_primedUids.contains(uid)) {
      for (final item in items) {
        final id = item['id'] as String? ?? '';
        if (id.isNotEmpty) seen.add(id);
      }
      _primedUids.add(uid);
      return const [];
    }
    final newlyArrived = <Map<String, dynamic>>[];
    for (final item in items) {
      final id = item['id'] as String? ?? '';
      if (id.isEmpty || !seen.add(id)) continue;
      final readBy = item['readBy'] as List<dynamic>? ?? const [];
      if (readBy.contains(uid)) continue;
      newlyArrived.add(item);
    }
    return newlyArrived;
  }

  /// Shows an immediate local heads-up notification for live in-app events.
  Future<void> showInstantNotification({
    required String id,
    required String title,
    required String body,
  }) async {
    if (kIsWeb) return;
    try {
      await initialize();
      await _local.show(
        id.hashCode & 0x7fffffff,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'rental_alerts',
            'Rental alerts',
            channelDescription: 'TrailGear rental status and timer alerts',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
      );
    } catch (_) {
      // Never block UI flows if local notification plugin is unavailable (e.g. tests).
    }
  }

  // Sets up local notification channels, permissions, and foreground push listeners.
  Future<void> initialize() async {
    if (_initialized || kIsWeb) return;
    tz_data.initializeTimeZones();
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    );
    await _local.initialize(settings);
    const androidChannel = AndroidNotificationChannel(
      'rental_alerts',
      'Rental alerts',
      description: 'TrailGear rental status and timer alerts',
      importance: Importance.high,
    );
    final androidPlugin = _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidPlugin?.createNotificationChannel(androidChannel);
    if (!Env.isLocalMode) {
      await _messaging.requestPermission(alert: true, badge: true, sound: true);
    }
    await androidPlugin?.requestNotificationsPermission();
    await androidPlugin?.requestExactAlarmsPermission();
    if (!Env.isLocalMode) {
      FirebaseMessaging.onMessage.listen((message) {
        final notification = message.notification;
        if (notification == null) return;
        _local.show(
          notification.hashCode,
          notification.title,
          notification.body,
          const NotificationDetails(
            android: AndroidNotificationDetails(
              'rental_alerts',
              'Rental alerts',
              channelDescription: 'TrailGear rental status and timer alerts',
              importance: Importance.high,
              priority: Priority.high,
            ),
            iOS: DarwinNotificationDetails(),
          ),
        );
      });
    }
    _initialized = true;
  }

  // Saves the device's FCM token to the user document and subscribes to user-specific alerts.
  Future<void> registerDevice(String uid) async {
    if (kIsWeb || Env.isLocalMode) return;
    final token = await _messaging.getToken();
    if (token != null) {
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'fcmToken': token,
        'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      await FirebaseMessaging.instance.subscribeToTopic('trailgear_$uid');
    }
  }

  // Schedules 15-minute and 5-minute local warnings before an active rental ends.
  Future<void> scheduleRentalAlerts({
    required String bookingId,
    required DateTime activatedAt,
    required int rentalHours,
    required DateTime serverNow,
  }) async {
    await cancelRentalAlerts(bookingId);
    final end = activatedAt.add(Duration(hours: rentalHours));
    final notifications = [
      (minutes: 15, id: _notificationId(bookingId, 15)),
      (minutes: 5, id: _notificationId(bookingId, 5)),
    ];
    for (final item in notifications) {
      final scheduledAt = end.subtract(Duration(minutes: item.minutes));
      if (!scheduledAt.isAfter(serverNow)) continue;
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'rental_alerts',
          'Rental alerts',
          channelDescription: 'TrailGear rental status and timer alerts',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      );
      final targetTime = tz.TZDateTime.from(scheduledAt, tz.UTC);
      final payload = jsonEncode({'bookingId': bookingId});
      try {
        await _local.zonedSchedule(
          item.id,
          'Rental time reminder',
          '${item.minutes} minutes remain on your TrailGear rental.',
          targetTime,
          details,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          payload: payload,
        );
      } catch (_) {
        // Fall back to inexact scheduling if exact-alarm permission was denied.
        await _local.zonedSchedule(
          item.id,
          'Rental time reminder',
          '${item.minutes} minutes remain on your TrailGear rental.',
          targetTime,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: payload,
        );
      }
    }
  }

  // Cancels any pending reminder alerts when a rental is returned early.
  Future<void> cancelRentalAlerts(String bookingId) async {
    await _local.cancel(_notificationId(bookingId, 15));
    await _local.cancel(_notificationId(bookingId, 5));
  }

  // Sends a deduplicated expiration alert to the renter and hub staff when an active rental is overdue.
  Future<void> notifyRentalExpiredIfNeeded({
    required String bookingId,
    required String gearName,
    required String renterUid,
    required String hubId,
  }) async {
    if (_notifiedOverdueIds.contains(bookingId)) return;
    _notifiedOverdueIds.add(bookingId);
    final label = gearName.trim().isEmpty ? 'your rented gear' : gearName.trim();
    await logSystemNotification(
      title: 'Rental time expired',
      message:
          'Your rental for $label has passed its return deadline. Late fees of ₱10.00/hour now apply.',
      type: 'rental_overdue',
      targetRole: 'renter_only',
      targetUserId: renterUid,
      hubId: hubId,
      relatedId: bookingId,
      dedupeKey: 'overdue_renter_$bookingId',
    );
    await logSystemNotification(
      title: 'Overdue rental alert',
      message:
          '$label is past its return deadline. Late fees of ₱10.00/hour now apply.',
      type: 'rental_overdue',
      targetRole: 'admin_staff',
      hubId: hubId,
      relatedId: bookingId,
      dedupeKey: 'overdue_staff_$bookingId',
    );
  }

  int _notificationId(String bookingId, int minutes) {
    var value = minutes;
    for (final unit in bookingId.codeUnits) {
      value = (value * 31 + unit) & 0x7fffffff;
    }
    return value;
  }

  static String normalizeScope(String raw) {
    final normalized = raw.trim().toLowerCase();
    return switch (normalized) {
      'admin' || 'admin_only' => 'admin_only',
      'vendor' || 'staff' || 'admin_staff' => 'admin_staff',
      'all' || 'admin_staff_renter' => 'all',
      'staff_renter' => 'staff_renter',
      'renter' || 'renter_only' => 'renter_only',
      _ => normalized.isEmpty ? 'all' : normalized,
    };
  }

  /// Logs a lightweight system event to Firestore `notifications` (Spark Plan).
  Future<void> logSystemNotification({
    required String title,
    required String message,
    required String type,
    required String targetRole,
    String? targetUid,
    String? targetUserId,
    String? hubId,
    String? relatedId,
    String? dedupeKey,
  }) async {
    try {
      final resolvedTargetUid = targetUserId ?? targetUid;
      final scope = normalizeScope(targetRole);
      final payload = <String, Object?>{
        'title': title.trim(),
        'message': message.trim(),
        'type': type,
        'targetRole': scope,
        if (resolvedTargetUid != null && resolvedTargetUid.isNotEmpty) ...{
          'targetUserId': resolvedTargetUid,
          'targetUid': resolvedTargetUid,
        },
        if (hubId != null && hubId.isNotEmpty) 'hubId': hubId,
        if (relatedId != null && relatedId.isNotEmpty) 'relatedId': relatedId,
        if (dedupeKey != null && dedupeKey.isNotEmpty) 'dedupeKey': dedupeKey,
        'readBy': <String>[],
        'createdAt': FieldValue.serverTimestamp(),
      };
      if (dedupeKey != null && dedupeKey.isNotEmpty) {
        final docRef = FirebaseFirestore.instance
            .collection('notifications')
            .doc(dedupeKey);
        final existing = await docRef.get();
        if (existing.exists) return;
        await docRef.set(payload);
        return;
      }
      await FirebaseFirestore.instance.collection('notifications').add(payload);
    } catch (_) {
      // Never block primary booking/gear/admin actions if notification write fails.
    }
  }

  bool _isAfterClearedAt(
    Map<String, dynamic> item,
    DateTime? notificationsClearedAt,
  ) {
    if (notificationsClearedAt == null) return true;
    final ts = item['createdAt'];
    if (ts is! Timestamp) return true;
    return ts.toDate().isAfter(notificationsClearedAt);
  }

  /// Streams recent system notifications scoped strictly to the signed-in user's role.
  Stream<List<Map<String, dynamic>>> watchSystemNotifications({
    required String role,
    required String uid,
    String? assignedHubId,
    DateTime? notificationsClearedAt,
  }) {
    final rawRole = role.trim().toLowerCase();
    final normalizedRole = rawRole == 'vendor' ? 'staff' : rawRole;
    final collection = FirebaseFirestore.instance.collection('notifications');

    if (normalizedRole == 'admin') {
      return collection
          .orderBy('createdAt', descending: true)
          .limit(60)
          .snapshots()
          .map(
            (snapshot) => snapshot.docs
                .map((doc) => <String, dynamic>{'id': doc.id, ...doc.data()})
                .where((item) {
                  if (!_isAfterClearedAt(item, notificationsClearedAt)) {
                    return false;
                  }
                  final scope = normalizeScope(
                    item['targetRole'] as String? ?? 'all',
                  );
                  if (scope != 'renter_only') return true;
                  final targetUid =
                      (item['targetUserId'] ?? item['targetUid']) as String?;
                  return targetUid == uid;
                })
                .toList(),
          );
    }

    if (normalizedRole == 'staff') {
      return collection
          .where(
            'targetRole',
            whereIn: const [
              'admin_staff',
              'staff',
              'vendor',
              'staff_renter',
              'all',
              'admin_staff_renter',
            ],
          )
          .limit(60)
          .snapshots()
          .map((snapshot) {
            final hubFilter = assignedHubId?.trim() ?? '';
            final list = snapshot.docs
                .map((doc) => <String, dynamic>{'id': doc.id, ...doc.data()})
                .where((item) {
                  if (!_isAfterClearedAt(item, notificationsClearedAt)) {
                    return false;
                  }
                  final scope = normalizeScope(
                    item['targetRole'] as String? ?? 'all',
                  );
                  if (scope == 'all') return true;
                  final targetUid =
                      (item['targetUserId'] ?? item['targetUid']) as String?;
                  if (targetUid != null &&
                      targetUid.isNotEmpty &&
                      targetUid == uid) {
                    return true;
                  }
                  final itemHubId = (item['hubId'] as String? ?? '').trim();
                  if (hubFilter.isNotEmpty &&
                      itemHubId.isNotEmpty &&
                      itemHubId != hubFilter) {
                    return false;
                  }
                  return true;
                })
                .toList();
            _sortNewestFirst(list);
            return list;
          });
    }

    // Renters receive personal alerts (targetUserId == uid) plus general announcements (all).
    final controller = StreamController<List<Map<String, dynamic>>>.broadcast();
    final personalMap = <String, Map<String, dynamic>>{};
    final broadcastMap = <String, Map<String, dynamic>>{};

    void emit() {
      final combined = <String, Map<String, dynamic>>{
        ...broadcastMap,
        ...personalMap,
      };
      final list = combined.values
          .where((item) {
            if (!_isAfterClearedAt(item, notificationsClearedAt)) return false;
            final scope = normalizeScope(
              item['targetRole'] as String? ?? 'all',
            );
            if (scope == 'admin_only' ||
                scope == 'admin_staff' ||
                scope == 'staff' ||
                scope == 'vendor') {
              return false;
            }
            if (scope == 'renter_only') {
              final targetUid =
                  (item['targetUserId'] ?? item['targetUid']) as String?;
              return targetUid == uid;
            }
            return true;
          })
          .toList();
      _sortNewestFirst(list);
      if (!controller.isClosed) controller.add(list);
    }

    final sub1 = collection
        .where('targetUserId', isEqualTo: uid)
        .limit(50)
        .snapshots()
        .listen((snap) {
          personalMap
            ..clear()
            ..addEntries(
              snap.docs.map(
                (d) => MapEntry(d.id, {'id': d.id, ...d.data()}),
              ),
            );
          emit();
        }, onError: controller.addError);

    final sub2 = collection
        .where('targetRole', whereIn: const ['all', 'admin_staff_renter'])
        .limit(20)
        .snapshots()
        .listen((snap) {
          broadcastMap
            ..clear()
            ..addEntries(
              snap.docs.map(
                (d) => MapEntry(d.id, {'id': d.id, ...d.data()}),
              ),
            );
          emit();
        }, onError: controller.addError);

    controller.onCancel = () async {
      await sub1.cancel();
      await sub2.cancel();
    };
    return controller.stream;
  }

  void _sortNewestFirst(List<Map<String, dynamic>> list) {
    list.sort((a, b) {
      final aTs = a['createdAt'];
      final bTs = b['createdAt'];
      final aMs = aTs is Timestamp ? aTs.millisecondsSinceEpoch : 0;
      final bMs = bTs is Timestamp ? bTs.millisecondsSinceEpoch : 0;
      return bMs.compareTo(aMs);
    });
  }

  /// Marks a single notification document as read by [uid].
  Future<void> markAsRead(String id, String uid) async {
    if (id.isEmpty || uid.isEmpty) return;
    await FirebaseFirestore.instance
        .collection('notifications')
        .doc(id)
        .update({
          'readBy': FieldValue.arrayUnion([uid]),
        });
  }

  /// Marks all given notification documents as read by [uid].
  Future<void> markAllAsRead(List<String> ids, String uid) async {
    if (ids.isEmpty || uid.isEmpty) return;
    final firestore = FirebaseFirestore.instance;
    final batch = firestore.batch();
    for (final id in ids) {
      batch.update(firestore.collection('notifications').doc(id), {
        'readBy': FieldValue.arrayUnion([uid]),
      });
    }
    await batch.commit();
  }
}
