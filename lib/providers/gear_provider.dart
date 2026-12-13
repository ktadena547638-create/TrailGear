// Streams all gear items and filters them by vendor or staff hub assignment.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/gear_item.dart';
import 'gear_service_provider.dart';

// Watches the full Firestore gear collection in real time.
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
  // Admins see all gear across every hub.
  if (role == 'admin') return items;
  // Hub staff see gear they own, unassigned gear, and gear at their assigned hub.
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
  // Regular vendors only see gear assigned to their user ID.
  return items.where((gear) => gear.vendorUid == uid).toList();
}
