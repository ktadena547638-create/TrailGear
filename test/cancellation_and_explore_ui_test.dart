import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trailgear_project/models/booking.dart';
import 'package:trailgear_project/models/gear_item.dart';
import 'package:trailgear_project/models/hub.dart';
import 'package:trailgear_project/providers/hubs_provider.dart';
import 'package:trailgear_project/providers/rental_cart_provider.dart';
import 'package:trailgear_project/screens/qr_receipt_screen.dart';
import 'package:trailgear_project/services/notification_service.dart';
import 'package:trailgear_project/widgets/cart_icon_button.dart';
import 'package:trailgear_project/widgets/gear_card.dart';
import 'package:trailgear_project/widgets/pickup_time_chip.dart';

GearItem _sampleGear() => const GearItem(
  id: 'gear-1',
  name: 'TrailPro Mountain Bike',
  category: 'Mountain Bikes',
  description: 'Full-suspension trail bike',
  size: 'M',
  specifications: '29er · Hydraulic disc',
  catalogSection: 'Trail',
  condition: 'good',
  conditionNotes: '',
  underRepair: false,
  paused: false,
  pausedByHub: false,
  rentable: true,
  hourlyRate: 150,
  dailyRate: 900,
  stockCount: 3,
  stockCapacity: 3,
  hubId: 'hub-1',
  hubName: 'Eden Ridge Hub',
  vendorUid: 'staff-1',
);

Booking _sampleBooking({
  required BookingStatus status,
  int rentalUnits = 2,
  String billingUnit = 'hourly',
}) {
  final start = DateTime(2026, 12, 20, 8, 0);
  return Booking(
    id: 'booking-1',
    gearId: 'gear-1',
    gearName: 'TrailPro Mountain Bike',
    hubId: 'hub-1',
    hubName: 'Eden Ridge Hub',
    vendorUid: 'staff-1',
    renterUid: 'renter-1',
    renterName: 'Alex Trail',
    rentalHours: billingUnit == 'daily' ? rentalUnits * 24 : rentalUnits,
    rentalUnits: rentalUnits,
    billingUnit: billingUnit,
    agreedRate: 150,
    totalAmount: 150.0 * rentalUnits,
    status: status,
    createdAt: start,
    serverTimestamp: start,
    startAt: start,
    endAt: start.add(Duration(hours: rentalUnits)),
  );
}

void main() {
  testWidgets(
    'GearCard shows Details and Add to Cart without Reserve or overflow at 320px',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(
        overrides: [
          hubsProvider.overrideWith(
            (_) => Stream.value([
              const Hub(
                id: 'hub-1',
                name: 'Eden Ridge Hub',
                address: 'Davao City',
                latitude: 7.0,
                longitude: 125.0,
                status: 'active',
              ),
            ]),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              appBar: AppBar(actions: const [CartIconButton()]),
              body: ListView(children: [GearCard(gear: _sampleGear())]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Details'), findsOneWidget);
      expect(find.text('Add to Cart'), findsOneWidget);
      expect(find.text('Reserve'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Add to Cart'));
      await tester.pumpAndSettle();

      expect(container.read(rentalCartProvider), hasLength(1));
      expect(find.text('View Cart'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
    },
  );

  testWidgets('PickupTimeChip renders only one checkmark when selected', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PickupTimeChip(
            hour: 8,
            selected: true,
            available: true,
            onSelected: (_) {},
          ),
        ),
      ),
    );

    final chip = tester.widget<ChoiceChip>(find.byType(ChoiceChip));
    expect(chip.showCheckmark, isFalse);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  });

  testWidgets(
    'QrReceiptScreen uses singular/plural units and gates Cancel Booking by status',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: QrReceiptScreen(
              booking: _sampleBooking(
                status: BookingStatus.pending,
                rentalUnits: 1,
              ),
              currentUserUid: 'renter-1',
            ),
          ),
        ),
      );

      expect(find.textContaining('1 hour ×'), findsOneWidget);
      expect(find.textContaining('hour(s)'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Cancel Booking'),
        200,
        scrollable: find.byType(Scrollable),
      );
      expect(find.text('Cancel Booking'), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: QrReceiptScreen(
              key: const ValueKey('active-pass'),
              booking: _sampleBooking(
                status: BookingStatus.active,
                rentalUnits: 2,
              ),
              currentUserUid: 'renter-1',
            ),
          ),
        ),
      );

      expect(find.textContaining('2 hours ×'), findsOneWidget);
      expect(find.text('Cancel Booking'), findsNothing);
    },
  );

  test('isCancellableBooking and reserved status mapping behave strictly', () {
    expect(bookingStatusFromString('reserved'), BookingStatus.pending);
    expect(
      isCancellableBooking(_sampleBooking(status: BookingStatus.pending)),
      isTrue,
    );
    expect(
      isCancellableBooking(_sampleBooking(status: BookingStatus.paid)),
      isTrue,
    );
    for (final blocked in [
      BookingStatus.active,
      BookingStatus.returned,
      BookingStatus.cancelled,
      BookingStatus.expired,
      BookingStatus.paymentFailed,
    ]) {
      expect(isCancellableBooking(_sampleBooking(status: blocked)), isFalse);
    }
  });

  test('NotificationService.collectNewUnreadPopups prevents stale re-pops', () {
    NotificationService.resetPopupTrackingForTests();
    const uid = 'staff-1';

    // Initial load has an existing unread notification -> must NOT pop.
    final initial = NotificationService.collectNewUnreadPopups(uid, [
      {'id': 'old-1', 'readBy': <String>[]},
    ]);
    expect(initial, isEmpty);

    // Next emission includes old-1, already-read new-read, and brand-new unread new-1.
    NotificationService.markPopupShown(uid, 'already-shown');
    final next = NotificationService.collectNewUnreadPopups(uid, [
      {'id': 'old-1', 'readBy': <String>[]},
      {
        'id': 'new-read',
        'readBy': [uid],
      },
      {'id': 'already-shown', 'readBy': <String>[]},
      {'id': 'new-1', 'readBy': <String>[]},
    ]);
    expect(next.map((e) => e['id']).toList(), ['new-1']);

    // Subsequent emission with same new-1 -> must NOT re-pop.
    final repeat = NotificationService.collectNewUnreadPopups(uid, [
      {'id': 'new-1', 'readBy': <String>[]},
    ]);
    expect(repeat, isEmpty);
  });
}
