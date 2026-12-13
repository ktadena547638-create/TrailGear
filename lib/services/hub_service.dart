// Reads, creates, updates, and safely deletes rental hub locations in Firestore.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/hub.dart';

// Manages hubs and cascades status or name changes to linked gear listings.
class HubService {
  HubService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  // Streams all hubs in real time for maps, filters, and admin tables.
  Stream<List<Hub>> watchHubs() => _firestore
      .collection('hubs')
      .snapshots()
      .map((snapshot) => snapshot.docs.map(Hub.fromDocument).toList())
      .distinct(listEquals);

  // Adds a new hub document and returns its generated ID.
  Future<String> createHub(Hub hub) async {
    final doc = await _firestore.collection('hubs').add({
      ...hub.toMap(),
      'createdAt': FieldValue.serverTimestamp(),
    });
    return doc.id;
  }

  // Counts pending, paid, or active bookings at a hub before editing or closing it.
  Future<int> countOpenBookingsForHub(String hubId) async {
    final snapshot = await _firestore
        .collection('bookings')
        .where('hubId', isEqualTo: hubId)
        .where('status', whereIn: ['pending', 'paid', 'active'])
        .get();
    return snapshot.docs.length;
  }

  // Counts paid or active rentals that block hub deletion.
  Future<int> countInProgressBookingsForHub(String hubId) async {
    final snapshot = await _firestore
        .collection('bookings')
        .where('hubId', isEqualTo: hubId)
        .where('status', whereIn: ['paid', 'active'])
        .get();
    return snapshot.docs.length;
  }

  // Saves hub edits and pauses or unpauses linked gear when the hub status changes.
  Future<void> updateHub(Hub updated, {required Hub previous}) async {
    final batch = _firestore.batch();
    final hubRef = _firestore.collection('hubs').doc(updated.id);
    batch.update(hubRef, updated.toMap());

    final nameChanged = updated.name.trim() != previous.name.trim();
    final statusChanged = updated.status != previous.status;

    if (nameChanged || statusChanged) {
      final gearSnap = await _firestore
          .collection('gear')
          .where('hubId', isEqualTo: updated.id)
          .get();

      for (final doc in gearSnap.docs) {
        final data = doc.data();
        final updates = <String, Object?>{};
        if (nameChanged) {
          updates['hubName'] = updated.name.trim();
        }
        if (statusChanged) {
          // Pause gear automatically on hub closure, but only unpause items paused by the hub.
          if (updated.status == 'renovation' || updated.status == 'closed') {
            final isAlreadyPaused = data['paused'] as bool? ?? false;
            if (!isAlreadyPaused) {
              updates['paused'] = true;
              updates['pausedByHub'] = true;
            }
          } else if (updated.status == 'active') {
            final pausedByHub = data['pausedByHub'] as bool? ?? false;
            if (pausedByHub) {
              updates['paused'] = false;
              updates['pausedByHub'] = false;
            }
          }
        }
        if (updates.isNotEmpty) {
          updates['updatedAt'] = FieldValue.serverTimestamp();
          batch.update(doc.reference, updates);
        }
      }
    }

    await batch.commit();
  }

  // Deletes a hub, unassigns its staff/vendors, and retires its gear if no rentals are active.
  Future<void> deleteHub(String hubId) async {
    final inProgress = await countInProgressBookingsForHub(hubId);
    if (inProgress > 0) {
      throw StateError(
        'Cannot delete this hub while $inProgress paid or active rental(s) are in progress.',
      );
    }

    final vendorsSnap = await _firestore
        .collection('users')
        .where('assignedHubId', isEqualTo: hubId)
        .get();
    final gearSnap = await _firestore
        .collection('gear')
        .where('hubId', isEqualTo: hubId)
        .get();

    final batch = _firestore.batch();
    batch.delete(_firestore.collection('hubs').doc(hubId));

    for (final vendor in vendorsSnap.docs) {
      batch.update(vendor.reference, {
        'assignedHubId': FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    for (final gear in gearSnap.docs) {
      batch.update(gear.reference, {
        'condition': 'retired',
        'rentable': false,
        'paused': true,
        'pausedByHub': false,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    await batch.commit();
  }
}
