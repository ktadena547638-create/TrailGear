import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

class AdminService {
  AdminService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  Future<Map<String, dynamic>> getDashboard(int periodDays) async {
    final cutoff = DateTime.now().subtract(Duration(days: periodDays));
    final gearSnap = await _firestore.collection('gear').get();
    final bookingsSnap = await _firestore
        .collection('bookings')
        .where('status', isEqualTo: 'returned')
        .get();

    var good = 0;
    var fairWorn = 0;
    var damaged = 0;
    var underRepair = 0;
    var retired = 0;

    final gearNames = <String, String>{};
    final rentalCounts = <String, int>{};

    for (final doc in gearSnap.docs) {
      final data = doc.data();
      final name = data['name'] as String? ?? 'Gear';
      gearNames[doc.id] = name;
      rentalCounts[doc.id] = 0;

      final condition = data['condition'] as String? ?? 'good';
      final repairing = data['underRepair'] as bool? ?? false;
      switch (condition) {
        case 'good':
          good++;
        case 'fair_worn':
          fairWorn++;
        case 'damaged':
          damaged++;
        case 'retired':
          retired++;
      }
      if (repairing) {
        underRepair++;
      }
    }

    var completedRentals = 0;
    for (final doc in bookingsSnap.docs) {
      final data = doc.data();
      final returnedAt =
          (data['returnedAt'] as Timestamp?)?.toDate() ??
          (data['createdAt'] as Timestamp?)?.toDate();
      if (returnedAt != null && returnedAt.isBefore(cutoff)) {
        continue;
      }
      completedRentals++;
      final gearId = data['gearId'] as String? ?? '';
      final gearName = data['gearName'] as String? ?? 'Gear';
      if (gearId.isNotEmpty) {
        gearNames.putIfAbsent(gearId, () => gearName);
        rentalCounts[gearId] = (rentalCounts[gearId] ?? 0) + 1;
      }
    }

    final usageEntries = rentalCounts.entries
        .map(
          (entry) => <String, dynamic>{
            'gearId': entry.key,
            'name': gearNames[entry.key] ?? 'Gear',
            'completedRentals': entry.value,
          },
        )
        .toList();

    final usedEntries =
        usageEntries
            .where((entry) => (entry['completedRentals'] as int) > 0)
            .toList()
          ..sort(
            (a, b) => (b['completedRentals'] as int).compareTo(
              a['completedRentals'] as int,
            ),
          );

    final leastUsed = [...usageEntries]
      ..sort(
        (a, b) => (a['completedRentals'] as int).compareTo(
          b['completedRentals'] as int,
        ),
      );

    return {
      'completedRentals': completedRentals,
      'mostUsed': usedEntries.take(5).toList(),
      'leastUsed': completedRentals == 0
          ? const <Map<String, dynamic>>[]
          : leastUsed.take(5).toList(),
      'conditions': {
        'good': good,
        'fairWorn': fairWorn,
        'damaged': damaged,
        'underRepair': underRepair,
        'retired': retired,
      },
    };
  }

  Stream<List<Map<String, dynamic>>> watchUsers() => _firestore
      .collection('users')
      .snapshots()
      .map(
        (snapshot) => snapshot.docs
            .map((doc) => <String, dynamic>{'uid': doc.id, ...doc.data()})
            .toList(),
      )
      .distinct(listEquals);

  Future<void> updateUserRole({
    required String targetUid,
    required String role,
    required String currentAdminUid,
    String? assignedHubId,
  }) async {
    if (!const {'renter', 'vendor', 'admin'}.contains(role)) {
      throw ArgumentError('Unsupported role: $role');
    }
    if (targetUid == currentAdminUid && role != 'admin') {
      final admins = await _firestore
          .collection('users')
          .where('role', isEqualTo: 'admin')
          .get();
      if (admins.docs.length <= 1) {
        throw StateError(
          'Cannot demote the last remaining admin. Promote another admin first.',
        );
      }
    }
    final updates = <String, Object?>{
      'role': role,
      'updatedAt': FieldValue.serverTimestamp(),
      if (role == 'vendor' &&
          assignedHubId != null &&
          assignedHubId.trim().isNotEmpty)
        'assignedHubId': assignedHubId.trim()
      else
        'assignedHubId': FieldValue.delete(),
    };
    await _firestore.collection('users').doc(targetUid).update(updates);
  }
}
