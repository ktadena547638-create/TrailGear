// Streams high-accuracy device GPS to active booking documents in Firestore.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';

// Manages foreground GPS streaming for renters with active in-use bookings.
class LiveLocationService {
  LiveLocationService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  StreamSubscription<Position>? _subscription;
  Set<String> _activeBookingIds = {};

  // Starts or updates high-accuracy GPS streaming for the given active booking IDs.
  Future<void> syncActiveBookings(List<String> bookingIds) async {
    final nextIds = bookingIds.where((id) => id.isNotEmpty).toSet();
    if (nextIds.isEmpty) {
      await stop();
      return;
    }
    _activeBookingIds = nextIds;
    if (_subscription != null) return;

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }

      const settings = LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      );

      // Push an immediate fix before subscribing to movement updates.
      try {
        final current = await Geolocator.getCurrentPosition(
          locationSettings: settings,
        );
        await _writePosition(current);
      } catch (_) {
        // Ignore single-fix timeout and rely on the stream below.
      }

      _subscription = Geolocator.getPositionStream(
        locationSettings: settings,
      ).listen(_writePosition, onError: (_) {});
    } catch (_) {
      // Ignore unsupported platform or permission errors without crashing.
    }
  }

  Future<void> _writePosition(Position position) async {
    if (_activeBookingIds.isEmpty) return;
    final batch = _firestore.batch();
    for (final bookingId in _activeBookingIds) {
      batch.update(_firestore.collection('bookings').doc(bookingId), {
        'renterLocation': {
          'lat': position.latitude,
          'lng': position.longitude,
          'accuracy': position.accuracy,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        'renterLat': position.latitude,
        'renterLng': position.longitude,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    try {
      await batch.commit();
    } catch (_) {
      // Ignore transient offline errors; next GPS fix will retry.
    }
  }

  // Stops the GPS stream when no active rentals remain.
  Future<void> stop() async {
    _activeBookingIds = {};
    await _subscription?.cancel();
    _subscription = null;
  }
}
