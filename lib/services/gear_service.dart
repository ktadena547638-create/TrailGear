// Reads, creates, updates, and retires gear listings in Firestore.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/gear_item.dart';

// Manages Firestore CRUD operations for the gear inventory collection.
class GearService {
  GearService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  // Streams all gear listings in real time for renters, vendors, and admins.
  Stream<List<GearItem>> watchGear() => _firestore
      .collection('gear')
      .snapshots()
      .map((snapshot) => snapshot.docs.map(GearItem.fromDocument).toList())
      .distinct(listEquals);

  // Creates a new gear listing or updates an existing one with an optimistic stock check.
  Future<void> save(
    GearItem gear, {
    String? id,
    int? expectedStockCount,
  }) async {
    final collection = _firestore.collection('gear');
    if (id == null) {
      await collection.add({
        ...gear.toMap(),
        'occupiedSlots': <Map<String, Object?>>[],
        'createdAt': FieldValue.serverTimestamp(),
      });
    } else {
      final reference = collection.doc(id);
      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(reference);
        if (!snapshot.exists) {
          throw StateError('This gear listing no longer exists.');
        }
        final current = snapshot.data()!;
        final rawStock = (current['stockCount'] as num?)?.toInt();
        if (rawStock == null) {
          throw StateError('This gear listing has an invalid stock count.');
        }
        final slots = current['occupiedSlots'] as List<dynamic>? ?? const [];
        final occupiedCount = slots.where((slot) {
          if (slot is! Map) return false;
          return const {'pending', 'paid', 'active'}.contains(slot['status']);
        }).length;
        final currentStock =
            (current['stockCapacity'] as num?)?.toInt() ??
            rawStock + occupiedCount;
        final requestedStock = gear.stockCount;
        // Guard against overwriting concurrent stock edits made by another admin.
        if (expectedStockCount != null &&
            currentStock != expectedStockCount &&
            requestedStock != expectedStockCount) {
          throw StateError(
            'Stock changed while editing. Reload the listing and try again.',
          );
        }
        final data = gear.toMap();
        data['stockCount'] = requestedStock;
        data['stockCapacity'] = requestedStock;
        transaction.update(reference, data);
      });
    }
  }

  // Retires a gear item instead of deleting it, blocked if any booking is still open.
  Future<void> delete(String id) async {
    final activeBookings = await _firestore
        .collection('bookings')
        .where('gearId', isEqualTo: id)
        .where('status', whereIn: ['pending', 'paid', 'active'])
        .limit(1)
        .get();
    if (activeBookings.docs.isNotEmpty) {
      throw StateError(
        'Cannot retire gear while pending, paid, or active bookings exist.',
      );
    }
    await _firestore.collection('gear').doc(id).update({
      'condition': 'retired',
      'rentable': false,
      'paused': true,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Updates only condition and availability fields (used by Staff roles).
  Future<void> updateConditionAndAvailability({
    required String id,
    required String condition,
    required String conditionNotes,
    required bool underRepair,
    required bool paused,
    required bool rentable,
  }) async {
    final isUnavailableCondition =
        condition == 'damaged' ||
        condition == 'under_repair' ||
        condition == 'retired' ||
        underRepair;
    final effectiveRentable = !isUnavailableCondition && !paused && rentable;
    await _firestore.collection('gear').doc(id).update({
      'condition': condition,
      'conditionNotes': conditionNotes.trim(),
      'underRepair': underRepair || condition == 'under_repair',
      'paused': paused,
      'rentable': effectiveRentable,
      'isAvailable': effectiveRentable,
      'isPaused': paused,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}
