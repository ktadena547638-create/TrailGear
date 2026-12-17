// Calculates sales totals, order breakdowns, and CSV exports from bookings.
import '../models/booking.dart';
import 'date_format.dart';

// Aggregated revenue and order-status metrics for a set of bookings.
class SalesSummary {
  const SalesSummary({
    required this.totalGrossSales,
    required this.baseRentalSales,
    required this.addOnSales,
    required this.totalOrders,
    required this.completedOrders,
    required this.activeOrders,
    required this.paidForPickupOrders,
    required this.cancelledOrders,
    required this.expiredOrders,
    required this.failedOrders,
    required this.averageOrderValue,
  });

  final double totalGrossSales;
  final double baseRentalSales;
  final double addOnSales;
  final int totalOrders;
  final int completedOrders;
  final int activeOrders;
  final int paidForPickupOrders;
  final int cancelledOrders;
  final int expiredOrders;
  final int failedOrders;
  final double averageOrderValue;

  int get activeOrPickupOrders => activeOrders + paidForPickupOrders;
  // Paid, active, and returned bookings that contribute to gross revenue and AOV.
  int get revenueOrders => completedOrders + activeOrPickupOrders;
  int get cancelledOrFailedOrders =>
      cancelledOrders + expiredOrders + failedOrders;

  // Summarizes order counts and splits gross sales into base rental vs. add-ons.
  factory SalesSummary.fromBookings(List<Booking> bookings) {
    var totalGross = 0.0;
    var baseTotal = 0.0;
    var addOnTotal = 0.0;
    var completed = 0;
    var active = 0;
    var paidForPickup = 0;
    var cancelled = 0;
    var expired = 0;
    var failed = 0;
    var revenueCount = 0;

    for (final b in bookings) {
      switch (b.status) {
        case BookingStatus.returned:
          completed++;
        case BookingStatus.paid:
          paidForPickup++;
        case BookingStatus.active:
          active++;
        case BookingStatus.cancelled:
          cancelled++;
        case BookingStatus.expired:
          expired++;
        case BookingStatus.paymentFailed:
          failed++;
        case BookingStatus.pending:
          break;
      }

      // Only count paid, active, or returned bookings toward gross revenue.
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
      activeOrders: active,
      paidForPickupOrders: paidForPickup,
      cancelledOrders: cancelled,
      expiredOrders: expired,
      failedOrders: failed,
      averageOrderValue: revenueCount == 0 ? 0.0 : totalGross / revenueCount,
    );
  }
}

// Returns true when a booking has been paid and counts toward sales revenue.
bool isRevenueBooking(Booking b) =>
    b.status == BookingStatus.paid ||
    b.status == BookingStatus.active ||
    b.status == BookingStatus.returned;

// Computes the total add-on price for a booking based on its billing unit and duration.
double bookingAddOnAmount(Booking b) {
  if (b.addOns.isEmpty) return 0.0;
  var sum = 0.0;
  for (final addOn in b.addOns) {
    sum += addOn.rateFor(b.billingUnit) * b.rentalUnits;
  }
  return sum;
}

// Normalizes a booking's creation or start time to its calendar day.
DateTime bookingActivityDate(Booking b) {
  final raw = b.createdAt ?? b.startAt;
  return DateTime(raw.year, raw.month, raw.day);
}

// Wraps fields containing commas, quotes, or newlines per RFC-4180 so CSV rows stay valid.
String _csvEscape(String value) {
  if (value.contains(',') ||
      value.contains('"') ||
      value.contains('\n') ||
      value.contains('\r')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

// Generates a CSV report with one row per booking followed by summary totals.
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
