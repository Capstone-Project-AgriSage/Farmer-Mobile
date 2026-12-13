import 'package:intl/intl.dart';

final _vnd = NumberFormat('#,##0', 'vi_VN');

/// Display only: round half away from zero; calculations retain API precision.
String formatCurrency(num amount) => '${_vnd.format(amount.round())} đ';

String formatVnd(num amount) => formatCurrency(amount);
