import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/utils/money.dart';
import '../../../shared/widgets/empty_data_widget.dart';
import '../../../shared/widgets/error_retry_widget.dart';
import '../../../shared/widgets/shimmer_loading_widget.dart';
import '../../orders/widgets/order_widgets.dart';
import '../data/exchange_models.dart';
import '../providers/exchange_providers.dart';
import '../widgets/exchange_widgets.dart';

class ExchangeListScreen extends ConsumerStatefulWidget {
  const ExchangeListScreen({super.key});

  @override
  ConsumerState<ExchangeListScreen> createState() => _ExchangeListScreenState();
}

class _ExchangeListScreenState extends ConsumerState<ExchangeListScreen> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final s = ref.read(myExchangesProvider);
      if (s.loadMoreError != null) return;
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) {
        ref.read(myExchangesProvider.notifier).loadMore();
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(myExchangesProvider);
    final notifier = ref.read(myExchangesProvider.notifier);

    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(title: const Text('Yêu cầu đổi hàng')),
      body: _body(state, notifier),
    );
  }

  Widget _body(ExchangeListState state, MyExchangesController notifier) {
    if (state.isLoading && state.items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: ShimmerListWidget(itemCount: 4, itemHeight: 100),
      );
    }
    if (state.error != null) {
      return ErrorRetryWidget(error: state.error!, onRetry: notifier.refresh);
    }
    if (state.items.isEmpty) {
      return RefreshIndicator(
        onRefresh: notifier.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(
              height: 400,
              child: EmptyDataWidget(
                message:
                    'Bạn chưa có yêu cầu đổi hàng nào.\nĐể đổi hàng, mở đơn hàng đã hoàn tất và chọn "Yêu cầu đổi hàng".',
                fallbackIcon: Icons.swap_horiz_rounded,
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: notifier.refresh,
      child: ListView.separated(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: state.items.length + 1,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, i) {
          if (i == state.items.length) return _footer(state, notifier);
          return _ExchangeCard(item: state.items[i]);
        },
      ),
    );
  }

  Widget _footer(ExchangeListState state, MyExchangesController notifier) {
    if (state.isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: Center(
            child: SizedBox(
                width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }
    if (state.loadMoreError != null) {
      return Center(
        child: TextButton.icon(
          key: const Key('exchanges_load_more_retry'),
          onPressed: notifier.loadMore,
          icon: const Icon(Icons.refresh),
          label: const Text('Không tải thêm được. Thử lại'),
        ),
      );
    }
    if (state.hasMore) {
      return Center(
        child: TextButton(
          key: const Key('exchanges_load_more'),
          onPressed: notifier.loadMore,
          child: const Text('Xem thêm'),
        ),
      );
    }
    return const SizedBox(height: 16);
  }
}

class _ExchangeCard extends StatelessWidget {
  const _ExchangeCard({required this.item});

  final ExchangeSummary item;

  @override
  Widget build(BuildContext context) {
    final diff = item.difference;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.045),
              blurRadius: 14,
              offset: const Offset(0, 4)),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: Key('exchange_${item.id}'),
          borderRadius: BorderRadius.circular(18),
          onTap: () => context.push('/exchanges/${item.id}'),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppColors.primaryLight,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.swap_horiz_rounded,
                          size: 20, color: AppColors.primary),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(item.returnNumber,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.labelLarge),
                    ),
                    const SizedBox(width: 8),
                    ExchangeStatusBadge(item.status),
                  ],
                ),
                const SizedBox(height: 6),
                Text('Đơn hàng ${item.orderNumber}',
                    style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
                const SizedBox(height: 10),
                const Divider(height: 1, color: AppColors.borderSubtle),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(formatDateTime(item.createdAt),
                        style: AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        switch (item.counterOutstanding) {
                          0 => diff == 0 ? 'Đổi ngang giá' : 'Đã thanh toán đủ',
                          final double remaining => (diff ?? 0) > 0
                              ? 'Còn phải trả ${formatVnd(remaining)}'
                              : 'Chờ hoàn ${formatVnd(remaining)}',
                          null => switch (diff) {
                          null => 'Hàng nhận ${formatVnd(item.replacementAmount)}',
                          0 => 'Đổi ngang giá',
                          > 0 => 'Trả thêm ${formatVnd(diff)}',
                          _ => 'Được hoàn ${formatVnd(diff.abs())}',
                          },
                        },
                        key: Key('exchange_money_${item.id}'),
                        textAlign: TextAlign.end,
                        style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
