// Formats and parses Philippine peso amounts and numeric form inputs.
import 'package:intl/intl.dart';

final NumberFormat _phpCurrency = NumberFormat.currency(
  locale: 'en_PH',
  symbol: '₱',
  decimalDigits: 2,
);

final NumberFormat _numberInputFormat = NumberFormat('#,##0.##', 'en_PH');

// Formats a number as Philippine pesos with two decimal places.
String formatPhp(num value) => _phpCurrency.format(value);

// Formats a number with comma grouping for editable price fields.
String formatNumberInput(num value) => _numberInputFormat.format(value);

// Parses a formatted numeric string and returns null if the input is invalid.
double? parseNumberInput(String value) {
  final normalized = value.trim();
  if (normalized.isEmpty ||
      !RegExp(r'^(?:\d+|\d{1,3}(?:,\d{3})+)(?:\.\d*)?$').hasMatch(normalized)) {
    return null;
  }
  final parsed = double.tryParse(normalized.replaceAll(',', ''));
  return parsed != null && parsed.isFinite ? parsed : null;
}

// Computes the overdue late fee at ₱10.00 per started hour beyond the deadline.
double computeOverdueLateFee(Duration overdue) {
  if (overdue.isNegative || overdue.inSeconds <= 0) return 0.0;
  final startedHours = (overdue.inSeconds / 3600).ceil();
  return startedHours * 10.0;
}

// Formats an overdue duration as HH:MM:SS.
String formatOverdueHms(Duration overdue) {
  final safe = overdue.isNegative ? Duration.zero : overdue;
  final hours = safe.inHours.toString().padLeft(2, '0');
  final minutes = safe.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = safe.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$hours:$minutes:$seconds';
}
