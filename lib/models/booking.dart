// Defines the Booking data model and status parser for Firestore rental records.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import 'gear_add_on.dart';

// Lifecycle stages of a gear booking from creation to return or cancellation.
enum BookingStatus {
  pending,
  paid,
  active,
  returned,
  cancelled,
  expired,
  paymentFailed,
}

// Represents a single gear rental booking stored in Firestore.
class Booking extends Equatable {
  const Booking({
    required this.id,
    required this.gearId,
    required this.gearName,
    required this.hubId,
    required this.hubName,
    required this.vendorUid,
    required this.renterUid,
    required this.renterName,
    required this.rentalHours,
    required this.totalAmount,
    required this.status,
    required this.createdAt,
    required this.serverTimestamp,
    required this.startAt,
    required this.endAt,
    this.renterPhotoUrl,
    this.activatedAt,
    this.billingUnit = 'hourly',
    int? rentalUnits,
    double? agreedRate,
    this.addOns = const [],
    this.checkoutId,
    this.checkoutGroupId,
    this.paymentStatus,
    this.paymentMethod,
    this.paidAt,
    this.pickedUpAt,
    this.returnedAt,
    this.cancelledAt,
    this.cancelledBy,
    this.cancelledByUid,
    this.cancelReason,
    this.refundStatus,
    this.renterLat,
    this.renterLng,
    this.renterLocationUpdatedAt,
    this.renterLocationAccuracy,
  }) : rentalUnits = rentalUnits ?? rentalHours,
       agreedRate = agreedRate ?? 0;

  final String id;
  final String gearId;
  final String gearName;
  final String hubId;
  final String hubName;
  final String vendorUid;
  final String renterUid;
  final String renterName;
  final String? renterPhotoUrl;
  final int rentalHours;
  final double totalAmount;
  final BookingStatus status;
  final DateTime? createdAt;
  final DateTime? serverTimestamp;
  final DateTime startAt;
  final DateTime endAt;
  final DateTime? activatedAt;
  final String billingUnit;
  final int rentalUnits;
  final double agreedRate;
  final List<GearAddOn> addOns;
  final String? checkoutId;
  final String? checkoutGroupId;
  final String? paymentStatus;
  final String? paymentMethod;
  final DateTime? paidAt;
  final DateTime? pickedUpAt;
  final DateTime? returnedAt;
  final DateTime? cancelledAt;
  final String? cancelledBy;
  final String? cancelledByUid;
  final String? cancelReason;
  final String? refundStatus;
  final double? renterLat;
  final double? renterLng;
  final DateTime? renterLocationUpdatedAt;
  final double? renterLocationAccuracy;

  // Builds a Booking from a Firestore document snapshot with safe fallbacks.
  factory Booking.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data() ?? <String, dynamic>{};
    DateTime? time(String key) {
      final value = data[key];
      return value is Timestamp ? value.toDate() : null;
    }

    final locMap = data['renterLocation'] is Map
        ? Map<String, dynamic>.from(data['renterLocation'] as Map)
        : null;
    final locUpdated = locMap?['updatedAt'] is Timestamp
        ? (locMap!['updatedAt'] as Timestamp).toDate()
        : null;
    final lat =
        (locMap?['lat'] as num?)?.toDouble() ??
        (data['renterLat'] as num?)?.toDouble() ??
        (data['lastKnownLat'] as num?)?.toDouble();
    final lng =
        (locMap?['lng'] as num?)?.toDouble() ??
        (data['renterLng'] as num?)?.toDouble() ??
        (data['lastKnownLng'] as num?)?.toDouble();
    final accuracy = (locMap?['accuracy'] as num?)?.toDouble();

    return Booking(
      id: document.id,
      gearId: data['gearId'] as String? ?? '',
      gearName: data['gearName'] as String? ?? 'Gear',
      hubId: data['hubId'] as String? ?? '',
      hubName: data['hubName'] as String? ?? '',
      vendorUid: data['vendorUid'] as String? ?? '',
      renterUid: data['renterUid'] as String? ?? '',
      renterName: data['renterName'] as String? ?? 'Renter',
      renterPhotoUrl: data['renterPhotoUrl'] as String?,
      rentalHours: (data['rentalHours'] as num?)?.toInt() ?? 1,
      totalAmount: (data['totalAmount'] as num?)?.toDouble() ?? 0,
      status: bookingStatusFromString(data['status'] as String?),
      createdAt: time('createdAt'),
      serverTimestamp: time('serverTimestamp'),
      startAt: time('startAt') ?? DateTime.now(),
      endAt: time('endAt') ?? DateTime.now(),
      activatedAt: time('activatedAt') ?? time('pickedUpAt'),
      billingUnit: data['billingUnit'] as String? ?? 'hourly',
      // Derive rental units in days or hours if the explicit field is missing.
      rentalUnits:
          (data['rentalUnits'] as num?)?.toInt() ??
          (data['billingUnit'] == 'daily'
              ? ((data['rentalHours'] as num?)?.toInt() ?? 24) ~/ 24
              : (data['rentalHours'] as num?)?.toInt() ?? 1),
      agreedRate:
          (data['agreedRate'] as num?)?.toDouble() ??
          (data['hourlyRate'] as num?)?.toDouble() ??
          0,
      addOns: (data['addOns'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((item) => GearAddOn.fromMap(Map<String, dynamic>.from(item)))
          .toList(),
      checkoutId: data['checkoutId'] as String?,
      checkoutGroupId:
          data['checkoutGroupId'] as String? ?? data['checkoutId'] as String?,
      paymentStatus: data['paymentStatus'] as String?,
      paymentMethod: data['paymentMethod'] as String?,
      paidAt: time('paidAt') ?? time('createdAt'),
      pickedUpAt: time('pickedUpAt') ?? time('activatedAt'),
      returnedAt: time('returnedAt'),
      cancelledAt: time('cancelledAt'),
      cancelledBy: data['cancelledBy'] as String?,
      cancelledByUid: data['cancelledByUid'] as String?,
      cancelReason: data['cancelReason'] as String?,
      refundStatus: data['refundStatus'] as String?,
      renterLat: lat,
      renterLng: lng,
      renterLocationUpdatedAt: locUpdated,
      renterLocationAccuracy: accuracy,
    );
  }

  @override
  List<Object?> get props => [
    id,
    gearId,
    gearName,
    hubId,
    hubName,
    vendorUid,
    renterUid,
    renterName,
    renterPhotoUrl,
    rentalHours,
    totalAmount,
    status,
    createdAt,
    serverTimestamp,
    startAt,
    endAt,
    activatedAt,
    billingUnit,
    rentalUnits,
    agreedRate,
    addOns,
    checkoutId,
    checkoutGroupId,
    paymentStatus,
    paymentMethod,
    paidAt,
    pickedUpAt,
    returnedAt,
    cancelledAt,
    cancelledBy,
    cancelledByUid,
    cancelReason,
    refundStatus,
    renterLat,
    renterLng,
    renterLocationUpdatedAt,
    renterLocationAccuracy,
  ];
}

// Maps stored status strings (including legacy aliases) to BookingStatus values.
BookingStatus bookingStatusFromString(String? value) =>
    switch (value?.trim().toLowerCase()) {
      'pending' ||
      'pending_payment' ||
      'awaiting_qr' ||
      'awaiting_qr_scan' ||
      'reserved' => BookingStatus.pending,
      'paid' || 'ready_for_pickup' || 'approved' => BookingStatus.paid,
      'active' || 'in_use' => BookingStatus.active,
      'returned' => BookingStatus.returned,
      'cancelled' || 'canceled' => BookingStatus.cancelled,
      'expired' => BookingStatus.expired,
      'payment_failed' => BookingStatus.paymentFailed,
      _ => throw FormatException('Unknown booking status: $value'),
    };

// Shared booking lifecycle helpers used consistently by Renter, Staff, and Admin views.
bool isForPickupBooking(Booking booking) =>
    booking.status == BookingStatus.pending ||
    booking.status == BookingStatus.paid;

bool isInUseBooking(Booking booking) => booking.status == BookingStatus.active;

bool isActiveQueueBooking(Booking booking) =>
    isForPickupBooking(booking) || isInUseBooking(booking);

/// Returns true only when a booking is in a pre-pickup state that may be cancelled.
bool isCancellableBooking(Booking booking) => isForPickupBooking(booking);
