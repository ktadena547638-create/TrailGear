import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/booking.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import '../widgets/rental_countdown.dart';
import '../widgets/status_badge.dart';

class QrReceiptScreen extends StatelessWidget {
  const QrReceiptScreen({
    required this.booking,
    this.bookings = const [],
    super.key,
  });

  final Booking booking;
  final List<Booking> bookings;

  List<Booking> get _allBookings => bookings.isEmpty ? [booking] : bookings;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _allBookings.length == 1 ? 'Rental QR pass' : 'Rental QR passes',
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
          if (_allBookings.any((b) => b.status == BookingStatus.paid)) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(14),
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
          for (final item in _allBookings) ...[
            _bookingPassCard(item),
            const SizedBox(height: 14),
          ],
          const SizedBox(height: 14),
          const Text(
            'Show this QR pass to the vendor. Keep it available offline for pickup.',
            textAlign: TextAlign.center,
            style: TextStyle(color: kSlateMoss),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: () => context.push('/renter/explore'),
            icon: const Icon(Icons.add_shopping_cart),
            label: const Text('Rent another item'),
          ),
          if (_allBookings.any(
            (item) => FirebaseAuth.instance.currentUser?.uid != item.renterUid,
          ))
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
    final unitWord = booking.billingUnit == 'daily' ? 'day' : 'hour';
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
              '${booking.rentalUnits} $unitWord(s) × ${formatPhp(booking.agreedRate)}',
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
