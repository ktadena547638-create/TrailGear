import '../models/booking.dart';
import 'date_format.dart';

class SalesSummary {
  const SalesSummary({
    required this.totalGrossSales,
    required this.baseRentalSales,
    required this.addOnSales,
    required this.totalOrders,
    required this.completedOrders,
    required this.activeOrPickupOrders,
    required this.cancelledOrFailedOrders,
    required this.averageOrderValue,
  });

  final double totalGrossSales;
  final double baseRentalSales;
  final double addOnSales;
  final int totalOrders;
  final int completedOrders;
  final int activeOrPickupOrders;
  final int cancelledOrFailedOrders;
  final double averageOrderValue;

  factory SalesSummary.fromBookings(List<Booking> bookings) {
    var totalGross = 0.0;
    var baseTotal = 0.0;
    var addOnTotal = 0.0;
    var completed = 0;
    var activeOrPickup = 0;
    var cancelledOrFailed = 0;
    var revenueCount = 0;

    for (final b in bookings) {
      switch (b.status) {
        case BookingStatus.returned:
          completed++;
          break;
        case BookingStatus.paid:
        case BookingStatus.active:
          activeOrPickup++;
          break;
        case BookingStatus.cancelled:
        case BookingStatus.expired:
        case BookingStatus.paymentFailed:
          cancelledOrFailed++;
          break;
        case BookingStatus.pending:
          break;
      }

      if (isRevenueBooking(b)) {
        revenueCount++;
        totalGross += b.totalAmount;
        final addOnAmt = bookingAddOnAmount(b);
        final baseAmt = (b.totalAmount - addOnAmt).clamp(0.0, b.totalAmount);
        addOnTotal += addOnAmt;
        baseTotal += baseAmt;
      }
    }

    return SalesSummary(
      totalGrossSales: totalGross,
      baseRentalSales: baseTotal,
      addOnSales: addOnTotal,
      totalOrders: bookings.length,
      completedOrders: completed,
      activeOrPickupOrders: activeOrPickup,
      cancelledOrFailedOrders: cancelledOrFailed,
      averageOrderValue: revenueCount == 0 ? 0.0 : totalGross / revenueCount,
    );
  }
}

bool isRevenueBooking(Booking b) =>
    b.status == BookingStatus.paid ||
    b.status == BookingStatus.active ||
    b.status == BookingStatus.returned;

double bookingAddOnAmount(Booking b) {
  if (b.addOns.isEmpty) return 0.0;
  var sum = 0.0;
  for (final addOn in b.addOns) {
    sum += addOn.rateFor(b.billingUnit) * b.rentalUnits;
  }
  return sum;
}

DateTime bookingActivityDate(Booking b) {
  final raw = b.createdAt ?? b.startAt;
  return DateTime(raw.year, raw.month, raw.day);
}

String _csvEscape(String value) {
  final cleaned = value.replaceAll('\r\n', ' ').replaceAll('\n', ' ');
  if (cleaned.contains(',') || cleaned.contains('"')) {
    return '"${cleaned.replaceAll('"', '""')}"';
  }
  return cleaned;
}

String buildBookingsCsv(List<Booking> bookings) {
  final buffer = StringBuffer();
  buffer.writeln(
    'Order ID,Date,Gear,Hub,Renter,Duration,Billing Unit,Status,Add-Ons,Base Sales (PHP),Add-On Sales (PHP),Total Paid (PHP)',
  );

  final sorted = [...bookings]
    ..sort((a, b) => bookingActivityDate(b).compareTo(bookingActivityDate(a)));

  for (final b in sorted) {
    final dateStr = formatReadableDate(bookingActivityDate(b));
    final addOnNames = b.addOns.isEmpty
        ? 'None'
        : b.addOns.map((a) => a.name).join(' + ');
    final addOnAmt = isRevenueBooking(b) ? bookingAddOnAmount(b) : 0.0;
    final baseAmt = isRevenueBooking(b)
        ? (b.totalAmount - addOnAmt).clamp(0.0, b.totalAmount)
        : 0.0;
    final totalAmt = isRevenueBooking(b) ? b.totalAmount : 0.0;

    buffer.writeln(
      [
        _csvEscape(b.id),
        _csvEscape(dateStr),
        _csvEscape(b.gearName),
        _csvEscape(b.hubName),
        _csvEscape(b.renterName),
        '${b.rentalUnits}',
        _csvEscape(b.billingUnit),
        _csvEscape(b.status.name),
        _csvEscape(addOnNames),
        baseAmt.toStringAsFixed(2),
        addOnAmt.toStringAsFixed(2),
        totalAmt.toStringAsFixed(2),
      ].join(','),
    );
  }

  final summary = SalesSummary.fromBookings(sorted);
  buffer.writeln('');
  buffer.writeln('Total Orders,${summary.totalOrders}');
  buffer.writeln('Completed Orders,${summary.completedOrders}');
  buffer.writeln('Active/Pickup Orders,${summary.activeOrPickupOrders}');
  buffer.writeln('Cancelled/Failed Orders,${summary.cancelledOrFailedOrders}');
  buffer.writeln(
    'Base Sales (PHP),${summary.baseRentalSales.toStringAsFixed(2)}',
  );
  buffer.writeln('Add-On Sales (PHP),${summary.addOnSales.toStringAsFixed(2)}');
  buffer.writeln(
    'Gross Sales (PHP),${summary.totalGrossSales.toStringAsFixed(2)}',
  );

  return buffer.toString();
}
