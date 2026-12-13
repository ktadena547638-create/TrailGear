// Live ticking countdown timer showing remaining rental time synced to server time.
import 'dart:async';

import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import '../models/booking.dart';
import '../services/notification_service.dart';
import '../services/server_clock.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';

// Displays HH:MM:SS remaining until the rental deadline or a red overdue notice.
class RentalCountdown extends StatefulWidget {
  const RentalCountdown({
    required this.activatedAt,
    required this.rentalHours,
    super.key,
  });

  final DateTime activatedAt;
  final int rentalHours;

  @override
  State<RentalCountdown> createState() => _RentalCountdownState();
}

class _RentalCountdownState extends State<RentalCountdown> {
  final _clock = ServerClock();
  Timer? _timer;
  DateTime? _now;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _syncClock();
  }

  Future<void> _syncClock() async {
    try {
      await _clock.synchronize();
      if (!mounted) return;
      setState(() => _now = _clock.now);
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _now = _clock.now);
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    if (_error != null) {
      return Text('Server timer unavailable: $_error');
    }
    if (now == null) return const Text('Syncing server timer…');
    final deadline = _clock.rentalDeadline(
      widget.activatedAt,
      widget.rentalHours,
    );
    final remaining = deadline.difference(now);
    if (remaining.isNegative) {
      final overdue = now.difference(deadline);
      final lateFee = computeOverdueLateFee(overdue);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Overdue: ${formatOverdueHms(overdue)}',
            style: const TextStyle(
              color: kAlertRed,
              fontWeight: FontWeight.bold,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Late fee: +${formatPhp(lateFee)} (₱10.00/hr)',
            style: const TextStyle(
              color: kAlertRed,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      );
    }
    final hours = remaining.inHours.toString().padLeft(2, '0');
    final minutes = remaining.inMinutes
        .remainder(60)
        .toString()
        .padLeft(2, '0');
    final seconds = remaining.inSeconds
        .remainder(60)
        .toString()
        .padLeft(2, '0');
    return Text(
      '$hours:$minutes:$seconds remaining',
      style: const TextStyle(
        color: kPineGreen,
        fontSize: 20,
        fontWeight: FontWeight.bold,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
  }
}

// Live ticking overdue timer and ₱10/hr late-fee badge for active bookings past their end time.
class OverdueTimerBadge extends StatefulWidget {
  const OverdueTimerBadge({
    required this.booking,
    this.compact = false,
    super.key,
  });

  final Booking booking;
  final bool compact;

  @override
  State<OverdueTimerBadge> createState() => _OverdueTimerBadgeState();
}

class _OverdueTimerBadgeState extends State<OverdueTimerBadge> {
  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _startTimerIfActive();
  }

  @override
  void didUpdateWidget(covariant OverdueTimerBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.booking.status != widget.booking.status ||
        oldWidget.booking.endAt != widget.booking.endAt) {
      _timer?.cancel();
      _startTimerIfActive();
    }
  }

  void _startTimerIfActive() {
    if (widget.booking.status != BookingStatus.active) return;
    _now = DateTime.now();
    _notifyIfExpired();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
      _notifyIfExpired();
    });
  }

  void _notifyIfExpired() {
    if (!_now.isAfter(widget.booking.endAt)) return;
    unawaited(
      NotificationService().notifyRentalExpiredIfNeeded(
        bookingId: widget.booking.id,
        gearName: widget.booking.gearName,
        renterUid: widget.booking.renterUid,
        hubId: widget.booking.hubId,
      ),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.booking.status != BookingStatus.active ||
        !_now.isAfter(widget.booking.endAt)) {
      return const SizedBox.shrink();
    }
    final overdue = _now.difference(widget.booking.endAt);
    final lateFee = computeOverdueLateFee(overdue);

    return Container(
      margin: EdgeInsets.only(top: widget.compact ? 4 : 8),
      padding: EdgeInsets.symmetric(
        horizontal: widget.compact ? 8 : 10,
        vertical: widget.compact ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFFFEBEE),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kAlertRed.withValues(alpha: 0.45)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.timer_off_outlined, size: 14, color: kAlertRed),
              const SizedBox(width: 4),
              Text(
                'Overdue: ${formatOverdueHms(overdue)}',
                style: TextStyle(
                  color: kAlertRed,
                  fontSize: widget.compact ? 11.5 : 12.5,
                  fontWeight: FontWeight.bold,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: kAlertRed,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Late fee: +${formatPhp(lateFee)}',
              style: TextStyle(
                color: kPureWhite,
                fontSize: widget.compact ? 10.5 : 11.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
