// Bottom sheet showing the gear items or bookings behind a fleet status metric card.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/booking.dart';
import '../models/gear_item.dart';
import '../providers/booking_service_provider.dart';
import '../providers/user_profile_provider.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import '../utils/error_mapper.dart';
import '../utils/fleet_metrics.dart';
import 'gear_details_sheet.dart';
import 'gear_thumbnail.dart';
import 'rental_handover_sheet.dart';
import 'status_badge.dart';

enum FleetStatusFilter { readyToRent, forPickup, inUse, inactiveOrInRepair }

// Opens a scrollable sheet listing either bookings (for pickup/in use) or gear (ready/inactive).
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
      ? (bookings.where((b) {
          if (filter == FleetStatusFilter.forPickup) {
            return isForPickupBooking(b);
          }
          return isInUseBooking(b);
        }).toList()
        ..sort(
          (a, b) =>
              (b.createdAt ?? b.startAt).compareTo(a.createdAt ?? a.startAt),
        ))
      : const <Booking>[];

  final filteredGears = !isBookingList
      ? gears.where((g) {
          final inactive = isGearInactiveOrInRepair(g);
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
    enableBatchPickup: filter == FleetStatusFilter.forPickup,
    enableBatchInUse: filter == FleetStatusFilter.inUse,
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
  bool enableBatchPickup = false,
  bool enableBatchInUse = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kPureWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      builder: (_, scrollController) => _DrilldownSheetBody(
        parentContext: context,
        sheetContext: sheetContext,
        scrollController: scrollController,
        title: title,
        gears: gears,
        bookings: bookings,
        isBookingList: isBookingList,
        enableBatchPickup: enableBatchPickup,
        enableBatchInUse: enableBatchInUse,
      ),
    ),
  );
}

class _DrilldownSheetBody extends ConsumerStatefulWidget {
  const _DrilldownSheetBody({
    required this.parentContext,
    required this.sheetContext,
    required this.scrollController,
    required this.title,
    required this.gears,
    required this.bookings,
    required this.isBookingList,
    required this.enableBatchPickup,
    required this.enableBatchInUse,
  });

  final BuildContext parentContext;
  final BuildContext sheetContext;
  final ScrollController scrollController;
  final String title;
  final List<GearItem> gears;
  final List<Booking> bookings;
  final bool isBookingList;
  final bool enableBatchPickup;
  final bool enableBatchInUse;

  @override
  ConsumerState<_DrilldownSheetBody> createState() =>
      _DrilldownSheetBodyState();
}

class _DrilldownSheetBodyState extends ConsumerState<_DrilldownSheetBody> {
  final Set<String> _selectedIds = {};
  bool _busy = false;

  Future<void> _runBatchConfirm() async {
    if (_busy || _selectedIds.isEmpty) return;
    final navigator = Navigator.of(widget.sheetContext);
    final messenger = ScaffoldMessenger.of(widget.parentContext);
    setState(() => _busy = true);
    try {
      final count = await ref
          .read(bookingServiceProvider)
          .confirmPickupBatch(_selectedIds.toList());
      if (!mounted) return;
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Confirmed pickup for $count item(s).'),
          backgroundColor: kSuccessGreen,
        ),
      );
    } catch (error) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(ErrorMapper.message(error)),
            backgroundColor: kAlertRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runBatchCancel() async {
    if (_busy || _selectedIds.isEmpty) return;
    final navigator = Navigator.of(widget.sheetContext);
    final messenger = ScaffoldMessenger.of(widget.parentContext);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Cancel selected pickups?'),
        content: Text(
          'Cancel ${_selectedIds.length} selected order(s) and restore their gear stock?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kAlertRed),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Cancel orders'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final count = await ref
          .read(bookingServiceProvider)
          .cancelPickupBatch(_selectedIds.toList());
      if (!mounted) return;
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Cancelled $count pickup order(s) and restored stock.'),
          backgroundColor: kPineGreen,
        ),
      );
    } catch (error) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(ErrorMapper.message(error)),
            backgroundColor: kAlertRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runBatchReturn() async {
    if (_busy || _selectedIds.isEmpty) return;
    final navigator = Navigator.of(widget.sheetContext);
    final messenger = ScaffoldMessenger.of(widget.parentContext);
    setState(() => _busy = true);
    try {
      final count = await ref
          .read(bookingServiceProvider)
          .returnRentalGroup(_selectedIds.toList());
      if (!mounted) return;
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Confirmed return for $count item(s).'),
          backgroundColor: kSuccessGreen,
        ),
      );
    } catch (error) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(ErrorMapper.message(error)),
            backgroundColor: kAlertRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runBatchEndSession() async {
    if (_busy || _selectedIds.isEmpty) return;
    final navigator = Navigator.of(widget.sheetContext);
    final messenger = ScaffoldMessenger.of(widget.parentContext);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('End selected sessions?'),
        content: Text(
          'End ${_selectedIds.length} active rental session(s) early and restore stock?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Keep active'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('End Session'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final count = await ref
          .read(bookingServiceProvider)
          .endSessionEarlyGroup(_selectedIds.toList());
      if (!mounted) return;
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Ended session for $count item(s).'),
          backgroundColor: kSuccessGreen,
        ),
      );
    } catch (error) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(ErrorMapper.message(error)),
            backgroundColor: kAlertRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.isBookingList
        ? widget.bookings.length
        : widget.gears.length;
    final totalUnits = widget.isBookingList
        ? count
        : widget.gears.fold<int>(
            0,
            (sum, g) => sum + (g.stockCapacity ?? g.stockCount),
          );
    final headerBadgeText = widget.isBookingList
        ? '$count ${count == 1 ? 'order' : 'orders'}'
        : '$count ${count == 1 ? 'listing' : 'listings'} · $totalUnits ${totalUnits == 1 ? 'unit' : 'units'}';
    final batchEnabled = widget.enableBatchPickup || widget.enableBatchInUse;
    final allSelected =
        batchEnabled &&
        widget.bookings.isNotEmpty &&
        _selectedIds.length == widget.bookings.length;
    final now = DateTime.now();
    final selectedBookings = widget.bookings
        .where((b) => _selectedIds.contains(b.id))
        .toList();
    final canEndSessionSelected =
        selectedBookings.isNotEmpty &&
        selectedBookings.every((b) => now.isBefore(b.endAt));

    return SafeArea(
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
                    widget.title,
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
                    headerBadgeText,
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
          if (batchEnabled && widget.bookings.isNotEmpty) ...[
            const Divider(height: 1, color: kStoneBorder),
            CheckboxListTile(
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              value: allSelected,
              onChanged: _busy
                  ? null
                  : (checked) {
                      setState(() {
                        if (checked == true) {
                          _selectedIds.addAll(
                            widget.bookings.map((b) => b.id),
                          );
                        } else {
                          _selectedIds.clear();
                        }
                      });
                    },
              title: Text(
                allSelected ? 'Deselect All' : 'Select All',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                ),
              ),
            ),
          ],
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
                    controller: widget.scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    itemCount: count,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (itemContext, index) {
                      if (widget.isBookingList) {
                        final booking = widget.bookings[index];
                        final selected = _selectedIds.contains(booking.id);
                        return _BookingDrilldownTile(
                          booking: booking,
                          showCheckbox: batchEnabled,
                          selected: selected,
                          onToggleSelected: _busy
                              ? null
                              : (checked) {
                                  setState(() {
                                    if (checked == true) {
                                      _selectedIds.add(booking.id);
                                    } else {
                                      _selectedIds.remove(booking.id);
                                    }
                                  });
                                },
                          onTap: () {
                            Navigator.pop(widget.sheetContext);
                            showRentalHandoverSheet(
                              widget.parentContext,
                              booking,
                            );
                          },
                        );
                      }
                      final gear = widget.gears[index];
                      return _GearDrilldownTile(
                        gear: gear,
                        onTap: () {
                          Navigator.pop(widget.sheetContext);
                          showGearDetailsSheet(
                            widget.parentContext,
                            gear,
                            isManageView: true,
                          );
                        },
                      );
                    },
                  ),
          ),
          if (widget.enableBatchPickup && _selectedIds.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: const BoxDecoration(
                color: kPureWhite,
                border: Border(top: BorderSide(color: kStoneBorder)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 42,
                      child: OutlinedButton(
                        onPressed: _busy ? null : _runBatchCancel,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: kAlertRed,
                          side: const BorderSide(color: kAlertRed),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Cancel (${_selectedIds.length})',
                            maxLines: 1,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (ref.watch(userProfileProvider).asData?.value['role'] ==
                      'admin') ...[
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 42,
                        child: FilledButton(
                          onPressed: _busy ? null : _runBatchConfirm,
                          style: FilledButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Approve Without QR (${_selectedIds.length})',
                              maxLines: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            )
          else if (widget.enableBatchInUse && _selectedIds.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: const BoxDecoration(
                color: kPureWhite,
                border: Border(top: BorderSide(color: kStoneBorder)),
              ),
              child: Row(
                children: [
                  if (canEndSessionSelected) ...[
                    Expanded(
                      child: SizedBox(
                        height: 42,
                        child: OutlinedButton(
                          onPressed: _busy ? null : _runBatchEndSession,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: kAlertRed,
                            side: const BorderSide(color: kAlertRed),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'End Session (${_selectedIds.length})',
                              maxLines: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: SizedBox(
                      height: 42,
                      child: FilledButton(
                        onPressed: _busy ? null : _runBatchReturn,
                        style: FilledButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Confirm Return (${_selectedIds.length})',
                            maxLines: 1,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _GearDrilldownTile extends StatelessWidget {
  const _GearDrilldownTile({required this.gear, required this.onTap});

  final GearItem gear;
  final VoidCallback onTap;

  String _conditionLabel(String raw) => switch (raw.trim().toLowerCase()) {
    'good' => 'Good',
    'fair_worn' => 'Fair / Worn',
    'under_repair' => 'Under repair',
    'damaged' => 'Damaged',
    'retired' => 'Retired',
    _ => raw.isEmpty ? 'Good' : raw,
  };

  @override
  Widget build(BuildContext context) {
    final normalizedCondition = gear.condition.trim().toLowerCase();
    final totalUnits = gear.stockCapacity ?? gear.stockCount;
    final statusLabel =
        gear.underRepair || normalizedCondition == 'under_repair'
        ? 'Under repair'
        : normalizedCondition == 'retired'
        ? 'Retired'
        : normalizedCondition == 'damaged'
        ? 'Damaged'
        : gear.pausedByHub
        ? 'Hub paused'
        : gear.paused || !gear.rentable
        ? 'Paused'
        : totalUnits <= 0
        ? 'Out of stock'
        : _conditionLabel(gear.condition);
    final unitWord = gear.stockCount == 1 ? 'unit' : 'units';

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
                    // Wrap prevents horizontal RenderFlex overflow on narrow screens or large text scales.
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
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
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: kPineGreen,
                            ),
                          ),
                        ),
                        Text(
                          '${gear.stockCount} $unitWord · ${formatPhp(gear.dailyRate)}/day',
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
  const _BookingDrilldownTile({
    required this.booking,
    required this.onTap,
    this.showCheckbox = false,
    this.selected = false,
    this.onToggleSelected,
  });

  final Booking booking;
  final VoidCallback onTap;
  final bool showCheckbox;
  final bool selected;
  final ValueChanged<bool?>? onToggleSelected;

  @override
  Widget build(BuildContext context) {
    final unitWord = booking.billingUnit == 'daily'
        ? (booking.rentalUnits == 1 ? 'day' : 'days')
        : (booking.rentalUnits == 1 ? 'hr' : 'hrs');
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
            border: Border.all(
              color: selected ? kPineGreen : kStoneBorder,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              if (showCheckbox) ...[
                Checkbox(value: selected, onChanged: onToggleSelected),
                const SizedBox(width: 4),
              ],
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
                        const SizedBox(width: 8),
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
