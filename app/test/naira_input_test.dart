import 'package:artisan_quote/data/naira_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('accepts common whole-naira grouping', () {
    for (final input in [
      '400000',
      '400 000',
      '400.000',
      '400,000',
      '₦ 400 000',
    ]) {
      expect(parseNaira(input), 400000);
    }
    expect(parseNaira('1,200,000'), 1200000);
  });
  test('rejects bad or fractional money instead of clearing it', () {
    for (final input in ['', '400.50', '400 00', 'four hundred', '-400']) {
      expect(() => parseNaira(input), throwsFormatException);
    }
  });
}
