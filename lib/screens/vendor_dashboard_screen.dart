// Vendor and staff operations screen showing live metrics, sales calendar, and pickup/return queue.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../providers/vendor_bookings_provider.dart';
import '../theme/app_colors.dart';
import '../widgets/admin_return_banner.dart';
import '../widgets/export_sales_dialog.dart';
import '../widgets/notifications_sheet.dart';
import '../widgets/topo_header.dart';
import '../widgets/vendor_overview.dart';
import '../widgets/vendor_queue.dart';

// Displays daily operations, CSV export, gear management, and QR pass scanning shortcuts.
class VendorDashboardScreen extends ConsumerStatefulWidget {
  const VendorDashboardScreen({super.key});

  @override
  ConsumerState<VendorDashboardScreen> createState() =>
      _VendorDashboardScreenState();
}

class _VendorDashboardScreenState extends ConsumerState<VendorDashboardScreen> {
  late DateTime _selectedDay;
  late int _displayYear;
  late int _displayMonth;

  @override
  void initState() {
    super.initState();
    // Default the sales calendar to today's date and current month.
    final now = DateTime.now();
    _selectedDay = DateTime(now.year, now.month, now.day);
    _displayYear = now.year;
    _displayMonth = now.month;
  }

  @override
  Widget build(BuildContext context) {
    final bookings =
        ref.watch(vendorBookingsProvider).asData?.value ?? const [];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Operations'),
        actions: [
          const NotificationsBellButton(),
          IconButton(
            tooltip: 'Export sales & orders',
            onPressed: () => showExportSalesDialog(
              context,
              allBookings: bookings,
              selectedDay: _selectedDay,
              selectedYear: _displayYear,
              selectedMonth: _displayMonth,
            ),
            icon: const Icon(Icons.download_rounded),
          ),
          IconButton(
            tooltip: 'Manage gear',
            onPressed: () => context.push('/vendor/manage'),
            icon: const Icon(Icons.inventory_2_outlined),
          ),
          IconButton(
            tooltip: 'Profile',
            onPressed: () => context.push('/profile'),
            icon: const Icon(Icons.person_outline),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const AdminReturnBanner(),
          const TopoHeader(
            title: 'Operations',
            subtitle: 'Live bookings and fleet availability',
          ),
          VendorOverview(
            selectedDay: _selectedDay,
            displayYear: _displayYear,
            displayMonth: _displayMonth,
            onSelectDay: (day) => setState(() => _selectedDay = day),
            onChangeMonth: (year, month) => setState(() {
              _displayYear = year;
              _displayMonth = month;
            }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Pickup and return queue',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: kTrailCharcoal,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: OutlinedButton.icon(
                          onPressed: () => context.push('/vendor/manage'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: kPineGreen,
                            side: const BorderSide(color: kPineGreen),
                          ),
                          icon: const Icon(Icons.inventory_2_outlined, size: 18),
                          label: const Text('Manage gear'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: FilledButton.icon(
                          onPressed: () => context.push('/vendor/scanner'),
                          icon: const Icon(Icons.qr_code_scanner, size: 18),
                          label: const Text('Scan pass'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const VendorQueue(),
        ],
      ),
    );
  }
}
