// Provides admin dashboard analytics, user role management, and account moderation.
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'notification_service.dart';

// Handles Firestore queries and updates reserved for admin users.
class AdminService {
  AdminService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  // Aggregates gear condition counts and most/least rented items over the last N days.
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

    // Tally fleet conditions and initialize zero rental counts for every gear item.
    for (final doc in gearSnap.docs) {
      final data = doc.data();
      final rawName =
          (data['name'] as String? ?? data['title'] as String? ?? '').trim();
      final name = rawName.isEmpty ? 'Unnamed Gear' : rawName;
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

    // Count completed rentals that fall within the selected time window.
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
      final rawGearName = (data['gearName'] as String? ?? '').trim();
      final gearName = rawGearName.isEmpty ? 'Unnamed Gear' : rawGearName;
      if (gearId.isNotEmpty) {
        gearNames.putIfAbsent(gearId, () => gearName);
        rentalCounts[gearId] = (rentalCounts[gearId] ?? 0) + 1;
      }
    }

    final usageEntries = rentalCounts.entries
        .map(
          (entry) => <String, dynamic>{
            'gearId': entry.key,
            'name': (gearNames[entry.key] ?? '').trim().isEmpty
                ? 'Unnamed Gear'
                : gearNames[entry.key]!,
            'completedRentals': entry.value,
          },
        )
        .toList();

    final sortedDesc = [...usageEntries]
      ..sort((a, b) {
        final cmp = (b['completedRentals'] as int).compareTo(
          a['completedRentals'] as int,
        );
        if (cmp != 0) return cmp;
        return (a['name'] as String).toLowerCase().compareTo(
          (b['name'] as String).toLowerCase(),
        );
      });

    List<Map<String, dynamic>> mostUsed = const [];
    List<Map<String, dynamic>> leastUsed = const [];

    // Show only the single highest-rented item (or ties) and single lowest-rented item (or ties).
    if (completedRentals > 0 && sortedDesc.isNotEmpty) {
      final highestCount = sortedDesc.first['completedRentals'] as int;
      final lowestCount = sortedDesc.last['completedRentals'] as int;
      if (highestCount > 0) {
        mostUsed = sortedDesc
            .where((entry) => entry['completedRentals'] == highestCount)
            .toList();
      }
      if (highestCount != lowestCount) {
        leastUsed = sortedDesc
            .where((entry) => entry['completedRentals'] == lowestCount)
            .toList()
          ..sort(
            (a, b) => (a['name'] as String).toLowerCase().compareTo(
              (b['name'] as String).toLowerCase(),
            ),
          );
      }
    }

    return {
      'completedRentals': completedRentals,
      'mostUsed': mostUsed,
      'leastUsed': leastUsed,
      'conditions': {
        'good': good,
        'fairWorn': fairWorn,
        'damaged': damaged,
        'underRepair': underRepair,
        'retired': retired,
      },
    };
  }

  // Streams all user documents for the admin user management tab.
  Stream<List<Map<String, dynamic>>> watchUsers() => _firestore
      .collection('users')
      .snapshots()
      .map(
        (snapshot) => snapshot.docs
            .map((doc) => <String, dynamic>{'uid': doc.id, ...doc.data()})
            .toList(),
      )
      .distinct(listEquals);

  // Changes a user's role and hub assignment, preventing removal of the last admin.
  Future<void> updateUserRole({
    required String targetUid,
    required String role,
    required String currentAdminUid,
    String? assignedHubId,
  }) async {
    final normalizedRole = role == 'vendor' ? 'staff' : role;
    if (!const {'renter', 'staff', 'admin'}.contains(normalizedRole)) {
      throw ArgumentError('Unsupported role: $role');
    }
    if (targetUid == currentAdminUid && normalizedRole != 'admin') {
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
    // Clear assignedHubId when switching a user back to renter or admin.
    final updates = <String, Object?>{
      'role': normalizedRole,
      'updatedAt': FieldValue.serverTimestamp(),
      if (normalizedRole == 'staff' &&
          assignedHubId != null &&
          assignedHubId.trim().isNotEmpty)
        'assignedHubId': assignedHubId.trim()
      else
        'assignedHubId': FieldValue.delete(),
    };
    await _firestore
        .collection('users')
        .doc(targetUid)
        .update(updates)
        .timeout(
          const Duration(seconds: 12),
          onTimeout: () => throw StateError(
            'Role update timed out. Check your connection and try again.',
          ),
        );
  }

  // Suspends or reactivates a user account while blocking self-blacklisting.
  Future<void> setUserBlacklisted({
    required String targetUid,
    required bool isBlacklisted,
    required String currentAdminUid,
  }) async {
    if (targetUid == currentAdminUid && isBlacklisted) {
      throw StateError('You cannot blacklist your own admin account.');
    }
    await _firestore.collection('users').doc(targetUid).update({
      'isBlacklisted': isBlacklisted,
      'status': isBlacklisted ? 'blacklisted' : 'active',
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  // Deletes a user's Firestore profile and purges their per-user notifications (blocked for the active admin).
  Future<void> removeUserAccount({
    required String targetUid,
    required String currentAdminUid,
  }) async {
    if (targetUid == currentAdminUid) {
      throw StateError('You cannot remove your own admin account.');
    }
    NotificationService.clearPopupTrackingForUser(targetUid);
    await NotificationService().purgeUserNotifications(targetUid);
    await _firestore.collection('users').doc(targetUid).delete();
  }

  // Assigns unique 6-digit public IDs to older user records that do not have one yet.
  Future<void> backfillMissingPublicIds(List<Map<String, dynamic>> users) async {
    final missing = users.where((u) {
      final pid = u['publicId'] as String?;
      return (pid == null || pid.isEmpty) && u['isDeleted'] != true;
    }).toList();
    if (missing.isEmpty) return;

    final existingIds = users
        .map((u) => u['publicId'] as String?)
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet();
    final random = math.Random.secure();
    for (final user in missing) {
      final uid = user['uid'] as String?;
      if (uid == null || uid.isEmpty) continue;
      String candidate;
      do {
        candidate = (100000 + random.nextInt(900000)).toString();
      } while (existingIds.contains(candidate));
      existingIds.add(candidate);
      try {
        await _firestore.collection('users').doc(uid).update({
          'publicId': candidate,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {
        // Ignore transient write errors during background backfill.
      }
    }
  }

  // Migrates any legacy vendor user documents to the unified staff role.
  Future<void> migrateLegacyVendorRoles(
    List<Map<String, dynamic>> users,
  ) async {
    final legacyVendors = users.where((u) {
      final role = (u['role'] as String? ?? '').toLowerCase();
      return role == 'vendor' && u['isDeleted'] != true;
    }).toList();
    for (final user in legacyVendors) {
      final uid = user['uid'] as String?;
      if (uid == null || uid.isEmpty) continue;
      try {
        await _firestore.collection('users').doc(uid).update({
          'role': 'staff',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {
        // Ignore transient write errors during background migration.
      }
    }
  }
}
