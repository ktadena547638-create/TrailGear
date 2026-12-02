import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../config/env.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {}

class NotificationService {
  NotificationService()
    : _local = FlutterLocalNotificationsPlugin(),
      _messaging = FirebaseMessaging.instance;

  final FlutterLocalNotificationsPlugin _local;
  final FirebaseMessaging _messaging;
  bool _initialized = false;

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

  Future<void> cancelRentalAlerts(String bookingId) async {
    await _local.cancel(_notificationId(bookingId, 15));
    await _local.cancel(_notificationId(bookingId, 5));
  }

  int _notificationId(String bookingId, int minutes) {
    var value = minutes;
    for (final unit in bookingId.codeUnits) {
      value = (value * 31 + unit) & 0x7fffffff;
    }
    return value;
  }
}
