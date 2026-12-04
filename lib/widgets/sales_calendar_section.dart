import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:intl/intl.dart';

import '../models/booking.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import '../utils/sales_metrics.dart';
import 'status_badge.dart';

enum TimeOfDayFilter {
  allDay('All Day'),
  morning('Morning (6AM–12PM)'),
  afternoon('Afternoon (12PM–6PM)'),
  evening('Evening (6PM–12AM)');

  const TimeOfDayFilter(this.label);
  final String label;

  bool matches(DateTime timestamp) {
    final hour = timestamp.hour;
    return switch (this) {
      TimeOfDayFilter.allDay => true,
      TimeOfDayFilter.morning => hour >= 6 && hour < 12,
      TimeOfDayFilter.afternoon => hour >= 12 && hour < 18,
      TimeOfDayFilter.evening => hour >= 18 && hour <= 23,
    };
  }
}

class SalesCalendarSection extends StatefulWidget {
  const SalesCalendarSection({
    required this.bookings,
    required this.selectedDay,
    required this.displayYear,
    required this.displayMonth,
    required this.onSelectDay,
    required this.onChangeMonth,
    super.key,
  });

  final List<Booking> bookings;
  final DateTime selectedDay;
  final int displayYear;
  final int displayMonth;
  final ValueChanged<DateTime> onSelectDay;
  final void Function(int year, int month) onChangeMonth;

  @override
  State<SalesCalendarSection> createState() => _SalesCalendarSectionState();
}

class _SalesCalendarSectionState extends State<SalesCalendarSection> {
  TimeOfDayFilter _timeFilter = TimeOfDayFilter.allDay;

  List<int> _availableYears() {
    final nowYear = DateTime.now().year;
    final years = <int>{nowYear, nowYear - 1, nowYear - 2, nowYear - 3};
    for (final b in widget.bookings) {
      years.add(bookingActivityDate(b).year);
    }
    if (widget.displayYear > 0) {
      years.add(widget.displayYear);
    }
    final list = years.toList()..sort((a, b) => b.compareTo(a));
    return [0, ...list]; // 0 represents "All Years"
  }

  void _prevMonth() {
    if (widget.displayMonth == 1) {
      final nextYear = widget.displayYear == 0 ? 0 : widget.displayYear - 1;
      widget.onChangeMonth(nextYear, 12);
    } else {
      widget.onChangeMonth(widget.displayYear, widget.displayMonth - 1);
    }
  }

  void _nextMonth() {
    if (widget.displayMonth == 12) {
      final nextYear = widget.displayYear == 0 ? 0 : widget.displayYear + 1;
      widget.onChangeMonth(nextYear, 1);
    } else {
      widget.onChangeMonth(widget.displayYear, widget.displayMonth + 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final years = _availableYears();
    final isAllYears = widget.displayYear == 0;
    final gridYear = isAllYears ? DateTime.now().year : widget.displayYear;

    final byDay = <DateTime, List<Booking>>{};
    final byMonthDay = <(int, int), List<Booking>>{};
    for (final b in widget.bookings) {
      final d = bookingActivityDate(b);
      byDay.putIfAbsent(d, () => []).add(b);
      byMonthDay.putIfAbsent((d.month, d.day), () => []).add(b);
    }

    final firstOfMonth = DateTime(gridYear, widget.displayMonth, 1);
    final daysInMonth = DateTime(gridYear, widget.displayMonth + 1, 0).day;
    final startWeekdayOffset = firstOfMonth.weekday % 7; // Sun = 0
    final totalCells = ((startWeekdayOffset + daysInMonth + 6) ~/ 7) * 7;

    final selectedKey = DateTime(
      widget.selectedDay.year,
      widget.selectedDay.month,
      widget.selectedDay.day,
    );
    final rawDayBookings = isAllYears
        ? (byMonthDay[(selectedKey.month, selectedKey.day)] ??
            const <Booking>[])
        : (byDay[selectedKey] ?? const <Booking>[]);
    final dayBookings = rawDayBookings
        .where((b) => _timeFilter.matches(b.createdAt ?? b.startAt))
        .toList();
    final daySummary = SalesSummary.fromBookings(dayBookings);
    final monthName = DateFormat('MMMM').format(firstOfMonth);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: kPureWhite,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: kStoneBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.calendar_month_outlined,
                    size: 18,
                    color: kPineGreen,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Sales & Activity Calendar',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: kTrailCharcoal,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: kLightGreen,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: kStoneBorder),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: widget.displayYear,
                        isDense: true,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: kPineGreen,
                        ),
                        items: years
                            .map(
                              (y) => DropdownMenuItem(
                                value: y,
                                child: Text(y == 0 ? 'All Years' : '$y'),
                              ),
                            )
                            .toList(),
                        onChanged: (y) {
                          if (y != null) {
                            widget.onChangeMonth(y, widget.displayMonth);
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    tooltip: 'Previous month',
                    onPressed: _prevMonth,
                    icon: const Icon(Icons.chevron_left, color: kPineGreen),
                  ),
                  Text(
                    isAllYears
                        ? '$monthName (All Years)'
                        : '$monthName ${widget.displayYear}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: kTrailCharcoal,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next month',
                    onPressed: _nextMonth,
                    icon: const Icon(Icons.chevron_right, color: kPineGreen),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Row(
                children: [
                  _WeekdayLabel('Sun'),
                  _WeekdayLabel('Mon'),
                  _WeekdayLabel('Tue'),
                  _WeekdayLabel('Wed'),
                  _WeekdayLabel('Thu'),
                  _WeekdayLabel('Fri'),
                  _WeekdayLabel('Sat'),
                ],
              ),
              const SizedBox(height: 6),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: totalCells,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                  childAspectRatio: 1.05,
                ),
                itemBuilder: (context, index) {
                  final dayNumber = index - startWeekdayOffset + 1;
                  if (dayNumber < 1 || dayNumber > daysInMonth) {
                    return const SizedBox.shrink();
                  }
                  final cellDate = DateTime(
                    gridYear,
                    widget.displayMonth,
                    dayNumber,
                  );
                  final hasBookings = isAllYears
                      ? (byMonthDay[(widget.displayMonth, dayNumber)]
                                ?.isNotEmpty ??
                            false)
                      : (byDay[cellDate]?.isNotEmpty ?? false);
                  final isSelected = isAllYears
                      ? (selectedKey.month == widget.displayMonth &&
                            selectedKey.day == dayNumber)
                      : cellDate == selectedKey;

                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => widget.onSelectDay(cellDate),
                    child: Container(
                      decoration: BoxDecoration(
                        color: isSelected
                            ? kPineGreen
                            : hasBookings
                            ? kLightGreen
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        border: isSelected
                            ? Border.all(color: kPineGreen)
                            : hasBookings
                            ? Border.all(
                                color: kPineGreen.withValues(alpha: 0.25),
                              )
                            : null,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '$dayNumber',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: isSelected || hasBookings
                                  ? FontWeight.bold
                                  : FontWeight.w500,
                              color: isSelected ? kPureWhite : kTrailCharcoal,
                            ),
                          ),
                          if (hasBookings) ...[
                            const SizedBox(height: 2),
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isSelected ? kPureWhite : kPineGreen,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: kPureWhite,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: kStoneBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isAllYears
                          ? 'Daily Sales & Orders · ${DateFormat('MMM d').format(selectedKey)} (All Years)'
                          : 'Daily Sales & Orders · ${formatReadableDate(selectedKey)}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: kTrailCharcoal,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: kLightGreen,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${dayBookings.length} ${dayBookings.length == 1 ? 'order' : 'orders'} · ${formatPhp(daySummary.totalGrossSales)}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: kPineGreen,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 34,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: TimeOfDayFilter.values.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final filter = TimeOfDayFilter.values[index];
                    final selected = _timeFilter == filter;
                    return ChoiceChip(
                      label: Text(filter.label),
                      selected: selected,
                      onSelected: (_) => setState(() => _timeFilter = filter),
                      selectedColor: kPineGreen,
                      backgroundColor: kPureWhite,
                      showCheckmark: false,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      side: BorderSide(
                        color: selected ? kPineGreen : kStoneBorder,
                      ),
                      labelStyle: TextStyle(
                        color: selected ? kPureWhite : kTrailCharcoal,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              if (dayBookings.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    _timeFilter == TimeOfDayFilter.allDay
                        ? 'No sales or orders recorded on this date.'
                        : 'No sales or orders recorded during ${_timeFilter.label}.',
                    style: const TextStyle(fontSize: 12.5, color: kSlateMoss),
                  ),
                )
              else
                ...dayBookings.map((b) {
                  final shortId = b.id.length > 8
                      ? b.id.substring(0, 8).toUpperCase()
                      : b.id.toUpperCase();
                  final addOnText = b.addOns.isEmpty
                      ? 'No add-ons'
                      : b.addOns.map((a) => a.name).join(', ');
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: kChalkWhite,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: kStoneBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${b.gearName} (#$shortId)',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                  color: kTrailCharcoal,
                                ),
                              ),
                            ),
                            Text(
                              formatPhp(b.totalAmount),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13.5,
                                color: kPineGreen,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Renter: ${b.renterName} · ${b.rentalUnits} ${b.billingUnit == 'daily' ? 'day(s)' : 'hr(s)'}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: kSlateMoss,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Add-ons: $addOnText',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: kSlateMoss,
                          ),
                        ),
                        const SizedBox(height: 6),
                        StatusBadge(status: b.status),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }
}

class _WeekdayLabel extends StatelessWidget {
  const _WeekdayLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Center(
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: kSlateMoss,
        ),
      ),
    ),
  );
}
