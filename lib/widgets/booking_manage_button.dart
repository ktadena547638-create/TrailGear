// Button and dialog flow allowing renters to extend, reschedule, or cancel an open booking.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../models/booking.dart';
import '../models/gear_item.dart';
import '../providers/booking_service_provider.dart';
import '../providers/gear_provider.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/error_mapper.dart';
import 'duration_wheel_picker.dart';

// Opens a reschedule or cancellation dialog and previews any price adjustment before saving.
class BookingManageButton extends ConsumerStatefulWidget {
  const BookingManageButton({required this.booking, super.key});

  final Booking booking;

  @override
  ConsumerState<BookingManageButton> createState() =>
      _BookingManageButtonState();
}

class _BookingManageButtonState extends ConsumerState<BookingManageButton> {
  bool _busy = false;

  Future<void> _open() async {
    final booking = widget.booking;
    final gears = ref.read(gearProvider).asData?.value ?? const <GearItem>[];
    final gear = gears.where((g) => g.id == booking.gearId).firstOrNull;
    final dailyRate = gear?.dailyRate ??
        (booking.billingUnit == 'daily'
            ? booking.agreedRate
            : booking.agreedRate * 6);
    final hourlyRate = gear?.hourlyRate ??
        (booking.billingUnit == 'hourly'
            ? booking.agreedRate
            : booking.agreedRate / 6);

    final input = await showDialog<_BookingChangeInput>(
      context: context,
      builder: (_) => _BookingChangeDialog(
        booking: booking,
        dailyRate: dailyRate,
        hourlyRate: hourlyRate,
      ),
    );
    if (input == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final service = ref.read(bookingServiceProvider);
      final preview = await service.previewChange(
        booking: booking,
        mode: input.mode,
        days: input.days,
        hours: input.hours,
        startAt: input.startAt,
      );
      if (!mounted) return;
      final adjustment = (preview['adjustment'] as num? ?? 0).toDouble();
      final isPending = booking.status == BookingStatus.pending;
      final message = input.mode == 'cancel'
          ? adjustment == 0
                ? 'Cancel this booking and release its reservation? No payment will be refunded because it is still unpaid.'
                : 'Cancel this booking? A local simulated refund of ${formatPhp(adjustment.abs())} will be recorded. No money moves in this demo.'
          : adjustment > 0
          ? 'The new total is ${formatPhp(preview['newTotal'] as num)}. The added charge is ${formatPhp(adjustment)}. This local demo records a simulation only; no money moves.'
          : adjustment < 0
          ? 'The new total is ${formatPhp(preview['newTotal'] as num)}. A local simulated refund of ${formatPhp(adjustment.abs())} will be recorded. No money moves in this demo.'
          : isPending
          ? 'The updated amount due at checkout will be ${formatPhp(preview['newTotal'] as num)}. No payment has been made yet.'
          : 'Update this booking to ${formatPhp(preview['newTotal'] as num)}?';
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            input.mode == 'cancel'
                ? 'Confirm cancellation'
                : 'Confirm booking change',
          ),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Go back'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      final result = await service.applyChange(
        booking: booking,
        mode: input.mode,
        preview: preview,
        startAt: input.startAt,
      );
      if (!mounted) return;
      final simulated = result['noMoneyMoved'] == true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result['status'] == 'cancelled'
                ? 'Booking canceled${simulated ? '. Local refund simulation recorded; no money moved.' : '.'}'
                : 'Booking updated${simulated ? '. Local adjustment simulation recorded; no money moved.' : '.'}',
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not change booking: ${ErrorMapper.message(error)}',
            ),
            backgroundColor: kAlertRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.booking.status == BookingStatus.returned ||
        widget.booking.status == BookingStatus.cancelled ||
        widget.booking.status == BookingStatus.expired ||
        widget.booking.status == BookingStatus.paymentFailed) {
      return const SizedBox.shrink();
    }
    return OutlinedButton.icon(
      onPressed: _busy ? null : _open,
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      icon: _busy
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.edit_calendar_outlined, size: 18),
      label: Text(
        widget.booking.status == BookingStatus.active
            ? 'Adjust duration'
            : 'Edit / cancel',
        maxLines: 1,
      ),
    );
  }
}

class _BookingChangeInput {
  const _BookingChangeInput({
    required this.mode,
    this.days,
    this.hours,
    this.startAt,
  });

  final String mode;
  final int? days;
  final int? hours;
  final DateTime? startAt;
}

class _BookingChangeDialog extends StatefulWidget {
  const _BookingChangeDialog({
    required this.booking,
    required this.dailyRate,
    required this.hourlyRate,
  });

  final Booking booking;
  final double dailyRate;
  final double hourlyRate;

  @override
  State<_BookingChangeDialog> createState() => _BookingChangeDialogState();
}

class _BookingChangeDialogState extends State<_BookingChangeDialog> {
  late int _days;
  late int _hours;
  late DateTime _startAt;
  late String _mode;

  @override
  void initState() {
    super.initState();
    final totalHours = widget.booking.rentalHours > 0
        ? widget.booking.rentalHours
        : (widget.booking.billingUnit == 'daily'
              ? widget.booking.rentalUnits * 24
              : widget.booking.rentalUnits);
    _days = totalHours ~/ 24;
    _hours = totalHours % 24;
    if (_days == 0 && _hours == 0) _hours = 1;
    _startAt = widget.booking.startAt;
    _mode = widget.booking.status == BookingStatus.active ? 'extend' : 'edit';
  }

  Future<void> _chooseStart() async {
    final now = DateTime.now();
    final selectedDate = await showDatePicker(
      context: context,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 90)),
      initialDate: _startAt.isBefore(now) ? now : _startAt,
    );
    if (selectedDate == null || !mounted) return;
    final selectedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_startAt),
    );
    if (selectedTime == null || !mounted) return;
    setState(() {
      _startAt = DateTime(
        selectedDate.year,
        selectedDate.month,
        selectedDate.day,
        selectedTime.hour,
        selectedTime.minute,
      );
    });
  }

  String _formatElapsed(Duration duration) {
    final safe = duration.isNegative ? Duration.zero : duration;
    final d = safe.inDays;
    final h = safe.inHours.remainder(24);
    final m = safe.inMinutes.remainder(60);
    if (d > 0) return '${d}d ${h}h ${m}m';
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.booking.status == BookingStatus.active;
    final newTotalHours = _days * 24 + _hours;
    final addOnDaily = widget.booking.addOns.fold<double>(
      0,
      (sum, a) => sum + a.dailyRate,
    );
    final addOnHourly = widget.booking.addOns.fold<double>(
      0,
      (sum, a) => sum + a.hourlyRate,
    );
    final recalculatedTotal = computeCombinedRentalTotal(
      days: _days,
      hours: _hours,
      dailyRate: widget.dailyRate,
      hourlyRate: widget.hourlyRate,
      addOnDailyRate: addOnDaily,
      addOnHourlyRate: addOnHourly,
    );
    final diff = recalculatedTotal - widget.booking.totalAmount;

    final now = DateTime.now();
    final activeStart = widget.booking.activatedAt ?? widget.booking.startAt;
    final elapsed = now.difference(activeStart);
    final updatedEnd = _startAt.add(Duration(hours: newTotalHours));
    final remaining = updatedEnd.difference(now);

    return AlertDialog(
      title: Text(active ? 'Adjust active rental' : 'Manage booking'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.booking.gearName,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              '${formatPhp(widget.dailyRate)}/day · ${formatPhp(widget.hourlyRate)}/hr',
              style: const TextStyle(fontSize: 12.5, color: kSlateMoss),
            ),
            if (active) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: kLightGreen,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: kStoneBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Elapsed / consumed: ${_formatElapsed(elapsed)}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: kTrailCharcoal,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      remaining.isNegative
                          ? 'Remaining: 0m (overdue by ${_formatElapsed(remaining.abs())})'
                          : 'Remaining with new duration: ${_formatElapsed(remaining)}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: remaining.isNegative ? kAlertRed : kPineGreen,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (!active) ...[
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'edit', label: Text('Edit')),
                  ButtonSegment(value: 'cancel', label: Text('Cancel')),
                ],
                selected: {_mode},
                onSelectionChanged: (value) =>
                    setState(() => _mode = value.first),
              ),
            ],
            if (_mode != 'cancel') ...[
              if (!active)
                TextButton.icon(
                  onPressed: _chooseStart,
                  icon: const Icon(Icons.calendar_month),
                  label: Text(
                    DateFormat('MMM d, yyyy · h:mm a').format(_startAt),
                  ),
                ),
              const SizedBox(height: 10),
              DurationWheelPicker(
                days: _days,
                hours: _hours,
                dailyRate: widget.dailyRate,
                hourlyRate: widget.hourlyRate,
                minTotalHours: active
                    ? (widget.booking.rentalHours > 0
                          ? widget.booking.rentalHours
                          : 1)
                    : 1,
                compact: true,
                onChanged: (d, h) => setState(() {
                  _days = d;
                  _hours = h;
                }),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Updated total due',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    formatPhp(recalculatedTotal),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: kPineGreen,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
              if (active)
                Text(
                  diff > 0.01
                      ? 'Additional charge: +${formatPhp(diff)}'
                      : 'Additional charge: +${formatPhp(0)}',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12,
                    color: kTrailCharcoal,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else if (diff.abs() >= 0.01)
                Text(
                  diff > 0
                      ? 'Additional charge: +${formatPhp(diff)}'
                      : 'Estimated refund: -${formatPhp(diff.abs())}',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 12,
                    color: diff > 0 ? kTrailCharcoal : kSuccessGreen,
                  ),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: () {
            final resolvedMode = active ? 'extend' : _mode;
            Navigator.pop(
              context,
              _BookingChangeInput(
                mode: resolvedMode,
                days: resolvedMode == 'cancel' ? null : _days,
                hours: resolvedMode == 'cancel' ? null : _hours,
                startAt: resolvedMode == 'edit' ? _startAt : null,
              ),
            );
          },
          child: Text(
            _mode == 'cancel'
                ? 'Review cancellation'
                : active
                ? 'Review extension'
                : 'Review change',
          ),
        ),
      ],
    );
  }
}
