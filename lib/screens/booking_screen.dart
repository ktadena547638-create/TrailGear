import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../config/env.dart';
import '../models/booking_slot.dart';
import '../models/gear_item.dart';
import '../providers/booking_service_provider.dart';
import '../providers/gear_provider.dart';
import '../providers/gear_bookings_provider.dart';
import '../providers/hubs_provider.dart';
import '../services/payment_service.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import '../utils/error_mapper.dart';
import '../widgets/topo_header.dart';
import '../widgets/gear_reviews_panel.dart';
import '../widgets/gear_thumbnail.dart';
import '../widgets/pickup_time_chip.dart';
import '../widgets/billing_unit_selector.dart';

class BookingScreen extends ConsumerStatefulWidget {
  const BookingScreen({required this.gear, super.key});

  final GearItem gear;

  @override
  ConsumerState<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends ConsumerState<BookingScreen> {
  DateTime _day = DateTime.now();
  int? _selectedHour;
  String? _billingUnit;
  int _duration = 2;
  bool _busy = false;
  bool _bookingCompleted = false;
  final Set<String> _selectedAddOnIds = {};

  DateTime _slotStart(int hour) =>
      DateTime(_day.year, _day.month, _day.day, hour);

  bool _isSafetyGearCategory(String category) {
    final c = category.toLowerCase();
    return c.contains('bike') || c.contains('skate');
  }

  Widget _safetyChoiceTile({
    required bool selected,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? kLightGreen : kChalkWhite,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? kPineGreen : kStoneBorder,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 22,
              color: selected ? kPineGreen : kSlateMoss,
            ),
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 2,
              softWrap: true,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: selected ? kPineGreen : kTrailCharcoal,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 2,
              softWrap: true,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11.5,
                color: kSlateMoss,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectDate() async {
    final selected = await showDatePicker(
      context: context,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 90)),
      initialDate: _day,
    );
    if (selected != null && mounted) {
      setState(() {
        _day = DateTime(selected.year, selected.month, selected.day);
        _selectedHour = null;
      });
    }
  }

  DateTime? _selectedEnd() {
    if (_selectedHour == null || _billingUnit == null) return null;
    final unitHours = _billingUnit == 'daily' ? 24 : 1;
    return _slotStart(_selectedHour!)
        .add(Duration(hours: _duration * unitHours));
  }

  Future<void> _book(GearItem gear) async {
    final hour = _selectedHour;
    final billingUnit = _billingUnit;
    if (hour == null || billingUnit == null || _busy) return;
    setState(() => _busy = true);
    try {
      final bookingService = ref.read(bookingServiceProvider);
      final bookingId = await bookingService.reserve(
        gear: gear,
        startAt: _slotStart(hour),
        billingUnit: billingUnit,
        rentalUnits: _duration,
        addOnIds: _selectedAddOnIds.toList(),
      );
      final booking = await bookingService.getById(bookingId);
      if (!mounted) return;
      final paymentResult = await PaymentService(bookings: bookingService)
          .payForBooking(context, bookingId, amount: booking.totalAmount);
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
      final paidBooking = await bookingService.getById(bookingId);
      if (mounted) {
        setState(() {
          _bookingCompleted = true;
          _selectedHour = null;
        });
        context.push('/pass', extra: paidBooking);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Booking was not completed: ${ErrorMapper.message(error)}',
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
    final gearItems = ref.watch(gearProvider).asData?.value;
    final liveGear = gearItems
        ?.where((item) => item.id == widget.gear.id)
        .firstOrNull;
    final gear = liveGear ?? widget.gear;
    final hubs = ref.watch(hubsProvider).asData?.value ?? const [];
    final hub = hubs.where((h) => h.id == gear.hubId).firstOrNull;
    final hubActive = hub?.isActive ?? true;
    final bookingSlots = ref.watch(gearBookingsProvider(gear.id));
    final slotItems = bookingSlots.asData?.value ?? const <BookingSlot>[];
    final chosenStart = _selectedHour == null
        ? null
        : _slotStart(_selectedHour!);
    final endAt = _selectedEnd();
    final hasCapacity =
        chosenStart != null &&
        endAt != null &&
        hasAvailableBookingCapacity(
          startAt: chosenStart,
          endAt: endAt,
          slots: slotItems,
          capacity: gear.stockCapacity ?? gear.stockCount,
        );
    final selectedSlotUnavailable =
        chosenStart != null &&
        (!chosenStart.isAfter(DateTime.now()) || !hasCapacity);
    final selectedRate = switch (_billingUnit) {
      'hourly' => gear.hourlyRate,
      'daily' => gear.dailyRate,
      _ => null,
    };
    final selectedAddOnCents = gear.addOns
        .where((addOn) => _selectedAddOnIds.contains(addOn.id))
        .fold<int>(
          0,
          (sum, addOn) =>
              sum + (addOn.rateFor(_billingUnit ?? 'hourly') * 100).round(),
        );
    final total = selectedRate == null
        ? null
        : ((selectedRate * 100).round() * _duration +
                  selectedAddOnCents * _duration) /
              100;
    final unitLabel = _billingUnit == 'daily' ? 'days' : 'hours';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Book and pay'),
        actions: [
          IconButton(
            tooltip: 'Renter dashboard',
            onPressed: () => context.go('/renter'),
            icon: const Icon(Icons.home_outlined),
          ),
        ],
      ),
      body: ListView(
        children: [
          TopoHeader(title: 'Reserve ${gear.name}', subtitle: gear.hubName),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  color: kPureWhite,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GearThumbnail(
                          photoUrl: gear.photoUrl,
                          fallbackIcon: gear.icon,
                          isDetailView: true,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          gear.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          [
                            if (gear.specifications.trim().isNotEmpty)
                              gear.specifications.trim(),
                            gear.hubName,
                          ].join(' · '),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          !hubActive
                              ? '${hub!.name} is currently ${hub.statusLabel.toLowerCase()} and cannot accept reservations.'
                              : gear.availabilityMessage,
                          style: TextStyle(
                            color: gear.canBeRented && hubActive
                                ? kSuccessGreen
                                : kAlertRed,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Customer reviews',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                GearReviewsPanel(gearId: gear.id),
                const SizedBox(height: 18),
                const Text(
                  'Choose billing',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                BillingUnitSelector(
                  selected: _billingUnit,
                  onChanged: (value) {
                    setState(() {
                      _billingUnit = value;
                      _duration = _billingUnit == 'daily' ? 1 : 2;
                      _selectedHour = null;
                    });
                  },
                ),
                if (_billingUnit == null) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Select Hourly or Daily to see the matching rate and rental terms.',
                    style: TextStyle(color: kSlateMoss),
                  ),
                ] else ...[
                  const SizedBox(height: 18),
                  Text(
                    '${formatPhp(selectedRate!)} per ${_billingUnit == 'daily' ? 'day' : 'hour'}',
                    style: const TextStyle(
                      color: kPineGreen,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (_isSafetyGearCategory(gear.category) &&
                      gear.addOns.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Builder(
                      builder: (context) {
                        final safetyPack = gear.addOns.first;
                        final included = _selectedAddOnIds.contains(
                          safetyPack.id,
                        );
                        final addOnRate = safetyPack.rateFor(_billingUnit!);
                        final rateText = addOnRate <= 0
                            ? 'Included (Free)'
                            : '+${formatPhp(addOnRate)}/${_billingUnit == 'daily' ? 'day' : 'hr'}';
                        return Card(
                          color: kPureWhite,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Add Safety Gear (Helmet & Pads)?',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: kTrailCharcoal,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _safetyChoiceTile(
                                        selected: included,
                                        icon: Icons.shield_outlined,
                                        title: 'Add Safety Gear',
                                        subtitle: rateText,
                                        onTap: () => setState(
                                          () => _selectedAddOnIds.add(
                                            safetyPack.id,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: _safetyChoiceTile(
                                        selected: !included,
                                        icon: Icons.close_rounded,
                                        title: 'No thanks',
                                        subtitle: 'Gear only',
                                        onTap: () => setState(
                                          () => _selectedAddOnIds.remove(
                                            safetyPack.id,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Pickup date',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _selectDate,
                        icon: const Icon(Icons.calendar_month),
                        label: Text(
                          '${_day.year}-${_day.month.toString().padLeft(2, '0')}-${_day.day.toString().padLeft(2, '0')}',
                        ),
                      ),
                    ],
                  ),
                  const Text(
                    'Choose a pickup time. Availability is checked for your full rental period.',
                    style: TextStyle(color: kSlateMoss),
                  ),
                  const Text(
                    'Unavailable time chips are already booked for some or all of your selected period.',
                    style: TextStyle(fontSize: 11, color: kSlateMoss),
                  ),
                  const SizedBox(height: 10),
                  bookingSlots.when(
                    loading: () => const Center(
                      child: Padding(
                        padding: EdgeInsets.all(18),
                        child: CircularProgressIndicator(),
                      ),
                    ),
                    error: (error, _) => Text(
                      'Could not check availability: ${ErrorMapper.message(error)}',
                    ),
                    data: (items) {
                      final slots = <Widget>[];
                      for (var hour = 8; hour <= 18; hour += 2) {
                        final start = _slotStart(hour);
                        final end = start.add(
                          Duration(
                            hours:
                                _duration * (_billingUnit == 'daily' ? 24 : 1),
                          ),
                        );
                        final available =
                            gear.canBeRented &&
                            start.isAfter(DateTime.now()) &&
                            hasAvailableBookingCapacity(
                              startAt: start,
                              endAt: end,
                              slots: items,
                              capacity: gear.stockCapacity ?? gear.stockCount,
                            );
                        final selected = _selectedHour == hour;
                        slots.add(
                          PickupTimeChip(
                            hour: hour,
                            selected: selected,
                            available: available,
                            onSelected: (value) =>
                                setState(() => _selectedHour = value),
                          ),
                        );
                      }
                      return Wrap(spacing: 8, runSpacing: 4, children: slots);
                    },
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Rental duration',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        onPressed: _duration > 1
                            ? () => setState(() => _duration--)
                            : null,
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      Text('$_duration $unitLabel'),
                      IconButton(
                        onPressed:
                            _duration < (_billingUnit == 'daily' ? 30 : 24)
                            ? () => setState(() => _duration++)
                            : null,
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  ),
                  if (endAt != null)
                    Text(
                      'Ends ${formatReadableDateTime(endAt)}',
                      style: const TextStyle(color: kSlateMoss),
                    ),
                  const Divider(height: 28),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Total due',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Text(
                        formatPhp(total!),
                        style: const TextStyle(
                          fontSize: 20,
                          color: kPineGreen,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _billingUnit == 'daily'
                        ? 'Late returns are billed in started days at the agreed daily rate.'
                        : 'Late returns are billed in started hours at the agreed hourly rate.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: kSlateMoss),
                  ),
                  const SizedBox(height: 16),
                  if (!_busy &&
                      !_bookingCompleted &&
                      chosenStart != null &&
                      selectedSlotUnavailable &&
                      gear.canBeRented)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 10),
                      child: Text(
                        'This gear is already booked for part of that time. Choose another pickup window.',
                        style: TextStyle(color: kAlertRed),
                      ),
                    ),
                  ElevatedButton.icon(
                    onPressed:
                        _busy ||
                            _billingUnit == null ||
                            _selectedHour == null ||
                            selectedSlotUnavailable ||
                            !gear.canBeRented ||
                            !hubActive ||
                            bookingSlots.isLoading
                        ? null
                        : () => _book(gear),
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
                      _busy ? 'Confirming booking…' : 'Reserve and pay',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    Env.useSimulatedPayments
                        ? 'Instant booking confirmation · TrailGear Pay / Pay at Hub'
                        : 'Card details are processed by Stripe and are never stored in TrailGear.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, color: kSlateMoss),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
