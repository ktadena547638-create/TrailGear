// Modal bottom sheet displaying itemized payment and rental details for a booking.
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:intl/intl.dart';

import '../models/booking.dart';
import '../theme/app_colors.dart';
import '../utils/currency.dart';
import '../utils/date_format.dart';
import '../utils/sales_metrics.dart';
import 'status_badge.dart';

/// Opens a full Order Receipt & Details modal for any booking.
Future<void> showOrderReceiptModal(BuildContext context, Booking booking) async {
  final shortId = booking.id.length > 8
      ? booking.id.substring(0, 8).toUpperCase()
      : booking.id.toUpperCase();
  final paidTimestamp = booking.paidAt ?? booking.createdAt;
  final paidText = paidTimestamp == null
      ? 'Pending payment'
      : '${formatReadableDate(paidTimestamp)} at ${DateFormat('h:mm a').format(paidTimestamp)}';
  final pickupWindow =
      '${DateFormat('MMM d, h:mm a').format(booking.startAt)} – ${DateFormat('h:mm a').format(booking.endAt)}';
  final addOnTotal = bookingAddOnAmount(booking);
  final baseTotal = (booking.totalAmount - addOnTotal).clamp(
    0.0,
    booking.totalAmount,
  );
  final unitLabel = booking.billingUnit == 'daily' ? 'day(s)' : 'hr(s)';

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kPureWhite,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: kStoneBorder,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(
                    Icons.receipt_long_outlined,
                    color: kPineGreen,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Order #$shortId',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: kTrailCharcoal,
                      ),
                    ),
                  ),
                  StatusBadge(status: booking.status),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: kChalkWhite,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: kStoneBorder),
                ),
                child: Column(
                  children: [
                    _receiptRow('Order ID', booking.id),
                    _receiptRow('Payment timestamp', paidText),
                    _receiptRow('Gear', booking.gearName),
                    _receiptRow('Rental hub', booking.hubName),
                    _receiptRow('Renter', booking.renterName),
                    _receiptRow(
                      'Duration',
                      '${booking.rentalUnits} $unitLabel (${booking.billingUnit})',
                    ),
                    _receiptRow('Pickup window', pickupWindow),
                    _receiptRow(
                      'Payment method',
                      booking.paymentMethod ?? 'TrailGear Pay',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: kLightGreen,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: kStoneBorder),
                ),
                child: Column(
                  children: [
                    _receiptRow(
                      'Base rate (${booking.rentalUnits} $unitLabel)',
                      formatPhp(baseTotal),
                    ),
                    if (booking.addOns.isEmpty)
                      _receiptRow('Add-ons', 'None')
                    else
                      ...booking.addOns.map(
                        (addOn) => _receiptRow(
                          addOn.name,
                          formatPhp(
                            addOn.rateFor(booking.billingUnit) *
                                booking.rentalUnits,
                          ),
                        ),
                      ),
                    const Divider(height: 16, color: kStoneBorder),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Total Paid',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: kTrailCharcoal,
                          ),
                        ),
                        Text(
                          formatPhp(booking.totalAmount),
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: kPineGreen,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 44,
                child: FilledButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _receiptRow(String label, String value) => Padding(
  padding: const EdgeInsets.only(bottom: 6),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        flex: 4,
        child: Text(
          label,
          style: const TextStyle(fontSize: 12.5, color: kSlateMoss),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        flex: 5,
        child: Text(
          value,
          textAlign: TextAlign.right,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: kTrailCharcoal,
          ),
        ),
      ),
    ],
  ),
);
