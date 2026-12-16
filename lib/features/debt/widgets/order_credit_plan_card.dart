import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/utils/money.dart';
import '../../orders/data/credit_plan.dart';
import '../../orders/widgets/order_widgets.dart';
import '../../orders/widgets/payment_schedule.dart';
import '../data/debt_models.dart';
import '../providers/debt_providers.dart';

/// Lịch trả của một đơn mua ghi nợ: ngày dự kiến tới khi nhận hàng, sau đó là các khoản nợ thật.
class OrderCreditPlanCard extends ConsumerWidget {
  const OrderCreditPlanCard(
      {super.key, required this.orderId, required this.plan, required this.cancelled});

  final String orderId;
  final OrderCreditPlan plan;
  final bool cancelled;

  static (String?, bool) _state(DebtEntrySummary e) {
    if (e.status == DebtStatus.cancelled) return ('Đã huỷ', false);
    if (e.status == DebtStatus.paid) {
      return (e.totalPaid > 0 ? 'Đã trả xong' : 'Không phải trả nữa', false);
    }
    if (e.isOverdue) return ('Quá hạn ${e.overdueDays} ngày', true);
    return (e.totalPaid > 0 ? 'Đã trả một phần' : null, false);
  }

  static ScheduleRow _row(DebtEntrySummary e) {
    final (state, late) = _state(e);
    // Trả hàng, giảm nợ không phải là trả tiền: ghi rõ và không đòi phần đó nữa.
    // Trừ vào tiền hàng trước; xoá nợ thì có thể miễn cả lãi.
    final reduced = e.reducedAmount ?? 0;
    final principal = (e.originalAmount - reduced).clamp(0, double.infinity).toDouble();
    final overflow = (reduced - e.originalAmount).clamp(0, double.infinity).toDouble();
    // Lãi đã cộng tới giờ và phần còn cộng thêm tới hạn.
    final interest = (e.interest.charged + e.interest.upcomingInterest - overflow)
        .clamp(0, double.infinity)
        .toDouble();
    final note = [
      if (reduced > 0) 'Đã trừ ${formatVnd(reduced)} (trả hàng, giảm nợ)',
      if (state != null) state,
    ].join(', ');
    return ScheduleRow(
      number: e.interest.installmentNumber,
      dueDate: e.dueDate,
      principal: principal,
      interest: interest,
      note: note.isEmpty ? null : note,
      late: late,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final received = plan.received && !cancelled;
    final debts = received ? ref.watch(orderDebtsProvider(orderId)) : null;
    final booked = debts?.valueOrNull ?? const <DebtEntrySummary>[];
    final rows = received
        ? ([for (final e in booked) _row(e)]..sort((a, b) => a.number.compareTo(b.number)))
        : [
            for (final p in plan.payments)
              ScheduleRow(
                  number: p.number, dueDate: p.dueDate, principal: p.principal, interest: p.interest),
          ];
    // Nhận ít hàng quá thì số kỳ có thể giảm: gọi đúng tên cách trả đã ghi nợ thật.
    final label = (booked.isEmpty ? null : booked.first.interest.planLabel) ?? plan.label;
    final hint = AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary);

    return SectionCard(
      key: const Key('order_credit_plan'),
      icon: Icons.event_note_outlined,
      title: label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (cancelled)
            Text('Đơn đã huỷ nên không ghi nợ.', style: hint)
          else ...[
            if (debts != null && debts.isLoading && rows.isEmpty)
              const Center(
                  child: SizedBox(
                      width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
            if (debts != null && debts.hasError && rows.isEmpty)
              Row(
                children: [
                  Expanded(child: Text('Chưa tải được lịch trả.', style: hint)),
                  TextButton(
                    key: const Key('order_credit_plan_retry'),
                    onPressed: () => ref.invalidate(orderDebtsProvider(orderId)),
                    child: const Text('Thử lại'),
                  ),
                ],
              ),
            if (rows.isNotEmpty) PaymentSchedule(rows: rows),
            if (!received) ...[
              const SizedBox(height: 8),
              Text(
                  'Lịch dự kiến, tính như bạn nhận hàng hôm nay. Nợ chỉ ghi vào mục Công nợ khi bạn nhận hàng, theo số lượng thực nhận.',
                  style: hint),
            ] else if (rows.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const Key('order_open_debt'),
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  // Sang tab Công nợ (có nút quay lại về tổng quan). Một khoản thì mở thẳng khoản đó.
                  onPressed: () => context.go(
                      booked.length == 1 ? '/debt/${booked.first.id}' : '/debt/list'),
                  child: const Text('Xem và trả trong mục Công nợ'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
