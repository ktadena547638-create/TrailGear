import 'dart:async';

import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import '../services/server_clock.dart';
import '../theme/app_colors.dart';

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
      return const Text(
        'Rental time has ended',
        style: TextStyle(color: kAlertRed, fontWeight: FontWeight.bold),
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
