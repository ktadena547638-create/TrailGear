// Bottom sheet used by vendors to verify pickup, activate rentals, and process returns.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/booking.dart';
import '../providers/booking_service_provider.dart';
import '../providers/user_profile_provider.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import '../utils/error_mapper.dart';
import 'rental_countdown.dart';
import 'status_badge.dart';

// Opens the rental handover modal for a booking from the vendor queue or drilldown.
Future<void> showRentalHandoverSheet(
  BuildContext context,
  Booking booking,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kPureWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: RentalHandoverSheet(
          booking: booking,
          onCompleted: () => Navigator.of(sheetContext).pop(),
        ),
      ),
    ),
  );
}

class RentalHandoverSheet extends ConsumerStatefulWidget {
  const RentalHandoverSheet({
    required this.booking,
    this.fromQrScan = false,
    this.onCompleted,
    this.onScanAnother,
    super.key,
  });

  final Booking booking;
  final bool fromQrScan;
  final VoidCallback? onCompleted;
  final VoidCallback? onScanAnother;

  @override
  ConsumerState<RentalHandoverSheet> createState() =>
      _RentalHandoverSheetState();
}

class _RentalHandoverSheetState extends ConsumerState<RentalHandoverSheet> {
  late Booking _booking;
  bool _busy = false;
  bool _pickupConfirmedInSession = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _booking = widget.booking;
  }

  @override
  void didUpdateWidget(covariant RentalHandoverSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.booking != widget.booking) {
      _booking = widget.booking;
    }
  }

  Future<void> _confirmPickup() async {
    if (_busy || _pickupConfirmedInSession) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final service = ref.read(bookingServiceProvider);
      await service.confirmPickup(_booking.id, qrVerified: widget.fromQrScan);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pickup confirmed. Rental is now in use.'),
          backgroundColor: kSuccessGreen,
        ),
      );
      if (widget.onCompleted != null) {
        widget.onCompleted!.call();
        return;
      }
      final updated = await service.getById(_booking.id);
      if (!mounted) return;
      setState(() {
        _booking = updated;
        _pickupConfirmedInSession = true;
        _busy = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = ErrorMapper.message(error);
          _busy = false;
        });
      }
    }
  }

  Future<void> _confirmReturn() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final service = ref.read(bookingServiceProvider);
      final result = await service.returnRental(_booking.id);
      final updated = await service.getById(_booking.id);
      if (!mounted) return;
      setState(() => _booking = updated);
      final fee = result['lateFeeAmount'] as num? ?? 0;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            fee > 0
                ? 'Rental returned. Late fee ${formatPhp(fee)} recorded.'
                : 'Return confirmed. Rental completed.',
          ),
          backgroundColor: kSuccessGreen,
        ),
      );
      widget.onCompleted?.call();
    } catch (error) {
      if (mounted) {
        setState(() => _error = ErrorMapper.message(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _endSessionEarly() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('End session now?'),
        content: Text(
          'Mark ${_booking.gearName} as returned immediately and restore available stock?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Keep active'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('End session'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final service = ref.read(bookingServiceProvider);
      await service.endSessionEarly(_booking.id);
      final updated = await service.getById(_booking.id);
      if (!mounted) return;
      setState(() => _booking = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Session ended early. Gear marked as returned.'),
          backgroundColor: kSuccessGreen,
        ),
      );
      widget.onCompleted?.call();
    } catch (error) {
      if (mounted) {
        setState(() => _error = ErrorMapper.message(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isPending = _booking.status == BookingStatus.pending;
    final isPaid = _booking.status == BookingStatus.paid;
    final isForPickup = isForPickupBooking(_booking);
    final isActive = isInUseBooking(_booking);
    final unitWord = _booking.billingUnit == 'daily' ? 'day(s)' : 'hour(s)';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.qr_code_2, color: kPineGreen, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isForPickup
                    ? 'Rental Handover'
                    : isActive
                    ? 'Active Rental Return'
                    : 'Rental Summary',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: kTrailCharcoal,
                ),
              ),
            ),
            if (isPaid || isActive)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F5E9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: kSuccessGreen.withValues(alpha: 0.5),
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.verified, size: 14, color: kSuccessGreen),
                    SizedBox(width: 4),
                    Text(
                      'PAID',
                      style: TextStyle(
                        color: kSuccessGreen,
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              )
            else if (isPending)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: kWarningAmber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: kWarningAmber.withValues(alpha: 0.5),
                  ),
                ),
                child: const Text(
                  'AWAITING SCAN',
                  style: TextStyle(
                    color: kWarningAmber,
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: StatusBadge(status: _booking.status),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: kChalkWhite,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: kStoneBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _booking.gearName.trim().isEmpty
                    ? 'Unnamed Gear'
                    : _booking.gearName,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: kTrailCharcoal,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${_booking.renterName} · ${_booking.hubName}',
                style: const TextStyle(color: kSlateMoss, fontSize: 13),
              ),
              const Divider(height: 18),
              _detailRow('Booking ID', _booking.id),
              _detailRow(
                'Duration',
                '${_booking.rentalUnits} $unitWord',
              ),
              _detailRow(
                'Schedule',
                formatReadableDateRange(_booking.startAt, _booking.endAt),
              ),
              _detailRow('Total paid', formatPhp(_booking.totalAmount)),
            ],
          ),
        ),
        if (isActive && _booking.activatedAt != null) ...[
          const SizedBox(height: 12),
          Center(
            child: RentalCountdown(
              activatedAt: _booking.activatedAt!,
              rentalHours: _booking.rentalHours,
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            _error!,
            style: const TextStyle(color: kAlertRed, fontSize: 13),
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: 16),
        if (isForPickup &&
            (widget.fromQrScan ||
                ref.watch(userProfileProvider).asData?.value['role'] ==
                    'admin'))
          FilledButton.icon(
            onPressed: _busy ? null : _confirmPickup,
            style: FilledButton.styleFrom(
              backgroundColor: kPineGreen,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            icon: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check_circle_outline),
            label: Text(
              _busy
                  ? 'Starting rental…'
                  : widget.fromQrScan
                  ? 'Confirm Pickup & Start Rental'
                  : 'Approve Without QR',
            ),
          )
        else if (isForPickup)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: kLightGreen,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: kStoneBorder),
            ),
            child: const Text(
              'Scan the renter QR pass at the counter to verify payment and confirm pickup.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: kTrailCharcoal,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          )
        else if (isActive && _pickupConfirmedInSession)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: kLightGreen,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              'Pickup confirmed. Rental is now in use. Scan or tap again when the gear is returned.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: kPineGreen,
                fontWeight: FontWeight.w600,
              ),
            ),
          )
        else if (isActive) ...[
          SizedBox(
            height: 42,
            child: FilledButton.icon(
              onPressed: _busy ? null : _confirmReturn,
              style: FilledButton.styleFrom(
                backgroundColor: kPineGreen,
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
                  : const Icon(Icons.assignment_return_outlined, size: 18),
              label: Text(
                _busy ? 'Completing…' : 'Confirm Return',
                maxLines: 1,
              ),
            ),
          ),
          if (DateTime.now().isBefore(_booking.endAt)) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 42,
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _endSessionEarly,
                style: OutlinedButton.styleFrom(
                  foregroundColor: kAlertRed,
                  side: const BorderSide(color: kAlertRed),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.stop_circle_outlined, size: 18),
                label: const Text('End Session', maxLines: 1),
              ),
            ),
          ],
        ]
        else
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: kLightGreen,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'Status: ${_booking.status.name.toUpperCase()}. No further handover action required.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: kPineGreen,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        if (widget.onScanAnother != null) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: _busy ? null : widget.onScanAnother,
            child: const Text('Scan another pass'),
          ),
        ],
      ],
    );
  }

  Widget _detailRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 92,
          child: Text(
            label,
            style: const TextStyle(color: kSlateMoss, fontSize: 12.5),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              color: kTrailCharcoal,
              fontWeight: FontWeight.w600,
              fontSize: 12.5,
            ),
          ),
        ),
      ],
    ),
  );
}
