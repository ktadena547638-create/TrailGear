import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import 'gear_add_on.dart';

enum BookingStatus {
  pending,
  paid,
  active,
  returned,
  cancelled,
  expired,
  paymentFailed,
}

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

  factory Booking.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data() ?? <String, dynamic>{};
    DateTime? time(String key) {
      final value = data[key];
      return value is Timestamp ? value.toDate() : null;
    }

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
      activatedAt: time('activatedAt'),
      billingUnit: data['billingUnit'] as String? ?? 'hourly',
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
  ];
}

BookingStatus bookingStatusFromString(String? value) => switch (value) {
  'pending' || 'pending_payment' => BookingStatus.pending,
  'paid' => BookingStatus.paid,
  'active' => BookingStatus.active,
  'returned' => BookingStatus.returned,
  'cancelled' || 'canceled' => BookingStatus.cancelled,
  'expired' => BookingStatus.expired,
  'payment_failed' => BookingStatus.paymentFailed,
  _ => throw FormatException('Unknown booking status: $value'),
};
