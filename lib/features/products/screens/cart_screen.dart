import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/money.dart';
import '../../../router/app_router.dart';
import '../../../shared/widgets/empty_data_widget.dart';
import '../../../shared/widgets/error_retry_widget.dart';
import '../../../shared/widgets/shimmer_loading_widget.dart';
import '../data/catalog_models.dart';
import '../data/catalog_repository.dart';
import '../providers/catalog_providers.dart';
import '../widgets/product_widgets.dart';

class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> with WidgetsBindingObserver {
  /// Dòng đang gửi lên server: khoá nút của dòng đó để khỏi bấm dồn.
  final Set<String> _busy = {};
  bool _clearing = false;
  bool _checkingStock = false;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Giá có thể đã đổi từ lần xem trước: luôn lấy giỏ mới khi mở màn.
    Future.microtask(() => ref.read(cartProvider.notifier).refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted && (ModalRoute.of(context)?.isCurrent ?? false) && _busy.isEmpty && !_checkingStock) {
      ref.read(cartProvider.notifier).refresh();
    }
  }

  Future<void> _checkout() async {
    if (_checkingStock || _busy.isNotEmpty || _clearing) return;
    setState(() => _checkingStock = true);
    try {
      await ref.read(cartProvider.notifier).refresh();
      if (!mounted) return;
      final latest = ref.read(cartProvider).asData?.value;
      final chosen = latest?.selected(_selected);
      if (chosen == null) { _toast('Chưa kiểm tra được tồn kho. Vui lòng thử lại.'); return; }
      if (!chosen.canCheckout) { _toast('Giỏ có hàng hết hoặc vượt số lượng còn mua được. Vui lòng kiểm tra lại.'); return; }
      context.push(AppRoutes.orderConfirm, extra: chosen.lines.map((l) => l.id).toSet());
    } finally { if (mounted) setState(() => _checkingStock = false); }
  }

  void _toast(String m) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _lineAction(String lineId, Future<void> Function() action) async {
    if (_busy.contains(lineId)) return;
    setState(() => _busy.add(lineId));
    try {
      await action();
    } on ApiException catch (e) {
      if (mounted) _toast(e.message);
    } finally {
      if (mounted) setState(() => _busy.remove(lineId));
    }
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Xoá toàn bộ giỏ hàng'),
        content: const Text('Bạn có chắc muốn xoá tất cả sản phẩm trong giỏ?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Huỷ')),
          TextButton(
            key: const Key('cart_clear_confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Xoá tất cả',
                style: TextStyle(color: AppColors.statusError)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _clearing = true);
    try {
      await ref.read(cartProvider.notifier).clear();
      if (mounted) _toast('Đã xoá toàn bộ giỏ hàng.');
    } on ApiException catch (e) {
      if (mounted) _toast(e.message);
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cartAsync = ref.watch(cartProvider);
    final cart = cartAsync.valueOrNull;
    final notifier = ref.read(cartProvider.notifier);
    final selectedCart = cart?.selected(_selected);

    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Giỏ hàng'),
            if (cart != null && !cart.isEmpty)
              Text('${cart.lines.length} sản phẩm',
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted)),
          ],
        ),
        actions: [
          if (cart != null && !cart.isEmpty)
            TextButton.icon(
              key: const Key('cart_clear'),
              onPressed: (_clearing || _busy.isNotEmpty) ? null : _confirmClear,
              style: TextButton.styleFrom(foregroundColor: AppColors.statusError),
              icon: const Icon(Icons.delete_sweep_outlined, size: 20),
              label: const Text('Xoá tất cả'),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: cartAsync.when(
        skipLoadingOnRefresh: true,
        skipLoadingOnReload: true,
        loading: () => const Padding(
          padding: EdgeInsets.all(16),
          child: ShimmerListWidget(itemCount: 3, itemHeight: 100),
        ),
        error: (e, _) => ErrorRetryWidget(error: e, onRetry: notifier.refresh),
        data: (cart) => cart.isEmpty
            ? EmptyDataWidget(
                message: 'Giỏ hàng của bạn đang trống.',
                fallbackIcon: Icons.shopping_cart_outlined,
                actionText: 'Xem sản phẩm',
                onActionPressed: () => context.go(AppRoutes.products),
              )
            : RefreshIndicator(
                onRefresh: notifier.refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    CheckboxListTile(
                      key: const Key('cart_select_all'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Chọn tất cả'),
                      value: cart.lines.every((l) => _selected.contains(l.id)),
                      onChanged: (_clearing || _busy.isNotEmpty) ? null : (value) => setState(() {
                        _selected.clear();
                        if (value == true) _selected.addAll(cart.lines.map((l) => l.id));
                      }),
                    ),
                    if (selectedCart?.hasUnavailable == true)
                      const _CartWarning(
                        key: Key('cart_unavailable_banner'),
                        text: 'Có sản phẩm không thể đặt mua. Hãy bỏ chọn hoặc xoá các sản phẩm này để tiếp tục.',
                      ),
                    if (selectedCart?.hasStockShortage == true)
                      const _CartWarning(
                        key: Key('cart_stock_banner'),
                        text: 'Cửa hàng không đủ hàng cho một số sản phẩm. Hãy giảm số lượng, bỏ chọn hoặc xoá để tiếp tục.',
                      ),
                    for (final line in cart.lines) ...[
                      _CartLineTile(
                        line: line,
                        selected: _selected.contains(line.id),
                        onSelected: (value) => setState(() {
                          if (value) { _selected.add(line.id); } else { _selected.remove(line.id); }
                        }),
                        busy: _busy.contains(line.id) || _clearing,
                        onQuantity: (q) => _lineAction(
                            line.id, () => notifier.setQuantity(line.id, q)),
                        onRemove: () =>
                            _lineAction(line.id, () => notifier.remove(line.id)),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 1),
                          child: Icon(Icons.info_outline_rounded,
                              size: 16, color: AppColors.textMuted),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Giá được tính theo bảng giá hiện hành mỗi khi bạn xem giỏ. '
                            'Giỏ hàng không giữ hàng; cửa hàng xác nhận còn hàng khi duyệt đơn.',
                            style: AppTextStyles.bodySmall
                                .copyWith(color: AppColors.textMuted, height: 1.5),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
      ),
      bottomNavigationBar: (cart == null || cart.isEmpty)
          ? null
          : _CheckoutBar(cart: selectedCart!, busy: _busy.isNotEmpty || _clearing || _checkingStock || cartAsync.isLoading, onCheckout: _checkout),
    );
  }
}

class _CartLineTile extends StatelessWidget {
  const _CartLineTile({
    required this.line,
    required this.busy,
    required this.selected,
    required this.onSelected,
    required this.onQuantity,
    required this.onRemove,
  });

  final CartLine line;
  final bool selected;
  final ValueChanged<bool> onSelected;
  final bool busy;
  final ValueChanged<int> onQuantity;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final available = line.isAvailable;
    return Container(
      key: Key('cart_line_${line.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: available
            ? null
            : Border.all(color: AppColors.statusWarning.withValues(alpha: 0.6)),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.045),
              blurRadius: 14,
              offset: const Offset(0, 4)),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Checkbox(key: Key('cart_select_${line.id}'), value: selected, onChanged: busy ? null : (v) => onSelected(v == true)),
          Opacity(
            opacity: available ? 1 : 0.5,
            child: SizedBox(
              width: 52,
              height: 52,
              child: ProductImage(
                  url: line.imageUrl,
                  iconSize: 30,
                  borderRadius: BorderRadius.circular(14)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(line.productName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.labelLarge.copyWith(
                              color: available
                                  ? AppColors.textPrimary
                                  : AppColors.textSecondary)),
                    ),
                    const SizedBox(width: 4),
                    // Nút xoá tròn nhỏ, vùng bấm vẫn đủ lớn.
                    SizedBox(
                      width: 36,
                      height: 36,
                      child: IconButton(
                        key: Key('cart_remove_${line.id}'),
                        tooltip: 'Xoá khỏi giỏ',
                        onPressed: busy ? null : onRemove,
                        style: IconButton.styleFrom(
                          backgroundColor: available
                              ? AppColors.surfaceSubtle
                              : AppColors.statusErrorSurface,
                        ),
                        icon: Icon(Icons.delete_outline_rounded,
                            size: 18,
                            color: available
                                ? AppColors.textMuted
                                : AppColors.statusError),
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  available && line.unitPrice != null
                      ? '${line.packagingName} · ${formatVnd(line.unitPrice!)}'
                      : line.packagingName,
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.textMuted),
                ),
                if (!available) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.statusWarningSurface,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(CartUnavailableReason.label(line.unavailableReason),
                        key: Key('cart_reason_${line.id}'),
                        style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.statusWarning,
                            fontWeight: FontWeight.w600)),
                  ),
                ],
                if (line.availableQuantity != null && !line.isShortOfStock) ...[
                  const SizedBox(height: 6),
                  Text('Còn ${line.availableQuantity} ${line.packagingName} có thể mua', key: Key('cart_available_${line.id}'), style: AppTextStyles.bodySmall.copyWith(color: AppColors.primary)),
                ],
                if (line.isShortOfStock) ...[
                  const SizedBox(height: 6),
                  Text(line.stockStatus == 'OUT_OF_STOCK' || line.availableQuantity == 0 ? 'Hết hàng. Vui lòng bỏ sản phẩm này hoặc chờ cửa hàng bổ sung.' : line.stockNote ?? 'Cửa hàng không đủ hàng.',
                      key: Key('cart_stock_${line.id}'),
                      style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.statusWarning,
                          fontWeight: FontWeight.w600)),
                ],
                const SizedBox(height: 10),
                LayoutBuilder(builder: (context, c) {
                  final stepper = Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      QuantityStepper(
                        key: Key('cart_qty_${line.id}'),
                        value: line.quantity,
                        max: (line.availableQuantity ?? CartRepository.maxQuantity).clamp(1, CartRepository.maxQuantity).toInt(),
                        enabled: available && !busy,
                        compact: true,
                        onChanged: onQuantity,
                      ),
                      if (busy)
                        const Padding(
                          padding: EdgeInsets.only(left: 8),
                          child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2)),
                        ),
                    ],
                  );
                  final total = FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      line.lineTotal == null ? '—' : formatVnd(line.lineTotal!),
                      key: Key('cart_total_${line.id}'),
                      maxLines: 1,
                      style: AppTextStyles.h4.copyWith(color: AppColors.primaryDark),
                    ),
                  );
                  // Đủ rộng: thành tiền cùng hàng với nút số lượng, sát phải.
                  if (c.maxWidth >= 230) {
                    return Row(
                      children: [
                        stepper,
                        const SizedBox(width: 8),
                        Expanded(child: total),
                      ],
                    );
                  }
                  // Màn hẹp: thành tiền xuống dòng riêng để số không bị thu quá nhỏ.
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      stepper,
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text('Thành tiền',
                              style: AppTextStyles.bodySmall
                                  .copyWith(color: AppColors.textMuted)),
                          const SizedBox(width: 8),
                          Expanded(child: total),
                        ],
                      ),
                    ],
                  );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CheckoutBar extends StatelessWidget {
  const _CheckoutBar({required this.cart, required this.busy, required this.onCheckout});

  final Cart cart;
  final bool busy;
  final VoidCallback onCheckout;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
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
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Tạm tính (${cart.lines.length} sản phẩm)',
                      style: AppTextStyles.bodySmall
                          .copyWith(color: AppColors.textSecondary)),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(formatVnd(cart.subtotal),
                        key: const Key('cart_subtotal'),
                        style: AppTextStyles.h2.copyWith(color: AppColors.primaryDark)),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            ElevatedButton(
              key: const Key('cart_checkout'),
              onPressed: (cart.canCheckout && !busy)
                  ? onCheckout
                  : null,
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(0, 52),
                padding: const EdgeInsets.symmetric(horizontal: 22),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Đặt hàng'),
                  SizedBox(width: 6),
                  Icon(Icons.arrow_forward_rounded, size: 20),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dải cảnh báo trên đầu giỏ hàng.
class _CartWarning extends StatelessWidget {
  const _CartWarning({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.statusWarningSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.statusWarning.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: AppColors.statusWarning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusWarning)),
          ),
        ],
      ),
    );
  }
}
