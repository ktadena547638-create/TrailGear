import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../models/booking.dart';
import '../providers/booking_service_provider.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/error_mapper.dart';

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
    final input = await showDialog<_BookingChangeInput>(
      context: context,
      builder: (_) => _BookingChangeDialog(booking: booking),
    );
    if (input == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final service = ref.read(bookingServiceProvider);
      final preview = await service.previewChange(
        booking: booking,
        mode: input.mode,
        rentalUnits: input.rentalUnits,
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
          : 'Update this booking? The agreed rate stays ${formatPhp(booking.agreedRate)} per ${booking.billingUnit == 'daily' ? 'day' : 'hour'}.';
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
        rentalUnits: input.rentalUnits,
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
      icon: _busy
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.edit_calendar_outlined),
      label: Text(
        widget.booking.status == BookingStatus.active
            ? 'Extend / shorten'
            : 'Edit / cancel',
      ),
    );
  }
}

class _BookingChangeInput {
  const _BookingChangeInput({
    required this.mode,
    this.rentalUnits,
    this.startAt,
  });

  final String mode;
  final int? rentalUnits;
  final DateTime? startAt;
}

class _BookingChangeDialog extends StatefulWidget {
  const _BookingChangeDialog({required this.booking});

  final Booking booking;

  @override
  State<_BookingChangeDialog> createState() => _BookingChangeDialogState();
}

class _BookingChangeDialogState extends State<_BookingChangeDialog> {
  late int _units;
  late DateTime _startAt;
  late String _mode;

  @override
  void initState() {
    super.initState();
    _units = widget.booking.rentalUnits;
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

  @override
  Widget build(BuildContext context) {
    final active = widget.booking.status == BookingStatus.active;
    final maxUnits = widget.booking.billingUnit == 'daily' ? 30 : 24;
    final unit = widget.booking.billingUnit == 'daily' ? 'days' : 'hours';
    return AlertDialog(
      title: Text(active ? 'Adjust active rental' : 'Manage booking'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${widget.booking.gearName} · ${widget.booking.rentalUnits} $unit at ${formatPhp(widget.booking.agreedRate)} per ${widget.booking.billingUnit == 'daily' ? 'day' : 'hour'}',
          ),
          if (active) ...[
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'extend', label: Text('Extend')),
                ButtonSegment(value: 'shorten', label: Text('Shorten')),
              ],
              selected: {_mode},
              onSelectionChanged: (value) =>
                  setState(() => _mode = value.first),
            ),
          ] else ...[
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
            const SizedBox(height: 8),
            Row(
              children: [
                const Expanded(child: Text('Duration')),
                IconButton(
                  onPressed: _units > 1 ? () => setState(() => _units--) : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Text('$_units $unit'),
                IconButton(
                  onPressed: _units < maxUnits
                      ? () => setState(() => _units++)
                      : null,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            _BookingChangeInput(
              mode: _mode,
              rentalUnits: _mode == 'cancel' ? null : _units,
              startAt: _mode == 'edit' ? _startAt : null,
            ),
          ),
          child: Text(
            _mode == 'cancel' ? 'Review cancellation' : 'Review change',
          ),
        ),
      ],
    );
  }
}
