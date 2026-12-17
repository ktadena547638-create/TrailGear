// Manages the renter's multi-item rental cart and per-item schedule state.
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/gear_item.dart';
import 'auth_state_provider.dart';

// Pairs a gear item in the cart with its add-ons and isolated per-item schedule settings.
class RentalCartEntry extends Equatable {
  RentalCartEntry({
    required this.gear,
    this.addOnIds = const [],
    this.scheduleMode = 'reserve',
    this.days = 0,
    this.hours = 2,
    DateTime? pickupDate,
    this.pickupHour,
    this.useNowStartAt,
  }) : pickupDate =
           pickupDate ??
           DateTime(
             DateTime.now().year,
             DateTime.now().month,
             DateTime.now().day,
           );

  final GearItem gear;
  final List<String> addOnIds;
  final String scheduleMode;
  final int days;
  final int hours;
  final DateTime pickupDate;
  final int? pickupHour;
  final DateTime? useNowStartAt;

  bool get isUseNow => scheduleMode == 'use_now';
  int get totalHours => (days * 24 + hours) < 1 ? 1 : (days * 24 + hours);
  String get billingUnit => (days > 0 && hours == 0) ? 'daily' : 'hourly';
  int get rentalUnits => billingUnit == 'daily' ? days : totalHours;

  DateTime get startAt {
    if (isUseNow) {
      return useNowStartAt ?? DateTime.now();
    }
    return DateTime(
      pickupDate.year,
      pickupDate.month,
      pickupDate.day,
      pickupHour ?? 8,
    );
  }

  RentalCartEntry copyWith({
    GearItem? gear,
    List<String>? addOnIds,
    String? scheduleMode,
    int? days,
    int? hours,
    DateTime? pickupDate,
    int? pickupHour,
    bool clearPickupHour = false,
    DateTime? useNowStartAt,
    bool clearUseNowStartAt = false,
  }) => RentalCartEntry(
    gear: gear ?? this.gear,
    addOnIds: addOnIds ?? this.addOnIds,
    scheduleMode: scheduleMode ?? this.scheduleMode,
    days: days ?? this.days,
    hours: hours ?? this.hours,
    pickupDate: pickupDate ?? this.pickupDate,
    pickupHour: clearPickupHour ? null : (pickupHour ?? this.pickupHour),
    useNowStartAt: clearUseNowStartAt
        ? null
        : (useNowStartAt ?? this.useNowStartAt),
  );

  @override
  List<Object?> get props => [
    gear,
    addOnIds,
    scheduleMode,
    days,
    hours,
    pickupDate,
    pickupHour,
    useNowStartAt,
  ];
}

// Holds cart items in memory and resets the cart whenever the signed-in user changes.
class RentalCartController extends Notifier<List<RentalCartEntry>> {
  String? _ownerUid;

  @override
  List<RentalCartEntry> build() {
    final uid = ref.watch(authStateProvider).asData?.value?.uid;
    // Clear the cart if a different user signs in on the same device.
    if (_ownerUid != uid) {
      _ownerUid = uid;
      return const [];
    }
    return stateOrNull ?? const [];
  }

  // Adds a gear item to the cart or returns an error if unavailable, duplicated, or from another hub.
  String? addGear(
    GearItem gear, {
    String initialScheduleMode = 'reserve',
  }) {
    if (!gear.canBeRented) {
      return gear.availabilityMessage;
    }
    if (state.any((entry) => entry.gear.id == gear.id)) {
      return '${gear.name} is already in your cart.';
    }
    if (state.isNotEmpty && state.first.gear.hubId != gear.hubId) {
      return 'All cart items must use the same pickup hub.';
    }
    final useNow = initialScheduleMode == 'use_now';
    state = [
      ...state,
      RentalCartEntry(
        gear: gear,
        scheduleMode: useNow ? 'use_now' : 'reserve',
        useNowStartAt: useNow ? DateTime.now() : null,
      ),
    ];
    return null;
  }

  // Removes a gear item from the cart by its ID.
  void removeGear(String gearId) {
    state = state.where((entry) => entry.gear.id != gearId).toList();
  }

  // Toggles an optional add-on for a specific gear entry in the cart.
  void setAddOnSelected(String gearId, String addOnId, bool selected) {
    state = [
      for (final entry in state)
        if (entry.gear.id == gearId)
          entry.copyWith(
            addOnIds: selected
                ? (entry.addOnIds.contains(addOnId)
                      ? entry.addOnIds
                      : [...entry.addOnIds, addOnId])
                : entry.addOnIds.where((id) => id != addOnId).toList(),
          )
        else
          entry,
    ];
  }

  // Switches a single cart item to Use Now with an immediate start timestamp.
  void switchToUseNow(String gearId) {
    final now = DateTime.now();
    state = [
      for (final entry in state)
        if (entry.gear.id == gearId)
          entry.copyWith(
            scheduleMode: 'use_now',
            useNowStartAt: now,
            clearPickupHour: true,
          )
        else
          entry,
    ];
  }

  // Switches a single cart item to Reserve with a valid default date and slot.
  void switchToReserve(
    String gearId, {
    required DateTime pickupDate,
    int? pickupHour,
  }) {
    state = [
      for (final entry in state)
        if (entry.gear.id == gearId)
          entry.copyWith(
            scheduleMode: 'reserve',
            pickupDate: pickupDate,
            pickupHour: pickupHour,
            clearPickupHour: pickupHour == null,
            clearUseNowStartAt: true,
          )
        else
          entry,
    ];
  }

  // Updates schedule options for a single item in the cart without affecting other items.
  void updateSchedule(
    String gearId, {
    String? scheduleMode,
    int? days,
    int? hours,
    DateTime? pickupDate,
    int? pickupHour,
    bool clearPickupHour = false,
  }) {
    state = [
      for (final entry in state)
        if (entry.gear.id == gearId)
          entry.copyWith(
            scheduleMode: scheduleMode,
            days: days,
            hours: hours,
            pickupDate: pickupDate,
            pickupHour: pickupHour,
            clearPickupHour: clearPickupHour,
          )
        else
          entry,
    ];
  }

  // Copies schedule mode, duration, and date/hour to every item in the cart when opted in.
  void applyScheduleToAll(RentalCartEntry source) {
    state = [
      for (final entry in state)
        entry.copyWith(
          scheduleMode: source.scheduleMode,
          days: source.days,
          hours: source.hours,
          pickupDate: source.pickupDate,
          pickupHour: source.pickupHour,
          clearPickupHour: source.pickupHour == null,
          useNowStartAt: source.useNowStartAt,
          clearUseNowStartAt: source.useNowStartAt == null,
        ),
    ];
  }

  // Empties the cart after checkout succeeds.
  void clear() {
    state = const [];
  }
}

final rentalCartProvider =
    NotifierProvider<RentalCartController, List<RentalCartEntry>>(
      RentalCartController.new,
    );
