// Defines the Hub data model for physical TrailGear pickup and return locations.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

// Represents a rental hub with coordinates, operating hours, and availability status.
class Hub extends Equatable {
  const Hub({
    required this.id,
    required this.name,
    required this.latitude,
    required this.longitude,
    this.address = '',
    this.operatingHours = defaultOperatingHours,
    this.status = 'active',
  });

  static const defaultOperatingHours = '08:00 AM - 06:00 PM';
  static const validStatuses = ['active', 'renovation', 'closed'];

  final String id;
  final String name;
  final double latitude;
  final double longitude;
  final String address;
  final String operatingHours;
  final String status;

  // Returns true if the hub is open for bookings and pickups.
  bool get isActive => status == 'active';

  // Converts the stored status code into a display label for the UI.
  String get statusLabel => switch (status) {
    'renovation' => 'Under Renovation',
    'closed' => 'Closed',
    _ => 'Active',
  };

  // Builds a Hub from a Firestore document, defaulting coordinates to Davao City if missing.
  factory Hub.fromDocument(DocumentSnapshot<Map<String, dynamic>> document) {
    final data = document.data() ?? <String, dynamic>{};
    final rawStatus = data['status'] as String? ?? 'active';
    final normalizedStatus = validStatuses.contains(rawStatus)
        ? rawStatus
        : 'active';
    final rawHours = (data['operatingHours'] as String? ?? '').trim();
    return Hub(
      id: document.id,
      name: data['name'] as String? ?? 'Unnamed hub',
      latitude: (data['latitude'] as num?)?.toDouble() ?? 7.0731,
      longitude: (data['longitude'] as num?)?.toDouble() ?? 125.6128,
      address: data['address'] as String? ?? '',
      operatingHours: rawHours.isEmpty ? defaultOperatingHours : rawHours,
      status: normalizedStatus,
    );
  }

  // Serializes this hub into a Firestore-ready map.
  Map<String, Object?> toMap() => {
    'name': name.trim(),
    'latitude': latitude,
    'longitude': longitude,
    'address': address.trim(),
    'operatingHours': operatingHours.trim().isEmpty
        ? defaultOperatingHours
        : operatingHours.trim(),
    'status': validStatuses.contains(status) ? status : 'active',
    'updatedAt': FieldValue.serverTimestamp(),
  };

  // Returns a modified copy of this hub for editing dialogs.
  Hub copyWith({
    String? id,
    String? name,
    double? latitude,
    double? longitude,
    String? address,
    String? operatingHours,
    String? status,
  }) {
    return Hub(
      id: id ?? this.id,
      name: name ?? this.name,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      address: address ?? this.address,
      operatingHours: operatingHours ?? this.operatingHours,
      status: status ?? this.status,
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    latitude,
    longitude,
    address,
    operatingHours,
    status,
  ];
}
