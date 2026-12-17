import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trailgear_project/models/booking.dart';
import 'package:trailgear_project/models/gear_item.dart';
import 'package:trailgear_project/providers/gear_provider.dart';
import 'package:trailgear_project/providers/vendor_bookings_provider.dart';
import 'package:trailgear_project/screens/qr_receipt_screen.dart';
import 'package:trailgear_project/screens/vendor_dashboard_screen.dart';
import 'package:trailgear_project/utils/csv_exporter.dart';
import 'package:trailgear_project/utils/fleet_metrics.dart';
import 'package:trailgear_project/utils/sales_metrics.dart';
import 'package:trailgear_project/widgets/fleet_drilldown_sheet.dart';

Booking _booking({
  required String id,
  required BookingStatus status,
  double totalAmount = 500,
  String gearName = 'Trail Pack',
  String renterName = 'Alex',
}) => Booking(
  id: id,
  gearId: 'g1',
  gearName: gearName,
  hubId: 'hub1',
  hubName: 'Eden Ridge Hub',
  vendorUid: 'v1',
  renterUid: 'r1',
  renterName: renterName,
  rentalHours: 24,
  rentalUnits: 1,
  billingUnit: 'daily',
  agreedRate: totalAmount,
  totalAmount: totalAmount,
  status: status,
  createdAt: DateTime(2026, 12, 10),
  serverTimestamp: DateTime(2026, 12, 10),
  startAt: DateTime(2026, 12, 10, 9),
  endAt: DateTime(2026, 12, 11, 9),
);

GearItem _gear({
  required String id,
  required String name,
  int stockCount = 1,
  String condition = 'good',
  bool underRepair = false,
  bool paused = false,
  bool rentable = true,
  double dailyRate = 420,
}) => GearItem(
  id: id,
  name: name,
  category: 'Tents',
  description: '',
  size: '2P',
  hourlyRate: 100,
  dailyRate: dailyRate,
  stockCount: stockCount,
  hubId: 'hub1',
  hubName: 'Eden Ridge Hub',
  vendorUid: 'v1',
  condition: condition,
  underRepair: underRepair,
  paused: paused,
  rentable: rentable,
);

void main() {
  test('CSV export uses RFC-4180 escaping and timestamped filenames', () {
    final fileName = CsvExporter.buildTimestampedFileName(
      now: DateTime(2026, 12, 17, 9, 5, 3),
    );
    expect(fileName, 'TrailGear_Report_20261217_090503.csv');

    final csv = buildBookingsCsv([
      _booking(
        id: 'b1',
        status: BookingStatus.returned,
        gearName: 'Camp "Pro", Tent\n2P',
        renterName: 'Doe, Jane',
      ),
    ]);
    expect(csv, contains('"Camp ""Pro"", Tent\n2P"'));
    expect(csv, contains('"Doe, Jane"'));
  });

  test('SalesSummary computes revenueOrders as AOV denominator', () {
    final summary = SalesSummary.fromBookings([
      _booking(id: 'b1', status: BookingStatus.returned, totalAmount: 600),
      _booking(id: 'b2', status: BookingStatus.paid, totalAmount: 400),
      _booking(id: 'b3', status: BookingStatus.cancelled, totalAmount: 999),
    ]);

    expect(summary.totalOrders, 3);
    expect(summary.revenueOrders, 2);
    expect(summary.totalGrossSales, 1000);
    expect(summary.averageOrderValue, 500);
  });

  test('isGearInactiveOrInRepair matches FleetMetrics inactive bucket', () {
    final active = _gear(id: 'g1', name: 'Active Tent', stockCount: 2);
    final paused = _gear(id: 'g2', name: 'Legacy First-Gen Trail', paused: true);
    final repair = _gear(
      id: 'g3',
      name: 'Repair Stove',
      underRepair: true,
      stockCount: 2,
    );

    expect(isGearInactiveOrInRepair(active), isFalse);
    expect(isGearInactiveOrInRepair(paused), isTrue);
    expect(isGearInactiveOrInRepair(repair), isTrue);

    final metrics = FleetMetrics.compute(
      gears: [active, paused, repair],
      bookings: const [],
    );
    expect(metrics.readyToRent, 2);
    expect(metrics.inactiveOrInRepair, 3);
  });

  testWidgets(
    'fleet drilldown sheet renders without overflow on 320px width and uses singular unit',
    (tester) async {
      tester.view.physicalSize = const Size(320, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final gears = [
        _gear(
          id: 'g1',
          name: 'Legacy First-Gen Trail',
          stockCount: 1,
          condition: 'fair_worn',
          underRepair: true,
          dailyRate: 1100,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showFleetStatusDrilldownSheet(
                    context,
                    title: 'Inactive / In Repair',
                    gears: gears,
                    bookings: const [],
                    filter: FleetStatusFilter.inactiveOrInRepair,
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('1 listing · 1 unit'), findsOneWidget);
      expect(find.text('Under repair'), findsOneWidget);
      expect(find.textContaining('1 unit · '), findsOneWidget);
    },
  );

  testWidgets('Group QR Pass uses compact title and Staff Hub avoids duplicate header', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final b1 = _booking(id: 'b1', status: BookingStatus.paid);
    final b2 = _booking(
      id: 'b2',
      status: BookingStatus.paid,
      gearName: 'Ultralight Sleeping Bag Long Name Edition',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: QrReceiptScreen(
          booking: b1,
          bookings: [b1, b2],
          currentUserUid: b1.renterUid,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Group QR Pass'), findsOneWidget);
    expect(find.text('Shared group QR pass'), findsNothing);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vendorBookingsProvider.overrideWith((ref) => Stream.value(const [])),
          gearProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: const MaterialApp(home: VendorDashboardScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Staff Hub'), findsOneWidget);
    expect(find.text('Operations'), findsOneWidget);
  });
}
