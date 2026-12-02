import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/gear_item.dart';
import 'auth_state_provider.dart';

class RentalCartEntry extends Equatable {
  const RentalCartEntry({required this.gear, this.addOnIds = const []});

  final GearItem gear;
  final List<String> addOnIds;

  RentalCartEntry copyWith({List<String>? addOnIds}) =>
      RentalCartEntry(gear: gear, addOnIds: addOnIds ?? this.addOnIds);

  @override
  List<Object?> get props => [gear, addOnIds];
}

class RentalCartController extends Notifier<List<RentalCartEntry>> {
  String? _ownerUid;

  @override
  List<RentalCartEntry> build() {
    final uid = ref.watch(authStateProvider).asData?.value?.uid;
    if (_ownerUid != uid) {
      _ownerUid = uid;
      return const [];
    }
    return stateOrNull ?? const [];
  }

  String? addGear(GearItem gear) {
    if (state.any((entry) => entry.gear.id == gear.id)) {
      return '${gear.name} is already in your cart.';
    }
    if (state.isNotEmpty && state.first.gear.hubId != gear.hubId) {
      return 'All cart items must use the same pickup hub.';
    }
    state = [...state, RentalCartEntry(gear: gear)];
    return null;
  }

  void removeGear(String gearId) {
    state = state.where((entry) => entry.gear.id != gearId).toList();
  }

  void setAddOnSelected(String gearId, String addOnId, bool selected) {
    state = [
      for (final entry in state)
        if (entry.gear.id == gearId)
          entry.copyWith(
            addOnIds: selected
                ? [...entry.addOnIds, addOnId]
                : entry.addOnIds.where((id) => id != addOnId).toList(),
          )
        else
          entry,
    ];
  }

  void clear() => state = const [];
}

final rentalCartProvider =
    NotifierProvider<RentalCartController, List<RentalCartEntry>>(
      RentalCartController.new,
    );
