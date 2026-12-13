import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trailgear_project/models/app_state.dart';
import 'package:trailgear_project/models/booking.dart';
import 'package:trailgear_project/models/booking_slot.dart';
import 'package:trailgear_project/models/gear_item.dart';
import 'package:trailgear_project/providers/app_state_provider.dart';
import 'package:trailgear_project/providers/auth_state_provider.dart';
import 'package:trailgear_project/providers/gear_bookings_provider.dart';
import 'package:trailgear_project/providers/gear_provider.dart';
import 'package:trailgear_project/providers/hubs_provider.dart';
import 'package:trailgear_project/providers/rental_cart_provider.dart';
import 'package:trailgear_project/screens/cart_screen.dart';
import 'package:trailgear_project/screens/renter_explore_screen.dart';
import 'package:trailgear_project/utils/currency.dart';
import 'package:trailgear_project/widgets/billing_unit_selector.dart';
import 'package:trailgear_project/widgets/pickup_time_chip.dart';

void main() {
  test('booking selections are managed by Riverpod state', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(appStateProvider), const AppState());
    container.read(appStateProvider.notifier).setRentalHours(4);
    container.read(appStateProvider.notifier).selectHub('eden-ridge');

    expect(container.read(appStateProvider).rentalHours, 4);
    expect(container.read(appStateProvider).selectedHubId, 'eden-ridge');
  });

  testWidgets('empty listings are distinct from a listings load error', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hubsProvider.overrideWith((ref) => Stream.value([])),
          gearProvider.overrideWith((ref) => Stream.value([])),
        ],
        child: const MaterialApp(home: Scaffold(body: RenterExploreScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No gear listings yet'), findsOneWidget);
    expect(find.textContaining('Could not load gear:'), findsNothing);

    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          hubsProvider.overrideWith((ref) => Stream.value([])),
          gearProvider.overrideWith(
            (ref) => Stream.error(StateError('permission-denied')),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: RenterExploreScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not load gear:'), findsOneWidget);
    expect(find.text('No gear listings yet'), findsNothing);
  });

  testWidgets(
    'billing and pickup time remain readable and selected at narrow width',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? billingUnit;
      int? pickupHour;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SingleChildScrollView(
                child: Column(
                  children: [
                    BillingUnitSelector(
                      selected: billingUnit,
                      onChanged: (value) => setState(() => billingUnit = value),
                    ),
                    Text(
                      billingUnit == null
                          ? 'Choose billing to see rates'
                          : formatPhp(1200),
                    ),
                    Wrap(
                      children: [
                        PickupTimeChip(
                          hour: 10,
                          selected: pickupHour == 10,
                          available: true,
                          onSelected: (value) =>
                              setState(() => pickupHour = value),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Choose billing to see rates'), findsOneWidget);
      expect(find.text('₱1,200.00'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Daily'));
      await tester.pumpAndSettle();
      expect(find.text('₱1,200.00'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Pickup time 10:00'));
      await tester.pumpAndSettle();
      final semantics = tester.getSemantics(
        find.bySemanticsLabel('Pickup time 10:00'),
      );
      expect(
        semantics.getSemanticsData().flagsCollection.isSelected.name,
        'isTrue',
      );
      expect(semantics.label, 'Pickup time 10:00');
      expect(tester.takeException(), isNull);
    },
  );

  // Verifies that when a cart item has a paid booking for a future time slot,
  // Reserve mode disables (greys out) the sold-out pickup time chip while
  // keeping unbooked slots available.
  testWidgets('cart greys out sold-out pickup time slots', (tester) async {
    const gear = GearItem(
      id: 'gear-1',
      name: 'Trail Bike',
      category: 'Bikes',
      description: 'Mountain bike',
      size: 'M',
      hourlyRate: 250,
      dailyRate: 1200,
      stockCount: 1,
      stockCapacity: 1,
      hubId: 'hub-1',
      hubName: 'Eden Ridge',
      vendorUid: 'vendor-1',
    );
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final bookedStart = DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 10);
    final bookedEnd = bookedStart.add(const Duration(hours: 2));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(null)),
          gearProvider.overrideWith((ref) => Stream.value([gear])),
          gearBookingsProvider(gear.id).overrideWith(
            (ref) => Stream.value([
              BookingSlot(
                bookingId: 'b-1',
                startAt: bookedStart,
                endAt: bookedEnd,
                status: BookingStatus.paid,
              ),
            ]),
          ),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              if (ref.watch(rentalCartProvider).isEmpty) {
                Future.microtask(
                  () => ref.read(rentalCartProvider.notifier).addGear(gear),
                );
              }
              return const CartScreen();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Ensure the cart item is in Reserve mode and scrolled into view.
    final reserveButton = find.text('Reserve');
    await tester.scrollUntilVisible(
      reserveButton,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    final scheduleSelector = tester.widget<SegmentedButton<String>>(
      find.byType(SegmentedButton<String>),
    );
    if (!scheduleSelector.selected.contains('reserve')) {
      await tester.tap(reserveButton);
      await tester.pumpAndSettle();
    }

    // Select tomorrow so all 08:00..18:00 slots are in the future.
    final calendarButton = find.byIcon(Icons.calendar_month);
    await tester.scrollUntilVisible(
      calendarButton,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(calendarButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('${tomorrow.day}').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final chip10Finder = find.byWidgetPredicate(
      (widget) => widget is PickupTimeChip && widget.hour == 10,
    );
    await tester.scrollUntilVisible(
      chip10Finder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    final chip10 = tester.widget<PickupTimeChip>(chip10Finder);
    final chip14 = tester.widget<PickupTimeChip>(
      find.byWidgetPredicate(
        (widget) => widget is PickupTimeChip && widget.hour == 14,
      ),
    );
    expect(chip10.available, isFalse);
    expect(chip14.available, isTrue);
  });
}
