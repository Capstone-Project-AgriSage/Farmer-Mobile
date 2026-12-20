import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/utils/money.dart';
import '../data/credit_plan.dart';
import 'order_widgets.dart';
import 'payment_schedule.dart';

/// Chọn cách trả một đơn mua ghi nợ: ba cách, lịch trả của cách đang chọn, điều khoản và ô đồng ý.
class CreditPlanPicker extends StatelessWidget {
  const CreditPlanPicker({
    super.key,
    required this.quote,
    required this.choice,
    required this.onChanged,
  });

  final CreditPlanQuote quote;
  final CreditPlanChoice? choice;
  final ValueChanged<CreditPlanChoice> onChanged;

  static String _interest(CreditPlanOption o) =>
      o.totalInterest > 0 ? 'lãi ${formatVnd(o.totalInterest)}' : 'không lãi';

  /// Cách trả khác nghĩa là tiền và ngày khác: phải đồng ý lại.
  void _pick(CreditPlanOption o) => onChanged(CreditPlanChoice(
      plan: o.plan, installments: o.installments, termsKey: quote.termsKey));

  String _summary(String plan, List<CreditPlanOption> options) {
    if (options.isEmpty) {
      if (plan == CreditPlanType.seasonEnd) return 'Hiện chưa có vụ nào đang nhận đơn.';
      final counts = quote.plans.where((o) => o.plan == CreditPlanType.installments).map((o) => o.installments);
      if (counts.isEmpty) return 'Chưa có kỳ hạn trả góp.';
      final minimum = counts.reduce((a, b) => a < b ? a : b);
      return 'Đơn từ ${formatVnd(quote.minInstallmentPrincipal * minimum)} mới trả góp được.';
    }
    if (plan == CreditPlanType.installments) {
      return 'Chia ${options.map((o) => o.installments).join(', ')} kỳ, mỗi tháng trả một kỳ.';
    }
    final o = options.first;
    if (plan == CreditPlanType.seasonEnd) {
      final season = o.seasonName == null ? '' : ' (${o.seasonName})';
      final day = o.payments.isEmpty ? '' : ', hạn chót ngày ${formatDate(o.payments.first.dueDate)}$season';
      return 'Trả dần lúc nào cũng được$day. Trả đủ vào hạn chót thì ${_interest(o)}.';
    }
    final day = o.payments.isEmpty ? '' : ', ngày ${formatDate(o.payments.first.dueDate)}';
    return 'Một lần$day, ${_interest(o)}.';
  }

  @override
  Widget build(BuildContext context) {
    final chosen = choice?.optionIn(quote);
    return Column(
      key: const Key('credit_plan_picker'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Bạn muốn trả theo cách nào?', style: AppTextStyles.labelLarge),
        const SizedBox(height: 8),
        for (final plan in CreditPlanType.all) ...[
          _planTile(plan, chosen),
          const SizedBox(height: 8),
        ],
        if (chosen != null) ...[
          const SizedBox(height: 8),
          Text('Lịch trả dự kiến', style: AppTextStyles.labelLarge),
          const SizedBox(height: 2),
          Text('Tính như bạn nhận hàng hôm nay. Ngày thật tính từ ngày bạn nhận hàng.',
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          PaymentSchedule(rows: [
            for (final p in chosen.payments)
              ScheduleRow(
                  number: p.number,
                  dueDate: p.dueDate,
                  principal: p.principal,
                  interest: p.interest),
          ]),
          const SizedBox(height: 16),
          Text('Điều khoản mua ghi nợ', style: AppTextStyles.labelLarge),
          const SizedBox(height: 6),
          for (final t in _terms(chosen.plan)) _bullet(t),
          const SizedBox(height: 8),
          _consent(),
        ],
      ],
    );
  }

  List<String> _terms(String plan) {
    final rateIntro = quote.interestFreeMonths == 0
        ? 'Tính lãi từ tháng đầu với mức'
        : 'Miễn lãi ${quote.interestFreeMonths} tháng đầu, sau đó lãi';
    return [
      if (plan == CreditPlanType.endOfMonth)
        'Trả đúng hạn thì không mất lãi. Nhận hàng sau ngày ${quote.cutoffDay} thì hạn trả là cuối tháng sau.'
      else ...[
        '$rateIntro ${formatRate(quote.monthlyInterestRate)} một tháng trên tiền hàng còn nợ'
            '${plan == CreditPlanType.installments ? ', cộng lại rồi chia đều cho các tháng tính lãi.' : '.'}',
        'Lãi tính theo tháng: tháng nào đã bắt đầu thì tính trọn tháng đó.',
        if (plan == CreditPlanType.seasonEnd)
          'Bạn trả dần lúc nào cũng được, mỗi lần bao nhiêu cũng được, miễn trả đủ trước hạn chót. '
              'Trả bớt sớm thì các tháng sau ít lãi hơn.'
        else
          'Trả hết sớm thì không mất lãi của các tháng chưa tới.',
      ],
      'Trả trễ thì phần trễ chịu lãi ${formatRate(quote.overdueMonthlyRate)} một tháng, tính theo số ngày trễ. '
          '${quote.overdueCreditBlockDays > 0 ? 'Trễ quá ${quote.overdueCreditBlockDays} ngày thì bạn' : 'Bạn'} '
          'trả xong phần trễ mới mua ghi nợ tiếp được.',
      'Đơn mua ghi nợ chỉ giao một lần. Bạn nhận bao nhiêu thì ghi nợ bấy nhiêu, phần không nhận sẽ huỷ.',
      'Trả lại hàng chỉ giảm tiền hàng; tiền lãi đã tính trước đó không hoàn lại.',
    ];
  }

  Widget _bullet(String text) {
    final style =
        AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary, height: 1.45);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('•  ', style: style),
          Expanded(child: Text(text, style: style)),
        ],
      ),
    );
  }

  Widget _planTile(String plan, CreditPlanOption? chosen) {
    final options = quote.available(plan);
    final enabled = options.isNotEmpty;
    final active = chosen?.plan == plan;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: active,
      enabled: enabled,
      child: Material(
        color: active ? AppColors.primaryLight : AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
              color: active ? AppColors.primary : AppColors.borderSubtle,
              width: active ? 1.5 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              key: Key('plan_$plan'),
              borderRadius: BorderRadius.circular(14),
              onTap: enabled && !active ? () => _pick(options.first) : null,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                        active
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 22,
                        color: active ? AppColors.primary : AppColors.borderStrong),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(CreditPlanType.title(plan),
                              style: AppTextStyles.labelLarge.copyWith(
                                  color: !enabled
                                      ? AppColors.textMuted
                                      : active
                                          ? AppColors.primaryDark
                                          : AppColors.textPrimary)),
                          const SizedBox(height: 2),
                          Text(_summary(plan, options),
                              style: AppTextStyles.bodySmall
                                  .copyWith(color: AppColors.textSecondary)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (active && plan == CreditPlanType.installments)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final o in options)
                      ChoiceChip(
                        key: Key('plan_installments_${o.installments}'),
                        showCheckmark: false,
                        label: Text('${o.installments} kỳ, ${_interest(o)}'),
                        labelStyle: AppTextStyles.bodySmall.copyWith(
                            color: identical(o, chosen) ? Colors.white : AppColors.textPrimary,
                            fontWeight: FontWeight.w600),
                        selectedColor: AppColors.primary,
                        backgroundColor: AppColors.surface,
                        selected: identical(o, chosen),
                        onSelected: (_) {
                          if (!identical(o, chosen)) _pick(o);
                        },
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _consent() {
    final agreed = choice?.termsAccepted ?? false;
    return Material(
      color: agreed ? AppColors.primaryLight : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: agreed ? AppColors.primary : AppColors.borderStrong),
      ),
      child: InkWell(
        key: const Key('credit_terms_agree'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => onChanged(choice!.accepted(!agreed)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
          child: Row(
            children: [
              Checkbox(value: agreed, onChanged: (v) => onChanged(choice!.accepted(v ?? false))),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text('Tôi đã xem lịch trả và đồng ý điều khoản mua ghi nợ này.',
                      style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
