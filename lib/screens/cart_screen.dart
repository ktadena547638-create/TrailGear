// Multi-item rental cart screen with isolated per-item Use Now / Reserve schedules and Days + Hours wheel.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../config/env.dart';
import '../models/booking.dart';
import '../models/booking_slot.dart';
import '../models/gear_item.dart';
import '../providers/booking_service_provider.dart';
import '../providers/gear_bookings_provider.dart';
import '../providers/gear_provider.dart';
import '../providers/rental_cart_provider.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/error_mapper.dart';
import '../widgets/duration_wheel_picker.dart';
import '../widgets/pickup_time_chip.dart';

// Lets renters configure each item's schedule, toggle add-ons, and pay together.
class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  bool _busy = false;
  bool _applySameToAll = false;

  bool _isEntryHourAvailable(
    RentalCartEntry entry,
    int hour,
    List<BookingSlot>? slots,
  ) {
    final start = DateTime(
      entry.pickupDate.year,
      entry.pickupDate.month,
      entry.pickupDate.day,
      hour,
    );
    if (!start.isAfter(DateTime.now())) return false;
    if (!entry.gear.canBeRented || slots == null) return false;
    final end = start.add(Duration(hours: entry.totalHours));
    return hasAvailableBookingCapacity(
      startAt: start,
      endAt: end,
      slots: slots,
      capacity: entry.gear.stockCapacity ?? entry.gear.stockCount,
    );
  }

  int? _firstAvailableHour(
    RentalCartEntry entry,
    DateTime date,
    List<BookingSlot>? slots,
  ) {
    if (slots == null) return null;
    final candidate = entry.copyWith(pickupDate: date);
    for (var hour = 8; hour <= 18; hour += 2) {
      if (_isEntryHourAvailable(candidate, hour, slots)) {
        return hour;
      }
    }
    return null;
  }

  bool _isUseNowAvailable(
    RentalCartEntry entry,
    List<BookingSlot>? slots,
  ) {
    if (!entry.gear.canBeRented || slots == null) return false;
    final now = DateTime.now();
    final end = now.add(Duration(hours: entry.totalHours));
    return hasAvailableBookingCapacity(
      startAt: now,
      endAt: end,
      slots: slots,
      capacity: entry.gear.stockCapacity ?? entry.gear.stockCount,
    );
  }

  bool _isEntryReady(
    RentalCartEntry entry,
    Map<String, AsyncValue<List<BookingSlot>>> slotsByGearId,
  ) {
    if (!entry.gear.canBeRented) return false;
    final slots = slotsByGearId[entry.gear.id]?.asData?.value;
    if (slots == null) return false;
    if (entry.isUseNow) {
      return _isUseNowAvailable(entry, slots);
    }
    final hour = entry.pickupHour;
    if (hour == null) return false;
    return _isEntryHourAvailable(entry, hour, slots);
  }

  double _itemTotal(RentalCartEntry entry) {
    var addOnDaily = 0.0;
    var addOnHourly = 0.0;
    for (final addOn in entry.gear.addOns) {
      if (entry.addOnIds.contains(addOn.id)) {
        addOnDaily += addOn.dailyRate;
        addOnHourly += addOn.hourlyRate;
      }
    }
    return computeCombinedRentalTotal(
      days: entry.days,
      hours: entry.hours,
      dailyRate: entry.gear.dailyRate,
      hourlyRate: entry.gear.hourlyRate,
      addOnDailyRate: addOnDaily,
      addOnHourlyRate: addOnHourly,
    );
  }

  Future<void> _selectDateFor(
    RentalCartEntry entry,
    List<BookingSlot>? slots,
  ) async {
    final selected = await showDatePicker(
      context: context,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 90)),
      initialDate: entry.pickupDate,
    );
    if (selected == null || !mounted) return;
    final normalized = DateTime(selected.year, selected.month, selected.day);
    final firstHour = _firstAvailableHour(entry, normalized, slots);
    final controller = ref.read(rentalCartProvider.notifier);
    controller.updateSchedule(
      entry.gear.id,
      pickupDate: normalized,
      pickupHour: firstHour,
      clearPickupHour: firstHour == null,
    );
    if (_applySameToAll) {
      controller.applyScheduleToAll(
        entry.copyWith(
          pickupDate: normalized,
          pickupHour: firstHour,
          clearPickupHour: firstHour == null,
        ),
      );
    }
  }

  // Reserves all cart items, runs checkout payment, clears the cart, and opens the shared QR pass.
  Future<void> _checkout(List<RentalCartEntry> entries) async {
    if (_busy || entries.isEmpty) return;
    setState(() => _busy = true);
    try {
      final service = ref.read(bookingServiceProvider);
      final reservation = await service.reserveCart(
        items: [
          for (final entry in entries)
            {
              'gearId': entry.gear.id,
              'addOnIds': entry.addOnIds,
              'startAt': entry.isUseNow ? DateTime.now() : entry.startAt,
              'days': entry.days,
              'hours': entry.hours,
              'billingUnit': entry.billingUnit,
              'rentalUnits': entry.rentalUnits,
              'scheduleMode': entry.scheduleMode,
            },
        ],
        startAt: entries.first.isUseNow
            ? DateTime.now()
            : entries.first.startAt,
        billingUnit: entries.first.billingUnit,
        rentalUnits: entries.first.rentalUnits,
      );
      if (!mounted) return;
      final bookingIds = (reservation['bookingIds'] as List).cast<String>();
      final bookings = <Booking>[];
      for (final id in bookingIds) {
        bookings.add(await service.getById(id));
      }
      if (!mounted) return;
      ref.read(rentalCartProvider.notifier).clear();
      context.push('/pass', extra: bookings);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Cart checkout was not completed: ${ErrorMapper.message(error)}',
            ),
            backgroundColor: kAlertRed,
            duration: const Duration(seconds: 6),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(rentalCartProvider);
    final liveGear =
        ref.watch(gearProvider).asData?.value ?? const <GearItem>[];
    final currentEntries = entries.map((entry) {
      final updated = liveGear.where((gear) => gear.id == entry.gear.id);
      return updated.isEmpty ? entry : entry.copyWith(gear: updated.first);
    }).toList();

    final slotsByGearId = <String, AsyncValue<List<BookingSlot>>>{
      for (final entry in currentEntries)
        entry.gear.id: ref.watch(gearBookingsProvider(entry.gear.id)),
    };
    final isCheckingReserveSlots = currentEntries.any(
      (entry) =>
          (slotsByGearId[entry.gear.id]?.isLoading ?? false) &&
          !(slotsByGearId[entry.gear.id]?.hasValue ?? false),
    );
    final reserveSlotError = currentEntries
        .map((entry) => slotsByGearId[entry.gear.id])
        .whereType<AsyncValue<List<BookingSlot>>>()
        .where((value) => value.hasError)
        .map((value) => value.error)
        .firstOrNull;
    final allReady =
        currentEntries.isNotEmpty &&
        !isCheckingReserveSlots &&
        reserveSlotError == null &&
        currentEntries.every((e) => _isEntryReady(e, slotsByGearId));
    final cartTotal = currentEntries.fold<double>(
      0,
      (total, entry) => total + _itemTotal(entry),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Rental cart'),
        actions: [
          IconButton(
            tooltip: 'Renter dashboard',
            onPressed: () => context.go('/renter'),
            icon: const Icon(Icons.home_outlined),
          ),
        ],
      ),
      body: currentEntries.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Your cart is empty. Add gear from Explore to book items together.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  color: kLightGreen,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ListTile(
                    leading: const Icon(Icons.hub_outlined, color: kPineGreen),
                    title: Text(
                      'Pickup hub: ${currentEntries.first.gear.hubName}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: const Text(
                      'Choose Use Now or Reserve per item, then pay once for a shared QR pass.',
                    ),
                  ),
                ),
                if (currentEntries.length > 1) ...[
                  const SizedBox(height: 8),
                  Card(
                    color: kPureWhite,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: kStoneBorder),
                    ),
                    child: SwitchListTile(
                      value: _applySameToAll,
                      onChanged: (value) {
                        setState(() => _applySameToAll = value);
                        if (value) {
                          ref
                              .read(rentalCartProvider.notifier)
                              .applyScheduleToAll(currentEntries.first);
                        }
                      },
                      title: const Text(
                        'Apply same schedule to all',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: const Text(
                        'Syncs mode, duration, and pickup time across items',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                for (final entry in currentEntries)
                  _cartItemCard(
                    entry,
                    slotsByGearId[entry.gear.id]?.asData?.value,
                  ),
                const SizedBox(height: 8),
                const Divider(height: 24),
                for (final entry in currentEntries) _itemPrice(entry),
                const Divider(height: 24),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Combined total',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(
                      formatPhp(cartTotal),
                      style: const TextStyle(
                        color: kPineGreen,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (reserveSlotError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Could not check availability: ${ErrorMapper.message(reserveSlotError)}',
                      style: const TextStyle(color: kAlertRed, fontSize: 12),
                    ),
                  ),
                SizedBox(
                  height: 44,
                  child: FilledButton.icon(
                    onPressed: _busy || !allReady
                        ? null
                        : () => _checkout(currentEntries),
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: _busy
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.lock_outline),
                    label: Text(
                      _busy ? 'Confirming...' : 'Checkout & Get Shared QR Pass',
                    ),
                  ),
                ),
                if (Env.useSimulatedPayments)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Instant booking confirmation · TrailGear Pay / Pay at Hub',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: kSlateMoss),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _cartItemCard(RentalCartEntry entry, List<BookingSlot>? slots) {
    final controller = ref.read(rentalCartProvider.notifier);
    final isUseNow = entry.isUseNow;

    void syncIfEnabled(RentalCartEntry next) {
      if (_applySameToAll) {
        controller.applyScheduleToAll(next);
      }
    }

    final canUseNow = _isUseNowAvailable(entry, slots);
    final anySlotAvailableToday =
        !isUseNow &&
        slots != null &&
        [8, 10, 12, 14, 16, 18].any((h) => _isEntryHourAvailable(entry, h, slots));

    return Card(
      key: ValueKey(entry.gear.id),
      color: kPureWhite,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: kStoneBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.gear.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          entry.gear.category,
                          if (entry.gear.specifications.trim().isNotEmpty)
                            entry.gear.specifications.trim(),
                        ].join(' · '),
                        style: const TextStyle(
                          color: kSlateMoss,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Remove ${entry.gear.name}',
                  onPressed: () => controller.removeGear(entry.gear.id),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: 'use_now',
                  enabled: canUseNow,
                  icon: const Icon(Icons.flash_on_outlined, size: 16),
                  label: const Text('Use Now'),
                ),
                const ButtonSegment(
                  value: 'reserve',
                  icon: Icon(Icons.event_available_outlined, size: 16),
                  label: Text('Reserve'),
                ),
              ],
              selected: {entry.scheduleMode},
              onSelectionChanged: (selection) {
                final nextMode = selection.first;
                if (nextMode == 'use_now') {
                  if (!canUseNow) return;
                  controller.switchToUseNow(entry.gear.id);
                  if (_applySameToAll) {
                    syncIfEnabled(
                      entry.copyWith(
                        scheduleMode: 'use_now',
                        useNowStartAt: DateTime.now(),
                        clearPickupHour: true,
                      ),
                    );
                  }
                } else {
                  final now = DateTime.now();
                  var targetDate = DateTime(
                    entry.pickupDate.year,
                    entry.pickupDate.month,
                    entry.pickupDate.day,
                  );
                  if (targetDate.isBefore(
                    DateTime(now.year, now.month, now.day),
                  )) {
                    targetDate = DateTime(now.year, now.month, now.day);
                  }
                  var firstHour = _firstAvailableHour(entry, targetDate, slots);
                  if (firstHour == null) {
                    final tomorrow = DateTime(
                      now.year,
                      now.month,
                      now.day,
                    ).add(const Duration(days: 1));
                    final tomorrowHour = _firstAvailableHour(
                      entry,
                      tomorrow,
                      slots,
                    );
                    if (tomorrowHour != null) {
                      targetDate = tomorrow;
                      firstHour = tomorrowHour;
                    }
                  }
                  controller.switchToReserve(
                    entry.gear.id,
                    pickupDate: targetDate,
                    pickupHour: firstHour,
                  );
                  if (_applySameToAll) {
                    syncIfEnabled(
                      entry.copyWith(
                        scheduleMode: 'reserve',
                        pickupDate: targetDate,
                        pickupHour: firstHour,
                        clearPickupHour: firstHour == null,
                        clearUseNowStartAt: true,
                      ),
                    );
                  }
                }
              },
            ),
            const SizedBox(height: 10),
            DurationWheelPicker(
              key: ValueKey('duration-${entry.gear.id}'),
              days: entry.days,
              hours: entry.hours,
              dailyRate: entry.gear.dailyRate,
              hourlyRate: entry.gear.hourlyRate,
              compact: true,
              onChanged: (d, h) {
                var next = entry.copyWith(days: d, hours: h);
                int? nextPickupHour = entry.pickupHour;
                var clearHour = false;
                if (!entry.isUseNow && nextPickupHour != null) {
                  if (!_isEntryHourAvailable(next, nextPickupHour, slots)) {
                    nextPickupHour = _firstAvailableHour(
                      next,
                      next.pickupDate,
                      slots,
                    );
                    clearHour = nextPickupHour == null;
                    next = next.copyWith(
                      pickupHour: nextPickupHour,
                      clearPickupHour: clearHour,
                    );
                  }
                }
                controller.updateSchedule(
                  entry.gear.id,
                  days: d,
                  hours: h,
                  pickupHour: nextPickupHour,
                  clearPickupHour: clearHour,
                );
                syncIfEnabled(next);
              },
            ),
            const SizedBox(height: 10),
            if (isUseNow)
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: slots == null
                      ? kChalkWhite
                      : canUseNow
                      ? kLightGreen
                      : kAlertRed.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: !canUseNow && slots != null
                      ? Border.all(color: kAlertRed.withValues(alpha: 0.4))
                      : null,
                ),
                child: Text(
                  slots == null
                      ? 'Checking immediate availability...'
                      : canUseNow
                      ? 'Available now — starts immediately upon confirmation.'
                      : 'Unavailable right now — all units are currently booked or in use for this duration. Switch to Reserve to pick a future slot.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: slots == null
                        ? kSlateMoss
                        : canUseNow
                        ? kPineGreen
                        : kAlertRed,
                  ),
                ),
              )
            else ...[
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Pickup date',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _selectDateFor(entry, slots),
                    icon: const Icon(Icons.calendar_month, size: 18),
                    label: Text(
                      DateFormat('MMM d, yyyy').format(entry.pickupDate),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (var hour = 8; hour <= 18; hour += 2)
                    PickupTimeChip(
                      hour: hour,
                      selected: entry.pickupHour == hour,
                      available: _isEntryHourAvailable(entry, hour, slots),
                      onSelected: (value) {
                        controller.updateSchedule(
                          entry.gear.id,
                          pickupHour: value,
                        );
                        syncIfEnabled(entry.copyWith(pickupHour: value));
                      },
                    ),
                ],
              ),
              if (slots != null && !anySlotAvailableToday)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'No pickup slots remain for this date. Choose another date.',
                    style: TextStyle(color: kAlertRed, fontSize: 12),
                  ),
                )
              else if (entry.pickupHour == null)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'Select an available pickup time.',
                    style: TextStyle(color: kSlateMoss, fontSize: 12),
                  ),
                ),
            ],
            if ((entry.gear.category.toLowerCase().contains('bike') ||
                    entry.gear.category.toLowerCase().contains('skate')) &&
                entry.gear.addOns.isNotEmpty) ...[
              const SizedBox(height: 10),
              _safetyAddOnRow(entry),
            ],
          ],
        ),
      ),
    );
  }

  Widget _safetyAddOnRow(RentalCartEntry entry) {
    final addOn = entry.gear.addOns.first;
    final included = entry.addOnIds.contains(addOn.id);
    final addOnTotal = computeCombinedRentalTotal(
      days: entry.days,
      hours: entry.hours,
      dailyRate: addOn.dailyRate,
      hourlyRate: addOn.hourlyRate,
    );
    final labelText = addOnTotal <= 0
        ? 'Safety Gear (Free)'
        : '${included ? 'Included' : 'Add Safety Gear'} (+${formatPhp(addOnTotal)})';
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 44,
            child: OutlinedButton.icon(
              onPressed: () => ref
                  .read(rentalCartProvider.notifier)
                  .setAddOnSelected(entry.gear.id, addOn.id, !included),
              style: OutlinedButton.styleFrom(
                backgroundColor: included ? kLightGreen : kChalkWhite,
                foregroundColor: included ? kPineGreen : kTrailCharcoal,
                side: BorderSide(
                  color: included ? kPineGreen : kStoneBorder,
                  width: included ? 1.8 : 1,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: Icon(
                included ? Icons.check_circle : Icons.shield_outlined,
                size: 18,
              ),
              label: Text(
                labelText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _itemPrice(RentalCartEntry entry) {
    final durationLabel = formatDurationSummary(entry.days, entry.hours);
    final baseTotal = computeCombinedRentalTotal(
      days: entry.days,
      hours: entry.hours,
      dailyRate: entry.gear.dailyRate,
      hourlyRate: entry.gear.hourlyRate,
    );
    final selectedAddOns = entry.gear.addOns.where(
      (addOn) => entry.addOnIds.contains(addOn.id),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${entry.gear.name} · $durationLabel',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(formatPhp(baseTotal)),
            ],
          ),
          for (final addOn in selectedAddOns)
            Padding(
              padding: const EdgeInsets.only(left: 14, top: 3),
              child: Row(
                children: [
                  Expanded(child: Text('${addOn.name} · $durationLabel')),
                  Text(
                    formatPhp(
                      computeCombinedRentalTotal(
                        days: entry.days,
                        hours: entry.hours,
                        dailyRate: addOn.dailyRate,
                        hourlyRate: addOn.hourlyRate,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
