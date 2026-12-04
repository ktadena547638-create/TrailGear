import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import 'gear_add_on.dart';

class GearItem extends Equatable {
  const GearItem({
    required this.id,
    required this.name,
    required this.category,
    required this.description,
    required String size,
    String? specifications,
    required this.hourlyRate,
    required this.dailyRate,
    required this.stockCount,
    required this.hubId,
    required this.hubName,
    required this.vendorUid,
    this.vendorName = '',
    this.photoUrl,
    this.catalogSection = 'Trail',
    this.condition = 'good',
    this.conditionNotes = '',
    this.underRepair = false,
    this.paused = false,
    this.pausedByHub = false,
    this.rentable = true,
    this.stockCapacity,
    this.reviewCount = 0,
    this.ratingTotal = 0,
    this.addOns = const [],
  }) : specifications = specifications ?? size;

  final String id;
  final String name;
  final String category;
  final String description;
  final String specifications;
  String get size => specifications;
  final double hourlyRate;
  final double dailyRate;
  final int stockCount;
  final String hubId;
  final String hubName;
  final String vendorUid;
  final String vendorName;
  final String? photoUrl;
  final String catalogSection;
  final String condition;
  final String conditionNotes;
  final bool underRepair;
  final bool paused;
  final bool pausedByHub;
  final bool rentable;
  final int? stockCapacity;
  final int reviewCount;
  final double ratingTotal;
  final List<GearAddOn> addOns;
  double get averageRating => reviewCount == 0 ? 0 : ratingTotal / reviewCount;
  bool get canBeRented {
    final normalized = condition.trim().toLowerCase();
    return rentable &&
        !paused &&
        !pausedByHub &&
        !underRepair &&
        normalized != 'damaged' &&
        normalized != 'retired' &&
        (stockCapacity ?? stockCount) > 0;
  }
  String get availabilityMessage {
    if (condition == 'retired') return 'Retired and unavailable';
    if (condition == 'damaged') return 'Unavailable — needs repair';
    if (pausedByHub) return 'Temporarily paused — hub unavailable';
    if (paused) return 'Temporarily paused by vendor';
    if (!rentable) return 'Unavailable — vendor has paused rentals';
    if ((stockCapacity ?? stockCount) <= 0) return 'Temporarily out of stock';
    return 'Ready to rent; availability depends on your time';
  }

  IconData get icon {
    if (category.toLowerCase().contains('bike')) return Icons.directions_bike;
    if (category.toLowerCase().contains('skate')) return Icons.roller_skating;
    if (category.toLowerCase().contains('pack')) return Icons.backpack;
    if (category.toLowerCase().contains('tent')) return Icons.cabin;
    return Icons.terrain;
  }

  factory GearItem.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data() ?? <String, dynamic>{};
    final slots = data['occupiedSlots'] as List<dynamic>? ?? const [];
    final occupiedCount = slots.where((slot) {
      if (slot is! Map) return false;
      return const {'pending', 'paid', 'active'}.contains(slot['status']);
    }).length;
    final rawStock = (data['stockCount'] as num?)?.toInt() ?? 0;
    final capacity =
        (data['stockCapacity'] as num?)?.toInt() ?? rawStock + occupiedCount;
    final addOns = (data['addOns'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((item) => GearAddOn.fromMap(Map<String, dynamic>.from(item)))
        .where(
          (item) =>
              item.id.isNotEmpty &&
              item.name.isNotEmpty &&
              item.hourlyRate >= 0 &&
              item.dailyRate >= 0,
        )
        .toList();
    final rawTitle =
        (data['name'] as String? ?? data['title'] as String? ?? '').trim();
    return GearItem(
      id: document.id,
      name: rawTitle.isEmpty ? 'Unnamed Gear' : rawTitle,
      category: data['category'] as String? ?? 'Other',
      description: data['description'] as String? ?? '',
      size: data['size'] as String? ?? data['specifications'] as String? ?? '',
      specifications:
          data['specifications'] as String? ?? data['size'] as String? ?? '',
      hourlyRate: (data['hourlyRate'] as num?)?.toDouble() ?? 0,
      dailyRate: (data['dailyRate'] as num?)?.toDouble() ?? 0,
      stockCount: capacity,
      hubId: data['hubId'] as String? ?? '',
      hubName: data['hubName'] as String? ?? '',
      vendorUid: data['vendorUid'] as String? ?? '',
      vendorName: data['vendorName'] as String? ?? '',
      photoUrl: data['photoUrl'] as String?,
      catalogSection: data['catalogSection'] as String? ?? 'Trail',
      condition: data['condition'] as String? ?? 'good',
      conditionNotes: data['conditionNotes'] as String? ?? '',
      underRepair: data['underRepair'] as bool? ?? false,
      paused: data['paused'] as bool? ?? false,
      pausedByHub: data['pausedByHub'] as bool? ?? false,
      rentable: data['rentable'] as bool? ?? true,
      stockCapacity: capacity,
      reviewCount: (data['reviewCount'] as num?)?.toInt() ?? 0,
      ratingTotal: (data['ratingTotal'] as num?)?.toDouble() ?? 0,
      addOns: addOns,
    );
  }

  Map<String, Object?> toMap() => {
    'name': name.trim(),
    'category': category.trim(),
    'description': description.trim(),
    'size': specifications.trim(),
    'specifications': specifications.trim(),
    'hourlyRate': hourlyRate,
    'dailyRate': dailyRate,
    'stockCount': stockCount,
    'hubId': hubId,
    'hubName': hubName,
    'vendorUid': vendorUid,
    'vendorName': vendorName.trim(),
    'photoUrl': photoUrl,
    'catalogSection': catalogSection,
    'condition': condition,
    'conditionNotes': conditionNotes.trim(),
    'underRepair': underRepair,
    'paused': paused,
    'pausedByHub': pausedByHub,
    'rentable': rentable,
    'stockCapacity': stockCapacity ?? stockCount,
    'reviewCount': reviewCount,
    'ratingTotal': ratingTotal,
    'addOns': addOns.map((item) => item.toMap()).toList(),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  @override
  List<Object?> get props => [
    id,
    name,
    category,
    description,
    specifications,
    hourlyRate,
    dailyRate,
    stockCount,
    hubId,
    hubName,
    vendorUid,
    vendorName,
    photoUrl,
    catalogSection,
    condition,
    conditionNotes,
    underRepair,
    paused,
    pausedByHub,
    rentable,
    stockCapacity,
    reviewCount,
    ratingTotal,
    addOns,
  ];
}
