// Main renter shell with Explore, My Bookings, and Profile tabs plus active rental alerts.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../config/env.dart';
import '../models/booking.dart';
import '../providers/renter_bookings_provider.dart';
import '../providers/rental_cart_provider.dart';
import '../providers/notification_service_provider.dart';
import '../providers/user_profile_provider.dart';
import '../services/server_clock.dart';
import '../utils/error_mapper.dart';
import '../widgets/active_pass_banner.dart';
import '../widgets/admin_return_banner.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/booking_manage_button.dart';
import '../widgets/notifications_sheet.dart';
import '../widgets/rental_countdown.dart';
import 'profile_screen.dart';
import 'renter_bookings_screen.dart';
import 'renter_explore_screen.dart';

// Hosts the renter navigation bar, active pass banner, and rental timer scheduling.
class RenterDashboardScreen extends ConsumerStatefulWidget {
  const RenterDashboardScreen({super.key});

  @override
  ConsumerState<RenterDashboardScreen> createState() =>
      _RenterDashboardScreenState();
}

class _RenterDashboardScreenState extends ConsumerState<RenterDashboardScreen> {
  int _tab = 0;
  Future<void>? _notificationSetup;
  final Map<String, int> _scheduledRentalHours = {};

  @override
  Widget build(BuildContext context) {
    // Sync local reminder notifications whenever the renter's bookings stream updates.
    ref.listen(renterBookingsProvider, (previous, next) {
      next.whenData(_updateRentalAlerts);
    });
    final profile =
        ref.watch(userProfileProvider).asData?.value ??
        const <String, dynamic>{};
    final name =
        profile['displayName'] as String? ??
        FirebaseAuth.instance.currentUser?.displayName ??
        'Renter';
    final photo =
        profile['selfieUrl'] as String? ??
        FirebaseAuth.instance.currentUser?.photoURL;
    final bookings = ref.watch(renterBookingsProvider);
    final renterBookings = bookings.asData?.value;
    // Pick the first active, paid, or awaiting-QR booking for the top quick-access banner.
    final activePass = renterBookings == null || renterBookings.isEmpty
        ? null
        : (renterBookings
                  .where((b) => b.status == BookingStatus.active)
                  .firstOrNull ??
              renterBookings
                  .where((b) => b.status == BookingStatus.paid)
                  .firstOrNull ??
              renterBookings
                  .where((b) => b.status == BookingStatus.pending)
                  .firstOrNull);

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.terrain, size: 20),
            SizedBox(width: 8),
            Text('TrailGear', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          const NotificationsBellButton(),
          if (Env.useSimulatedPayments)
            Consumer(
              builder: (context, ref, _) => IconButton(
                tooltip:
                    'Rental cart (${ref.watch(rentalCartProvider).length} items)',
                onPressed: () => context.push('/cart'),
                icon: Badge(
                  label: Text('${ref.watch(rentalCartProvider).length}'),
                  isLabelVisible: ref.watch(rentalCartProvider).isNotEmpty,
                  child: const Icon(Icons.shopping_cart_outlined),
                ),
              ),
            ),
          IconButton(
            tooltip: 'Profile',
            onPressed: () => setState(() => _tab = 2),
            icon: ProfileAvatar(name: name, photoUrl: photo, radius: 16),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          const AdminReturnBanner(),
          if (activePass != null && _tab != 1 && _tab != 2) ...[
            ActivePassBanner(booking: activePass),
            if (activePass.status == BookingStatus.active &&
                activePass.activatedAt != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Rental deadline',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          RentalCountdown(
                            activatedAt: activePass.activatedAt!,
                            rentalHours: activePass.rentalHours,
                          ),
                        ],
                      ),
                    ),
                    BookingManageButton(booking: activePass),
                  ],
                ),
              ),
          ],
          Expanded(
            child: IndexedStack(
              index: _tab,
              children: const [
                RenterExploreScreen(),
                RenterBookingsScreen(),
                ProfileScreen(),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore),
            label: 'Explore',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'My Bookings',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }

  // Schedules or cancels local reminder notifications for active and completed rentals.
  Future<void> _updateRentalAlerts(List<Booking> bookings) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final notifications = ref.read(notificationServiceProvider);
    _notificationSetup ??= notifications.initialize().then((_) async {
      try {
        await notifications.registerDevice(user.uid);
      } catch (_) {
        // Local countdown alerts should still be scheduled even if FCM
        // registration fails (e.g. offline or missing permissions).
      }
    });
    try {
      await _notificationSetup;
      final clock = ServerClock();
      await clock.synchronize();
      for (final booking in bookings) {
        if (booking.status == BookingStatus.active &&
            booking.activatedAt != null) {
          if (_scheduledRentalHours[booking.id] != booking.rentalHours) {
            await notifications.cancelRentalAlerts(booking.id);
            await notifications.scheduleRentalAlerts(
              bookingId: booking.id,
              activatedAt: booking.activatedAt!,
              rentalHours: booking.rentalHours,
              serverNow: clock.now,
            );
            _scheduledRentalHours[booking.id] = booking.rentalHours;
          }
        } else if (booking.status == BookingStatus.returned ||
            booking.status == BookingStatus.expired ||
            booking.status == BookingStatus.cancelled) {
          await notifications.cancelRentalAlerts(booking.id);
          _scheduledRentalHours.remove(booking.id);
        }
      }
    } catch (error) {
      _notificationSetup = null;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Rental alerts are unavailable: ${ErrorMapper.message(error)}',
            ),
          ),
        );
      }
    }
  }
}
