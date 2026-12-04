import 'package:flutter/material.dart'; // ignore: deprecated_member_use

import '../models/booking.dart';
import '../models/gear_item.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import 'gear_details_sheet.dart';
import 'gear_thumbnail.dart';
import 'rental_handover_sheet.dart';
import 'status_badge.dart';

enum FleetStatusFilter { readyToRent, forPickup, inUse, inactiveOrInRepair }

bool _isGearInactiveOrRepair(GearItem gear) {
  final normalizedCondition = gear.condition.trim().toLowerCase();
  return !gear.canBeRented ||
      gear.underRepair ||
      gear.paused ||
      gear.pausedByHub ||
      !gear.rentable ||
      normalizedCondition == 'damaged' ||
      normalizedCondition == 'retired';
}

Future<void> showFleetStatusDrilldownSheet(
  BuildContext context, {
  required String title,
  required List<GearItem> gears,
  required List<Booking> bookings,
  required FleetStatusFilter filter,
}) {
  final isBookingList =
      filter == FleetStatusFilter.forPickup || filter == FleetStatusFilter.inUse;

  final filteredBookings = isBookingList
      ? bookings.where((b) {
          if (filter == FleetStatusFilter.forPickup) {
            return b.status == BookingStatus.paid;
          }
          return b.status == BookingStatus.active;
        }).toList()
      : const <Booking>[];

  final filteredGears = !isBookingList
      ? gears.where((g) {
          final inactive = _isGearInactiveOrRepair(g);
          return filter == FleetStatusFilter.inactiveOrInRepair
              ? inactive
              : !inactive;
        }).toList()
      : const <GearItem>[];

  return _showDrilldownSheet(
    context,
    title: title,
    gears: filteredGears,
    bookings: filteredBookings,
    isBookingList: isBookingList,
  );
}

Future<void> showConditionDrilldownSheet(
  BuildContext context, {
  required String title,
  required List<GearItem> gears,
}) {
  return _showDrilldownSheet(
    context,
    title: title,
    gears: gears,
    bookings: const [],
    isBookingList: false,
  );
}

Future<void> _showDrilldownSheet(
  BuildContext context, {
  required String title,
  required List<GearItem> gears,
  required List<Booking> bookings,
  required bool isBookingList,
}) {
  final count = isBookingList ? bookings.length : gears.length;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kPureWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      builder: (_, scrollController) => SafeArea(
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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: kTrailCharcoal,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: kLightGreen,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: kStoneBorder),
                    ),
                    child: Text(
                      '$count ${count == 1 ? 'item' : 'items'}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: kPineGreen,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: kStoneBorder),
            Expanded(
              child: count == 0
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'No items in this category right now.',
                          style: TextStyle(color: kSlateMoss),
                        ),
                      ),
                    )
                  : ListView.separated(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      itemCount: count,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (itemContext, index) {
                        if (isBookingList) {
                          final booking = bookings[index];
                          return _BookingDrilldownTile(
                            booking: booking,
                            onTap: () {
                              Navigator.pop(sheetContext);
                              showRentalHandoverSheet(context, booking);
                            },
                          );
                        }
                        final gear = gears[index];
                        return _GearDrilldownTile(
                          gear: gear,
                          onTap: () {
                            Navigator.pop(sheetContext);
                            showGearDetailsSheet(
                              context,
                              gear,
                              isManageView: true,
                            );
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _GearDrilldownTile extends StatelessWidget {
  const _GearDrilldownTile({required this.gear, required this.onTap});

  final GearItem gear;
  final VoidCallback onTap;

  String _conditionLabel(String raw) => switch (raw.trim().toLowerCase()) {
    'good' => 'Good',
    'fair_worn' => 'Fair / Worn',
    'damaged' => 'Damaged',
    'retired' => 'Retired',
    _ => raw.isEmpty ? 'Good' : raw,
  };

  @override
  Widget build(BuildContext context) {
    final statusLabel = gear.underRepair
        ? 'Under repair'
        : gear.pausedByHub
        ? 'Hub paused'
        : gear.paused
        ? 'Paused'
        : _conditionLabel(gear.condition);

    return Material(
      color: kChalkWhite,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kStoneBorder),
          ),
          child: Row(
            children: [
              GearThumbnail(
                photoUrl: gear.photoUrl,
                fallbackIcon: gear.icon,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      gear.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14.5,
                        color: kTrailCharcoal,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${gear.category} · ${gear.hubName.isEmpty ? 'TrailGear Hub' : gear.hubName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: kSlateMoss),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: kLightGreen,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            statusLabel,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: kPineGreen,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${gear.stockCount} units · ${formatPhp(gear.dailyRate)}/day',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: kSlateMoss,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: kPineGreen, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookingDrilldownTile extends StatelessWidget {
  const _BookingDrilldownTile({required this.booking, required this.onTap});

  final Booking booking;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final unitWord = booking.billingUnit == 'daily' ? 'day(s)' : 'hr(s)';
    return Material(
      color: kChalkWhite,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kStoneBorder),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            booking.gearName.trim().isEmpty
                                ? 'Unnamed Gear'
                                : booking.gearName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14.5,
                              color: kTrailCharcoal,
                            ),
                          ),
                        ),
                        Text(
                          formatPhp(booking.totalAmount),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                            color: kPineGreen,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${booking.renterName} · ${booking.hubName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: kSlateMoss),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${formatReadableDateRange(booking.startAt, booking.endAt)} · ${booking.rentalUnits} $unitWord',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: kSlateMoss),
                    ),
                    const SizedBox(height: 6),
                    StatusBadge(status: booking.status),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right, color: kPineGreen, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}
