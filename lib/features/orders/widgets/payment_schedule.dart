import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/utils/money.dart';
import 'order_widgets.dart';

/// Một dòng của lịch trả; [note] hiện dưới ngày, ví dụ "Đã trả xong".
class ScheduleRow {
  const ScheduleRow({
    required this.number,
    required this.dueDate,
    required this.principal,
    required this.interest,
    this.note,
    this.late = false,
  });

  final int number;
  final DateTime dueDate;
  final double principal;
  final double interest;
  final String? note;
  final bool late;

  double get total => principal + interest;
}

/// Lịch trả: mỗi kỳ một dòng (ngày đến hạn, trong đó tiền hàng và lãi, số phải trả), cuối bảng là tổng.
class PaymentSchedule extends StatelessWidget {
  const PaymentSchedule({super.key, required this.rows});

  final List<ScheduleRow> rows;

  @override
  Widget build(BuildContext context) {
    final many = rows.length > 1;
    final principal = rows.fold<double>(0, (s, r) => s + r.principal);
    final interest = rows.fold<double>(0, (s, r) => s + r.interest);
    return Column(
      children: [
        for (final r in rows)
          _line(
            key: Key('schedule_${r.number}'),
            title: many ? 'Kỳ ${r.number}: ${formatDate(r.dueDate)}' : formatDate(r.dueDate),
            principal: r.principal,
            interest: r.interest,
            note: r.note,
            noteColor: r.late ? AppColors.debtOverdue : AppColors.textSecondary,
          ),
        if (many)
          _line(
            key: const Key('schedule_total'),
            title: 'Cộng',
            principal: principal,
            interest: interest,
            bold: true,
            last: true,
          ),
      ],
    );
  }

  Widget _line({
    required Key key,
    required String title,
    required double principal,
    required double interest,
    String? note,
    Color? noteColor,
    bool bold = false,
    bool last = false,
  }) =>
      Container(
        key: key,
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: AppColors.borderSubtle)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: AppTextStyles.bodySmall
                          .copyWith(fontWeight: bold ? FontWeight.w700 : FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(
                    interest > 0
                        ? 'Tiền hàng ${formatVnd(principal)}, lãi ${formatVnd(interest)}'
                        : 'Không lãi',
                    style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
                  ),
                  if (note != null)
                    Text(note,
                        style: AppTextStyles.caption
                            .copyWith(color: noteColor, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(formatVnd(principal + interest),
                style: AppTextStyles.bodySmall
                    .copyWith(fontWeight: bold ? FontWeight.w800 : FontWeight.w700)),
          ],
        ),
      );
}
