import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/money.dart';
import '../../../shared/widgets/empty_data_widget.dart';
import '../../../shared/widgets/error_retry_widget.dart';
import '../../../shared/widgets/shimmer_loading_widget.dart';
import '../../orders/providers/order_providers.dart';
import '../../returns/data/return_models.dart';
import '../../returns/providers/return_providers.dart';
import '../data/exchange_models.dart';
import '../data/exchange_repository.dart';
import '../providers/exchange_providers.dart';
import '../widgets/replacement_picker_sheet.dart';

/// Chọn hàng đổi lại, hàng muốn nhận và lý do để gửi yêu cầu đổi hàng cho một đơn đã hoàn tất.
class ExchangeRequestScreen extends ConsumerStatefulWidget {
  const ExchangeRequestScreen({super.key, required this.orderId});

  final String orderId;

  @override
  ConsumerState<ExchangeRequestScreen> createState() => _ExchangeRequestScreenState();
}

class _ExchangeRequestScreenState extends ConsumerState<ExchangeRequestScreen> {
  static const maxReplacementQuantity = 999;

  final _reason = TextEditingController();
  final Map<String, int> _units = {};

  /// Hàng muốn nhận, theo thứ tự thêm.
  final List<ReplacementChoice> _replacements = [];
  bool _submitting = false;
  bool _showReasonError = false;
  String? _error;

  /// Lần gửi trước: cùng nội dung thì dùng lại khoá, để bấm gửi lại sau lỗi mạng không tạo yêu cầu thứ hai.
  ({String signature, String key})? _attempt;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  List<ReturnSelection> _selections(Returnable r) => [
        for (final i in r.available)
          if ((_units[i.orderItemId] ?? 0) > 0)
            ReturnSelection(i, _units[i.orderItemId]!, 'OTHER'),
      ];

  Future<void> _addReplacement() async {
    final choice = await showModalBottomSheet<ReplacementChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const ReplacementPickerSheet(maxQuantity: maxReplacementQuantity),
    );
    if (choice == null || !mounted) return;
    setState(() {
      _error = null;
      final at = _replacements.indexWhere((r) => r.key == choice.key);
      if (at < 0) {
        _replacements.add(choice);
      } else {
        final q = _replacements[at].quantity + choice.quantity;
        _replacements[at] = _replacements[at]
            .withQuantity(q > maxReplacementQuantity ? maxReplacementQuantity : q);
      }
    });
  }

  void _setReplacement(int index, int quantity) => setState(() {
        _error = null;
        if (quantity <= 0) {
          _replacements.removeAt(index);
        } else {
          _replacements[index] = _replacements[index].withQuantity(quantity);
        }
      });

  Future<void> _submit(Returnable r) async {
    final picked = _selections(r);
    if (picked.isEmpty || _replacements.isEmpty) return;
    final reason = _reason.text.trim();
    if (reason.isEmpty) {
      setState(() {
        _showReasonError = true;
        _error = null;
      });
      return;
    }
    final lines = <ReturnLineRequest>[];
    for (final s in picked) {
      final part = ReturnLineRequest.allocate(s);
      if (part.isEmpty) {
        setState(() => _error =
            'Số lượng đổi của "${s.item.productName}" không còn khả dụng. Vui lòng tải lại.');
        return;
      }
      lines.addAll(part);
    }
    final replacements = List<ReplacementChoice>.of(_replacements);
    final signature = jsonEncode(ExchangeRepository.body(
      orderId: widget.orderId,
      requestKey: '',
      reason: reason,
      lines: lines,
      replacements: replacements,
    ));
    if (_attempt?.signature != signature) {
      _attempt = (signature: signature, key: newRequestKey());
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final created = await ref.read(exchangeRepositoryProvider).create(
            orderId: widget.orderId,
            requestKey: _attempt!.key,
            reason: reason,
            lines: lines,
            replacements: replacements,
          );
      if (!mounted) return;
      ref
        ..invalidate(exchangeableProvider(widget.orderId))
        ..invalidate(returnableProvider(widget.orderId))
        ..invalidate(myExchangesProvider);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã gửi yêu cầu đổi hàng cho cửa hàng.')));
      context.pushReplacement('/exchanges/${created.id}');
    } catch (error) {
      // Cả lỗi ngoài dự kiến (dữ liệu sai dạng...) cũng phải mở lại nút gửi.
      final e = ApiException.from(error);
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = e.message;
      });
      // Số liệu có thể đã đổi (vừa có yêu cầu khác): tải lại.
      if (e.statusCode == 422) ref.invalidate(exchangeableProvider(widget.orderId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final exchangeable = ref.watch(exchangeableProvider(widget.orderId));

    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(title: const Text('Yêu cầu đổi hàng')),
      body: exchangeable.when(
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
            error: e, onRetry: () => ref.invalidate(exchangeableProvider(widget.orderId))),
        data: (x) => x.blockedReason != null
            ? EmptyDataWidget(
                key: const Key('exc_blocked'),
                message: x.blockedReason!,
                fallbackIcon: Icons.swap_horiz_rounded,
              )
            : _content(x.returnable),
      ),
    );
  }

  Widget _content(Returnable r) {
    final items = r.available;
    if (items.isEmpty) {
      return const EmptyDataWidget(
        message:
            'Đơn hàng này không còn hàng nào có thể đổi.\nHàng đã trả, đang trả hoặc đang đổi được trừ ra.',
        fallbackIcon: Icons.swap_horiz_rounded,
      );
    }
    final names = ref.watch(orderDetailProvider(widget.orderId)).valueOrNull;
    String? packaging(String itemId) {
      for (final l in names?.items ?? const []) {
        if (l.id == itemId) return l.packagingName;
      }
      return null;
    }

    final picked = _selections(r);
    final returnValue = picked.fold<double>(0, (a, s) => a + s.value);
    final replacementValue = _replacements.fold<double>(0, (a, c) => a + c.estimate);
    final difference = replacementValue - returnValue;
    final reasonMissing = _showReasonError && _reason.text.trim().isEmpty;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'Đơn ${r.orderNumber}. Chọn hàng muốn đổi lại và hàng muốn nhận. Sau khi cửa hàng duyệt, '
                  'bạn mang hàng cần đổi đến cửa hàng; cửa hàng kiểm tra rồi giao hàng mới và tính tiền chênh lệch.',
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.primaryDark),
                ),
              ),
              const SizedBox(height: 16),
              const _StepTitle('1. Hàng muốn đổi lại'),
              for (final i in items) ...[
                _ItemCard(
                  item: i,
                  packaging: packaging(i.orderItemId),
                  units: _units[i.orderItemId] ?? 0,
                  enabled: !_submitting,
                  onUnits: (v) => setState(() {
                    _units[i.orderItemId] = v;
                    _error = null;
                  }),
                ),
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 4),
              const _StepTitle('2. Hàng muốn nhận'),
              for (var n = 0; n < _replacements.length; n++) ...[
                _ReplacementCard(
                  choice: _replacements[n],
                  enabled: !_submitting,
                  maxQuantity: maxReplacementQuantity,
                  onQuantity: (q) => _setReplacement(n, q),
                ),
                const SizedBox(height: 12),
              ],
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('exc_add_replacement'),
                  onPressed: _submitting ? null : _addReplacement,
                  icon: const Icon(Icons.add_shopping_cart_outlined),
                  label: Text(_replacements.isEmpty ? 'Chọn sản phẩm muốn nhận' : 'Thêm sản phẩm khác'),
                ),
              ),
              const SizedBox(height: 20),
              const _StepTitle('3. Lý do đổi hàng'),
              TextField(
                key: const Key('exc_reason'),
                controller: _reason,
                enabled: !_submitting,
                maxLines: 3,
                maxLength: ExchangeRepository.maxTextLength,
                onChanged: (_) {
                  if (_showReasonError) setState(() {});
                },
                decoration: InputDecoration(
                  hintText: 'Ví dụ: cần loại phân phù hợp giai đoạn nuôi trái',
                  alignLabelWithHint: true,
                  errorText: reasonMissing ? 'Vui lòng nhập lý do đổi hàng' : null,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Container(
                  key: const Key('exc_error'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.statusErrorSurface,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(_error!,
                      style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusError)),
                ),
              ],
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: AppColors.borderSubtle)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (picked.isNotEmpty && _replacements.isNotEmpty) ...[
                  _TotalRow('Hàng đổi lại (ước tính)', formatVnd(returnValue),
                      valueKey: const Key('exc_return_total')),
                  _TotalRow('Hàng nhận (ước tính)', formatVnd(replacementValue),
                      valueKey: const Key('exc_replacement_total')),
                  _TotalRow(differenceText(difference), formatVnd(difference.abs()),
                      bold: true, valueKey: const Key('exc_difference')),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Cửa hàng chốt giá khi nhận yêu cầu và tính tiền chênh lệch sau khi kiểm tra hàng. '
                      'Nếu đơn còn nợ, giá trị hàng đổi lại được trừ vào công nợ trước.',
                      style: AppTextStyles.caption.copyWith(color: AppColors.textMuted),
                    ),
                  ),
                ] else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      picked.isEmpty
                          ? 'Chọn ít nhất một món muốn đổi lại.'
                          : 'Chọn ít nhất một sản phẩm muốn nhận.',
                      key: const Key('exc_missing'),
                      style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
                    ),
                  ),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    key: const Key('exc_submit'),
                    onPressed: picked.isEmpty || _replacements.isEmpty || _submitting
                        ? null
                        : () => _submit(r),
                    child: _submitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Gửi yêu cầu đổi hàng'),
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

class _StepTitle extends StatelessWidget {
  const _StepTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text, style: AppTextStyles.labelLarge),
      );
}

class _TotalRow extends StatelessWidget {
  const _TotalRow(this.label, this.value, {this.bold = false, this.valueKey});

  final String label;
  final String value;
  final bool bold;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(label,
                  style: AppTextStyles.bodySmall.copyWith(
                      color: bold ? AppColors.textPrimary : AppColors.textSecondary,
                      fontWeight: bold ? FontWeight.w600 : FontWeight.w400)),
            ),
            Text(value,
                key: valueKey,
                style: AppTextStyles.bodyMedium
                    .copyWith(fontWeight: bold ? FontWeight.bold : FontWeight.w600)),
          ],
        ),
      );
}

BoxDecoration _cardDecoration({bool selected = false}) => BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: selected ? Border.all(color: AppColors.primary, width: 1.5) : null,
      boxShadow: [
        BoxShadow(
            color: Colors.black.withValues(alpha: 0.045),
            blurRadius: 14,
            offset: const Offset(0, 4)),
      ],
    );

class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.item,
    required this.packaging,
    required this.units,
    required this.enabled,
    required this.onUnits,
  });

  final ReturnableItem item;
  final String? packaging;
  final int units;
  final bool enabled;
  final ValueChanged<int> onUnits;

  @override
  Widget build(BuildContext context) {
    final id = item.orderItemId;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(selected: units > 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(item.productName,
              style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
            'Đã nhận ${formatReturnQty(item.fulfilled, item.conversion, packaging)} · '
            'còn đổi được ${formatReturnQty(item.returnable, item.conversion, packaging)}',
            style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
          ),
          Text('Đơn giá ${formatVnd(item.unitPrice)}${packaging != null ? ' / $packaging' : ''}',
              style: AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
          const SizedBox(height: 12),
          if (item.onlyFraction)
            Text(
              'Chỉ còn phần lẻ, không đủ một ${packaging ?? 'đơn vị bán'}. Vui lòng liên hệ cửa hàng để đổi.',
              key: Key('exc_fraction_$id'),
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusWarning),
            )
          else
            _Stepper(
              label: 'Số lượng đổi lại',
              value: units,
              max: item.maxUnits,
              enabled: enabled,
              keyPrefix: 'exc_$id',
              onChanged: onUnits,
            ),
        ],
      ),
    );
  }
}

class _ReplacementCard extends StatelessWidget {
  const _ReplacementCard({
    required this.choice,
    required this.enabled,
    required this.maxQuantity,
    required this.onQuantity,
  });

  final ReplacementChoice choice;
  final bool enabled;
  final int maxQuantity;
  final ValueChanged<int> onQuantity;

  @override
  Widget build(BuildContext context) {
    final k = choice.key;
    final price = choice.packaging.price;
    return Container(
      key: Key('exc_rep_$k'),
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(selected: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(choice.productName,
                    style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
              ),
              IconButton(
                key: Key('exc_rep_remove_$k'),
                tooltip: 'Bỏ sản phẩm này',
                visualDensity: VisualDensity.compact,
                onPressed: enabled ? () => onQuantity(0) : null,
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
          Text(
            '${choice.packaging.label}${price != null ? ' · ${formatVnd(price)}' : ''}',
            style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 8),
          _Stepper(
            label: 'Số lượng nhận',
            value: choice.quantity,
            min: 1,
            max: maxQuantity,
            enabled: enabled,
            keyPrefix: 'exc_rep_$k',
            onChanged: onQuantity,
          ),
        ],
      ),
    );
  }
}

/// Nút −/+ cho số lượng nguyên trong khoảng [min]..[max].
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.max,
    required this.enabled,
    required this.keyPrefix,
    required this.onChanged,
    this.min = 0,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final bool enabled;
  final String keyPrefix;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Text(label,
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
          ),
          IconButton.outlined(
            key: Key('${keyPrefix}_minus'),
            tooltip: 'Giảm',
            onPressed: enabled && value > min ? () => onChanged(value - 1) : null,
            icon: const Icon(Icons.remove),
          ),
          SizedBox(
            width: 44,
            child: Text('$value',
                key: Key('${keyPrefix}_qty'),
                textAlign: TextAlign.center,
                style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.bold)),
          ),
          IconButton.outlined(
            key: Key('${keyPrefix}_plus'),
            tooltip: 'Tăng',
            onPressed: enabled && value < max ? () => onChanged(value + 1) : null,
            icon: const Icon(Icons.add),
          ),
        ],
      );
}
