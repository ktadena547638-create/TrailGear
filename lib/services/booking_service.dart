// Manages gear reservations, cart checkouts, payments, pickups, returns, and schedule changes.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../models/booking.dart';
import '../models/booking_slot.dart';
import '../models/gear_add_on.dart';
import '../models/gear_item.dart';
import '../models/hub.dart';

// Handles Firestore transactions for the full booking lifecycle.
class BookingService {
  BookingService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  // Reserves a single gear item for a time window and locks its slot in a transaction.
  Future<String> reserve({
    required GearItem gear,
    required DateTime startAt,
    required String billingUnit,
    required int rentalUnits,
    int? days,
    int? hours,
    List<String> addOnIds = const [],
  }) async {
    final renter = _auth.currentUser;
    if (renter == null) {
      throw StateError('Sign in before booking gear.');
    }
    final useCombined = days != null || hours != null;
    final safeDays = (days ?? 0).clamp(0, 365);
    final safeHours = (hours ?? 0).clamp(0, 23);
    if (useCombined) {
      if (safeDays * 24 + safeHours < 1) {
        throw ArgumentError('Rental duration must be at least 1 hour.');
      }
    } else {
      _validateReservationParams(billingUnit, rentalUnits);
    }

    final rentalHours = useCombined
        ? safeDays * 24 + safeHours
        : (billingUnit == 'daily' ? rentalUnits * 24 : rentalUnits);
    final effectiveBillingUnit = useCombined
        ? ((safeDays > 0 && safeHours == 0) ? 'daily' : 'hourly')
        : billingUnit;
    final effectiveRentalUnits = useCombined
        ? (effectiveBillingUnit == 'daily' ? safeDays : rentalHours)
        : rentalUnits;
    final endAt = startAt.add(Duration(hours: rentalHours));
    final bookingRef = _firestore.collection('bookings').doc();
    final gearRef = _firestore.collection('gear').doc(gear.id);
    final userRef = _firestore.collection('users').doc(renter.uid);

    await _firestore.runTransaction((transaction) async {
      final gearSnap = await transaction.get(gearRef);
      if (!gearSnap.exists) {
        throw StateError('This gear listing no longer exists.');
      }
      final liveGear = GearItem.fromDocument(gearSnap);
      final hubRef = _firestore.collection('hubs').doc(liveGear.hubId);
      final hubSnap = await transaction.get(hubRef);
      if (!hubSnap.exists) {
        throw StateError('This rental hub is no longer available.');
      }
      final hub = Hub.fromDocument(hubSnap);
      if (!hub.isActive) {
        throw StateError(
          '${hub.name} is currently ${hub.statusLabel.toLowerCase()} and cannot accept new bookings.',
        );
      }
      if (!liveGear.canBeRented) {
        throw StateError(liveGear.availabilityMessage);
      }

      final slots = _parseSlots(gearSnap.data()?['occupiedSlots']);
      final capacity = liveGear.stockCapacity ?? liveGear.stockCount;
      if (!hasAvailableBookingCapacity(
        startAt: startAt,
        endAt: endAt,
        slots: slots,
        capacity: capacity,
      )) {
        throw StateError(
          'The selected pickup window is no longer available for this gear.',
        );
      }

      final userSnap = await transaction.get(userRef);
      final userData = userSnap.data() ?? const <String, dynamic>{};
      final renterName =
          (userData['displayName'] as String?)?.trim().isNotEmpty == true
          ? (userData['displayName'] as String).trim()
          : (renter.displayName?.trim().isNotEmpty == true
                ? renter.displayName!.trim()
                : 'TrailGear renter');
      final renterPhotoUrl =
          userData['selfieUrl'] as String? ?? renter.photoURL;

      final selectedAddOns = _resolveAddOns(liveGear, addOnIds);
      final agreedRate = effectiveBillingUnit == 'daily'
          ? liveGear.dailyRate
          : liveGear.hourlyRate;
      final addOnTotal = useCombined
          ? _sumCombinedAddOns(selectedAddOns, safeDays, safeHours)
          : _sumAddOns(selectedAddOns, effectiveBillingUnit, effectiveRentalUnits);
      final totalAmount = _roundCurrency(
        useCombined
            ? (safeDays * liveGear.dailyRate +
                  safeHours * liveGear.hourlyRate +
                  addOnTotal)
            : (agreedRate * effectiveRentalUnits + addOnTotal),
      );

      transaction.set(bookingRef, {
        'gearId': liveGear.id,
        'gearName': liveGear.name,
        'hubId': liveGear.hubId,
        'hubName': hub.name,
        'vendorUid': liveGear.vendorUid,
        'renterUid': renter.uid,
        'renterName': renterName,
        'renterPhotoUrl': ?renterPhotoUrl,
        'billingUnit': effectiveBillingUnit,
        'rentalUnits': effectiveRentalUnits,
        'rentalHours': rentalHours,
        'agreedRate': agreedRate,
        'totalAmount': totalAmount,
        'addOns': selectedAddOns.map((a) => a.toMap()).toList(),
        'status': 'pending_payment',
        'startAt': Timestamp.fromDate(startAt),
        'endAt': Timestamp.fromDate(endAt),
        'serverTimestamp': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      final rawSlots = List<Map<String, dynamic>>.from(
        (gearSnap.data()?['occupiedSlots'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e)),
      );
      rawSlots.add({
        'bookingId': bookingRef.id,
        'startAt': Timestamp.fromDate(startAt),
        'endAt': Timestamp.fromDate(endAt),
        'status': 'pending_payment',
      });
      transaction.update(gearRef, {
        'occupiedSlots': rawSlots,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });

    return bookingRef.id;
  }

  // Reserves multiple cart items in one transaction with optional per-item schedules.
  Future<Map<String, dynamic>> reserveCart({
    required List<Map<String, dynamic>> items,
    required DateTime startAt,
    required String billingUnit,
    required int rentalUnits,
  }) async {
    final renter = _auth.currentUser;
    if (renter == null) {
      throw StateError('Sign in before booking gear.');
    }
    if (items.isEmpty) {
      throw ArgumentError('Your rental cart is empty.');
    }
    _validateReservationParams(billingUnit, rentalUnits);

    final checkoutRef = _firestore.collection('checkouts').doc();
    final userRef = _firestore.collection('users').doc(renter.uid);

    final bookingIds = <String>[];
    var grandTotal = 0.0;

    await _firestore.runTransaction((transaction) async {
      final userSnap = await transaction.get(userRef);
      final userData = userSnap.data() ?? const <String, dynamic>{};
      final renterName =
          (userData['displayName'] as String?)?.trim().isNotEmpty == true
          ? (userData['displayName'] as String).trim()
          : (renter.displayName?.trim().isNotEmpty == true
                ? renter.displayName!.trim()
                : 'TrailGear renter');
      final renterPhotoUrl =
          userData['selfieUrl'] as String? ?? renter.photoURL;

      final gearSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final item in items) {
        final gearId = item['gearId'] as String? ?? '';
        if (gearId.isEmpty) {
          throw ArgumentError('Cart item is missing a gearId.');
        }
        gearSnaps.add(
          await transaction.get(_firestore.collection('gear').doc(gearId)),
        );
      }

      final hubSnaps = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final gearSnap in gearSnaps) {
        if (!gearSnap.exists) {
          throw StateError('One of the gear items in your cart no longer exists.');
        }
        final hubId = gearSnap.data()?['hubId'] as String? ?? '';
        if (hubId.isNotEmpty && !hubSnaps.containsKey(hubId)) {
          hubSnaps[hubId] = await transaction.get(
            _firestore.collection('hubs').doc(hubId),
          );
        }
      }

      grandTotal = 0;
      bookingIds.clear();

      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        final hasCombined = item['days'] != null || item['hours'] != null;
        final safeDays = ((item['days'] as num?)?.toInt() ?? 0).clamp(0, 365);
        final safeHours = ((item['hours'] as num?)?.toInt() ?? 0).clamp(0, 23);
        final itemBillingUnit = hasCombined
            ? ((safeDays > 0 && safeHours == 0) ? 'daily' : 'hourly')
            : ((item['billingUnit'] as String?) ?? billingUnit);
        final itemHours = hasCombined
            ? (safeDays * 24 + safeHours)
            : ((itemBillingUnit == 'daily'
                  ? ((item['rentalUnits'] as num?)?.toInt() ?? rentalUnits) * 24
                  : ((item['rentalUnits'] as num?)?.toInt() ?? rentalUnits)));
        final itemUnits = hasCombined
            ? (itemBillingUnit == 'daily' ? safeDays : itemHours)
            : ((item['rentalUnits'] as num?)?.toInt() ?? rentalUnits);
        if (hasCombined) {
          if (itemHours < 1) {
            throw ArgumentError('Rental duration must be at least 1 hour.');
          }
        } else {
          _validateReservationParams(itemBillingUnit, itemUnits);
        }
        final itemStartAt = (item['startAt'] as DateTime?) ?? startAt;
        final itemEndAt = itemStartAt.add(Duration(hours: itemHours));
        final scheduleMode =
            (item['scheduleMode'] as String?) ?? 'reserve';

        final gearSnap = gearSnaps[i];
        final liveGear = GearItem.fromDocument(gearSnap);
        final hubSnap = hubSnaps[liveGear.hubId];
        if (hubSnap == null || !hubSnap.exists) {
          throw StateError('A rental hub for your cart item is unavailable.');
        }
        final hub = Hub.fromDocument(hubSnap);
        if (!hub.isActive) {
          throw StateError(
            '${hub.name} is currently ${hub.statusLabel.toLowerCase()} and cannot accept bookings.',
          );
        }
        if (!liveGear.canBeRented) {
          throw StateError('${liveGear.name}: ${liveGear.availabilityMessage}');
        }

        final slots = _parseSlots(gearSnap.data()?['occupiedSlots']);
        final capacity = liveGear.stockCapacity ?? liveGear.stockCount;
        if (!hasAvailableBookingCapacity(
          startAt: itemStartAt,
          endAt: itemEndAt,
          slots: slots,
          capacity: capacity,
        )) {
          throw StateError(
            '${liveGear.name} does not have enough stock for the selected time window.',
          );
        }

        final addOnIds = (item['addOnIds'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList();
        final selectedAddOns = _resolveAddOns(liveGear, addOnIds);
        final agreedRate = itemBillingUnit == 'daily'
            ? liveGear.dailyRate
            : liveGear.hourlyRate;
        final addOnTotal = hasCombined
            ? _sumCombinedAddOns(selectedAddOns, safeDays, safeHours)
            : _sumAddOns(selectedAddOns, itemBillingUnit, itemUnits);
        final totalAmount = _roundCurrency(
          hasCombined
              ? (safeDays * liveGear.dailyRate +
                    safeHours * liveGear.hourlyRate +
                    addOnTotal)
              : (agreedRate * itemUnits + addOnTotal),
        );
        grandTotal = _roundCurrency(grandTotal + totalAmount);

        final bookingRef = _firestore.collection('bookings').doc();
        bookingIds.add(bookingRef.id);

        transaction.set(bookingRef, {
          'checkoutId': checkoutRef.id,
          'checkoutGroupId': checkoutRef.id,
          'scheduleMode': scheduleMode,
          'gearId': liveGear.id,
          'gearName': liveGear.name,
          'hubId': liveGear.hubId,
          'hubName': hub.name,
          'vendorUid': liveGear.vendorUid,
          'renterUid': renter.uid,
          'renterName': renterName,
          'renterPhotoUrl': ?renterPhotoUrl,
          'billingUnit': itemBillingUnit,
          'rentalUnits': itemUnits,
          'rentalHours': itemHours,
          'agreedRate': agreedRate,
          'totalAmount': totalAmount,
          'addOns': selectedAddOns.map((a) => a.toMap()).toList(),
          'status': 'pending_payment',
          'startAt': Timestamp.fromDate(itemStartAt),
          'endAt': Timestamp.fromDate(itemEndAt),
          'serverTimestamp': FieldValue.serverTimestamp(),
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });

        final rawSlots = List<Map<String, dynamic>>.from(
          (gearSnap.data()?['occupiedSlots'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e)),
        );
        rawSlots.add({
          'bookingId': bookingRef.id,
          'startAt': Timestamp.fromDate(itemStartAt),
          'endAt': Timestamp.fromDate(itemEndAt),
          'status': 'pending_payment',
        });
        transaction.update(gearSnap.reference, {
          'occupiedSlots': rawSlots,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      transaction.set(checkoutRef, {
        'renterUid': renter.uid,
        'bookingIds': bookingIds,
        'totalAmount': grandTotal,
        'status': 'pending_payment',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });

    return {
      'checkoutId': checkoutRef.id,
      'checkoutGroupId': checkoutRef.id,
      'bookingIds': bookingIds,
      'totalAmount': grandTotal,
    };
  }

  // Fetches all bookings belonging to a shared cart checkout group.
  Future<List<Booking>> getBookingsByGroup(String checkoutGroupId) async {
    final byGroup = await _firestore
        .collection('bookings')
        .where('checkoutGroupId', isEqualTo: checkoutGroupId)
        .get();
    if (byGroup.docs.isNotEmpty) {
      return byGroup.docs.map(Booking.fromDocument).toList();
    }
    final byCheckout = await _firestore
        .collection('bookings')
        .where('checkoutId', isEqualTo: checkoutGroupId)
        .get();
    return byCheckout.docs.map(Booking.fromDocument).toList();
  }

  // Confirms pickup for multiple paid bookings in sequence.
  Future<int> confirmPickupBatch(
    List<String> bookingIds, {
    bool qrVerified = false,
  }) async {
    var count = 0;
    for (final id in bookingIds) {
      await confirmPickup(id, qrVerified: qrVerified);
      count++;
    }
    return count;
  }

  static const Set<String> _prePickupStatuses = {
    'pending',
    'pending_payment',
    'awaiting_qr',
    'awaiting_qr_scan',
    'paid',
    'ready_for_pickup',
    'approved',
    'reserved',
  };

  static const Set<String> _paidStatuses = {
    'paid',
    'ready_for_pickup',
    'approved',
  };

  /// Atomically cancels one or more pre-pickup bookings for the signed-in renter,
  /// releases their `occupiedSlots` on gear, and writes persistent notifications
  /// for the renter, hub staff, and admins.
  Future<
    ({
      int cancelledCount,
      bool hadPaidItems,
      String itemSummary,
      String renterNotificationId,
      String renterNotificationTitle,
      String renterNotificationBody,
    })
  >
  cancelBookingByRenter({
    required List<String> bookingIds,
    String? reason,
  }) async {
    final renter = _auth.currentUser;
    if (renter == null) {
      throw StateError('Sign in before cancelling a booking.');
    }
    final uniqueIds = bookingIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (uniqueIds.isEmpty) {
      throw ArgumentError('Select at least one booking to cancel.');
    }
    final trimmedReason = reason?.trim() ?? '';

    var hadPaidItems = false;
    final cancelledDetails = <Map<String, dynamic>>[];

    await _firestore.runTransaction((transaction) async {
      hadPaidItems = false;
      cancelledDetails.clear();

      final bookingSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final id in uniqueIds) {
        final snap = await transaction.get(
          _firestore.collection('bookings').doc(id),
        );
        if (!snap.exists) {
          throw StateError('Booking no longer exists.');
        }
        final data = snap.data()!;
        if (data['renterUid'] != renter.uid) {
          throw StateError('You can only cancel your own bookings.');
        }
        final status = (data['status'] as String? ?? '').trim().toLowerCase();
        if (status == 'active' || status == 'in_use') {
          throw StateError(
            'This booking has already been handed over and cannot be cancelled.',
          );
        }
        if (status == 'returned') {
          throw StateError('Returned bookings cannot be cancelled.');
        }
        if (status == 'cancelled' || status == 'canceled') {
          throw StateError('This booking has already been cancelled.');
        }
        if (!_prePickupStatuses.contains(status)) {
          throw StateError('This booking can no longer be cancelled.');
        }
        bookingSnaps.add(snap);
      }

      final uniqueGearIds = bookingSnaps
          .map((s) => (s.data()?['gearId'] as String? ?? '').trim())
          .where((id) => id.isNotEmpty)
          .toSet();
      final gearSnaps = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final gearId in uniqueGearIds) {
        gearSnaps[gearId] = await transaction.get(
          _firestore.collection('gear').doc(gearId),
        );
      }

      final cancelledIdSet = uniqueIds.toSet();
      for (final snap in bookingSnaps) {
        final data = snap.data()!;
        final status = (data['status'] as String? ?? '').trim().toLowerCase();
        final isPaid = _paidStatuses.contains(status);
        if (isPaid) hadPaidItems = true;

        transaction.update(snap.reference, {
          'status': 'cancelled',
          'cancelledAt': FieldValue.serverTimestamp(),
          'cancelledBy': 'renter',
          'cancelledByUid': renter.uid,
          if (trimmedReason.isNotEmpty) 'cancelReason': trimmedReason,
          if (isPaid) 'refundStatus': 'pending_review',
          'updatedAt': FieldValue.serverTimestamp(),
        });

        cancelledDetails.add({'id': snap.id, ...data});
      }

      for (final entry in gearSnaps.entries) {
        if (!entry.value.exists) continue;
        final rawSlots = List<Map<String, dynamic>>.from(
          (entry.value.data()?['occupiedSlots'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e)),
        );
        rawSlots.removeWhere(
          (slot) => cancelledIdSet.contains(slot['bookingId']),
        );
        transaction.update(entry.value.reference, {
          'occupiedSlots': rawSlots,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });

    final first = cancelledDetails.first;
    final firstGearName =
        (first['gearName'] as String?)?.trim().isNotEmpty == true
        ? (first['gearName'] as String).trim()
        : 'Gear';
    final itemSummary = cancelledDetails.length == 1
        ? firstGearName
        : '$firstGearName + ${cancelledDetails.length - 1} more';
    final hubId = (first['hubId'] as String? ?? '').trim();
    final hubName = (first['hubName'] as String?)?.trim().isNotEmpty == true
        ? (first['hubName'] as String).trim()
        : 'Hub';
    final renterName =
        (first['renterName'] as String?)?.trim().isNotEmpty == true
        ? (first['renterName'] as String).trim()
        : (renter.displayName?.trim().isNotEmpty == true
              ? renter.displayName!.trim()
              : 'Renter');
    final startTs = first['startAt'];
    final startAt = startTs is Timestamp ? startTs.toDate() : DateTime.now();
    final scheduleText = DateFormat('MMM d, yyyy · h:mm a').format(startAt);
    final primaryId = first['id'] as String;
    final groupKey = uniqueIds.length == 1
        ? primaryId
        : (first['checkoutGroupId'] as String? ?? primaryId);
    final keySuffix = '${groupKey}_${uniqueIds.length}';
    final renterNotifId = 'cancel_renter_$keySuffix';
    final hubNotifId = 'cancel_hub_$keySuffix';

    const renterTitle = 'Booking cancelled';
    final renterBody =
        'Booking cancelled: $itemSummary. Slot released.${hadPaidItems ? ' Contact hub staff regarding payment.' : ''}';
    final staffTitle = 'Booking cancelled by $renterName';
    final staffBody =
        'Booking cancelled by $renterName: $itemSummary at $hubName ($scheduleText). Slot released.${trimmedReason.isNotEmpty ? ' Reason: $trimmedReason' : ''}';

    await _logNotificationWithId(
      docId: renterNotifId,
      title: renterTitle,
      message: renterBody,
      type: 'booking_cancelled',
      targetRole: 'renter_only',
      targetUid: renter.uid,
      hubId: hubId,
      relatedId: primaryId,
    );
    await _logNotificationWithId(
      docId: hubNotifId,
      title: staffTitle,
      message: staffBody,
      type: 'booking_cancelled',
      targetRole: 'admin_staff',
      hubId: hubId,
      relatedId: primaryId,
    );

    return (
      cancelledCount: cancelledDetails.length,
      hadPaidItems: hadPaidItems,
      itemSummary: itemSummary,
      renterNotificationId: renterNotifId,
      renterNotificationTitle: renterTitle,
      renterNotificationBody: renterBody,
    );
  }

  Future<void> _logNotificationWithId({
    required String docId,
    required String title,
    required String message,
    required String type,
    required String targetRole,
    String? targetUid,
    String? hubId,
    String? relatedId,
  }) async {
    try {
      final scope = switch (targetRole.trim().toLowerCase()) {
        'admin' || 'admin_only' => 'admin_only',
        'vendor' || 'staff' || 'admin_staff' => 'admin_staff',
        'renter' || 'renter_only' => 'renter_only',
        'staff_renter' => 'staff_renter',
        'all' || 'admin_staff_renter' => 'all',
        _ => targetRole,
      };
      await _firestore.collection('notifications').doc(docId).set({
        'title': title.length > 150 ? title.substring(0, 150) : title,
        'message': message.length > 500 ? message.substring(0, 500) : message,
        'type': type,
        'targetRole': scope,
        if (targetUid != null && targetUid.isNotEmpty) ...{
          'targetUserId': targetUid,
          'targetUid': targetUid,
        },
        if (hubId != null && hubId.isNotEmpty) 'hubId': hubId,
        if (relatedId != null && relatedId.isNotEmpty) 'relatedId': relatedId,
        'dedupeKey': docId,
        'readBy': <String>[],
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // Notification logging is best-effort and must not block transactions.
    }
  }

  // Cancels multiple paid pickup bookings, releases gear slots, and notifies users.
  Future<int> cancelPickupBatch(List<String> bookingIds) async {
    var count = 0;
    for (final id in bookingIds) {
      final booking = await getById(id);
      if (booking.status != BookingStatus.paid &&
          booking.status != BookingStatus.pending) {
        continue;
      }
      await applyChange(
        booking: booking,
        mode: 'cancel',
        preview: {'newTotal': 0.0, 'adjustment': -booking.totalAmount},
      );
      final shortId = id.length > 6
          ? id.substring(0, 6).toUpperCase()
          : id.toUpperCase();
      await _logNotification(
        title: 'Pickup #$shortId cancelled',
        message:
            'Pickup #$shortId (${booking.gearName}) was cancelled and stock was restored.',
        type: 'pickup_cancelled',
        targetRole: 'staff',
        targetUid: booking.renterUid,
        hubId: booking.hubId,
        relatedId: id,
      );
      count++;
    }
    return count;
  }

  // Marks multiple active bookings as returned in sequence.
  Future<int> returnRentalGroup(List<String> bookingIds) async {
    var count = 0;
    for (final id in bookingIds) {
      await returnRental(id);
      count++;
    }
    return count;
  }

  // Ends multiple active bookings early in sequence.
  Future<int> endSessionEarlyGroup(List<String> bookingIds) async {
    var count = 0;
    for (final id in bookingIds) {
      await endSessionEarly(id);
      count++;
    }
    return count;
  }

  // Ends an active rental early, restores gear stock, and logs notifications.
  Future<Map<String, dynamic>> endSessionEarly(String bookingId) async {
    final bookingRef = _firestore.collection('bookings').doc(bookingId);
    final result = await returnRental(bookingId);
    await bookingRef.update({
      'earlyReturnAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return result;
  }

  // Streams bookings placed by a specific renter.
  Stream<List<Booking>> watchRenterBookings(String uid) => _firestore
      .collection('bookings')
      .where('renterUid', isEqualTo: uid)
      .snapshots()
      .map((snapshot) => snapshot.docs.map(Booking.fromDocument).toList())
      .distinct(listEquals);

  // Streams bookings assigned to a specific vendor.
  Stream<List<Booking>> watchVendorBookings(String uid) => _firestore
      .collection('bookings')
      .where('vendorUid', isEqualTo: uid)
      .snapshots()
      .map((snapshot) => snapshot.docs.map(Booking.fromDocument).toList())
      .distinct(listEquals);

  // Streams all bookings across hubs for vendor, staff, and admin queues.
  Stream<List<Booking>> watchAllBookings() => _firestore
      .collection('bookings')
      .snapshots()
      .map((snapshot) => snapshot.docs.map(Booking.fromDocument).toList())
      .distinct(listEquals);

  // Streams occupied time slots from a gear document to check availability.
  Stream<List<BookingSlot>> watchGearBookings(String gearId) => _firestore
      .collection('gear')
      .doc(gearId)
      .snapshots()
      .map((snapshot) {
        final slots = snapshot.data()?['occupiedSlots'] as List<dynamic>? ?? [];
        return slots
            .map(
              (slot) =>
                  BookingSlot.fromMap(Map<String, dynamic>.from(slot as Map)),
            )
            .toList();
      })
      .distinct(listEquals);

  Future<Booking> getById(String bookingId) async {
    final snapshot = await _firestore
        .collection('bookings')
        .doc(bookingId)
        .get(const GetOptions(source: Source.server));
    if (!snapshot.exists) {
      throw StateError('The booking could not be loaded.');
    }
    return Booking.fromDocument(snapshot);
  }

  Future<Map<String, dynamic>> createPaymentIntent(String bookingId) async {
    throw UnsupportedError(
      'Stripe Cloud Functions are disabled in Spark mode. Enable SIMULATE_PAYMENTS.',
    );
  }

  Future<void> simulateEmulatorPayment(
    String bookingId, {
    required bool succeeds,
  }) async {
    await _settleBookings(
      [_firestore.collection('bookings').doc(bookingId)],
      succeeds: succeeds,
    );
  }

  Future<void> simulateEmulatorCheckout(
    String checkoutId, {
    required bool succeeds,
  }) async {
    final checkoutRef = _firestore.collection('checkouts').doc(checkoutId);
    final checkoutSnap = await checkoutRef.get();
    if (!checkoutSnap.exists) {
      throw StateError('This checkout session no longer exists.');
    }
    final bookingIds =
        (checkoutSnap.data()?['bookingIds'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList();
    if (bookingIds.isEmpty) {
      throw StateError('This checkout session has no bookings.');
    }
    await _settleBookings(
      bookingIds.map((id) => _firestore.collection('bookings').doc(id)).toList(),
      succeeds: succeeds,
      checkoutRef: checkoutRef,
    );
  }

  // Verifies payment on QR scan for any pending_payment bookings in the scanned pass.
  Future<void> verifyPaymentOnQrScan(List<String> bookingIds) async {
    if (bookingIds.isEmpty) return;
    await _settleBookings(
      bookingIds.map((id) => _firestore.collection('bookings').doc(id)).toList(),
      succeeds: true,
      qrVerified: true,
    );
  }

  // Marks bookings as paid or failed, updates gear slots, and writes test receipts.
  Future<void> _settleBookings(
    List<DocumentReference<Map<String, dynamic>>> bookingRefs, {
    required bool succeeds,
    DocumentReference<Map<String, dynamic>>? checkoutRef,
    bool qrVerified = false,
  }) async {
    await _firestore.runTransaction((transaction) async {
      final bookingSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];
      for (final ref in bookingRefs) {
        bookingSnaps.add(await transaction.get(ref));
      }

      final gearSnaps = <String, DocumentSnapshot<Map<String, dynamic>>>{};
      for (final bSnap in bookingSnaps) {
        if (!bSnap.exists) {
          throw StateError('Booking ${bSnap.id} no longer exists.');
        }
        final gearId = bSnap.data()?['gearId'] as String? ?? '';
        if (gearId.isNotEmpty && !gearSnaps.containsKey(gearId)) {
          gearSnaps[gearId] = await transaction.get(
            _firestore.collection('gear').doc(gearId),
          );
        }
      }

      final gearSlotsMap = <String, List<Map<String, dynamic>>>{};
      for (final entry in gearSnaps.entries) {
        gearSlotsMap[entry.key] = List<Map<String, dynamic>>.from(
          (entry.value.data()?['occupiedSlots'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e)),
        );
      }

      final newStatus = succeeds ? 'paid' : 'payment_failed';

      for (final bSnap in bookingSnaps) {
        final data = bSnap.data()!;
        final currentStatus = data['status'] as String?;
        if (currentStatus != 'pending' &&
            currentStatus != 'pending_payment') {
          continue;
        }
        final gearId = data['gearId'] as String? ?? '';

        transaction.update(bSnap.reference, {
          'status': newStatus,
          if (succeeds) ...{
            'paymentStatus': 'paid',
            'paymentMethod': 'TrailGear Pay / Pay at Hub',
            'paidAt': FieldValue.serverTimestamp(),
            if (qrVerified) ...{
              'qrVerified': true,
              'qrScannedAt': FieldValue.serverTimestamp(),
            },
          },
          'noMoneyMoved': true,
          'updatedAt': FieldValue.serverTimestamp(),
        });

        final slots = gearSlotsMap[gearId];
        if (slots != null) {
          if (succeeds) {
            for (final slot in slots) {
              if (slot['bookingId'] == bSnap.id) {
                slot['status'] = 'paid';
              }
            }
          } else {
            slots.removeWhere((slot) => slot['bookingId'] == bSnap.id);
          }
        }

        if (succeeds) {
          final receiptRef = _firestore.collection('test_inbox').doc();
          final agreedRate = (data['agreedRate'] as num?)?.toDouble() ?? 0;
          final rentalUnits = (data['rentalUnits'] as num?)?.toInt() ?? 1;
          final billingUnit = data['billingUnit'] as String? ?? 'hourly';
          final total = (data['totalAmount'] as num?)?.toDouble() ?? 0;
          final addOns = (data['addOns'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .toList();
          final items = <Map<String, dynamic>>[
            {
              'description':
                  '${data['gearName'] ?? 'Gear'} (${billingUnit == 'daily' ? 'Daily' : 'Hourly'})',
              'quantity': rentalUnits,
              'amount': _roundCurrency(agreedRate * rentalUnits),
            },
            for (final addOn in addOns)
              {
                'description': 'Add-on: ${addOn['name'] ?? 'Extra'}',
                'quantity': rentalUnits,
                'amount': _roundCurrency(
                  ((((billingUnit == 'daily'
                                  ? addOn['dailyRate']
                                  : addOn['hourlyRate']) as num?)
                              ?.toDouble() ??
                          0) *
                      rentalUnits),
                ),
              },
          ];

          transaction.set(receiptRef, {
            'type': 'payment',
            'noMoneyMoved': true,
            'bookingId': bSnap.id,
            'renterUid': data['renterUid'],
            'vendorUid': data['vendorUid'],
            'gearName': data['gearName'],
            'hubName': data['hubName'],
            'billingUnit': billingUnit,
            'rentalUnits': rentalUnits,
            'agreedRate': agreedRate,
            'total': total,
            'items': items,
            'createdAt': FieldValue.serverTimestamp(),
          });
        }
      }

      for (final entry in gearSlotsMap.entries) {
        final gearRef = gearSnaps[entry.key]?.reference;
        if (gearRef != null && gearSnaps[entry.key]!.exists) {
          transaction.update(gearRef, {
            'occupiedSlots': entry.value,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
      }

      if (checkoutRef != null) {
        transaction.update(checkoutRef, {
          'status': newStatus,
          'noMoneyMoved': true,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });

    if (succeeds) {
      for (final ref in bookingRefs) {
        final snap = await ref.get();
        final data = snap.data();
        if (data == null) continue;
        final shortId = snap.id.length > 6
            ? snap.id.substring(0, 6).toUpperCase()
            : snap.id.toUpperCase();
        final gearName = data['gearName'] as String? ?? 'Gear';
        final hubName = data['hubName'] as String? ?? 'Hub';
        await _logNotification(
          title: 'New booking #$shortId',
          message: 'New booking #$shortId for $gearName at $hubName',
          type: 'booking_created',
          targetRole: 'staff',
          targetUid: data['renterUid'] as String?,
          hubId: data['hubId'] as String?,
          relatedId: snap.id,
        );
      }
    }
  }

  Future<void> confirmPayment(String bookingId, String paymentIntentId) async {
    throw UnsupportedError(
      'Stripe Cloud Functions are disabled in Spark mode. Enable SIMULATE_PAYMENTS.',
    );
  }

  // Marks a paid booking as active upon pickup and notifies the renter.
  Future<void> confirmPickup(
    String bookingId, {
    bool qrVerified = false,
  }) async {
    final bookingRef = _firestore.collection('bookings').doc(bookingId);

    await _firestore.runTransaction((transaction) async {
      final bookingSnap = await transaction.get(bookingRef);
      if (!bookingSnap.exists) {
        throw StateError('Booking not found.');
      }
      final data = bookingSnap.data()!;
      final status = data['status'] as String?;
      final isPendingPickup =
          status == 'pending' ||
          status == 'pending_payment' ||
          status == 'awaiting_qr' ||
          status == 'awaiting_qr_scan';
      if (!isPendingPickup &&
          status != 'paid' &&
          status != 'ready_for_pickup' &&
          status != 'approved') {
        throw StateError(
          'Booking must be awaiting pickup before starting rental (current: $status).',
        );
      }

      final gearId = data['gearId'] as String? ?? '';
      final gearRef = _firestore.collection('gear').doc(gearId);
      final gearSnap = gearId.isNotEmpty
          ? await transaction.get(gearRef)
          : null;

      transaction.update(bookingRef, {
        'status': 'active',
        if (isPendingPickup) ...{
          'paymentStatus': 'paid',
          'paymentMethod': 'TrailGear Pay / Pay at Hub',
          'paidAt': FieldValue.serverTimestamp(),
          'noMoneyMoved': true,
        },
        'activatedAt': FieldValue.serverTimestamp(),
        'pickedUpAt': FieldValue.serverTimestamp(),
        if (qrVerified) ...{
          'qrVerified': true,
          'qrScannedAt': FieldValue.serverTimestamp(),
        },
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (gearSnap != null && gearSnap.exists) {
        final slots = List<Map<String, dynamic>>.from(
          (gearSnap.data()?['occupiedSlots'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e)),
        );
        for (final slot in slots) {
          if (slot['bookingId'] == bookingId) {
            slot['status'] = 'active';
          }
        }
        transaction.update(gearRef, {
          'occupiedSlots': slots,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });

    final snap = await bookingRef.get();
    final data = snap.data();
    if (data != null) {
      final shortId = bookingId.length > 6
          ? bookingId.substring(0, 6).toUpperCase()
          : bookingId.toUpperCase();
      final gearName = data['gearName'] as String? ?? 'Gear';
      await _logNotification(
        title: 'Rental #$shortId picked up',
        message: 'Rental #$shortId ($gearName) has been picked up.',
        type: 'pickup_confirmed',
        targetRole: 'staff',
        targetUid: data['renterUid'] as String?,
        hubId: data['hubId'] as String?,
        relatedId: bookingId,
      );
    }
  }

  // Validates a scanned QR pass and activates the rental in a single transaction.
  Future<void> verifyHandover({
    required String bookingId,
    required String renterUid,
    required String gearId,
    required int duration,
    required String serverTimestamp,
    String? billingUnit,
    int? rentalUnits,
    double? agreedRate,
    double? totalAmount,
    String? startAt,
    String? endAt,
    bool qrVerified = true,
  }) async {
    final bookingRef = _firestore.collection('bookings').doc(bookingId);
    final gearRef = _firestore.collection('gear').doc(gearId);

    await _firestore.runTransaction((transaction) async {
      final bookingSnap = await transaction.get(bookingRef);
      if (!bookingSnap.exists) {
        throw StateError('Booking not found.');
      }
      final data = bookingSnap.data()!;
      if (data['renterUid'] != renterUid || data['gearId'] != gearId) {
        throw StateError('Pass details do not match this booking.');
      }
      final status = data['status'] as String?;
      final isPendingPickup =
          status == 'pending' ||
          status == 'pending_payment' ||
          status == 'awaiting_qr' ||
          status == 'awaiting_qr_scan';
      if (!isPendingPickup &&
          status != 'paid' &&
          status != 'ready_for_pickup' &&
          status != 'approved') {
        throw StateError(
          'Booking must be awaiting pickup before handover (current: $status).',
        );
      }

      final gearSnap = await transaction.get(gearRef);
      final slots = List<Map<String, dynamic>>.from(
        (gearSnap.data()?['occupiedSlots'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e)),
      );
      for (final slot in slots) {
        if (slot['bookingId'] == bookingId) {
          slot['status'] = 'active';
        }
      }

      transaction.update(bookingRef, {
        'status': 'active',
        if (isPendingPickup) ...{
          'paymentStatus': 'paid',
          'paymentMethod': 'TrailGear Pay / Pay at Hub',
          'paidAt': FieldValue.serverTimestamp(),
          'noMoneyMoved': true,
        },
        'activatedAt': FieldValue.serverTimestamp(),
        'pickedUpAt': FieldValue.serverTimestamp(),
        if (qrVerified) ...{
          'qrVerified': true,
          'qrScannedAt': FieldValue.serverTimestamp(),
        },
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (gearSnap.exists) {
        transaction.update(gearRef, {
          'occupiedSlots': slots,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }

  // Completes an active rental, calculates any late fee after a 15-minute grace period, and frees the slot.
  Future<Map<String, dynamic>> returnRental(String bookingId) async {
    final bookingRef = _firestore.collection('bookings').doc(bookingId);
    var lateFeeAmount = 0.0;
    var lateFeeStatus = 'none';

    await _firestore.runTransaction((transaction) async {
      final bookingSnap = await transaction.get(bookingRef);
      if (!bookingSnap.exists) {
        throw StateError('Booking not found.');
      }
      final data = bookingSnap.data()!;
      final status = data['status'] as String?;
      if (status != 'active' && status != 'in_use') {
        throw StateError('Only active rentals can be returned.');
      }

      final gearId = data['gearId'] as String? ?? '';
      final gearRef = _firestore.collection('gear').doc(gearId);
      final gearSnap = gearId.isNotEmpty
          ? await transaction.get(gearRef)
          : null;

      final endAt = (data['endAt'] as Timestamp?)?.toDate() ?? DateTime.now();
      final now = DateTime.now();
      if (now.isAfter(endAt)) {
        final overdueSeconds = now.difference(endAt).inSeconds;
        if (overdueSeconds > 0) {
          final lateHours = (overdueSeconds / 3600).ceil();
          lateFeeAmount = _roundCurrency(lateHours * 10.0);
          if (lateFeeAmount > 0) {
            lateFeeStatus = 'simulated_charged';
          }
        }
      }

      final totalAmount = (data['totalAmount'] as num?)?.toDouble() ?? 0;
      final finalTotal = _roundCurrency(totalAmount + lateFeeAmount);

      transaction.update(bookingRef, {
        'status': 'returned',
        'returnedAt': FieldValue.serverTimestamp(),
        'lateFeeAmount': lateFeeAmount,
        'lateFeeStatus': lateFeeStatus,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (gearSnap != null && gearSnap.exists) {
        final slots = List<Map<String, dynamic>>.from(
          (gearSnap.data()?['occupiedSlots'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e)),
        )..removeWhere((slot) => slot['bookingId'] == bookingId);

        transaction.update(gearRef, {
          'occupiedSlots': slots,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      final receiptRef = _firestore.collection('test_inbox').doc();
      transaction.set(receiptRef, {
        'type': 'return',
        'noMoneyMoved': true,
        'bookingId': bookingId,
        'renterUid': data['renterUid'],
        'vendorUid': data['vendorUid'],
        'gearName': data['gearName'],
        'hubName': data['hubName'],
        'billingUnit': data['billingUnit'],
        'rentalUnits': data['rentalUnits'],
        'agreedRate': data['agreedRate'],
        'total': finalTotal,
        'items': [
          {'description': 'Rental total', 'amount': totalAmount},
          if (lateFeeAmount > 0)
            {'description': 'Late return fee', 'amount': lateFeeAmount},
        ],
        'createdAt': FieldValue.serverTimestamp(),
      });

      final revenueRef = _firestore.collection('vendorRevenue').doc(bookingId);
      transaction.set(revenueRef, {
        'bookingId': bookingId,
        'vendorUid': data['vendorUid'],
        'hubId': data['hubId'],
        'gearId': gearId,
        'amount': finalTotal,
        'lateFeeAmount': lateFeeAmount,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });

    final snap = await bookingRef.get();
    final data = snap.data();
    if (data != null) {
      final shortId = bookingId.length > 6
          ? bookingId.substring(0, 6).toUpperCase()
          : bookingId.toUpperCase();
      final gearName = data['gearName'] as String? ?? 'Gear';
      await _logNotification(
        title: 'Rental #$shortId returned',
        message: 'Rental #$shortId ($gearName) has been returned.',
        type: 'rental_returned',
        targetRole: 'staff',
        targetUid: data['renterUid'] as String?,
        hubId: data['hubId'] as String?,
        relatedId: bookingId,
      );
    }

    return {
      'lateFeeAmount': lateFeeAmount,
      'lateFeeStatus': lateFeeStatus,
    };
  }

  Future<void> _logNotification({
    required String title,
    required String message,
    required String type,
    required String targetRole,
    String? targetUid,
    String? hubId,
    String? relatedId,
  }) async {
    try {
      final scope = switch (targetRole.trim().toLowerCase()) {
        'admin' || 'admin_only' => 'admin_only',
        'vendor' || 'staff' || 'admin_staff' => 'admin_staff',
        'renter' || 'renter_only' => 'renter_only',
        'staff_renter' => 'staff_renter',
        'all' || 'admin_staff_renter' => 'all',
        _ => targetRole,
      };
      await _firestore.collection('notifications').add({
        'title': title,
        'message': message,
        'type': type,
        'targetRole': scope,
        if (targetUid != null && targetUid.isNotEmpty) ...{
          'targetUserId': targetUid,
          'targetUid': targetUid,
        },
        if (hubId != null && hubId.isNotEmpty) 'hubId': hubId,
        if (relatedId != null && relatedId.isNotEmpty) 'relatedId': relatedId,
        'readBy': <String>[],
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // Notification logging is best-effort and must not block transactions.
    }
  }

  // Calculates the price difference and checks slot availability before changing or cancelling a booking.
  Future<Map<String, dynamic>> previewChange({
    required Booking booking,
    required String mode,
    int? rentalUnits,
    int? days,
    int? hours,
    DateTime? startAt,
  }) async {
    if (mode == 'cancel') {
      if (booking.status == BookingStatus.active) {
        throw StateError('Active rentals cannot be cancelled.');
      }
      final adjustment = booking.status == BookingStatus.paid
          ? -booking.totalAmount
          : 0.0;
      return {
        'newTotal': 0.0,
        'adjustment': _roundCurrency(adjustment),
        'expectedTotalAmount': 0.0,
        'expectedStartAtMillis': booking.startAt.millisecondsSinceEpoch,
        'expectedEndAtMillis': booking.endAt.millisecondsSinceEpoch,
      };
    }

    final useCombined = days != null || hours != null;
    final safeDays = (days ?? 0).clamp(0, 365);
    final safeHours = (hours ?? 0).clamp(0, 23);
    final newUnits = rentalUnits ?? booking.rentalUnits;
    if (useCombined) {
      if (safeDays * 24 + safeHours < 1) {
        throw ArgumentError('Duration must be at least 1 hour.');
      }
    } else if (newUnits < 1) {
      throw ArgumentError('Duration must be at least 1 unit.');
    }

    final gearSnap = await _firestore.collection('gear').doc(booking.gearId).get();
    if (!gearSnap.exists) {
      throw StateError('This gear listing no longer exists.');
    }
    final liveGear = GearItem.fromDocument(gearSnap);

    final newStart = startAt ?? booking.startAt;
    final newHours = useCombined
        ? (safeDays * 24 + safeHours)
        : (booking.billingUnit == 'daily' ? newUnits * 24 : newUnits);
    if (mode == 'extend' && newHours < booking.rentalHours) {
      throw ArgumentError('Active rentals can only be extended, not shortened.');
    }
    final newBillingUnit = useCombined
        ? ((safeDays > 0 && safeHours == 0) ? 'daily' : 'hourly')
        : booking.billingUnit;
    final resolvedUnits = useCombined
        ? (newBillingUnit == 'daily' ? safeDays : newHours)
        : newUnits;
    final resolvedRate = newBillingUnit == 'daily'
        ? liveGear.dailyRate
        : liveGear.hourlyRate;
    final newEnd = newStart.add(Duration(hours: newHours));
    final addOnTotal = useCombined
        ? _sumCombinedAddOns(booking.addOns, safeDays, safeHours)
        : _sumAddOns(booking.addOns, booking.billingUnit, newUnits);
    final newTotal = _roundCurrency(
      useCombined
          ? (safeDays * liveGear.dailyRate +
                safeHours * liveGear.hourlyRate +
                addOnTotal)
          : (booking.agreedRate * newUnits + addOnTotal),
    );
    final adjustment = booking.status == BookingStatus.pending
        ? 0.0
        : _roundCurrency(newTotal - booking.totalAmount);

    final slots = _parseSlots(gearSnap.data()?['occupiedSlots'])
        .where((s) => s.bookingId != booking.id)
        .toList();
    final capacity = liveGear.stockCapacity ?? liveGear.stockCount;
    if (!hasAvailableBookingCapacity(
      startAt: newStart,
      endAt: newEnd,
      slots: slots,
      capacity: capacity,
    )) {
      throw StateError('The updated time window is unavailable.');
    }

    return {
      'newTotal': newTotal,
      'adjustment': adjustment,
      'expectedTotalAmount': newTotal,
      'expectedStartAtMillis': newStart.millisecondsSinceEpoch,
      'expectedEndAtMillis': newEnd.millisecondsSinceEpoch,
      'expectedBillingUnit': newBillingUnit,
      'expectedRentalUnits': resolvedUnits,
      'expectedRentalHours': newHours,
      'expectedAgreedRate': useCombined ? resolvedRate : booking.agreedRate,
    };
  }

  // Applies a confirmed reschedule or cancellation and records any simulated refund or charge.
  Future<Map<String, dynamic>> applyChange({
    required Booking booking,
    required String mode,
    required Map<String, dynamic> preview,
    int? rentalUnits,
    DateTime? startAt,
  }) async {
    final bookingRef = _firestore.collection('bookings').doc(booking.id);
    final gearRef = _firestore.collection('gear').doc(booking.gearId);
    var resultStatus = booking.status.name;

    await _firestore.runTransaction((transaction) async {
      final bookingSnap = await transaction.get(bookingRef);
      if (!bookingSnap.exists) {
        throw StateError('Booking no longer exists.');
      }
      final gearSnap = await transaction.get(gearRef);
      final data = bookingSnap.data()!;
      final currentStatus = data['status'] as String? ?? 'pending';

      final rawSlots = gearSnap.exists
          ? List<Map<String, dynamic>>.from(
              (gearSnap.data()?['occupiedSlots'] as List<dynamic>? ?? const [])
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e)),
            )
          : <Map<String, dynamic>>[];

      if (mode == 'cancel') {
        if (currentStatus == 'active' || currentStatus == 'returned') {
          throw StateError('This booking can no longer be cancelled.');
        }
        resultStatus = 'cancelled';
        rawSlots.removeWhere((slot) => slot['bookingId'] == booking.id);
        transaction.update(bookingRef, {
          'status': 'cancelled',
          'updatedAt': FieldValue.serverTimestamp(),
        });
        if (gearSnap.exists) {
          transaction.update(gearRef, {
            'occupiedSlots': rawSlots,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
        if (currentStatus == 'paid') {
          final receiptRef = _firestore.collection('test_inbox').doc();
          transaction.set(receiptRef, {
            'type': 'adjustment',
            'noMoneyMoved': true,
            'bookingId': booking.id,
            'renterUid': data['renterUid'],
            'vendorUid': data['vendorUid'],
            'gearName': data['gearName'],
            'hubName': data['hubName'],
            'billingUnit': data['billingUnit'],
            'rentalUnits': data['rentalUnits'],
            'agreedRate': data['agreedRate'],
            'total': -(data['totalAmount'] as num? ?? 0),
            'items': [
              {
                'description': 'Simulated cancellation refund',
                'amount': -(data['totalAmount'] as num? ?? 0),
              },
            ],
            'createdAt': FieldValue.serverTimestamp(),
          });
        }
        return;
      }

      final newUnits =
          (preview['expectedRentalUnits'] as num?)?.toInt() ??
          rentalUnits ??
          booking.rentalUnits;
      final newStart = DateTime.fromMillisecondsSinceEpoch(
        preview['expectedStartAtMillis'] as int,
      );
      final newEnd = DateTime.fromMillisecondsSinceEpoch(
        preview['expectedEndAtMillis'] as int,
      );
      final newTotal = (preview['expectedTotalAmount'] as num).toDouble();
      final newHours =
          (preview['expectedRentalHours'] as num?)?.toInt() ??
          (booking.billingUnit == 'daily' ? newUnits * 24 : newUnits);
      final newBillingUnit =
          (preview['expectedBillingUnit'] as String?) ?? booking.billingUnit;
      final newAgreedRate =
          (preview['expectedAgreedRate'] as num?)?.toDouble() ??
          booking.agreedRate;

      if (gearSnap.exists) {
        final liveGear = GearItem.fromDocument(gearSnap);
        final otherSlots = _parseSlots(gearSnap.data()?['occupiedSlots'])
            .where((s) => s.bookingId != booking.id)
            .toList();
        final capacity = liveGear.stockCapacity ?? liveGear.stockCount;
        if (!hasAvailableBookingCapacity(
          startAt: newStart,
          endAt: newEnd,
          slots: otherSlots,
          capacity: capacity,
        )) {
          throw StateError('The updated time window is no longer available.');
        }

        for (final slot in rawSlots) {
          if (slot['bookingId'] == booking.id) {
            slot['startAt'] = Timestamp.fromDate(newStart);
            slot['endAt'] = Timestamp.fromDate(newEnd);
          }
        }
        transaction.update(gearRef, {
          'occupiedSlots': rawSlots,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      final previousTotal = (data['totalAmount'] as num?)?.toDouble() ?? 0;
      transaction.update(bookingRef, {
        'billingUnit': newBillingUnit,
        'rentalUnits': newUnits,
        'rentalHours': newHours,
        'agreedRate': newAgreedRate,
        'startAt': Timestamp.fromDate(newStart),
        'endAt': Timestamp.fromDate(newEnd),
        'totalAmount': newTotal,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      final diff = _roundCurrency(newTotal - previousTotal);
      if (currentStatus == 'paid' || currentStatus == 'active') {
        if (diff != 0) {
          final receiptRef = _firestore.collection('test_inbox').doc();
          transaction.set(receiptRef, {
            'type': 'adjustment',
            'noMoneyMoved': true,
            'bookingId': booking.id,
            'renterUid': data['renterUid'],
            'vendorUid': data['vendorUid'],
            'gearName': data['gearName'],
            'hubName': data['hubName'],
            'billingUnit': data['billingUnit'],
            'rentalUnits': newUnits,
            'agreedRate': data['agreedRate'],
            'total': diff,
            'items': [
              {
                'description': diff > 0
                    ? 'Simulated extension charge'
                    : 'Simulated shortening refund',
                'amount': diff,
              },
            ],
            'createdAt': FieldValue.serverTimestamp(),
          });
        }
      }
    });

    return {'status': resultStatus, 'noMoneyMoved': true};
  }

  void _validateReservationParams(String billingUnit, int rentalUnits) {
    if (billingUnit != 'hourly' && billingUnit != 'daily') {
      throw ArgumentError('Unsupported billing unit: $billingUnit');
    }
    if (rentalUnits < 1) {
      throw ArgumentError('Rental duration must be at least 1.');
    }
  }

  List<BookingSlot> _parseSlots(dynamic rawSlots) {
    if (rawSlots is! List) return const [];
    return rawSlots
        .whereType<Map>()
        .map((slot) => BookingSlot.fromMap(Map<String, dynamic>.from(slot)))
        .toList();
  }

  List<GearAddOn> _resolveAddOns(GearItem gear, List<String> addOnIds) {
    if (addOnIds.isEmpty) return const [];
    final idSet = addOnIds.toSet();
    return gear.addOns.where((a) => idSet.contains(a.id)).toList();
  }

  double _sumAddOns(
    List<GearAddOn> addOns,
    String billingUnit,
    int rentalUnits,
  ) {
    var sum = 0.0;
    for (final addOn in addOns) {
      final rate = billingUnit == 'daily' ? addOn.dailyRate : addOn.hourlyRate;
      sum += rate * rentalUnits;
    }
    return sum;
  }

  double _sumCombinedAddOns(List<GearAddOn> addOns, int days, int hours) {
    var sum = 0.0;
    for (final addOn in addOns) {
      sum += addOn.dailyRate * days + addOn.hourlyRate * hours;
    }
    return sum;
  }

  double _roundCurrency(double value) => (value * 100).round() / 100;
}
