import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:farmer_mobile/core/utils/money.dart';

void main() {
  test('grouped money typing and deletion preserve raw whole dong and caret', () {
    const formatter = WholeDongInputFormatter();
    var value = const TextEditingValue(text: '', selection: TextSelection.collapsed(offset: 0));
    for (final digit in '123456789'.split('')) {
      final next = TextEditingValue(text: value.text + digit, selection: TextSelection.collapsed(offset: value.text.length + 1));
      value = formatter.formatEditUpdate(value, next);
    }
    expect(value.text, '123.456.789');
    expect(parseWholeDongInput(value.text), 123456789);
    expect(value.selection.end, value.text.length);
    final deleted = formatter.formatEditUpdate(value, TextEditingValue(text: value.text.substring(0, value.text.length - 1), selection: TextSelection.collapsed(offset: value.text.length - 1)));
    expect(deleted.text, '12.345.678');
    expect(formatter.formatEditUpdate(deleted, const TextEditingValue(text: '-100')), deleted);
    expect(formatter.formatEditUpdate(deleted, const TextEditingValue(text: '1,20')), deleted);
  });
  test('money edits reject invalid input and never strip signs or fractions', () {
    const formatter = WholeDongInputFormatter();
    const old = TextEditingValue(text: '100');
    for (final value in ['-100', '1,20', '1.20', '1e6', 'Infinity', '1.2a0']) {
      expect(formatter.formatEditUpdate(old, TextEditingValue(text: value)), old);
    }
    expect(formatter.formatEditUpdate(old, const TextEditingValue(text: '1.200.000')).text, '1.200.000');
    expect(parseWholeDongInput('1.200.000'), 1200000);
    expect(isWholeDong(100.5), isFalse);
    expect(isWholeDong(double.nan), isFalse);
    expect(isWholeDong(double.infinity), isFalse);
    expect(isWholeDong(100), isTrue);
  });
  test('VND display rounds half away from zero without changing source totals', () {
    final cases = <num, String>{
      double.nan: '—', double.infinity: '—', double.negativeInfinity: '—',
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
