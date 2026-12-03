import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/gear_item.dart';
import 'gear_service_provider.dart';

final gearProvider = StreamProvider<List<GearItem>>(
  (ref) => ref.read(gearServiceProvider).watchGear(),
);

/// Shared filter for Vendor Dashboard metrics and Manage Gear list so counts
/// and visible listings always match 100%.
List<GearItem> filterVendorManagedGear(
  List<GearItem> items, {
  required String? uid,
  required String role,
  String? assignedHubId,
}) {
  if (role == 'admin') return items;
  if (role == 'staff') {
    final hubId = assignedHubId?.trim() ?? '';
    if (hubId.isEmpty) return items;
    return items
        .where(
          (gear) =>
              gear.vendorUid == uid ||
              gear.vendorUid.isEmpty ||
              gear.hubId == hubId,
        )
        .toList();
  }
  return items.where((gear) => gear.vendorUid == uid).toList();
}
