import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/money.dart';
import '../../../router/app_router.dart';
import '../../../shared/widgets/error_retry_widget.dart';
import '../../../shared/widgets/shimmer_loading_widget.dart';
import '../../orders/widgets/order_widgets.dart';
import '../../payment/providers/payment_providers.dart';
import '../../payment/widgets/payment_actions.dart';
import '../../returns/data/return_models.dart';
import '../../returns/providers/return_providers.dart';
import '../../returns/screens/return_detail_screen.dart' show ReturnPickupView;
import '../data/exchange_models.dart';
import '../data/exchange_repository.dart';
import '../providers/exchange_providers.dart';
import '../widgets/exchange_widgets.dart';

class ExchangeDetailScreen extends ConsumerStatefulWidget {
  const ExchangeDetailScreen({super.key, required this.exchangeId});

  final String exchangeId;

  @override
  ConsumerState<ExchangeDetailScreen> createState() => _ExchangeDetailScreenState();
}

class _ExchangeDetailScreenState extends ConsumerState<ExchangeDetailScreen> {
  bool _cancelling = false;

  Future<void> _refresh() async {
    ref.invalidate(exchangeDetailProvider(widget.exchangeId));
    ref.invalidate(myExchangesProvider);
    await ref
        .read(exchangeDetailProvider(widget.exchangeId).future)
        .then((_) {}, onError: (_) {});
  }

  Future<void> _cancel(ExchangeDetail d) async {
    final reason = await showDialog<String>(
      barrierDismissible: false,
      context: context,
      builder: (_) => _CancelDialog(number: d.returnDetail.returnNumber),
    );
    if (reason == null || !mounted) return;
    setState(() => _cancelling = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(exchangeRepositoryProvider).cancel(d.id, reason);
      if (!mounted) return;
      await _refresh();
      ref
        ..invalidate(exchangeableProvider(d.orderId))
        ..invalidate(returnableProvider(d.orderId));
      messenger.showSnackBar(const SnackBar(content: Text('Đã huỷ yêu cầu đổi hàng.')));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      await _refresh();
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  /// Đổi tại nhà, hàng mới đắt hơn: trả phần chênh lệch của đơn thay thế qua payOS, như một đơn mua online.
  Future<void> _payDifference(ExchangeDetail d) async {
    final orderId = d.replacementOrder?.orderId;
    if (orderId == null) return;
    await openPayosPayment(
      router: GoRouter.of(context),
      messenger: ScaffoldMessenger.of(context),
      start: () => ref.read(paymentLauncherProvider).startOrderPayment(orderId),
    );
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(exchangeDetailProvider(widget.exchangeId));
    final d = detail.valueOrNull;

    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(
        leading: BackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go(AppRoutes.exchangeList),
        ),
        title: const Text('Chi tiết đổi hàng'),
      ),
      body: detail.when(
        skipLoadingOnRefresh: true,
        loading: () => ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: const [
            ShimmerLoadingWidget(height: 110, borderRadius: 18),
            SizedBox(height: 12),
            ShimmerLoadingWidget(height: 200, borderRadius: 18),
            SizedBox(height: 12),
            ShimmerLoadingWidget(height: 120, borderRadius: 18),
          ],
        ),
        error: (e, _) => ErrorRetryWidget(
            error: e,
            onRetry: () => ref.invalidate(exchangeDetailProvider(widget.exchangeId))),
        data: (x) => RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              _Header(detail: x),
              // One trip: only while the exchange waits for the money (a refused or expired one has nothing to pay).
              if (x.remainingToPay > 0 && (!x.oneTrip || x.status == ExchangeStatus.approved)) ...[
                const SizedBox(height: 12),
                _PayDifferenceCard(
                  amount: x.remainingToPay,
                  dueAt: x.oneTrip ? x.settlement?.paymentDueAt : null,
                  onPay: () => _payDifference(x),
                ),
              ],
              if (x.settlement case final one? when one.doorDecidedByName != null) ...[
                const SizedBox(height: 12),
                _DoorResult(settlement: one, done: x.status == ExchangeStatus.completed),
              ],
              if (x.atHome && !x.oneTrip && ReturnPickupView.shows(x.returnDetail)) ...[
                const SizedBox(height: 12),
                SectionCard(
                  icon: Icons.local_shipping_outlined,
                  title: 'Cửa hàng đến lấy hàng đổi',
                  child: ReturnPickupView(detail: x.returnDetail),
                ),
              ],
              if (x.atHome) ...[
                const SizedBox(height: 12),
                _RefundSection(detail: x),
              ],
              const SizedBox(height: 12),
              SectionCard(
                icon: Icons.timeline,
                title: 'Tiến trình',
                child: ExchangeTimeline(detail: x),
              ),
              const SizedBox(height: 12),
              _ReturnedSection(detail: x),
              const SizedBox(height: 12),
              _ReplacementSection(detail: x),
              // Yêu cầu bị từ chối/huỷ thì không có tiền: ẩn mục để khỏi gây hiểu nhầm.
              if (!ExchangeStatus.isFailed(x.status)) ...[
                const SizedBox(height: 12),
                _MoneySection(detail: x),
              ],
              const SizedBox(height: 12),
              SectionCard(
                icon: Icons.notes,
                title: 'Lý do đổi hàng',
                child: Text(x.reason,
                    key: const Key('exchange_reason'), style: AppTextStyles.bodySmall),
              ),
              if (x.returnDetail.evidenceImageUrl != null) ...[
                const SizedBox(height: 12),
                SectionCard(icon: Icons.photo_outlined, title: 'Ảnh tình trạng hàng đổi',
                  child: Image.network(x.returnDetail.evidenceImageUrl!, height: 180, fit: BoxFit.contain,
                    errorBuilder: (context, error, stack) => const Text('Không tải được ảnh. Vui lòng thử lại.'))),
              ],
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
      bottomNavigationBar: d != null && d.canCancel
          ? Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 20,
                      offset: const Offset(0, -6)),
                ],
              ),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    key: const Key('exchange_cancel'),
                    onPressed: _cancelling ? null : () => _cancel(d),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.statusError,
                      side: const BorderSide(color: AppColors.statusError),
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: _cancelling
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Huỷ yêu cầu đổi hàng'),
                  ),
                ),
              ),
            )
          : null,
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.detail});

  final ExchangeDetail detail;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = ExchangeStatus.colors(detail.status);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
              detail.atHome
                  ? '${detail.returnDetail.returnNumber} · ${ExchangeMethod.label(detail.method)}'
                  : detail.returnDetail.returnNumber,
              key: const Key('exchange_number'),
              style: AppTextStyles.caption.copyWith(color: fg, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(detail.progressLabel,
              key: const Key('exchange_status'),
              style: AppTextStyles.h3.copyWith(color: fg)),
          const SizedBox(height: 6),
          Text(detail.progressHint,
              style: AppTextStyles.bodySmall.copyWith(color: fg)),
          const SizedBox(height: 8),
          InkWell(
            key: const Key('exchange_open_order'),
            onTap: () => context.push('/orders/${detail.orderId}'),
            child: Text('Đơn hàng ${detail.orderNumber} ›',
                style: AppTextStyles.bodySmall.copyWith(color: fg, fontWeight: FontWeight.w700)),
          ),
          if (detail.replacementOrderId != null) ...[
            const SizedBox(height: 4),
            InkWell(
              key: const Key('exchange_open_replacement_order'),
              onTap: () => context.push('/orders/${detail.replacementOrderId}'),
              child: Text(
                  detail.replacementOrderNumber == null
                      ? 'Đơn hàng mới ›'
                      : 'Đơn hàng mới ${detail.replacementOrderNumber} ›',
                  style:
                      AppTextStyles.bodySmall.copyWith(color: fg, fontWeight: FontWeight.w700)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Đổi tại nhà, hàng mới đắt hơn: còn phải trả phần chênh lệch để cửa hàng giao hàng.
class _PayDifferenceCard extends StatelessWidget {
  const _PayDifferenceCard({required this.amount, required this.onPay, this.dueAt});

  final double amount;
  final VoidCallback onPay;

  /// Đổi tại nhà một chuyến: hạn trả, quá hạn yêu cầu tự huỷ.
  final DateTime? dueAt;

  @override
  Widget build(BuildContext context) => Container(
        key: const Key('exchange_pay_card'),
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.statusWarningSurface, borderRadius: BorderRadius.circular(18)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Cần thanh toán chênh lệch', style: AppTextStyles.labelLarge),
            const SizedBox(height: 4),
            Text(formatVnd(amount),
                key: const Key('exchange_pay_amount'),
                style: AppTextStyles.h3.copyWith(color: AppColors.statusWarning)),
            const SizedBox(height: 4),
            Text(
                dueAt == null
                    ? 'Thanh toán qua payOS. Sau khi nhận tiền, cửa hàng xác nhận và giao hàng mới tới bạn.'
                    : 'Thanh toán qua payOS trước ${formatDateTime(dueAt!)}. Sau khi nhận tiền, cửa hàng giao hàng mới và '
                        'nhận hàng cũ trong cùng một chuyến. Quá hạn, yêu cầu đổi tự huỷ.',
                key: const Key('exchange_pay_hint'),
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                key: const Key('exchange_pay_difference'),
                onPressed: onPay,
                style: ElevatedButton.styleFrom(minimumSize: const Size(0, 50)),
                icon: const Icon(Icons.qr_code_2),
                label: const Text('Thanh toán chênh lệch'),
              ),
            ),
          ],
        ),
      );
}

/// Đổi tại nhà một chuyến: ai của cửa hàng đã kiểm tra hàng cũ qua video, và vì sao không đổi được (nếu có).
class _DoorResult extends StatelessWidget {
  const _DoorResult({required this.settlement, required this.done});

  final ExchangeSettlement settlement;
  final bool done;

  @override
  Widget build(BuildContext context) => SectionCard(
        icon: done ? Icons.verified_outlined : Icons.report_gmailerrorred_outlined,
        title: done ? 'Đã đổi tại nhà' : 'Không đổi được khi giao',
        child: Column(
          key: const Key('exchange_door_result'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Người kiểm tra hàng cũ: ${settlement.doorDecidedByName}', style: AppTextStyles.bodyMedium),
            if (!done && settlement.doorFailureReason != null)
              Text('Lý do: ${settlement.doorFailureReason}',
                  key: const Key('exchange_door_reason'),
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusError)),
          ],
        ),
      );
}

/// Đổi tại nhà: nếu cửa hàng phải hoàn tiền thì nhận thế nào (số tài khoản che bớt).
class _RefundSection extends StatelessWidget {
  const _RefundSection({required this.detail});

  final ExchangeDetail detail;

  @override
  Widget build(BuildContext context) {
    final bank = detail.refundBank;
    final cash = detail.returnDetail.refunds
        .where((r) => r.method == 'CASH' && r.status == 'PENDING')
        .firstOrNull;
    final one = detail.settlement;
    return SectionCard(
      icon: Icons.payments_outlined,
      title: 'Nhận tiền hoàn chênh lệch',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (one != null && one.oneTrip && one.originalSettlement == ExchangeOriginal.credit)
            Text('Đơn mua ghi nợ: tiền chênh lệch được cộng vào hoặc trừ bớt nợ của bạn.',
                key: const Key('exchange_refund_credit'),
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
          if (one != null && one.transferDue > 0)
            Text('Cửa hàng sẽ chuyển khoản ${formatVnd(one.transferDue)} cho bạn và gửi ảnh chuyển khoản.',
                key: const Key('exchange_transfer_due'),
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
          if (one != null && one.cashAtDoor > 0 && detail.status != ExchangeStatus.completed)
            Text('Khi đổi xong, nhân viên giao hàng đưa bạn ${formatVnd(one.cashAtDoor)} tiền mặt; bạn ký nhận trên máy.',
                key: const Key('exchange_cash_at_door'),
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
          Text(ExchangeRefundMethod.label(detail.refundMethod ?? ExchangeRefundMethod.cashOnDelivery),
              key: const Key('exchange_refund_method'), style: AppTextStyles.bodyMedium),
          if (bank != null)
            Text('${bank.bankName} · ${bank.maskedAccount} · ${bank.accountHolder}',
                key: const Key('exchange_refund_bank'),
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
          if (cash != null)
            Text('Nhân viên giao hàng sẽ đưa bạn ${formatVnd(cash.amount)} khi giao hàng mới; bạn ký nhận trên máy.',
                key: const Key('exchange_refund_cash_pending'),
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
          if (cash == null)
            Text('Chỉ dùng khi hàng mới rẻ hơn hàng đổi lại.',
                style: AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
        ],
      ),
    );
  }
}

/// Hàng mang đi đổi: số lượng theo phiếu trả, tên theo đơn gốc, kết quả kiểm tra của cửa hàng.
class _ReturnedSection extends StatelessWidget {
  const _ReturnedSection({required this.detail});

  final ExchangeDetail detail;

  @override
  Widget build(BuildContext context) {
    final items = detail.returnDetail.items;
    return SectionCard(
      icon: Icons.assignment_return_outlined,
      title: 'Hàng đổi lại',
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(height: 20, color: AppColors.borderSubtle),
            _ReturnedRow(item: items[i], names: detail.originalItems[items[i].orderItemId]),
          ],
        ],
      ),
    );
  }
}

class _ReturnedRow extends StatelessWidget {
  const _ReturnedRow({required this.item, required this.names});

  final ReturnItem item;
  final ({String productName, String packagingName})? names;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(names?.productName ?? 'Sản phẩm',
                  style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: 8),
            Text(formatVnd(item.value),
                style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 2),
        Text(
            'Số lượng: ${formatReturnQty(item.baseQuantity, item.conversion, names?.packagingName)}',
            key: Key('exchange_returned_qty_${item.id}'),
            style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
        if (item.inspected) ...[
          const SizedBox(height: 4),
          if (item.refused)
            Text('Không được nhận đổi — không giảm nợ/hoàn tiền.',
                style: AppTextStyles.caption.copyWith(color: AppColors.statusError)),
          Text('Kết quả kiểm tra: ${conditionLabel(item.condition)}',
              key: Key('exchange_condition_${item.id}'),
              style: AppTextStyles.caption
                  .copyWith(color: AppColors.primaryDark, fontWeight: FontWeight.w600)),
          if (item.inspectionNote != null && item.inspectionNote!.isNotEmpty)
            Text('"${item.inspectionNote}"',
                style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
        ],
      ],
    );
  }
}

class _ReplacementSection extends StatelessWidget {
  const _ReplacementSection({required this.detail});

  final ExchangeDetail detail;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      icon: Icons.inventory_2_outlined,
      title: 'Hàng nhận',
      child: Column(
        children: [
          for (final r in detail.replacements)
            Padding(
              key: Key('exchange_replacement_${r.id}'),
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.productName,
                            style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w600)),
                        Text('${r.quantity} × ${r.packagingName} · ${formatVnd(r.unitPrice)}',
                            style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(formatVnd(r.lineTotal),
                      style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _MoneySection extends StatelessWidget {
  const _MoneySection({required this.detail});

  final ExchangeDetail detail;

  @override
  Widget build(BuildContext context) {
    final r = detail.returnDetail;
    final diff = detail.difference;
    return SectionCard(
      icon: Icons.payments_outlined,
      title: 'Tiền chênh lệch',
      child: Column(
        children: [
          InfoRow('Giá trị hàng đổi lại', formatVnd(r.totalReturnAmount),
              valueKey: const Key('exchange_return_total')),
          if (r.totalDebtAdjustment > 0)
            InfoRow('Trừ vào công nợ', formatVnd(r.totalDebtAdjustment),
                valueKey: const Key('exchange_debt')),
          InfoRow('Giá trị hàng nhận', formatVnd(detail.replacementAmount),
              valueKey: const Key('exchange_replacement_total')),
          InfoRow(
            detail.counterOutstanding != null
                ? 'Chênh lệch ban đầu'
                : diff == null
                    ? 'Tiền chênh lệch'
                    : differenceText(diff, onCredit: detail.onCredit),
            diff == null ? 'Chờ kiểm tra hàng' : formatVnd(diff.abs()),
            bold: true,
            valueKey: const Key('exchange_difference'),
          ),
          if ((detail.counterOutstanding ?? 0) > 0)
            InfoRow(
              (diff ?? 0) > 0 ? 'Còn phải trả' : 'Chờ hoàn tiền',
              formatVnd(detail.counterOutstanding!),
              bold: true,
            ),
          if (detail.status != ExchangeStatus.completed)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Tiền chênh lệch chính thức được tính sau khi cửa hàng kiểm tra hàng đổi lại. '
                'Giá trị hàng thu hồi được dùng để bù vào hàng mới trước.',
                style: AppTextStyles.caption.copyWith(color: AppColors.textMuted),
              ),
            ),
        ],
      ),
    );
  }
}

/// Hỏi lý do huỷ. Controller thuộc về dialog để không bị dispose sớm.
class _CancelDialog extends StatefulWidget {
  const _CancelDialog({required this.number});

  final String number;

  @override
  State<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<_CancelDialog> {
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
      title: const Text('Huỷ yêu cầu đổi hàng'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Bạn muốn huỷ yêu cầu ${widget.number}?',
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          TextField(
            key: const Key('exchange_cancel_reason'),
            controller: _controller,
            maxLines: 3,
            maxLength: ExchangeRepository.maxTextLength,
            decoration: InputDecoration(
              hintText: 'Lý do huỷ',
              counterText: '',
              errorMaxLines: 2,
              errorText: _showError ? 'Vui lòng nhập lý do huỷ' : null,
            ),
            onChanged: (_) {
              if (_showError) setState(() => _showError = false);
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const Key('exchange_cancel_close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Không huỷ'),
        ),
        ElevatedButton(
          key: const Key('exchange_cancel_submit'),
          onPressed: _submit,
          style: ElevatedButton.styleFrom(minimumSize: const Size(100, 44)),
          child: const Text('Huỷ yêu cầu'),
        ),
      ],
    );
  }
}
