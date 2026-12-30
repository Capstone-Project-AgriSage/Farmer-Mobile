import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/utils/money.dart';
import '../../../shared/widgets/error_retry_widget.dart';
import '../../../shared/widgets/shimmer_loading_widget.dart';
import '../../orders/widgets/order_widgets.dart';
import '../data/debt_statement.dart';
import '../providers/debt_providers.dart';

/// Đối chiếu công nợ: nợ đầu kỳ, từng lần tăng giảm và nợ cuối kỳ của một khoảng ngày.
class DebtStatementScreen extends ConsumerStatefulWidget {
  const DebtStatementScreen({super.key});

  @override
  ConsumerState<DebtStatementScreen> createState() => _DebtStatementScreenState();
}

class _DebtStatementScreenState extends ConsumerState<DebtStatementScreen> {
  late final _periods = statementPeriods(DateTime.now());
  late StatementPeriod _period = _periods.values.first;

  Future<void> _pickPeriod() async {
    final today = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(today.year, today.month, today.day),
      initialDateRange: DateTimeRange(start: _period.from, end: _period.to),
      helpText: 'Chọn khoảng ngày',
      cancelText: 'Huỷ',
      saveText: 'Xem',
    );
    if (picked == null || !mounted) return;
    final period = (from: picked.start, to: picked.end);
    if (statementDays(period) > maxStatementDays) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Mỗi lần xem được nhiều nhất $maxStatementDays ngày.')));
      return;
    }
    setState(() => _period = period);
  }

  @override
  Widget build(BuildContext context) {
    // Cửa hàng vừa thu tiền thì sổ nợ đổi: bảng này cũng được tải lại.
    ref.watch(debtSyncProvider);
    final statement = ref.watch(debtStatementProvider(_period));
    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(
        title: const Text('Đối chiếu công nợ'),
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: () => ref
            .refresh(debtStatementProvider(_period).future)
            .then<void>((_) {}, onError: (_) {}),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            _periodPicker(),
            const SizedBox(height: 16),
            ...statement.when(
              skipLoadingOnRefresh: true,
              loading: () => const [
                ShimmerLoadingWidget(height: 190, borderRadius: 18),
                SizedBox(height: 16),
                ShimmerLoadingWidget(height: 220, borderRadius: 18),
              ],
              error: (e, _) => [
                SizedBox(
                  height: 320,
                  child: ErrorRetryWidget(
                      error: e,
                      onRetry: () => ref.invalidate(debtStatementProvider(_period))),
                ),
              ],
              data: _content,
            ),
          ],
        ),
      ),
    );
  }

  Widget _periodPicker() {
    final custom = !_periods.values.contains(_period);
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final p in _periods.entries)
          ChoiceChip(
            key: Key('statement_${p.key}'),
            label: Text(p.key),
            selected: _period == p.value,
            onSelected: (_) => setState(() => _period = p.value),
          ),
        ChoiceChip(
          key: const Key('statement_custom'),
          label: Text(custom
              ? '${formatDate(_period.from)} - ${formatDate(_period.to)}'
              : 'Chọn ngày'),
          selected: custom,
          onSelected: (_) => _pickPeriod(),
        ),
      ],
    );
  }

  List<Widget> _content(DebtStatement s) => [
        SectionCard(
          icon: Icons.fact_check_outlined,
          title: 'Từ ${formatDate(s.fromDate)} đến ${formatDate(s.toDate)}',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InfoRow('Nợ đầu kỳ', formatVnd(s.opening.total),
                  valueKey: const Key('statement_opening')),
              InfoRow('Tăng trong kỳ', formatVnd(s.increases),
                  valueKey: const Key('statement_increases')),
              InfoRow('Giảm trong kỳ', formatVnd(s.decreases),
                  valueColor: AppColors.statusSuccess,
                  valueKey: const Key('statement_decreases')),
              const Divider(height: 20, color: AppColors.borderSubtle),
              InfoRow('Nợ cuối kỳ', formatVnd(s.closing.total),
                  bold: true, valueKey: const Key('statement_closing')),
              if (s.closing.total > 0) ...[
                InfoRow('Tiền gốc', formatVnd(s.closing.principal)),
                InfoRow('Lãi trong hạn', formatVnd(s.closing.interest)),
                InfoRow('Lãi trả trễ', formatVnd(s.closing.overdueInterest)),
              ],
              if (s.overdueAmount > 0)
                InfoRow('Đã quá hạn', formatVnd(s.overdueAmount),
                    valueColor: AppColors.debtOverdue,
                    valueKey: const Key('statement_overdue')),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          icon: Icons.swap_vert,
          title: 'Phát sinh trong kỳ',
          child: s.lines.isEmpty
              ? Text('Không có phát sinh trong khoảng thời gian này.',
                  key: const Key('statement_empty'),
                  style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary))
              : Column(
                  children: [
                    for (final (i, line) in s.lines.indexed) ...[
                      if (i > 0) const Divider(height: 20, color: AppColors.borderSubtle),
                      _line(line),
                    ],
                  ],
                ),
        ),
        const SizedBox(height: 16),
        Text(
          'Thấy số nào chưa đúng, bạn mở khoản nợ đó và bấm "Khiếu nại", hoặc liên hệ '
          '${s.storeName.isEmpty ? 'cửa hàng' : s.storeName}'
          '${s.storePhone == null ? '' : ' (${s.storePhone})'}.',
          style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 24),
      ];

  Widget _line(DebtStatementLine line) {
    final less = line.decrease > 0;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(line.label, style: AppTextStyles.bodyMedium),
              const SizedBox(height: 2),
              Text(formatDate(line.date),
                  style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(less ? '- ${formatVnd(line.decrease)}' : '+ ${formatVnd(line.increase)}',
                style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w700,
                    color: less ? AppColors.statusSuccess : AppColors.textPrimary)),
            const SizedBox(height: 2),
            Text('Còn ${formatVnd(line.balance)}',
                style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
          ],
        ),
      ],
    );
  }
}
