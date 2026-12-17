// Alarm-style Days + Hours drum wheel picker and combined pricing helpers.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import '../theme/app_colors.dart';
import '../utils/currency.dart';

// Computes the combined base and add-on total for days + hours.
double computeCombinedRentalTotal({
  required int days,
  required int hours,
  required double dailyRate,
  required double hourlyRate,
  double addOnDailyRate = 0,
  double addOnHourlyRate = 0,
}) {
  final dayCents = ((dailyRate + addOnDailyRate) * 100).round() * days;
  final hourCents = ((hourlyRate + addOnHourlyRate) * 100).round() * hours;
  return (dayCents + hourCents) / 100;
}

// Formats a days + hours duration into a short readable label.
String formatDurationSummary(int days, int hours) {
  final parts = <String>[
    if (days > 0) '$days ${days == 1 ? 'day' : 'days'}',
    if (hours > 0) '$hours ${hours == 1 ? 'hr' : 'hrs'}',
  ];
  return parts.isEmpty ? '1 hr' : parts.join(' ');
}

// Scrollable Days + Hours drum picker modeled after an alarm/timer wheel.
class DurationWheelPicker extends StatefulWidget {
  const DurationWheelPicker({
    required this.days,
    required this.hours,
    required this.dailyRate,
    required this.hourlyRate,
    required this.onChanged,
    this.maxDays = 30,
    this.minTotalHours = 1,
    this.compact = false,
    super.key,
  });

  final int days;
  final int hours;
  final double dailyRate;
  final double hourlyRate;
  final void Function(int days, int hours) onChanged;
  final int maxDays;
  final int minTotalHours;
  final bool compact;

  @override
  State<DurationWheelPicker> createState() => _DurationWheelPickerState();
}

class _DurationWheelPickerState extends State<DurationWheelPicker> {
  late FixedExtentScrollController _daysController;
  late FixedExtentScrollController _hoursController;
  late int _days;
  late int _hours;
  bool _isProgrammaticSync = false;

  @override
  void initState() {
    super.initState();
    _days = widget.days.clamp(0, widget.maxDays);
    _hours = widget.hours.clamp(0, 23);
    if (_days == 0 && _hours == 0) _hours = 1;
    _daysController = FixedExtentScrollController(initialItem: _days);
    _hoursController = FixedExtentScrollController(initialItem: _hours);
  }

  @override
  void didUpdateWidget(covariant DurationWheelPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextDays = widget.days.clamp(0, widget.maxDays);
    final nextHours = (nextDays == 0 && widget.hours == 0)
        ? 1
        : widget.hours.clamp(0, 23);
    final daysChanged = nextDays != _days;
    final hoursChanged = nextHours != _hours;
    if (!daysChanged && !hoursChanged) return;

    _days = nextDays;
    _hours = nextHours;

    // Defer controller jumps until after build and suppress onChanged echo.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _isProgrammaticSync = true;
      try {
        if (daysChanged &&
            _daysController.hasClients &&
            _daysController.selectedItem != _days) {
          _daysController.jumpToItem(_days);
        }
        if (hoursChanged &&
            _hoursController.hasClients &&
            _hoursController.selectedItem != _hours) {
          _hoursController.jumpToItem(_hours);
        }
      } finally {
        _isProgrammaticSync = false;
      }
    });
  }

  @override
  void dispose() {
    _daysController.dispose();
    _hoursController.dispose();
    super.dispose();
  }

  void _animateTo(FixedExtentScrollController controller, int target) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && controller.hasClients) {
        controller.animateToItem(
          target,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _handleDaysChanged(int nextDays) {
    if (_isProgrammaticSync) return;
    var resolvedDays = nextDays;
    var nextHours = _hours;
    final minTotal = widget.minTotalHours < 1 ? 1 : widget.minTotalHours;
    if (resolvedDays * 24 + nextHours < minTotal) {
      resolvedDays = (minTotal ~/ 24).clamp(0, widget.maxDays);
      nextHours = (minTotal % 24).clamp(0, 23);
      if (resolvedDays != nextDays) {
        _animateTo(_daysController, resolvedDays);
      }
      if (nextHours != _hours) {
        _animateTo(_hoursController, nextHours);
      }
    }
    if (resolvedDays == _days && nextHours == _hours) return;
    setState(() {
      _days = resolvedDays;
      _hours = nextHours;
    });
    widget.onChanged(_days, _hours);
  }

  void _handleHoursChanged(int nextHours) {
    if (_isProgrammaticSync) return;
    var resolvedDays = _days;
    var resolvedHours = nextHours;
    final minTotal = widget.minTotalHours < 1 ? 1 : widget.minTotalHours;
    if (resolvedDays * 24 + resolvedHours < minTotal) {
      resolvedDays = (minTotal ~/ 24).clamp(0, widget.maxDays);
      resolvedHours = (minTotal % 24).clamp(0, 23);
      if (resolvedDays != _days) {
        _animateTo(_daysController, resolvedDays);
      }
      if (resolvedHours != nextHours) {
        _animateTo(_hoursController, resolvedHours);
      }
    }
    if (resolvedDays == _days && resolvedHours == _hours) return;
    setState(() {
      _days = resolvedDays;
      _hours = resolvedHours;
    });
    widget.onChanged(_days, _hours);
  }

  @override
  Widget build(BuildContext context) {
    final wheelHeight = widget.compact ? 118.0 : 144.0;
    final itemExtent = widget.compact ? 38.0 : 44.0;
    final baseTotal = computeCombinedRentalTotal(
      days: _days,
      hours: _hours,
      dailyRate: widget.dailyRate,
      hourlyRate: widget.hourlyRate,
    );

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kPureWhite,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kStoneBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Days',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: kSlateMoss,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Hours',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: kSlateMoss,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: wheelHeight,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  height: itemExtent,
                  decoration: BoxDecoration(
                    color: kLightGreen,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: kPineGreen.withValues(alpha: 0.25),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: _WheelColumn(
                        controller: _daysController,
                        itemCount: widget.maxDays + 1,
                        selectedValue: _days,
                        itemExtent: itemExtent,
                        unitSuffix: 'd',
                        onSelectedItemChanged: _handleDaysChanged,
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        ':',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: kPineGreen,
                        ),
                      ),
                    ),
                    Expanded(
                      child: _WheelColumn(
                        controller: _hoursController,
                        itemCount: 24,
                        selectedValue: _hours,
                        itemExtent: itemExtent,
                        unitSuffix: 'h',
                        onSelectedItemChanged: _handleHoursChanged,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Duration: ${formatDurationSummary(_days, _hours)} (${_days * 24 + _hours}h)',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: kTrailCharcoal,
                  ),
                ),
              ),
              Text(
                formatPhp(baseTotal),
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.bold,
                  color: kPineGreen,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WheelColumn extends StatelessWidget {
  const _WheelColumn({
    required this.controller,
    required this.itemCount,
    required this.selectedValue,
    required this.itemExtent,
    required this.unitSuffix,
    required this.onSelectedItemChanged,
  });

  final FixedExtentScrollController controller;
  final int itemCount;
  final int selectedValue;
  final double itemExtent;
  final String unitSuffix;
  final ValueChanged<int> onSelectedItemChanged;

  @override
  Widget build(BuildContext context) {
    return ListWheelScrollView.useDelegate(
      controller: controller,
      itemExtent: itemExtent,
      physics: const FixedExtentScrollPhysics(),
      perspective: 0.003,
      diameterRatio: 1.35,
      onSelectedItemChanged: onSelectedItemChanged,
      childDelegate: ListWheelChildBuilderDelegate(
        childCount: itemCount,
        builder: (context, index) {
          final isSelected = index == selectedValue;
          return Center(
            child: Text(
              '$index$unitSuffix',
              style: TextStyle(
                fontSize: isSelected ? 20 : 16,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected
                    ? kPineGreen
                    : kSlateMoss.withValues(alpha: 0.65),
              ),
            ),
          );
        },
      ),
    );
  }
}
