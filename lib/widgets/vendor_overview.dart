// Displays fleet status cards, total sales summary, and the interactive sales calendar for vendors.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/gear_provider.dart';
import '../providers/vendor_bookings_provider.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/fleet_metrics.dart';
import '../utils/sales_metrics.dart';
import 'fleet_drilldown_sheet.dart';
import 'sales_calendar_section.dart';
import 'vendor_metric_card.dart';

// Combines live fleet counts and revenue analytics on the vendor dashboard.
class VendorOverview extends ConsumerWidget {
  const VendorOverview({
    required this.selectedDay,
    required this.displayYear,
    required this.displayMonth,
    required this.onSelectDay,
    required this.onChangeMonth,
    super.key,
  });

  final DateTime selectedDay;
  final int displayYear;
  final int displayMonth;
  final ValueChanged<DateTime> onSelectDay;
  final void Function(int year, int month) onChangeMonth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookings =
        ref.watch(vendorBookingsProvider).asData?.value ?? const [];
    final gears = ref.watch(gearProvider).asData?.value ?? const [];
    final metrics = FleetMetrics.compute(gears: gears, bookings: bookings);
    final sales = SalesSummary.fromBookings(bookings);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              VendorMetricCard(
                label: 'Ready to Rent',
                value: '${metrics.readyToRent}',
                onTap: () => showFleetStatusDrilldownSheet(
                  context,
                  title: 'Ready to Rent',
                  gears: gears,
                  bookings: bookings,
                  filter: FleetStatusFilter.readyToRent,
                ),
              ),
              const SizedBox(width: 8),
              VendorMetricCard(
                label: 'For Pickup',
                value: '${metrics.forPickup}',
                onTap: () => showFleetStatusDrilldownSheet(
                  context,
                  title: 'For Pickup',
                  gears: gears,
                  bookings: bookings,
                  filter: FleetStatusFilter.forPickup,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              VendorMetricCard(
                label: 'In Use',
                value: '${metrics.inUse}',
                onTap: () => showFleetStatusDrilldownSheet(
                  context,
                  title: 'In Use',
                  gears: gears,
                  bookings: bookings,
                  filter: FleetStatusFilter.inUse,
                ),
              ),
              const SizedBox(width: 8),
              VendorMetricCard(
                label: 'Inactive / In Repair',
                value: '${metrics.inactiveOrInRepair}',
                onTap: () => showFleetStatusDrilldownSheet(
                  context,
                  title: 'Inactive / In Repair',
                  gears: gears,
                  bookings: bookings,
                  filter: FleetStatusFilter.inactiveOrInRepair,
                ),
              ),
            ],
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.payments_outlined,
                      size: 18,
                      color: kPineGreen,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Sales & Orders Summary',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: kTrailCharcoal,
                        ),
                      ),
                    ),
                    Text(
                      formatPhp(sales.totalGrossSales),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: kPineGreen,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Divider(height: 1, color: kStoneBorder),
                const SizedBox(height: 10),
                _SummaryRow(
                  label: 'Base Rental Sales',
                  value: formatPhp(sales.baseRentalSales),
                ),
                _SummaryRow(
                  label: 'Safety Gear Add-On Sales',
                  value: formatPhp(sales.addOnSales),
                ),
                _SummaryRow(
                  label: 'Total Orders (All Statuses)',
                  value: '${sales.totalOrders}',
                ),
                _SummaryRow(
                  label: 'Paid Orders (Revenue)',
                  value: '${sales.revenueOrders}',
                ),
                _SummaryRow(
                  label: 'Completed Orders',
                  value: '${sales.completedOrders}',
                ),
                _SummaryRow(
                  label: 'Active / Pickup Orders',
                  value: '${sales.activeOrPickupOrders}',
                ),
                if (sales.cancelledOrFailedOrders > 0)
                  _SummaryRow(
                    label: 'Cancelled / Expired / Failed',
                    value: '${sales.cancelledOrFailedOrders}',
                  ),
                _SummaryRow(
                  label: 'Average Order Value (Paid)',
                  value: formatPhp(sales.averageOrderValue),
                  isLast: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SalesCalendarSection(
            bookings: bookings,
            selectedDay: selectedDay,
            displayYear: displayYear,
            displayMonth: displayMonth,
            onSelectDay: onSelectDay,
            onChangeMonth: onChangeMonth,
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    this.isLast = false,
  });

  final String label;
  final String value;
  final bool isLast;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: isLast ? 0 : 6),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 13, color: kSlateMoss),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: kTrailCharcoal,
          ),
        ),
      ],
    ),
  );
}
