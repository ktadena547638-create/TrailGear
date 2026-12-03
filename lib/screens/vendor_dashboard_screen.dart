import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:go_router/go_router.dart';

import '../theme/app_colors.dart';
import '../widgets/admin_return_banner.dart';
import '../widgets/topo_header.dart';
import '../widgets/vendor_overview.dart';
import '../widgets/vendor_queue.dart';

class VendorDashboardScreen extends StatelessWidget {
  const VendorDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Vendor dashboard'),
      actions: [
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
      children: [
        const AdminReturnBanner(),
        const TopoHeader(
          title: 'Rental operations',
          subtitle: 'Live bookings and fleet availability',
        ),
        const VendorOverview(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Pickup and return queue',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: kTrailCharcoal,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: () => context.push('/vendor/scanner'),
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Scan pass'),
              ),
            ],
          ),
        ),
        const VendorQueue(),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => context.push('/vendor/manage'),
      icon: const Icon(Icons.edit),
      label: const Text('Manage gear'),
      backgroundColor: kSafetyOrange,
      foregroundColor: kPureWhite,
    ),
  );
}
