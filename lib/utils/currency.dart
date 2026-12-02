import 'package:intl/intl.dart';

final NumberFormat _phpCurrency = NumberFormat.currency(
  locale: 'en_PH',
  symbol: '₱',
  decimalDigits: 2,
);

final NumberFormat _numberInputFormat = NumberFormat('#,##0.##', 'en_PH');

String formatPhp(num value) => _phpCurrency.format(value);

String formatNumberInput(num value) => _numberInputFormat.format(value);

double? parseNumberInput(String value) {
  final normalized = value.trim();
  if (normalized.isEmpty ||
      !RegExp(r'^(?:\d+|\d{1,3}(?:,\d{3})+)(?:\.\d*)?$').hasMatch(normalized)) {
    return null;
  }
  final parsed = double.tryParse(normalized.replaceAll(',', ''));
  return parsed != null && parsed.isFinite ? parsed : null;
}
