// Configures GoRouter routes and enforces role-based redirects for renters, vendors, and admins.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/booking.dart';
import '../models/gear_item.dart';
import '../providers/auth_service_provider.dart';
import '../providers/auth_state_provider.dart';
import '../providers/user_profile_provider.dart';
import '../screens/booking_screen.dart';
import '../screens/cart_screen.dart';
import '../screens/admin_dashboard_screen.dart';
import '../screens/complete_profile_screen.dart';
import '../screens/edit_profile_screen.dart';
import '../screens/login_screen.dart';
import '../screens/manage_gear_screen.dart';
import '../screens/profile_screen.dart';
import '../screens/qr_receipt_screen.dart';
import '../screens/receipt_inbox_screen.dart';
import '../screens/renter_dashboard_screen.dart';
import '../screens/renter_explore_screen.dart';
import '../screens/selfie_capture_screen.dart';
import '../screens/vendor_dashboard_screen.dart';
import '../screens/vendor_scanner_screen.dart';
import '../widgets/admin_return_banner.dart';
import '../widgets/cart_icon_button.dart';
import '../widgets/route_error_screen.dart';

// Provides the app router and refreshes redirects whenever auth or profile state changes.
final appRouterProvider = Provider<GoRouter>((ref) {
  final authService = ref.read(authServiceProvider);
  final router = GoRouter(
    initialLocation: '/',
    redirect: (context, state) async {
      final auth = ref.read(authStateProvider);
      final location = state.matchedLocation;
      if (authService.authTransitionInProgress.value) {
        return location == '/login' || location == '/selfie'
            ? null
            : '/loading';
      }
      // Show a loading screen while initial auth state is still resolving.
      if (auth.isLoading && !auth.hasValue) {
        return location == '/loading' ? null : '/loading';
      }
      if (auth.hasError) {
        return location == '/auth-error' ? null : '/auth-error';
      }

      // Send signed-out users to login while still allowing selfie capture during sign-up.
      final user = auth.asData?.value ?? FirebaseAuth.instance.currentUser;
      if (user == null) {
        return location == '/login' || location == '/selfie' ? null : '/login';
      }
      if (location == '/selfie') return null;

      final userProfileAsync = ref.read(userProfileProvider);
      if (userProfileAsync.isLoading || !userProfileAsync.hasValue) {
        return location == '/loading' ? null : '/loading';
      }
      if (userProfileAsync.hasError) {
        return location == '/auth-error' ? null : '/auth-error';
      }
      final profileData =
          userProfileAsync.asData?.value ?? const <String, dynamic>{};
      // Sign out and block blacklisted or deleted accounts immediately.
      if (profileData['isBlacklisted'] == true ||
          profileData['status'] == 'blacklisted' ||
          profileData['isDeleted'] == true) {
        await ref.read(authServiceProvider).signOut();
        return '/login';
      }
      // Require new or reset users to finish setting up their profile before entering dashboards.
      final username = (profileData['username'] as String?)?.trim() ?? '';
      if (profileData['profileCompleted'] == false || username.isEmpty) {
        return location == '/complete-profile' ? null : '/complete-profile';
      }

      // Route each user to their role-specific home and block cross-role access.
      final profileRole = profileData['role'] as String?;
      final rawRole = (profileRole != null && profileRole.isNotEmpty)
          ? profileRole
          : await authService.getUserRole(user);
      final role = rawRole == 'vendor' ? 'staff' : rawRole;
      final isAdmin = role == 'admin';
      final isStaff = role == 'staff';
      final staffLocations = {'/vendor', '/vendor/manage', '/vendor/scanner'};
      if (isAdmin) {
        if (location == '/login' ||
            location == '/complete-profile' ||
            location == '/' ||
            location == '/loading' ||
            location == '/auth-error') {
          return '/admin';
        }
        return null;
      }
      if (location == '/admin') return isStaff ? '/vendor' : '/renter';
      final renterLocations = {
        '/renter',
        '/renter/explore',
        '/booking',
        '/cart',
        '/pass',
      };
      if (isStaff) {
        if (renterLocations.contains(location) ||
            location == '/login' ||
            location == '/complete-profile' ||
            location == '/' ||
            location == '/loading' ||
            location == '/auth-error') {
          return '/vendor';
        }
      } else {
        if (staffLocations.contains(location) ||
            location == '/login' ||
            location == '/complete-profile' ||
            location == '/' ||
            location == '/loading' ||
            location == '/auth-error') {
          return '/renter';
        }
      }
      return null;
    },
    routes: [
      GoRoute(path: '/', builder: (context, state) => const Scaffold()),
      GoRoute(
        path: '/loading',
        builder: (context, state) =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/complete-profile',
        builder: (context, state) => const CompleteProfileScreen(),
      ),
      GoRoute(
        path: '/profile',
        builder: (context, state) => Scaffold(
          appBar: AppBar(title: const Text('Profile')),
          body: const ProfileScreen(),
        ),
      ),
      GoRoute(
        path: '/edit-profile',
        builder: (context, state) => const EditProfileScreen(),
      ),
      GoRoute(
        path: '/selfie',
        builder: (context, state) => const SelfieCaptureScreen(),
      ),
      GoRoute(
        path: '/renter',
        builder: (context, state) => const RenterDashboardScreen(),
      ),
      GoRoute(
        path: '/renter/explore',
        builder: (context, state) => Scaffold(
          appBar: AppBar(
            title: const Text('Rent another item'),
            actions: [
              const CartIconButton(),
              IconButton(
                tooltip: 'Renter dashboard',
                onPressed: () => context.go('/renter'),
                icon: const Icon(Icons.home_outlined),
              ),
            ],
          ),
          body: const Column(
            children: [
              AdminReturnBanner(),
              Expanded(child: RenterExploreScreen()),
            ],
          ),
        ),
      ),
      GoRoute(path: '/cart', builder: (context, state) => const CartScreen()),
      // Guards /booking so missing extra data shows an error page instead of crashing.
      GoRoute(
        path: '/booking',
        builder: (context, state) {
          final gear = state.extra;
          if (gear is! GearItem) {
            return const RouteErrorScreen(
              key: ValueKey('invalid-gear-route'),
              message: 'This gear listing could not be opened.',
            );
          }
          return BookingScreen(gear: gear);
        },
      ),
      // Supports opening either a single booking pass or a multi-item checkout group.
      GoRoute(
        path: '/pass',
        builder: (context, state) {
          final booking = state.extra;
          if (booking is List<Booking> && booking.isNotEmpty) {
            return QrReceiptScreen(booking: booking.first, bookings: booking);
          }
          if (booking is! Booking) {
            return const RouteErrorScreen(
              key: ValueKey('invalid-pass-route'),
              message: 'This rental pass could not be opened.',
            );
          }
          return QrReceiptScreen(booking: booking);
        },
      ),
      GoRoute(
        path: '/inbox',
        builder: (context, state) => const ReceiptInboxScreen(),
      ),
      GoRoute(
        path: '/admin',
        builder: (context, state) => const AdminDashboardScreen(),
      ),
      GoRoute(
        path: '/vendor',
        builder: (context, state) => const VendorDashboardScreen(),
      ),
      GoRoute(
        path: '/vendor/manage',
        builder: (context, state) => const ManageGearScreen(),
      ),
      GoRoute(
        path: '/vendor/scanner',
        builder: (context, state) => const VendorScannerScreen(),
      ),
      GoRoute(
        path: '/auth-error',
        builder: (context, state) => const RouteErrorScreen(
          message: 'Authentication could not be verified. Try again later.',
        ),
      ),
    ],
  );
  // Re-run route redirects whenever Firebase auth, transition state, or user profile data updates.
  ref.listen(authStateProvider, (_, _) => router.refresh());
  ref.listen(userProfileProvider, (_, _) => router.refresh());
  authService.authTransitionInProgress.addListener(router.refresh);
  ref.onDispose(() {
    authService.authTransitionInProgress.removeListener(router.refresh);
    router.dispose();
  });
  return router;
});
