import 'package:flutter_test/flutter_test.dart';
import 'package:trailgear_project/utils/currency.dart';

void main() {
  test('Philippine peso values use grouping and two decimal places', () {
    expect(formatPhp(1200), '₱1,200.00');
    expect(formatPhp(8.5), '₱8.50');
  });

  test('grouped numeric input parses while malformed commas are rejected', () {
    expect(parseNumberInput('1,200'), 1200);
    expect(parseNumberInput('1,200.50'), 1200.5);
    expect(parseNumberInput('1200.50'), 1200.5);
    expect(parseNumberInput('12,00'), isNull);
    expect(parseNumberInput('1,200.00,1'), isNull);
    expect(formatNumberInput(1200), '1,200');
  });
}
