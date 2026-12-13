import 'package:flutter_test/flutter_test.dart';
import 'package:farmer_mobile/core/utils/money.dart';

void main() {
  test('VND display rounds half away from zero without changing source totals', () {
    final cases = <num, String>{
      3533128.571429: '3.533.129 đ', 74195700: '74.195.700 đ',
      0: '0 đ', 0.49: '0 đ', -0.49: '0 đ',
      0.5: '1 đ', -0.5: '-1 đ', 999.5: '1.000 đ',
      -3533128.571429: '-3.533.129 đ',
    };
    for (final entry in cases.entries) {
      expect(formatCurrency(entry.key), entry.value);
      expect(formatVnd(entry.key), entry.value);
    }
    const stockValue = 74195700;
    const average = stockValue / 21;
    expect(formatVnd(average), '3.533.129 đ');
    expect(formatVnd(stockValue), '74.195.700 đ');
    expect(average, stockValue / 21);
    expect(formatVnd(0.4 + 0.4), '1 đ');
  });
}
