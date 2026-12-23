import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/money.dart';
import '../../../shared/widgets/error_retry_widget.dart';
import '../../../shared/widgets/shimmer_loading_widget.dart';
import '../../orders/data/order_models.dart';
import '../../orders/providers/order_providers.dart';
import '../../orders/widgets/order_widgets.dart';
import '../data/debt_models.dart';
import '../data/debt_repository.dart';
import '../providers/debt_providers.dart';
import '../widgets/debt_widgets.dart';

class DebtDetailScreen extends ConsumerStatefulWidget {
  const DebtDetailScreen({super.key, required this.debtId});

  final String debtId;

  @override
  ConsumerState<DebtDetailScreen> createState() => _DebtDetailScreenState();
}

class _DebtDetailScreenState extends ConsumerState<DebtDetailScreen> {
  bool _disputing = false;

  Future<void> _dispute() async {
    final reason = await showDialog<String>(
      barrierDismissible: false,
      context: context,
      builder: (_) => const _DisputeDialog(),
    );
    if (reason == null || !mounted) return;
    setState(() => _disputing = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(debtRepositoryProvider).dispute(widget.debtId, reason);
      if (!mounted) return;
      ref.invalidate(debtEntryProvider(widget.debtId));
      invalidateDebt(ref);
      messenger.showSnackBar(const SnackBar(
          content: Text('Đã gửi khiếu nại. Cửa hàng sẽ xem xét và phản hồi.')));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _disputing = false);
    }
  }

  bool _requesting = false;

  Future<void> _requestExtension() async {
    final d = ref.read(debtEntryProvider(widget.debtId)).valueOrNull;
    if (d == null) return;
    final input = await showModalBottomSheet<({String reason, String note})>(
      context: context,
      // Phủ cả thanh điều hướng dưới, để không lỡ tay chuyển tab khi đang viết.
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ExtensionSheet(entry: d),
    );
    if (input == null || !mounted) return;
    setState(() => _requesting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(debtRepositoryProvider)
          .requestExtension(widget.debtId, input.reason, input.note);
      if (!mounted) return;
      ref.invalidate(debtExtensionProvider(widget.debtId));
      messenger.showSnackBar(const SnackBar(
          content: Text('Đã gửi yêu cầu gia hạn. Cửa hàng sẽ xem xét và báo lại cho bạn.')));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      // Có thể cửa hàng vừa đổi trạng thái: tải lại để nút hiện đúng.
      if (mounted) ref.invalidate(debtExtensionProvider(widget.debtId));
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(debtSyncProvider);
    final entry = ref.watch(debtEntryProvider(widget.debtId));

    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(
        title: const Text('Chi tiết công nợ'),
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: entry.when(
        loading: () => const _DetailSkeleton(),
        error: (e, _) => ErrorRetryWidget(
            error: e, onRetry: () => ref.invalidate(debtEntryProvider(widget.debtId))),
        data: (d) => _content(d),
      ),
    );
  }

  Widget _content(DebtEntryDetail d) {
    final overdue = d.isOverdue && !d.isClosed;
    final (statusFg, statusBg) = overdue
        ? (AppColors.debtOverdue, AppColors.statusErrorSurface)
        : DebtStatus.colors(d.status);

    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              // Cả lời xin gia hạn: cửa hàng có thể vừa đồng ý hoặc từ chối.
              ref
                ..invalidate(debtEntryProvider(widget.debtId))
                ..invalidate(debtExtensionProvider(widget.debtId));
              await Future.wait<Object?>([
                ref.read(debtEntryProvider(widget.debtId).future).catchError((_) => d),
                ref
                    .read(debtExtensionProvider(widget.debtId).future)
                    .then<Object?>((r) => r, onError: (_) => null),
              ]);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  key: const Key('debt_status_banner'),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: const BoxDecoration(
                            color: Colors.white, shape: BoxShape.circle),
                        child: Icon(
                          d.isClosed
                              ? Icons.check_circle_rounded
                              : (overdue ||
                                      d.status == DebtStatus.disputed ||
                                      d.status == DebtStatus.open)
                                  ? Icons.warning_amber_rounded
                                  : Icons.timelapse_rounded,
                          color: statusFg,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Trạng thái',
                                style: AppTextStyles.caption.copyWith(color: statusFg)),
                            Text(
                              overdue
                                  ? '${DebtStatus.label(d.status)} · quá hạn ${d.overdueDays} ngày'
                                  : DebtStatus.label(d.status),
                              style: AppTextStyles.labelLarge
                                  .copyWith(color: statusFg, fontSize: 16),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.black.withValues(alpha: 0.045),
                          blurRadius: 14,
                          offset: const Offset(0, 4)),
                    ],
                  ),
                  child: Column(
                    children: [
                      Text(d.isClosed ? 'Giá trị khoản nợ' : 'Còn phải trả',
                          style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textMuted, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          formatVnd(d.isClosed ? d.chargedAmount : d.outstandingAmount),
                          key: const Key('debt_amount'),
                          style: AppTextStyles.h1.copyWith(
                              color: d.isClosed ? AppColors.textPrimary : AppColors.statusError),
                        ),
                      ),
                      if (!d.isClosed && d.totalPaid > 0 && d.chargedAmount > 0) ...[
                        const SizedBox(height: 14),
                        DebtProgressBar(
                          key: const Key('debt_progress'),
                          value: d.totalPaid / d.chargedAmount,
                          color: AppColors.statusSuccess,
                        ),
                      ],
                      const SizedBox(height: 16),
                      const Divider(height: 1, color: AppColors.borderSubtle),
                      const SizedBox(height: 12),
                      InfoRow('Mã khoản nợ', d.entryNumber),
                      if (d.orderNumber != null) InfoRow('Đơn hàng', d.orderNumber!),
                      if (d.interest.planLabel != null)
                        InfoRow(
                            'Cách trả',
                            [d.interest.planLabel, d.interest.installmentText]
                                .whereType<String>()
                                .join(' · '),
                            key: const Key('debt_plan')),
                      InfoRow('Nguồn', DebtEntryDetail.sourceLabel(d.sourceType)),
                      InfoRow('Ngày lập', formatDate(d.createdAt)),
                      InfoRow('Hạn thanh toán', formatDate(d.dueDate),
                          valueColor: overdue ? AppColors.statusError : null,
                          bold: overdue),
                      InfoRow(d.interest.planType == null ? 'Giá trị ghi nợ' : 'Tiền hàng',
                          formatVnd(d.originalAmount)),
                      if (d.interest.interestAmount > 0)
                        InfoRow('Lãi trong kỳ', formatVnd(d.interest.interestAmount),
                            key: const Key('debt_interest')),
                      if (d.interest.overdueInterestAmount > 0)
                        InfoRow('Lãi trả trễ', formatVnd(d.interest.overdueInterestAmount),
                            key: const Key('debt_overdue_interest'),
                            valueColor: AppColors.statusError),
                      InfoRow('Đã trả', formatVnd(d.totalPaid),
                          valueColor: d.totalPaid > 0 ? AppColors.statusSuccess : null),
                      if (d.reduced > 0)
                        InfoRow('Đã giảm (trả hàng, giảm nợ, xóa nợ)', formatVnd(d.reduced),
                            key: const Key('debt_reduced')),
                      InfoRow('Còn nợ', formatVnd(d.outstandingAmount)),
                      if (!d.isClosed && d.interest.upcomingInterest > 0) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Đến hạn bạn trả ${formatVnd(d.outstandingAmount + d.interest.upcomingInterest)}, gồm ${formatVnd(d.interest.upcomingInterest)} lãi chưa tới ngày tính. Trả hết trước ngày tính lãi thì không mất phần lãi này.',
                          key: const Key('debt_upcoming'),
                          style: AppTextStyles.bodySmall
                              .copyWith(color: AppColors.textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
                if (d.orderId != null) _DebtBreakdown(entry: d),
                if (d.orderLines.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  SectionCard(
                    icon: Icons.inventory_2_outlined,
                    title: 'Vật tư của đơn hàng',
                    child: Column(
                      children: [
                        for (final l in d.orderLines)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(l.productName,
                                          style: AppTextStyles.bodySmall
                                              .copyWith(fontWeight: FontWeight.w500)),
                                      Text('${l.packagingName} × ${l.quantity}',
                                          style: AppTextStyles.caption
                                              .copyWith(color: AppColors.textMuted)),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(formatVnd(l.lineTotal),
                                    style: AppTextStyles.bodySmall
                                        .copyWith(fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                if (d.transactions.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  SectionCard(
                    icon: Icons.swap_vert,
                    title: 'Biến động công nợ',
                    child: Column(
                      children: [for (final t in d.transactions) _TransactionRow(t)],
                    ),
                  ),
                ],
                if (d.actions.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  SectionCard(
                    icon: Icons.forum_outlined,
                    title: 'Khiếu nại và xử lý',
                    child: Column(
                      children: [for (final a in d.actions) _ActionRow(a)],
                    ),
                  ),
                ],
                if (d.status == DebtStatus.disputed) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const Key('debt_disputed_note'),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.statusWarningSurface,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.info_outline_rounded,
                            size: 20, color: AppColors.statusWarning),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Khoản nợ đang chờ cửa hàng xem xét. Trong lúc chờ, khoản nợ vẫn còn hiệu lực và vẫn có thể thanh toán.',
                            style: AppTextStyles.bodySmall
                                .copyWith(color: AppColors.statusWarning),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (!d.isClosed && d.outstandingAmount > 0 && d.interest.canExtend) ...[
                  const SizedBox(height: 16),
                  _ExtensionSection(
                    entry: d,
                    requesting: _requesting,
                    onRequest: _requestExtension,
                  ),
                ],
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
        if (!d.isClosed)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 20,
                    offset: const Offset(0, -6))
              ],
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  if (d.canDispute) ...[
                    Expanded(
                      flex: 2,
                      child: OutlinedButton(
                        key: const Key('debt_dispute'),
                        onPressed: _disputing ? null : _dispute,
                        style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8)),
                        child: _disputing
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2))
                            : const FittedBox(child: Text('Khiếu nại')),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    flex: 3,
                    child: ElevatedButton.icon(
                      key: const Key('debt_pay'),
                      // Trả đúng khoản này (chế độ chọn khoản), không trừ sang khoản khác.
                      onPressed: () => context.push('/debt/repay?entry=${d.id}'),
                      icon: const Icon(Icons.payments_outlined, size: 20),
                      label: const FittedBox(child: Text('Trả nợ')),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _TransactionRow extends StatelessWidget {
  const _TransactionRow(this.t);

  final DebtTransaction t;

  @override
  Widget build(BuildContext context) {
    final up = t.amountDelta > 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: up ? AppColors.statusErrorSurface : AppColors.statusSuccessSurface,
              shape: BoxShape.circle,
            ),
            child: Icon(up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                size: 18, color: up ? AppColors.statusError : AppColors.statusSuccess),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(DebtTransaction.label(t.type),
                    style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w500)),
                Text(formatDateTime(t.occurredAt),
                    style: AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
                if (t.note != null && t.note!.isNotEmpty)
                  Text(t.note!,
                      style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text('${up ? '+' : '−'}${formatVnd(t.amountDelta.abs())}',
              style: AppTextStyles.bodySmall.copyWith(
                  fontWeight: FontWeight.w700,
                  color: up ? AppColors.statusError : AppColors.statusSuccess)),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow(this.a);

  final DebtAction a;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(DebtAction.label(a.type),
              style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w600)),
          if ((a.type == 'CHANGE_DUE_DATE' || a.type == 'ROLLOVER') && a.newDueDate != null)
            Text('Hạn mới: ${formatDate(a.newDueDate!)}', style: AppTextStyles.caption),
          if (a.reason.isNotEmpty)
            Text('"${a.reason}"',
                style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
          Text(formatDateTime(a.createdAt),
              style: AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
        ],
      ),
    );
  }
}

/// Hỏi lý do khiếu nại. Controller thuộc về dialog để không bị dispose sớm.
class _DisputeDialog extends StatefulWidget {
  const _DisputeDialog();

  @override
  State<_DisputeDialog> createState() => _DisputeDialogState();
}

class _DisputeDialogState extends State<_DisputeDialog> {
  final _controller = TextEditingController();
  bool _showError = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _showError = true);
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Khiếu nại khoản nợ'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Cho cửa hàng biết khoản nợ này sai ở đâu. Khiếu nại không làm thay đổi số tiền cho đến khi cửa hàng xử lý.',
            style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('dispute_reason'),
            controller: _controller,
            maxLines: 4,
            maxLength: DebtRepository.maxReasonLength,
            decoration: InputDecoration(
              hintText: 'Ví dụ: Tôi chưa nhận đủ hàng',
              counterText: '',
              errorMaxLines: 2,
              errorText: _showError ? 'Vui lòng nhập lý do khiếu nại' : null,
            ),
            onChanged: (_) {
              if (_showError) setState(() => _showError = false);
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const Key('dispute_cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Đóng'),
        ),
        ElevatedButton(
          key: const Key('dispute_submit'),
          onPressed: _submit,
          style: ElevatedButton.styleFrom(minimumSize: const Size(100, 44)),
          child: const Text('Gửi khiếu nại'),
        ),
      ],
    );
  }
}

/// Xin gia hạn: trạng thái lời xin gần nhất và nút xin (khi được phép).
class _ExtensionSection extends ConsumerWidget {
  const _ExtensionSection({
    required this.entry,
    required this.requesting,
    required this.onRequest,
  });

  final DebtEntryDetail entry;
  final bool requesting;
  final VoidCallback onRequest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ext = ref.watch(debtExtensionProvider(entry.id));
    final latest = ext.valueOrNull;
    final disputed = entry.status == DebtStatus.disputed;
    // Chỉ cho xin khi đã biết chắc chưa có lời xin nào đang chờ.
    final canRequest = ext.hasValue && !disputed && !(latest?.isPending ?? false);

    final children = <Widget>[];
    if (latest != null && latest.isPending) {
      children.add(_note(
        key: const Key('extension_pending'),
        icon: Icons.hourglass_top_rounded,
        color: const Color(0xFF1565C0),
        background: const Color(0xFFE3F2FD),
        text:
            'Bạn đã xin gia hạn ngày ${formatDate(latest.requestedAt)} (${ExtensionReason.label(latest.reasonCode)}). Cửa hàng đang xem xét; trong lúc chờ, hạn trả cũ vẫn giữ nguyên.',
      ));
    } else if (latest != null && latest.isRejected) {
      final why = latest.decisionNote?.trim() ?? '';
      children.add(_note(
        key: const Key('extension_rejected'),
        icon: Icons.info_outline_rounded,
        color: AppColors.statusWarning,
        background: AppColors.statusWarningSurface,
        text: 'Cửa hàng chưa đồng ý gia hạn lần xin ngày ${formatDate(latest.requestedAt)}.'
            '${why.isNotEmpty ? ' Lý do: $why' : ''}',
      ));
    } else if (latest != null && latest.status == DebtExtensionRequest.approved) {
      children.add(_note(
        key: const Key('extension_approved'),
        icon: Icons.check_circle_outline_rounded,
        color: AppColors.statusSuccess,
        background: AppColors.statusSuccessSurface,
        text:
            'Cửa hàng đã đồng ý gia hạn${latest.decidedAt != null ? ' ngày ${formatDate(latest.decidedAt!)}' : ''}. Hạn trả mới: ${formatDate(entry.dueDate)}.',
      ));
    }
    if (disputed) {
      children.add(Text(
        'Khoản nợ đang khiếu nại nên chưa xin gia hạn được. Chờ cửa hàng xử lý khiếu nại trước.',
        key: const Key('extension_blocked_dispute'),
        style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
      ));
    } else if (latest == null || !latest.isPending) {
      children.add(Text(
        'Gặp khó khăn chưa trả kịp (mất mùa, thiên tai...)? Bạn có thể xin cửa hàng dời hạn trả. Cửa hàng sẽ xem và báo lại.',
        style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
      ));
    }
    if (canRequest) {
      children.add(Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          key: const Key('debt_request_extension'),
          onPressed: requesting ? null : onRequest,
          icon: requesting
              ? const SizedBox(
                  width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.event_repeat_rounded, size: 20),
          label: Text(latest?.isRejected ?? false ? 'Xin gia hạn lại' : 'Xin gia hạn'),
        ),
      ));
    }

    return SectionCard(
      icon: Icons.event_repeat_rounded,
      title: 'Gia hạn khoản nợ',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            children[i],
          ],
        ],
      ),
    );
  }

  Widget _note({
    required Key key,
    required IconData icon,
    required Color color,
    required Color background,
    required String text,
  }) =>
      Container(
        key: key,
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(12)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text, style: AppTextStyles.bodySmall.copyWith(color: color)),
            ),
          ],
        ),
      );
}

/// Hỏi lý do xin gia hạn. Trả về (mã lý do, mô tả) hoặc null nếu đóng.
class _ExtensionSheet extends StatefulWidget {
  const _ExtensionSheet({required this.entry});

  final DebtEntryDetail entry;

  @override
  State<_ExtensionSheet> createState() => _ExtensionSheetState();
}

class _ExtensionSheetState extends State<_ExtensionSheet> {
  final _note = TextEditingController();
  String? _reason;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    final note = _note.text.trim();
    if (_reason == null) {
      setState(() => _error = 'Vui lòng chọn lý do xin gia hạn.');
      return;
    }
    if (note.length < DebtRepository.minExtensionNote) {
      setState(() => _error =
          'Vui lòng mô tả rõ hơn một chút (ít nhất ${DebtRepository.minExtensionNote} ký tự) để cửa hàng xem xét.');
      return;
    }
    Navigator.of(context).pop((reason: _reason!, note: note));
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.entry;
    return Padding(
      // Chừa bàn phím và cả thanh điều hướng của máy, để không che nút Gửi yêu cầu.
      padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 +
              MediaQuery.viewInsetsOf(context).bottom +
              MediaQuery.paddingOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Xin gia hạn khoản nợ', style: AppTextStyles.h3),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(d.orderNumber ?? d.entryNumber,
                            style: AppTextStyles.bodySmall
                                .copyWith(fontWeight: FontWeight.w600)),
                      ),
                      Text(formatVnd(d.outstandingAmount),
                          style: AppTextStyles.bodySmall
                              .copyWith(fontWeight: FontWeight.w700)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text('Hạn trả hiện tại: ${formatDate(d.dueDate)}',
                      style: AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text('Lý do', style: AppTextStyles.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final code in ExtensionReason.codes)
                  ChoiceChip(
                    key: Key('extension_reason_$code'),
                    label: Text(ExtensionReason.label(code)),
                    selected: _reason == code,
                    onSelected: (_) => setState(() {
                      _reason = code;
                      _error = null;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('extension_note'),
              controller: _note,
              maxLines: 4,
              maxLength: DebtRepository.maxExtensionNote,
              decoration: const InputDecoration(
                labelText: 'Mô tả thêm',
                hintText: 'Ví dụ: Lúa bị ngập, xin dời trả sang vụ sau',
                alignLabelWithHint: true,
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            Text(
              'Đây chỉ là lời xin. Cửa hàng sẽ xem và báo lại: đồng ý dời hạn, hoặc nói rõ vì sao chưa được. Trong lúc chờ, hạn trả cũ vẫn giữ nguyên.',
              style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!,
                  key: const Key('extension_error'),
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusError)),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const Key('extension_cancel'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Đóng'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    key: const Key('extension_submit'),
                    onPressed: _submit,
                    child: const Text('Gửi yêu cầu'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Khung chờ của màn chi tiết: biểu ngữ trạng thái, thẻ số tiền, một thẻ nội dung.
class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton();

  @override
  Widget build(BuildContext context) => ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: const [
          ShimmerLoadingWidget(height: 72, borderRadius: 18),
          SizedBox(height: 16),
          ShimmerLoadingWidget(height: 300, borderRadius: 20),
          SizedBox(height: 16),
          ShimmerLoadingWidget(height: 140, borderRadius: 18),
        ],
      );
}

/// Vì sao số ghi nợ khác tổng đơn: giá trị hàng đổi lại (đơn nhận khi đổi hàng) và tiền đã trả khi mua được trừ trước.
/// Chỉ hiện khi có phần được trừ; lỗi tải thì im lặng (phần còn lại của màn vẫn dùng được).
class _DebtBreakdown extends ConsumerWidget {
  const _DebtBreakdown({required this.entry});

  final DebtEntryDetail entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orderId = entry.orderId!;
    final pay = ref.watch(orderPaymentsProvider(orderId)).valueOrNull;
    if (pay == null) return const SizedBox.shrink();
    var debtAmount = entry.originalAmount;
    if (entry.interest.installmentCount > 1) {
      // Trả góp: đơn được ghi thành nhiều khoản, so với tổng đơn thì phải cộng đủ các kỳ.
      final all = ref.watch(orderDebtsProvider(orderId)).valueOrNull;
      if (all == null) return const SizedBox.shrink();
      debtAmount = all.fold(0, (sum, e) => sum + e.originalAmount);
    }
    final paid = [for (final p in pay.payments) if (p.status == PaymentStatus.paid && p.amount > 0) p];
    if (paid.isEmpty || pay.orderTotal <= debtAmount) return const SizedBox.shrink();
    final exchange = paid.any((p) => p.method == PaymentMethod.exchangeCredit);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: SectionCard(
        key: const Key('debt_breakdown'),
        icon: Icons.receipt_long_outlined,
        title: 'Vì sao ghi nợ ${formatVnd(debtAmount)}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InfoRow('Tổng đơn hàng', formatVnd(pay.orderTotal)),
            for (final p in paid)
              InfoRow(
                p.method == PaymentMethod.exchangeCredit
                    ? 'Trừ giá trị hàng bạn đổi lại'
                    : 'Đã trả khi mua (${PaymentMethod.label(p.method)})',
                '−${formatVnd(p.amount)}',
                valueColor: AppColors.statusSuccess,
              ),
            InfoRow('Ghi nợ', formatVnd(debtAmount), bold: true),
            if (exchange) ...[
              const SizedBox(height: 8),
              Text(
                'Đây là hàng bạn nhận khi đổi hàng. Giá trị hàng bạn đổi lại được trừ vào đơn này trước, '
                'phần còn lại được ghi nợ.',
                key: const Key('debt_breakdown_exchange'),
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
