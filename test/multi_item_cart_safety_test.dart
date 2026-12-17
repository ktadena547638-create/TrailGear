import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trailgear_project/models/gear_item.dart';
import 'package:trailgear_project/providers/rental_cart_provider.dart';
import 'package:trailgear_project/widgets/duration_wheel_picker.dart';

GearItem _sampleGear(String id, String name) => GearItem(
  id: id,
  name: name,
  category: 'Tent',
  description: 'Sample trail gear',
  size: 'Standard',
  vendorUid: 'vendor-1',
  hubId: 'hub-1',
  hubName: 'Matina Hub',
  hourlyRate: 50,
  dailyRate: 300,
  stockCount: 3,
  stockCapacity: 3,
  condition: 'good',
  rentable: true,
);

void main() {
  testWidgets(
    'Multi-item cart schedules and DurationWheelPicker update without lifecycle mutations',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final controller = container.read(rentalCartProvider.notifier);
      expect(controller.addGear(_sampleGear('g1', 'Kyine')), isNull);
      expect(controller.addGear(_sampleGear('g2', 'Trail Tent')), isNull);
      expect(controller.addGear(_sampleGear('g3', 'Camp Stove')), isNull);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  final items = ref.watch(rentalCartProvider);
                  return ListView(
                    children: [
                      for (final entry in items)
                        Card(
                          key: ValueKey(entry.gear.id),
                          child: DurationWheelPicker(
                            key: ValueKey('duration-${entry.gear.id}'),
                            days: entry.days,
                            hours: entry.hours,
                            dailyRate: entry.gear.dailyRate,
                            hourlyRate: entry.gear.hourlyRate,
                            compact: true,
                            onChanged: (d, h) {
                              ref
                                  .read(rentalCartProvider.notifier)
                                  .updateSchedule(
                                    entry.gear.id,
                                    days: d,
                                    hours: h,
                                  );
                            },
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Update schedule for one item and sync to all, then remove middle item.
      controller.updateSchedule('g1', days: 1, hours: 4);
      await tester.pumpAndSettle();
      expect(container.read(rentalCartProvider).first.days, 1);
      expect(container.read(rentalCartProvider).first.hours, 4);

      controller.removeGear('g2');
      await tester.pumpAndSettle();
      expect(
        container.read(rentalCartProvider).map((e) => e.gear.id).toList(),
        ['g1', 'g3'],
      );
      expect(tester.takeException(), isNull);
    },
  );
}
