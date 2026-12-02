import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../orders/widgets/order_widgets.dart';
import '../data/exchange_models.dart';

class ExchangeStatusBadge extends StatelessWidget {
  const ExchangeStatusBadge(this.status, {super.key});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = ExchangeStatus.colors(status);
    return StatusChip(text: ExchangeStatus.label(status), fg: fg, bg: bg);
  }
}

/// Tiến trình một yêu cầu đổi hàng; thời điểm lấy từ nhật ký của yêu cầu.
class ExchangeTimeline extends StatelessWidget {
  const ExchangeTimeline({super.key, required this.detail});

  final ExchangeDetail detail;

  @override
  Widget build(BuildContext context) {
    final d = detail;
    final steps = <(String, DateTime?)>[
      ('Gửi yêu cầu', d.createdAt),
      ('Cửa hàng duyệt', d.last('EXCHANGE_APPROVE')?.occurredAt),
      ('Cửa hàng nhận hàng cần đổi', d.last('EXCHANGE_RECEIVE')?.occurredAt),
      ('Kiểm tra xong, tính chênh lệch', d.last('EXCHANGE_COMPLETE_INSPECTION')?.occurredAt),
      ('Nhận hàng mới, hoàn tất', d.completedAt ?? d.last('EXCHANGE_COMPLETE')?.occurredAt),
    ];

    if (ExchangeStatus.isFailed(d.status)) {
      // Dừng ở các bước đã đạt, rồi một bước kết thúc màu đỏ.
      final rejected = d.status == ExchangeStatus.rejected;
      final end = d.last(rejected ? 'EXCHANGE_REJECT' : 'EXCHANGE_CANCEL');
      final reached = [steps.first, if (steps[1].$2 != null) steps[1]];
      return Column(children: [
        for (final r in reached) _row(r.$1, r.$2, _State.done),
        _row(rejected ? 'Cửa hàng từ chối' : 'Đã huỷ yêu cầu', end?.occurredAt, _State.failed,
            note: end?.reason, last: true),
      ]);
    }

    final reachedIndex = switch (d.status) {
      ExchangeStatus.requested => 0,
      ExchangeStatus.approved => 1,
      ExchangeStatus.received => 2,
      ExchangeStatus.readyToComplete => 3,
      ExchangeStatus.completed => 4,
      _ => 0,
    };
    return Column(children: [
      for (var i = 0; i < steps.length; i++)
        _row(
          steps[i].$1,
          steps[i].$2,
          i < reachedIndex || (i == reachedIndex && d.status == ExchangeStatus.completed)
              ? _State.done
              : i == reachedIndex
                  ? _State.current
                  : _State.todo,
          last: i == steps.length - 1,
        ),
    ]);
  }

  Widget _row(String label, DateTime? at, _State state, {String? note, bool last = false}) {
    final (icon, color) = switch (state) {
      _State.done => (Icons.check_circle_rounded, AppColors.statusSuccess),
      _State.current => (Icons.radio_button_checked_rounded, AppColors.primary),
      _State.failed => (Icons.cancel_rounded, AppColors.statusError),
      _State.todo => (Icons.radio_button_unchecked_rounded, AppColors.borderStrong),
    };
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              Icon(icon, size: 20, color: color),
              if (!last)
                Expanded(child: Container(width: 2, color: AppColors.borderSubtle)),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: AppTextStyles.bodySmall.copyWith(
                          fontWeight: state == _State.todo ? FontWeight.w400 : FontWeight.w600,
                          color: state == _State.todo
                              ? AppColors.textMuted
                              : state == _State.failed
                                  ? AppColors.statusError
                                  : AppColors.textPrimary)),
                  if (at != null)
                    Text(formatDateTime(at),
                        style: AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
                  if (note != null && note.isNotEmpty)
                    Text('Lý do: $note',
                        key: const Key('exchange_end_reason'),
                        style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _State { done, current, failed, todo }
