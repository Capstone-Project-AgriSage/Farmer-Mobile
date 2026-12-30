import '../../../core/network/json_utils.dart';
import '../../orders/data/order_models.dart' show PaymentMethod;

/// Số nợ tại một thời điểm, tách gốc và lãi.
class DebtStatementBalance {
  const DebtStatementBalance({this.principal = 0, this.interest = 0, this.overdueInterest = 0});

  final double principal;
  final double interest;
  final double overdueInterest;

  double get total => principal + interest + overdueInterest;

  factory DebtStatementBalance.fromJson(Map<String, dynamic> json) => DebtStatementBalance(
        principal: asDoubleOr0(json['principal']),
        interest: asDoubleOr0(json['interest']),
        overdueInterest: asDoubleOr0(json['overdueInterest']),
      );
}

/// Một dòng phát sinh: một đơn mua chịu, một phiếu trả nợ, lãi của một tháng...
class DebtStatementLine {
  const DebtStatementLine({
    required this.date,
    required this.kind,
    this.reference,
    this.detail,
    this.increase = 0,
    this.decrease = 0,
    this.balance = 0,
  });

  final DateTime date;
  final String kind;
  final String? reference;
  final String? detail;
  final double increase;
  final double decrease;

  /// Còn nợ sau dòng này.
  final double balance;

  String get label => switch (kind) {
        'PURCHASE' => 'Mua chịu${reference == null ? '' : ' đơn $reference'}'
            '${detail == null ? '' : ', trả $detail kỳ'}',
        'MANUAL_DEBT' => 'Cửa hàng ghi nợ ${reference ?? ''}${detail == null ? '' : ': $detail'}',
        'INTEREST' => 'Lãi trong hạn tháng $detail',
        'OVERDUE_INTEREST' => 'Lãi trả trễ tháng $detail',
        'PAYMENT' => 'Trả nợ, phiếu $reference'
            '${detail == null ? '' : ' (${PaymentMethod.label(detail!)})'}',
        'RETURN' => 'Trả hàng ${reference ?? ''}${detail == null ? '' : ' của đơn $detail'}',
        _ => 'Cửa hàng giảm nợ ${reference ?? ''}${detail == null ? '' : ': $detail'}',
      };

  factory DebtStatementLine.fromJson(Map<String, dynamic> json) => DebtStatementLine(
        date: DateTime.parse(json['date'] as String),
        kind: json['kind'] as String? ?? '',
        reference: json['reference'] as String?,
        detail: json['detail'] as String?,
        increase: asDoubleOr0(json['increase']),
        decrease: asDoubleOr0(json['decrease']),
        balance: asDoubleOr0(json['balance']),
      );
}

/// Bảng đối chiếu công nợ của một khoảng ngày (`/api/me/debt/statement`):
/// nợ đầu kỳ + tăng − giảm = nợ cuối kỳ.
class DebtStatement {
  const DebtStatement({
    required this.fromDate,
    required this.toDate,
    required this.opening,
    required this.closing,
    this.lines = const [],
    this.overdueAmount = 0,
    this.storeName = '',
    this.storePhone,
  });

  final DateTime fromDate;
  final DateTime toDate;
  final DebtStatementBalance opening;
  final DebtStatementBalance closing;
  final List<DebtStatementLine> lines;
  final double overdueAmount;
  final String storeName;
  final String? storePhone;

  double get increases => lines.fold(0, (sum, l) => sum + l.increase);
  double get decreases => lines.fold(0, (sum, l) => sum + l.decrease);

  factory DebtStatement.fromJson(Map<String, dynamic> json) {
    final store = json['store'] as Map<String, dynamic>? ?? const {};
    return DebtStatement(
      fromDate: DateTime.parse(json['fromDate'] as String),
      toDate: DateTime.parse(json['toDate'] as String),
      opening: DebtStatementBalance.fromJson(json['opening'] as Map<String, dynamic>),
      closing: DebtStatementBalance.fromJson(json['closing'] as Map<String, dynamic>),
      lines: [
        for (final l in json['lines'] as List? ?? const [])
          DebtStatementLine.fromJson(l as Map<String, dynamic>),
      ],
      overdueAmount: asDoubleOr0(json['overdueAmount']),
      storeName: store['name'] as String? ?? '',
      storePhone: store['phoneNumber'] as String?,
    );
  }
}

/// Khoảng ngày của bảng đối chiếu, tính cả hai đầu.
typedef StatementPeriod = ({DateTime from, DateTime to});

/// Backend chỉ nhận tối đa 366 ngày mỗi lần.
const maxStatementDays = 366;

int statementDays(StatementPeriod p) =>
    DateTime.utc(p.to.year, p.to.month, p.to.day)
        .difference(DateTime.utc(p.from.year, p.from.month, p.from.day))
        .inDays +
    1;

/// Các khoảng ngày hay xem, theo ngày [today].
Map<String, StatementPeriod> statementPeriods(DateTime today) {
  final day = DateTime(today.year, today.month, today.day);
  return {
    'Tháng này': (from: DateTime(day.year, day.month), to: day),
    'Tháng trước': (
      from: DateTime(day.year, day.month - 1),
      to: DateTime(day.year, day.month, 0),
    ),
    '6 tháng gần đây': (from: DateTime(day.year, day.month - 5), to: day),
  };
}
