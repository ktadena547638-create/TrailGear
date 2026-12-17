// Displays scannable QR rental passes and itemized receipts for one or more bookings.
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/booking.dart';
import '../providers/renter_bookings_provider.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import '../widgets/cancel_booking_dialog.dart';
import '../widgets/rental_countdown.dart';
import '../widgets/status_badge.dart';

// Shows QR pass cards that vendors scan at the hub to start a rental.
class QrReceiptScreen extends ConsumerStatefulWidget {
  const QrReceiptScreen({
    required this.booking,
    this.bookings = const [],
    this.currentUserUid,
    super.key,
  });

  final Booking booking;
  final List<Booking> bookings;
  // Optional override for widget tests; defaults to FirebaseAuth.instance.currentUser?.uid.
  final String? currentUserUid;

  @override
  ConsumerState<QrReceiptScreen> createState() => _QrReceiptScreenState();
}

class _QrReceiptScreenState extends ConsumerState<QrReceiptScreen> {
  bool _cancelling = false;

  List<Booking> get _seedBookings =>
      widget.bookings.isEmpty ? [widget.booking] : widget.bookings;

  List<Booking> _resolveLiveBookings() {
    final seed = _seedBookings;
    if (Firebase.apps.isEmpty) return seed;
    final liveList = ref.watch(renterBookingsProvider).asData?.value;
    if (liveList == null || liveList.isEmpty) return seed;
    final liveById = {for (final b in liveList) b.id: b};
    return seed.map((b) => liveById[b.id] ?? b).toList();
  }

  @override
  Widget build(BuildContext context) {
    final allBookings = _resolveLiveBookings();
    final activeUid =
        widget.currentUserUid ??
        (Firebase.apps.isNotEmpty
            ? FirebaseAuth.instance.currentUser?.uid
            : null);
    final isOwner = allBookings.every((item) => activeUid == item.renterUid);
    final cancellableItems = allBookings.where(isCancellableBooking).toList();
    final allCancelled = allBookings.every(
      (b) => b.status == BookingStatus.cancelled,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          allBookings.length == 1 ? 'Rental QR Pass' : 'Group QR Pass',
        ),
        actions: [
          IconButton(
            tooltip: 'Renter dashboard',
            onPressed: () => context.go('/renter'),
            icon: const Icon(Icons.home_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (allCancelled) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFEBEE),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kAlertRed.withValues(alpha: 0.4)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.cancel_outlined, color: kAlertRed, size: 28),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Booking Cancelled',
                          style: TextStyle(
                            color: kAlertRed,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'This reservation was cancelled and its gear slot has been released.',
                          style: TextStyle(
                            color: kTrailCharcoal,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ] else if (allBookings.any(
            (b) => b.status == BookingStatus.pending,
          )) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: kWarningAmber.withValues(alpha: 0.45),
                ),
              ),
              child: const Row(
                children: [
                  Icon(Icons.qr_code_scanner, color: kWarningAmber, size: 28),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Awaiting QR Scan at Hub',
                          style: TextStyle(
                            color: kTrailCharcoal,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Show this QR pass to hub staff to verify payment and unlock pickup.',
                          style: TextStyle(
                            color: kTrailCharcoal,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ] else if (allBookings.any((b) => b.status == BookingStatus.paid)) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kSuccessGreen.withValues(alpha: 0.4)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.check_circle, color: kSuccessGreen, size: 28),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Booking Confirmed',
                          style: TextStyle(
                            color: kPineGreen,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Your rental is paid and ready for pickup. Show this QR pass at the hub.',
                          style: TextStyle(
                            color: kTrailCharcoal,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (allBookings.length > 1)
            _groupPassCard(allBookings)
          else
            _bookingPassCard(allBookings.first),
          const SizedBox(height: 14),
          if (!allCancelled)
            const Text(
              'Show this QR pass to the hub staff. Keep it available offline for pickup.',
              textAlign: TextAlign.center,
              style: TextStyle(color: kSlateMoss),
            ),
          if (isOwner && cancellableItems.isNotEmpty) ...[
            const SizedBox(height: 14),
            SizedBox(
              height: 44,
              child: OutlinedButton.icon(
                onPressed: _cancelling
                    ? null
                    : () async {
                        setState(() => _cancelling = true);
                        try {
                          await showCancelBookingFlow(
                            context,
                            ref,
                            bookings: cancellableItems,
                          );
                        } finally {
                          if (mounted) setState(() => _cancelling = false);
                        }
                      },
                style: OutlinedButton.styleFrom(
                  foregroundColor: kAlertRed,
                  side: const BorderSide(color: kAlertRed),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: _cancelling
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cancel_outlined, size: 18),
                label: Text(
                  allBookings.length > 1
                      ? 'Cancel Reservation'
                      : 'Cancel Booking',
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => context.push('/renter/explore'),
            icon: const Icon(Icons.add_shopping_cart),
            label: const Text('Rent another item'),
          ),
          if (!isOwner)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text(
                'This pass belongs to a different account.',
                textAlign: TextAlign.center,
                style: TextStyle(color: kAlertRed),
              ),
            ),
        ],
      ),
    );
  }

  // Renders a single shared QR pass for multi-item cart checkouts.
  Widget _groupPassCard(List<Booking> items) {
    final first = items.first;
    final groupId = first.checkoutGroupId ?? first.checkoutId ?? first.id;
    final activeItems = items
        .where((b) => b.status != BookingStatus.cancelled)
        .toList();
    final grandTotal = activeItems.fold<double>(
      0,
      (sum, b) => sum + b.totalAmount,
    );
    final payload = jsonEncode({
      'checkoutGroupId': groupId,
      'bookingIds': activeItems.map((b) => b.id).toList(),
      'renterUid': first.renterUid,
      'totalAmount': grandTotal,
    });
    return Card(
      color: kPureWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: kStoneBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const Icon(Icons.terrain, color: kPineGreen, size: 32),
            const SizedBox(height: 8),
            const Text(
              'TRAILGEAR GROUP PASS',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: kPineGreen,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.8,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${items.length} items · ${first.hubName}',
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: kSlateMoss, fontSize: 13),
            ),
            const SizedBox(height: 14),
            QrImageView(
              data: payload,
              version: QrVersions.auto,
              size: 224,
              backgroundColor: kPureWhite,
              errorCorrectionLevel: QrErrorCorrectLevel.H,
            ),
            const SizedBox(height: 12),
            Text(
              'Group $groupId',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: kSlateMoss),
            ),
            const Divider(height: 24),
            for (final item in items) ...[
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          item.gearName.trim().isEmpty
                              ? 'Unnamed Gear'
                              : item.gearName,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14.5,
                            color: kTrailCharcoal,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        formatPhp(item.totalAmount),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: kPineGreen,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${item.rentalUnits} ${item.billingUnit == 'daily' ? (item.rentalUnits == 1 ? 'day' : 'days') : (item.rentalUnits == 1 ? 'hour' : 'hours')} · ${formatReadableDateRange(item.startAt, item.endAt)}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: kSlateMoss,
                    ),
                  ),
                  if (item.addOns.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Add-ons: ${item.addOns.map((a) => a.name).join(', ')}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: kPineGreen,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  StatusBadge(status: item.status),
                ],
              ),
              const Divider(height: 20),
            ],
            _receiptRow(
              'Total paid (${items.length} items)',
              formatPhp(grandTotal),
              bold: true,
            ),
          ],
        ),
      ),
    );
  }

  // Encodes booking details into a JSON QR payload and renders the pass card.
  Widget _bookingPassCard(Booking booking) {
    final timestampIso =
        (booking.serverTimestamp ?? booking.createdAt ?? DateTime.now())
            .toUtc()
            .toIso8601String();
    final payload = jsonEncode({
      'bookingId': booking.id,
      'renterUid': booking.renterUid,
      'gearId': booking.gearId,
      'duration': booking.rentalHours,
      'serverTimestamp': timestampIso,
      'billingUnit': booking.billingUnit,
      'rentalUnits': booking.rentalUnits,
      'agreedRate': booking.agreedRate,
      'totalAmount': booking.totalAmount,
      'startAt': booking.startAt.toUtc().toIso8601String(),
      'endAt': booking.endAt.toUtc().toIso8601String(),
    });
    final unitWord = booking.billingUnit == 'daily'
        ? (booking.rentalUnits == 1 ? 'day' : 'days')
        : (booking.rentalUnits == 1 ? 'hour' : 'hours');
    final baseAmount = booking.agreedRate * booking.rentalUnits;
    return Card(
      color: kPureWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: kStoneBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          children: [
            const Icon(Icons.terrain, color: kPineGreen, size: 32),
            const SizedBox(height: 8),
            const Text(
              'TRAILGEAR PASS',
              style: TextStyle(
                color: kPineGreen,
                fontWeight: FontWeight.w900,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(height: 16),
            QrImageView(
              data: payload,
              version: QrVersions.auto,
              size: 224,
              backgroundColor: kPureWhite,
              errorCorrectionLevel: QrErrorCorrectLevel.H,
            ),
            const SizedBox(height: 16),
            Text(
              booking.gearName.trim().isEmpty
                  ? 'Unnamed Gear'
                  : booking.gearName,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: kTrailCharcoal,
              ),
            ),
            Text(booking.hubName, style: const TextStyle(color: kSlateMoss)),
            const SizedBox(height: 12),
            StatusBadge(status: booking.status),
            const SizedBox(height: 14),
            Text(
              'Booking ${booking.id}',
              style: const TextStyle(fontSize: 12, color: kSlateMoss),
            ),
            const SizedBox(height: 4),
            Text(
              formatReadableDateRange(booking.startAt, booking.endAt),
              textAlign: TextAlign.center,
              style: const TextStyle(color: kSlateMoss),
            ),
            const Divider(height: 24),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Receipt summary',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: kTrailCharcoal,
                  fontSize: 13.5,
                ),
              ),
            ),
            const SizedBox(height: 8),
            _receiptRow(
              '${booking.rentalUnits} $unitWord × ${formatPhp(booking.agreedRate)}',
              formatPhp(baseAmount),
            ),
            for (final addOn in booking.addOns)
              _receiptRow(
                'Add-on: ${addOn.name} (${booking.rentalUnits} × ${formatPhp(addOn.rateFor(booking.billingUnit))})',
                formatPhp(addOn.rateFor(booking.billingUnit) * booking.rentalUnits),
              ),
            _receiptRow(
              'Payment method',
              booking.paymentMethod ?? 'TrailGear Pay / Pay at Hub',
            ),
            const Divider(height: 16),
            _receiptRow(
              'Total paid',
              formatPhp(booking.totalAmount),
              bold: true,
            ),
            if (booking.status == BookingStatus.active &&
                booking.activatedAt != null) ...[
              const Divider(height: 28),
              const Text('Rental countdown'),
              const SizedBox(height: 6),
              RentalCountdown(
                activatedAt: booking.activatedAt!,
                rentalHours: booking.rentalHours,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _receiptRow(String label, String value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: bold ? 14 : 12.5,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              color: bold ? kTrailCharcoal : kSlateMoss,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: bold ? 15 : 12.5,
            fontWeight: bold ? FontWeight.bold : FontWeight.w600,
            color: bold ? kPineGreen : kTrailCharcoal,
          ),
        ),
      ],
    ),
  );
}
