import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/booking.dart';
import '../models/booking_slot.dart';
import '../models/gear_add_on.dart';
import '../models/gear_item.dart';
import '../models/hub.dart';

class BookingService {
  BookingService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  Future<String> reserve({
    required GearItem gear,
    required DateTime startAt,
    required String billingUnit,
    required int rentalUnits,
    List<String> addOnIds = const [],
  }) async {
    final renter = _auth.currentUser;
    if (renter == null) {
      throw StateError('Sign in before booking gear.');
    }
    _validateReservationParams(billingUnit, rentalUnits);

    final rentalHours = billingUnit == 'daily'
        ? rentalUnits * 24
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
      final agreedRate = billingUnit == 'daily'
          ? liveGear.dailyRate
          : liveGear.hourlyRate;
      final addOnTotal = _sumAddOns(selectedAddOns, billingUnit, rentalUnits);
      final totalAmount = _roundCurrency(agreedRate * rentalUnits + addOnTotal);

      transaction.set(bookingRef, {
        'gearId': liveGear.id,
        'gearName': liveGear.name,
        'hubId': liveGear.hubId,
        'hubName': hub.name,
        'vendorUid': liveGear.vendorUid,
        'renterUid': renter.uid,
        'renterName': renterName,
        'renterPhotoUrl': ?renterPhotoUrl,
        'billingUnit': billingUnit,
        'rentalUnits': rentalUnits,
        'rentalHours': rentalHours,
        'agreedRate': agreedRate,
        'totalAmount': totalAmount,
        'addOns': selectedAddOns.map((a) => a.toMap()).toList(),
        'status': 'pending',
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
        'status': 'pending',
      });
      transaction.update(gearRef, {
        'occupiedSlots': rawSlots,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });

    return bookingRef.id;
  }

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

    final rentalHours = billingUnit == 'daily'
        ? rentalUnits * 24
        : rentalUnits;
    final endAt = startAt.add(Duration(hours: rentalHours));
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
          startAt: startAt,
          endAt: endAt,
          slots: slots,
          capacity: capacity,
        )) {
          throw StateError(
            '${liveGear.name} does not have enough stock for the selected time window.',
          );
        }

        final addOnIds = (items[i]['addOnIds'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList();
        final selectedAddOns = _resolveAddOns(liveGear, addOnIds);
        final agreedRate = billingUnit == 'daily'
            ? liveGear.dailyRate
            : liveGear.hourlyRate;
        final addOnTotal = _sumAddOns(selectedAddOns, billingUnit, rentalUnits);
        final totalAmount = _roundCurrency(
          agreedRate * rentalUnits + addOnTotal,
        );
        grandTotal = _roundCurrency(grandTotal + totalAmount);

        final bookingRef = _firestore.collection('bookings').doc();
        bookingIds.add(bookingRef.id);

        transaction.set(bookingRef, {
          'checkoutId': checkoutRef.id,
          'gearId': liveGear.id,
          'gearName': liveGear.name,
          'hubId': liveGear.hubId,
          'hubName': hub.name,
          'vendorUid': liveGear.vendorUid,
          'renterUid': renter.uid,
          'renterName': renterName,
          'renterPhotoUrl': ?renterPhotoUrl,
          'billingUnit': billingUnit,
          'rentalUnits': rentalUnits,
          'rentalHours': rentalHours,
          'agreedRate': agreedRate,
          'totalAmount': totalAmount,
          'addOns': selectedAddOns.map((a) => a.toMap()).toList(),
          'status': 'pending',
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
          'status': 'pending',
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
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });

    return {
      'checkoutId': checkoutRef.id,
      'bookingIds': bookingIds,
      'totalAmount': grandTotal,
    };
  }

  Stream<List<Booking>> watchRenterBookings(String uid) => _firestore
      .collection('bookings')
      .where('renterUid', isEqualTo: uid)
      .snapshots()
      .map((snapshot) => snapshot.docs.map(Booking.fromDocument).toList())
      .distinct(listEquals);

  Stream<List<Booking>> watchVendorBookings(String uid) => _firestore
      .collection('bookings')
      .where('vendorUid', isEqualTo: uid)
      .snapshots()
      .map((snapshot) => snapshot.docs.map(Booking.fromDocument).toList())
      .distinct(listEquals);

  Stream<List<Booking>> watchAllBookings() => _firestore
      .collection('bookings')
      .snapshots()
      .map((snapshot) => snapshot.docs.map(Booking.fromDocument).toList())
      .distinct(listEquals);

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

  Future<void> _settleBookings(
    List<DocumentReference<Map<String, dynamic>>> bookingRefs, {
    required bool succeeds,
    DocumentReference<Map<String, dynamic>>? checkoutRef,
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
        if (data['status'] != 'pending') continue;
        final gearId = data['gearId'] as String? ?? '';

        transaction.update(bSnap.reference, {
          'status': newStatus,
          if (succeeds) ...{
            'paymentStatus': 'paid',
            'paymentMethod': 'TrailGear Pay / Pay at Hub',
            'paidAt': FieldValue.serverTimestamp(),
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
  }

  Future<void> confirmPayment(String bookingId, String paymentIntentId) async {
    throw UnsupportedError(
      'Stripe Cloud Functions are disabled in Spark mode. Enable SIMULATE_PAYMENTS.',
    );
  }

  Future<void> confirmPickup(String bookingId) async {
    final bookingRef = _firestore.collection('bookings').doc(bookingId);

    await _firestore.runTransaction((transaction) async {
      final bookingSnap = await transaction.get(bookingRef);
      if (!bookingSnap.exists) {
        throw StateError('Booking not found.');
      }
      final data = bookingSnap.data()!;
      final status = data['status'] as String?;
      if (status != 'paid' && status != 'ready_for_pickup') {
        throw StateError(
          'Booking must be paid / ready for pickup before starting rental (current: $status).',
        );
      }

      final gearId = data['gearId'] as String? ?? '';
      final gearRef = _firestore.collection('gear').doc(gearId);
      final gearSnap = gearId.isNotEmpty
          ? await transaction.get(gearRef)
          : null;

      transaction.update(bookingRef, {
        'status': 'active',
        'activatedAt': FieldValue.serverTimestamp(),
        'pickedUpAt': FieldValue.serverTimestamp(),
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
  }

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
      if (status != 'paid' && status != 'ready_for_pickup') {
        throw StateError(
          'Booking must be in paid status before handover (current: $status).',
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
        'activatedAt': FieldValue.serverTimestamp(),
        'pickedUpAt': FieldValue.serverTimestamp(),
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
        final lateMinutes = now.difference(endAt).inMinutes;
        if (lateMinutes > 15) {
          final lateHours = (lateMinutes / 60).ceil();
          final agreedRate = (data['agreedRate'] as num?)?.toDouble() ?? 0;
          final billingUnit = data['billingUnit'] as String? ?? 'hourly';
          final hourlyEquivalent = billingUnit == 'daily'
              ? agreedRate / 24
              : agreedRate;
          lateFeeAmount = _roundCurrency(lateHours * hourlyEquivalent);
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

    return {
      'lateFeeAmount': lateFeeAmount,
      'lateFeeStatus': lateFeeStatus,
    };
  }

  Future<Map<String, dynamic>> previewChange({
    required Booking booking,
    required String mode,
    int? rentalUnits,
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

    final newUnits = rentalUnits ?? booking.rentalUnits;
    if (newUnits < 1) {
      throw ArgumentError('Duration must be at least 1 unit.');
    }
    final newStart = startAt ?? booking.startAt;
    final newHours = booking.billingUnit == 'daily' ? newUnits * 24 : newUnits;
    final newEnd = newStart.add(Duration(hours: newHours));
    final addOnTotal = _sumAddOns(booking.addOns, booking.billingUnit, newUnits);
    final newTotal = _roundCurrency(booking.agreedRate * newUnits + addOnTotal);
    final adjustment = booking.status == BookingStatus.pending
        ? 0.0
        : _roundCurrency(newTotal - booking.totalAmount);

    final gearSnap = await _firestore.collection('gear').doc(booking.gearId).get();
    if (!gearSnap.exists) {
      throw StateError('This gear listing no longer exists.');
    }
    final liveGear = GearItem.fromDocument(gearSnap);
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
    };
  }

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

      final newUnits = rentalUnits ?? booking.rentalUnits;
      final newStart = DateTime.fromMillisecondsSinceEpoch(
        preview['expectedStartAtMillis'] as int,
      );
      final newEnd = DateTime.fromMillisecondsSinceEpoch(
        preview['expectedEndAtMillis'] as int,
      );
      final newTotal = (preview['expectedTotalAmount'] as num).toDouble();
      final newHours = booking.billingUnit == 'daily'
          ? newUnits * 24
          : newUnits;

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
        'rentalUnits': newUnits,
        'rentalHours': newHours,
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

  double _roundCurrency(double value) => (value * 100).round() / 100;
}
