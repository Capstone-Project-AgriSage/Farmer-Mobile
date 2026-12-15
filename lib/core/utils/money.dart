import 'package:intl/intl.dart';
import 'package:flutter/services.dart';

final _vnd = NumberFormat('#,##0', 'vi_VN');

/// Display only: round half away from zero; calculations retain API precision.
String formatCurrency(num amount) => amount.isFinite
    ? '${_vnd.format(amount.round())} đ'
    : '—';

String formatVnd(num amount) => formatCurrency(amount);

bool isWholeDong(num amount) => amount.isFinite && amount == amount.truncate() && amount.abs() <= 9007199254740991;

String formatMoneyInput(int amount) => _vnd.format(amount);

int? parseWholeDongInput(String text) {
  final value = text.trim();
  if (!RegExp(r'^\d+$').hasMatch(value) && !RegExp(r'^\d{1,3}(?:\.\d{3})+$').hasMatch(value)) return null;
  final amount = int.tryParse(value.replaceAll('.', ''));
  return amount != null && isWholeDong(amount) ? amount : null;
}

/// Reject invalid edits instead of turning a negative/fractional paste into a different amount.
class WholeDongInputFormatter extends TextInputFormatter {
  const WholeDongInputFormatter({this.maxDigits = 12});
  final int maxDigits;
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    if (newValue.text.isEmpty) return newValue;
    var amount = parseWholeDongInput(newValue.text);
    // A single digit edit can temporarily shift the existing grouping dots (1.000 -> 1.0000).
    final oldSelection = oldValue.selection;
    if (amount == null && oldSelection.isValid && RegExp(r'^[\d.]+$').hasMatch(newValue.text)) {
      final start = oldSelection.start.clamp(0, oldValue.text.length);
      final end = oldSelection.end.clamp(0, oldValue.text.length);
      final prefix = oldValue.text.substring(0, start);
      final suffix = oldValue.text.substring(end);
      final insertedLength = newValue.text.length - prefix.length - suffix.length;
      if (insertedLength >= 0 && newValue.text.startsWith(prefix) && newValue.text.endsWith(suffix)) {
        final inserted = newValue.text.substring(prefix.length, prefix.length + insertedLength);
        if (RegExp(r'^\d?$').hasMatch(inserted)) amount = parseWholeDongInput(newValue.text.replaceAll('.', ''));
      } else if (newValue.text.length == oldValue.text.length - 1) {
        amount = parseWholeDongInput(newValue.text.replaceAll('.', ''));
      }
    }
    final digits = newValue.text.replaceAll('.', '');
    if (amount == null || digits.length > maxDigits) return oldValue;
    final text = formatMoneyInput(amount);
    final caret = newValue.selection.end.clamp(0, newValue.text.length);
    final before = RegExp(r'\d').allMatches(newValue.text.substring(0, caret)).length;
    var position = 0;
    var seen = 0;
    while (position < text.length && seen < before) {
      if (text[position] != '.') seen++;
      position++;
    }
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: position));
  }
}
