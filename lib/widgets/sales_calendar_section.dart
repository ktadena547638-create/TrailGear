// Interactive monthly calendar and time-of-day filter for reviewing daily sales and orders.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:intl/intl.dart';

import '../models/booking.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import '../utils/sales_metrics.dart';
import 'order_receipt_modal.dart';
import 'status_badge.dart';

// Filters bookings by morning, afternoon, or evening pickup/order hours.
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

// Displays a month grid with daily sales totals and a list of orders for the selected day.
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

  void _openSalesExplorer(
    BuildContext context, {
    required DateTime selectedDay,
    required int displayYear,
    required int displayMonth,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kPureWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        minChildSize: 0.55,
        maxChildSize: 0.95,
        builder: (_, scrollController) => _SalesOrdersExplorerSheet(
          bookings: widget.bookings,
          initialDay: selectedDay,
          initialYear: displayYear == 0 ? DateTime.now().year : displayYear,
          initialMonth: displayMonth,
          scrollController: scrollController,
        ),
      ),
    );
  }

  Future<void> _openMonthYearPicker(List<int> years) async {
    var pickedYear = widget.displayYear;
    var pickedMonth = widget.displayMonth;
    final confirmed = await showDialog<(int, int)>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('Select Month & Year'),
            content: SizedBox(
              width: 320,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: years.contains(pickedYear)
                        ? pickedYear
                        : years.first,
                    decoration: const InputDecoration(labelText: 'Year'),
                    items: years
                        .map(
                          (y) => DropdownMenuItem(
                            value: y,
                            child: Text(y == 0 ? 'All Years' : '$y'),
                          ),
                        )
                        .toList(),
                    onChanged: (y) {
                      if (y != null) setDialogState(() => pickedYear = y);
                    },
                  ),
                  const SizedBox(height: 14),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: 12,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 2.2,
                        ),
                    itemBuilder: (context, index) {
                      final month = index + 1;
                      final selected = pickedMonth == month;
                      final label = DateFormat(
                        'MMM',
                      ).format(DateTime(2026, month));
                      return OutlinedButton(
                        onPressed: () =>
                            setDialogState(() => pickedMonth = month),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: selected ? kPineGreen : kPureWhite,
                          foregroundColor: selected
                              ? kPureWhite
                              : kTrailCharcoal,
                          side: BorderSide(
                            color: selected ? kPineGreen : kStoneBorder,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: EdgeInsets.zero,
                        ),
                        child: Text(
                          label,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, (pickedYear, pickedMonth)),
                child: const Text('Apply'),
              ),
            ],
          );
        },
      ),
    );
    if (confirmed != null) {
      widget.onChangeMonth(confirmed.$1, confirmed.$2);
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
    final dayBookings = isAllYears
        ? (byMonthDay[(selectedKey.month, selectedKey.day)] ??
            const <Booking>[])
        : (byDay[selectedKey] ?? const <Booking>[]);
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
              const Row(
                children: [
                  Icon(
                    Icons.calendar_month_outlined,
                    size: 18,
                    color: kPineGreen,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Calendar',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: kTrailCharcoal,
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
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _openMonthYearPicker(years),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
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
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.arrow_drop_down,
                            size: 20,
                            color: kPineGreen,
                          ),
                        ],
                      ),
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
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kStoneBorder),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _openSalesExplorer(
              context,
              selectedDay: selectedKey,
              displayYear: widget.displayYear,
              displayMonth: widget.displayMonth,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isAllYears
                              ? 'Sales & Orders · ${DateFormat('MMM d').format(selectedKey)} (All Years)'
                              : 'Sales & Orders · ${formatReadableDate(selectedKey)}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: kTrailCharcoal,
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Tap to explore Daily, Monthly, Yearly & All Years',
                          style: TextStyle(
                            fontSize: 11,
                            color: kPineGreen,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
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
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${dayBookings.length} ${dayBookings.length == 1 ? 'order' : 'orders'} · ${formatPhp(daySummary.totalGrossSales)}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: kPineGreen,
                          ),
                        ),
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.chevron_right,
                          size: 16,
                          color: kPineGreen,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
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

// Full Sales & Orders Explorer modal with Daily, Monthly, Yearly, and All Years tabs.
class _SalesOrdersExplorerSheet extends StatefulWidget {
  const _SalesOrdersExplorerSheet({
    required this.bookings,
    required this.initialDay,
    required this.initialYear,
    required this.initialMonth,
    required this.scrollController,
  });

  final List<Booking> bookings;
  final DateTime initialDay;
  final int initialYear;
  final int initialMonth;
  final ScrollController scrollController;

  @override
  State<_SalesOrdersExplorerSheet> createState() =>
      _SalesOrdersExplorerSheetState();
}

class _SalesOrdersExplorerSheetState extends State<_SalesOrdersExplorerSheet> {
  late DateTime _day;
  late int _month;
  late int _year;

  @override
  void initState() {
    super.initState();
    _day = widget.initialDay;
    _month = widget.initialMonth;
    _year = widget.initialYear;
  }

  List<int> _yearsList() {
    final years = <int>{DateTime.now().year, _year};
    for (final b in widget.bookings) {
      years.add(bookingActivityDate(b).year);
    }
    return years.toList()..sort((a, b) => b.compareTo(a));
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDate: _day,
    );
    if (picked != null && mounted) {
      setState(() => _day = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Widget _buildPeriodBody(List<Booking> items, {Widget? filterBar}) {
    final summary = SalesSummary.fromBookings(items);
    final sorted = items.toList()
      ..sort((a, b) {
        final ta = a.paidAt ?? a.createdAt ?? a.startAt;
        final tb = b.paidAt ?? b.createdAt ?? b.startAt;
        return tb.compareTo(ta);
      });

    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.all(16),
      children: [
        if (filterBar != null) ...[filterBar, const SizedBox(height: 10)],
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: kLightGreen,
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
                      'Total Sales: ${formatPhp(summary.totalGrossSales)}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: kPineGreen,
                      ),
                    ),
                  ),
                  Text(
                    '${summary.totalOrders} ${summary.totalOrders == 1 ? 'order' : 'orders'}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: kTrailCharcoal,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Base: ${formatPhp(summary.baseRentalSales)} · Add-ons: ${formatPhp(summary.addOnSales)} · Completed: ${summary.completedOrders}',
                style: const TextStyle(fontSize: 12, color: kSlateMoss),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (sorted.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: Text(
                'No sales or orders recorded for this period.',
                style: TextStyle(color: kSlateMoss),
              ),
            ),
          )
        else
          for (final b in sorted) _explorerOrderTile(b),
      ],
    );
  }

  Widget _explorerOrderTile(Booking b) {
    final shortId = b.id.length > 8
        ? b.id.substring(0, 8).toUpperCase()
        : b.id.toUpperCase();
    final paidTime = b.paidAt ?? b.createdAt;
    final paidLabel = paidTime != null
        ? 'Paid ${DateFormat('MMM d, h:mm a').format(paidTime)}'
        : 'Reserved ${DateFormat('MMM d, h:mm a').format(b.startAt)}';
    final pickupRange =
        'Pickup ${DateFormat('MMM d, h:mm a').format(b.startAt)} – ${DateFormat('h:mm a').format(b.endAt)}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: kPureWhite,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => showOrderReceiptModal(context, b),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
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
                  '$paidLabel • $pickupRange',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: kPineGreen,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Renter: ${b.renterName} · ${b.hubName}',
                  style: const TextStyle(fontSize: 12, color: kSlateMoss),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    StatusBadge(status: b.status),
                    const Text(
                      'Tap for receipt ›',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: kPineGreen,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final years = _yearsList();
    final dayKey = DateTime(_day.year, _day.month, _day.day);
    final dailyItems = widget.bookings
        .where((b) => bookingActivityDate(b) == dayKey)
        .toList();
    final monthlyItems = widget.bookings.where((b) {
      final d = bookingActivityDate(b);
      return d.year == _year && d.month == _month;
    }).toList();
    final yearlyItems = widget.bookings
        .where((b) => bookingActivityDate(b).year == _year)
        .toList();

    return DefaultTabController(
      length: 4,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: kStoneBorder,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Row(
                children: [
                  Icon(Icons.analytics_outlined, color: kPineGreen),
                  SizedBox(width: 8),
                  Text(
                    'Sales & Orders Explorer',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: kTrailCharcoal,
                    ),
                  ),
                ],
              ),
            ),
            const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: kPineGreen,
              unselectedLabelColor: kSlateMoss,
              indicatorColor: kPineGreen,
              tabs: [
                Tab(text: 'Daily'),
                Tab(text: 'Monthly'),
                Tab(text: 'Yearly'),
                Tab(text: 'All Years'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _buildPeriodBody(
                    dailyItems,
                    filterBar: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Selected date',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _pickDay,
                          icon: const Icon(Icons.calendar_month, size: 18),
                          label: Text(formatReadableDate(dayKey)),
                        ),
                      ],
                    ),
                  ),
                  _buildPeriodBody(
                    monthlyItems,
                    filterBar: Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: _month,
                            decoration: const InputDecoration(
                              labelText: 'Month',
                              isDense: true,
                            ),
                            items: [
                              for (var m = 1; m <= 12; m++)
                                DropdownMenuItem(
                                  value: m,
                                  child: Text(
                                    DateFormat('MMMM').format(DateTime(2026, m)),
                                  ),
                                ),
                            ],
                            onChanged: (m) {
                              if (m != null) setState(() => _month = m);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: years.contains(_year)
                                ? _year
                                : years.first,
                            decoration: const InputDecoration(
                              labelText: 'Year',
                              isDense: true,
                            ),
                            items: [
                              for (final y in years)
                                DropdownMenuItem(value: y, child: Text('$y')),
                            ],
                            onChanged: (y) {
                              if (y != null) setState(() => _year = y);
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  _buildPeriodBody(
                    yearlyItems,
                    filterBar: DropdownButtonFormField<int>(
                      initialValue: years.contains(_year) ? _year : years.first,
                      decoration: const InputDecoration(
                        labelText: 'Year',
                        isDense: true,
                      ),
                      items: [
                        for (final y in years)
                          DropdownMenuItem(value: y, child: Text('$y')),
                      ],
                      onChanged: (y) {
                        if (y != null) setState(() => _year = y);
                      },
                    ),
                  ),
                  _buildPeriodBody(widget.bookings),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
