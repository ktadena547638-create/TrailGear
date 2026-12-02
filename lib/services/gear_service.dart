import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/gear_item.dart';

class GearService {
  GearService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  Stream<List<GearItem>> watchGear() => _firestore
      .collection('gear')
      .snapshots()
      .map((snapshot) => snapshot.docs.map(GearItem.fromDocument).toList())
      .distinct(listEquals);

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
}
