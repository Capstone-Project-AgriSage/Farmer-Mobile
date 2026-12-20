import 'package:intl/intl.dart';

import '../../../core/network/json_utils.dart';

/// Cách trả một đơn mua ghi nợ (`CreditPlanType` của backend).
abstract final class CreditPlanType {
  static const endOfMonth = 'END_OF_MONTH';
  static const installments = 'INSTALLMENTS';
  static const seasonEnd = 'SEASON_END';

  static const all = [endOfMonth, installments, seasonEnd];

  static String title(String plan) => switch (plan) {
        endOfMonth => 'Trả cuối tháng',
        installments => 'Trả góp hằng tháng',
        seasonEnd => 'Trả cuối vụ',
        _ => plan,
      };

  static String label(String plan, int count) => plan != installments
      ? title(plan)
      : count > 1
          ? 'Trả góp $count kỳ'
          : 'Trả một lần sau 1 tháng';
}

final _rate = NumberFormat('0.##', 'vi_VN');

/// "1,5%": backend trả lãi theo phần trăm mỗi tháng.
String formatRate(double rate) => '${_rate.format(rate)}%';

/// Một lần phải trả: tiền hàng, lãi và ngày đến hạn.
class CreditPayment {
  const CreditPayment({
    required this.number,
    required this.dueDate,
    required this.principal,
    required this.interest,
    required this.total,
  });

  final int number;
  final DateTime dueDate;
  final double principal;
  final double interest;
  final double total;

  factory CreditPayment.fromJson(Map<String, dynamic> json) => CreditPayment(
        number: asInt(json['number']) ?? 1,
        dueDate: asDate(json['dueDate']) ?? DateTime.now(),
        principal: asDoubleOr0(json['principal']),
        interest: asDoubleOr0(json['interest']),
        total: asDoubleOr0(json['total']),
      );

  static List<CreditPayment> listFrom(Object? json) => [
        for (final p in (json as List? ?? const []))
          CreditPayment.fromJson(p as Map<String, dynamic>),
      ];
}

/// Một cách trả trong bảng báo giá.
class CreditPlanOption {
  const CreditPlanOption({
    required this.plan,
    required this.installments,
    required this.available,
    required this.totalInterest,
    required this.totalAmount,
    required this.payments,
    this.seasonName,
  });

  final String plan;
  final int installments;
  final bool available;
  final double totalInterest;
  final double totalAmount;
  final List<CreditPayment> payments;
  final String? seasonName;

  factory CreditPlanOption.fromJson(Map<String, dynamic> json) => CreditPlanOption(
        plan: json['plan'] as String? ?? '',
        installments: asInt(json['installments']) ?? 1,
        available: json['available'] as bool? ?? false,
        totalInterest: asDoubleOr0(json['totalInterest']),
        totalAmount: asDoubleOr0(json['totalAmount']),
        payments: CreditPayment.listFrom(json['payments']),
        seasonName: (json['season'] as Map<String, dynamic>?)?['name'] as String?,
      );
}

/// `POST /api/me/credit-plans/quote`: lịch trả như thể nhận hàng hôm nay và trả đúng hạn.
class CreditPlanQuote {
  const CreditPlanQuote({
    required this.amount,
    required this.interestFreeMonths,
    required this.monthlyInterestRate,
    required this.overdueMonthlyRate,
    required this.minInstallmentPrincipal,
    required this.termsKey,
    required this.eligible,
    required this.reasonCode,
    required this.overdueAmount,
    required this.plans,
    this.cutoffDay = 20,
    this.overdueCreditBlockDays = 0,
  });

  static const overdueDebt = 'OVERDUE_DEBT';

  final double amount;
  final int interestFreeMonths;
  final double monthlyInterestRate;
  final double overdueMonthlyRate;
  final double minInstallmentPrincipal;

  /// Dấu của bộ điều khoản; gửi kèm khi đặt để backend biết bạn đồng ý đúng bản nào.
  final String termsKey;
  final bool eligible;
  final String reasonCode;
  final double overdueAmount;
  final List<CreditPlanOption> plans;

  /// Mua ghi nợ bị chặn khi có khoản nợ trễ hạn quá số ngày này (0 = trễ là chặn).
  final int cutoffDay;
  final int overdueCreditBlockDays;

  List<CreditPlanOption> available(String plan) =>
      [for (final o in plans) if (o.available && o.plan == plan) o];

  factory CreditPlanQuote.fromJson(Map<String, dynamic> json) => CreditPlanQuote(
        amount: asDoubleOr0(json['amount']),
        interestFreeMonths: asInt(json['interestFreeMonths']) ?? 0,
        monthlyInterestRate: asDoubleOr0(json['monthlyInterestRate']),
        overdueMonthlyRate: asDoubleOr0(json['overdueMonthlyRate']),
        minInstallmentPrincipal: asDoubleOr0(json['minInstallmentPrincipal']),
        termsKey: json['termsKey'] as String? ?? '',
        eligible: json['eligible'] as bool? ?? false,
        reasonCode: json['reasonCode'] as String? ?? '',
        overdueAmount: asDoubleOr0(json['overdueAmount']),
        cutoffDay: asInt(json['cutoffDay']) ?? 20,
        overdueCreditBlockDays: asInt(json['overdueCreditBlockDays']) ?? 0,
        plans: [
          for (final p in (json['plans'] as List? ?? const []))
            CreditPlanOption.fromJson(p as Map<String, dynamic>),
        ],
      );
}

/// Cách trả nông dân đã chọn và đồng ý, gửi kèm đơn mua ghi nợ.
class CreditPlanChoice {
  const CreditPlanChoice({
    required this.plan,
    required this.installments,
    required this.termsKey,
    this.termsAccepted = false,
  });

  final String plan;
  final int installments;
  final String termsKey;
  final bool termsAccepted;

  CreditPlanChoice accepted(bool value) => CreditPlanChoice(
      plan: plan, installments: installments, termsKey: termsKey, termsAccepted: value);

  /// Cách trả này trong [quote]; null khi điều khoản đã khác hoặc không còn chọn được.
  CreditPlanOption? optionIn(CreditPlanQuote quote) {
    if (quote.termsKey != termsKey) return null;
    for (final o in quote.available(plan)) {
      if (o.installments == installments) return o;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'plan': plan,
        if (plan == CreditPlanType.installments) 'installments': installments,
        'termsAccepted': termsAccepted,
        'termsKey': termsKey,
      };
}

/// Cách trả đã lưu trên đơn. [payments] rỗng khi đã nhận hàng: lúc đó các khoản nợ là lịch trả thật.
class OrderCreditPlan {
  const OrderCreditPlan({
    required this.plan,
    required this.installments,
    required this.payments,
  });

  final String plan;
  final int installments;
  final List<CreditPayment> payments;

  bool get received => payments.isEmpty;
  String get label => CreditPlanType.label(plan, installments);

  factory OrderCreditPlan.fromJson(Map<String, dynamic> json) => OrderCreditPlan(
        plan: json['plan'] as String? ?? '',
        installments: asInt(json['installments']) ?? 1,
        payments: CreditPayment.listFrom(json['payments']),
      );
}

/// Phần kỳ và lãi của một khoản nợ. [planType] null = khoản nợ không tính lãi (có trước khi áp dụng, ghi tay).
class DebtInterestInfo {
  const DebtInterestInfo({
    this.planType,
    this.installmentNumber = 1,
    this.installmentCount = 1,
    this.interestAmount = 0,
    this.overdueInterestAmount = 0,
    this.upcomingInterest = 0,
  });

  final String? planType;
  final int installmentNumber;
  final int installmentCount;

  /// Lãi trong kỳ và lãi trả trễ đã cộng vào nợ tới giờ, kể cả phần đã trả.
  final double interestAmount;
  final double overdueInterestAmount;

  /// Chưa phải nợ: lãi còn cộng thêm tới ngày đến hạn nếu trả đúng hạn.
  final double upcomingInterest;

  double get charged => interestAmount + overdueInterestAmount;

  /// "Kỳ 2/6"; null khi khoản nợ chỉ trả một lần.
  String? get installmentText => planType != null && installmentCount > 1
      ? 'Kỳ $installmentNumber/$installmentCount'
      : null;

  String? get planLabel =>
      planType == null ? null : CreditPlanType.label(planType!, installmentCount);

  /// Chỉ nợ trả cuối vụ (hoặc nợ không có cách trả) mới dời sang vụ sau được.
  bool get canExtend => planType == null || planType == CreditPlanType.seasonEnd;

  static DebtInterestInfo fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return const DebtInterestInfo();
    return DebtInterestInfo(
      planType: json['planType'] as String?,
      installmentNumber: asInt(json['installmentNumber']) ?? 1,
      installmentCount: asInt(json['installmentCount']) ?? 1,
      interestAmount: asDoubleOr0(json['interestAmount']),
      overdueInterestAmount: asDoubleOr0(json['overdueInterestAmount']),
      upcomingInterest: asDoubleOr0(json['upcomingInterest']),
    );
  }
}
