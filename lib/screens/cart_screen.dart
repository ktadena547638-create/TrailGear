import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';

import '../config/env.dart';
import '../models/booking.dart';
import '../models/booking_slot.dart';
import '../models/gear_item.dart';
import '../providers/booking_service_provider.dart';
import '../providers/gear_bookings_provider.dart';
import '../providers/gear_provider.dart';
import '../providers/rental_cart_provider.dart';
import '../services/payment_service.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/error_mapper.dart';
import '../widgets/pickup_time_chip.dart';
import '../widgets/billing_unit_selector.dart';

class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  DateTime _pickupDate = DateTime.now();
  String? _billingUnit;
  int _duration = 2;
  int? _pickupHour;
  bool _busy = false;
  bool _bookingCompleted = false;

  DateTime _startAt(int hour) =>
      DateTime(_pickupDate.year, _pickupDate.month, _pickupDate.day, hour);

  bool _isHourAvailable(
    int hour,
    List<RentalCartEntry> entries,
    Map<String, AsyncValue<List<BookingSlot>>> slotsByGearId,
  ) {
    final start = _startAt(hour);
    if (!start.isAfter(DateTime.now())) return false;
    final unitHours = _billingUnit == 'daily' ? 24 : 1;
    final end = start.add(Duration(hours: _duration * unitHours));
    for (final entry in entries) {
      if (!entry.gear.canBeRented) return false;
      final slots = slotsByGearId[entry.gear.id]?.asData?.value;
      if (slots == null) return false;
      final available = hasAvailableBookingCapacity(
        startAt: start,
        endAt: end,
        slots: slots,
        capacity: entry.gear.stockCapacity ?? entry.gear.stockCount,
      );
      if (!available) return false;
    }
    return true;
  }

  Future<void> _selectDate() async {
    final selected = await showDatePicker(
      context: context,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 90)),
      initialDate: _pickupDate,
    );
    if (selected != null && mounted) {
      setState(() {
        _pickupDate = DateTime(selected.year, selected.month, selected.day);
        _pickupHour = null;
      });
    }
  }

  double _itemTotal(RentalCartEntry entry, String billingUnit) {
    final gearRate = billingUnit == 'daily'
        ? entry.gear.dailyRate
        : entry.gear.hourlyRate;
    final addOnCents = entry.gear.addOns
        .where((addOn) => entry.addOnIds.contains(addOn.id))
        .fold<int>(
          0,
          (total, addOn) => total + (addOn.rateFor(billingUnit) * 100).round(),
        );
    final unitCents = (gearRate * 100).round() + addOnCents;
    return unitCents * _duration / 100;
  }

  Future<void> _checkout(List<RentalCartEntry> entries) async {
    final billingUnit = _billingUnit;
    final pickupHour = _pickupHour;
    if (_busy || billingUnit == null || pickupHour == null || entries.isEmpty) {
      return;
    }
    setState(() => _busy = true);
    try {
      final service = ref.read(bookingServiceProvider);
      final reservation = await service.reserveCart(
        items: [
          for (final entry in entries)
            {'gearId': entry.gear.id, 'addOnIds': entry.addOnIds},
        ],
        startAt: _startAt(pickupHour),
        billingUnit: billingUnit,
        rentalUnits: _duration,
      );
      if (!mounted) return;
      final checkoutId = reservation['checkoutId'] as String;
      final bookingIds = (reservation['bookingIds'] as List).cast<String>();
      final paymentResult = await PaymentService(bookings: service)
          .payForCheckout(
            context,
            checkoutId,
            amount: (reservation['totalAmount'] as num).toDouble(),
          );
      if (paymentResult == PaymentResult.failed) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Simulated payment did not go through. No real money was charged. Your hold was released, so you can retry immediately.',
              ),
              backgroundColor: kPineGreen,
            ),
          );
        }
        return;
      }
      final bookings = <Booking>[];
      for (final id in bookingIds) {
        bookings.add(await service.getById(id));
      }
      if (!mounted) return;
      setState(() {
        _bookingCompleted = true;
        _pickupHour = null;
      });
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
      return updated.isEmpty
          ? entry
          : RentalCartEntry(gear: updated.first, addOnIds: entry.addOnIds);
    }).toList();
    final cartTotal = _billingUnit == null
        ? null
        : currentEntries.fold<double>(
            0,
            (total, entry) => total + _itemTotal(entry, _billingUnit!),
          );
    final slotsByGearId = _billingUnit == null
        ? const <String, AsyncValue<List<BookingSlot>>>{}
        : <String, AsyncValue<List<BookingSlot>>>{
            for (final entry in currentEntries)
              entry.gear.id: ref.watch(gearBookingsProvider(entry.gear.id)),
          };
    final isCheckingSlots = slotsByGearId.values.any(
      (value) => value.isLoading && !value.hasValue,
    );
    final slotError = slotsByGearId.values
        .where((value) => value.hasError)
        .map((value) => value.error)
        .firstOrNull;
    final selectedSlotUnavailable =
        _billingUnit != null &&
        _pickupHour != null &&
        !isCheckingSlots &&
        slotError == null &&
        !_isHourAvailable(_pickupHour!, currentEntries, slotsByGearId);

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
                  child: ListTile(
                    leading: const Icon(Icons.hub_outlined, color: kPineGreen),
                    title: Text(
                      'Shared pickup hub: ${currentEntries.first.gear.hubName}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: const Text(
                      'Every item uses one pickup date, time, billing unit, and rental duration.',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                for (final entry in currentEntries) _cartItem(entry),
                const SizedBox(height: 12),
                const Text(
                  'Choose billing before rates and totals',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                ),
                const SizedBox(height: 8),
                BillingUnitSelector(
                  selected: _billingUnit,
                  onChanged: (value) {
                    setState(() {
                      _billingUnit = value;
                      _duration = _billingUnit == 'daily' ? 1 : 2;
                      _pickupHour = null;
                    });
                  },
                ),
                if (_billingUnit == null)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text(
                      'Select Hourly or Daily to see matching rates and the combined total.',
                    ),
                  )
                else ...[
                  const SizedBox(height: 12),
                  for (final entry in currentEntries)
                    _itemPrice(entry, _billingUnit!),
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
                        formatPhp(cartTotal!),
                        style: const TextStyle(
                          color: kPineGreen,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Shared pickup date',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _selectDate,
                        icon: const Icon(Icons.calendar_month),
                        label: Text(
                          '${_pickupDate.year}-${_pickupDate.month.toString().padLeft(2, '0')}-${_pickupDate.day.toString().padLeft(2, '0')}',
                        ),
                      ),
                    ],
                  ),
                  const Text(
                    'Choose one pickup time for every item. Availability and stock are rechecked together before any hold is created.',
                    style: TextStyle(color: kSlateMoss),
                  ),
                  const Text(
                    'Unavailable time chips are already booked for some or all of your selected period.',
                    style: TextStyle(fontSize: 11, color: kSlateMoss),
                  ),
                  const SizedBox(height: 8),
                  if (isCheckingSlots)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(18),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  else if (slotError != null)
                    Text(
                      'Could not check availability: ${ErrorMapper.message(slotError)}',
                    )
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (var hour = 8; hour <= 18; hour += 2)
                          PickupTimeChip(
                            hour: hour,
                            selected: _pickupHour == hour,
                            available: _isHourAvailable(
                              hour,
                              currentEntries,
                              slotsByGearId,
                            ),
                            onSelected: (value) =>
                                setState(() => _pickupHour = value),
                          ),
                      ],
                    ),
                  if (_billingUnit != null && _pickupHour != null) ...[
                    const SizedBox(height: 8),
                    Card(
                      color: kLightGreen,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          'Shared pickup window: ${DateFormat('EEE, MMM d · h:mm a').format(_startAt(_pickupHour!))} to ${DateFormat('EEE, MMM d · h:mm a').format(_startAt(_pickupHour!).add(Duration(hours: _duration * (_billingUnit == 'daily' ? 24 : 1))))} · ${currentEntries.first.gear.hubName}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Shared rental duration',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        onPressed: _duration > 1
                            ? () => setState(() => _duration--)
                            : null,
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      Text(
                        '$_duration ${_billingUnit == 'daily' ? 'days' : 'hours'}',
                      ),
                      IconButton(
                        onPressed:
                            _duration < (_billingUnit == 'daily' ? 30 : 24)
                            ? () => setState(() => _duration++)
                            : null,
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (!_busy && !_bookingCompleted && selectedSlotUnavailable)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        'The selected pickup time is unavailable for this duration.',
                        style: TextStyle(color: kAlertRed, fontSize: 12),
                      ),
                    ),
                  FilledButton.icon(
                    onPressed: _busy ||
                            _pickupHour == null ||
                            isCheckingSlots ||
                            slotError != null ||
                            selectedSlotUnavailable
                        ? null
                        : () => _checkout(currentEntries),
                    icon: _busy
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.lock_outline),
                    label: Text(_busy ? 'Confirming…' : 'Reserve all and pay'),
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
              ],
            ),
    );
  }

  Widget _cartItem(RentalCartEntry entry) => Card(
    color: kPureWhite,
    margin: const EdgeInsets.only(bottom: 8),
    child: ExpansionTile(
      title: Text(
        entry.gear.name,
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      subtitle: Text(
        [
          entry.gear.category,
          if (entry.gear.specifications.trim().isNotEmpty)
            entry.gear.specifications.trim(),
          entry.gear.hubName,
        ].join(' · '),
      ),
      trailing: IconButton(
        tooltip: 'Remove ${entry.gear.name}',
        onPressed: () =>
            ref.read(rentalCartProvider.notifier).removeGear(entry.gear.id),
        icon: const Icon(Icons.delete_outline),
      ),
      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      children: [
        if (!(entry.gear.category.toLowerCase().contains('bike') ||
                entry.gear.category.toLowerCase().contains('skate')) ||
            entry.gear.addOns.isEmpty)
          const Align(
            alignment: Alignment.centerLeft,
            child: Text('No safety gear add-ons for this item.'),
          )
        else ...[
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Add Safety Gear (Helmet & Pads)?',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 8),
          Builder(
            builder: (context) {
              final addOn = entry.gear.addOns.first;
              final included = entry.addOnIds.contains(addOn.id);
              final rateText = _billingUnit == null
                  ? 'Select Hourly/Daily'
                  : (addOn.rateFor(_billingUnit!) <= 0
                      ? 'Included (Free)'
                      : '+${formatPhp(addOn.rateFor(_billingUnit!))}/${_billingUnit == 'daily' ? 'day' : 'hr'}');
              return Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => ref
                          .read(rentalCartProvider.notifier)
                          .setAddOnSelected(entry.gear.id, addOn.id, true),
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
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                      ),
                      icon: const Icon(Icons.shield_outlined, size: 18),
                      label: Text(
                        'Yes ($rateText)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => ref
                          .read(rentalCartProvider.notifier)
                          .setAddOnSelected(entry.gear.id, addOn.id, false),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: !included ? kLightGreen : kChalkWhite,
                        foregroundColor: !included ? kPineGreen : kTrailCharcoal,
                        side: BorderSide(
                          color: !included ? kPineGreen : kStoneBorder,
                          width: !included ? 1.8 : 1,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                      ),
                      icon: const Icon(Icons.close_rounded, size: 18),
                      label: const Text(
                        'No thanks',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ],
    ),
  );

  Widget _itemPrice(RentalCartEntry entry, String billingUnit) {
    final rate = billingUnit == 'daily'
        ? entry.gear.dailyRate
        : entry.gear.hourlyRate;
    final unitName = billingUnit == 'daily' ? 'day' : 'hour';
    final unitsLabel = '$_duration $unitName${_duration == 1 ? '' : 's'}';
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
                  '${entry.gear.name} rental · $unitsLabel',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(formatPhp(rate * _duration)),
            ],
          ),
          for (final addOn in selectedAddOns)
            Padding(
              padding: const EdgeInsets.only(left: 14, top: 3),
              child: Row(
                children: [
                  Expanded(child: Text('${addOn.name} · $unitsLabel')),
                  Text(
                    formatPhp(
                      (addOn.rateFor(billingUnit) * 100).round() *
                          _duration /
                          100,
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
