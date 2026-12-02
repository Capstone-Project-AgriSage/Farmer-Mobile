import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session_provider.dart';
import '../../../core/network/api_exception.dart';
import '../data/exchange_models.dart';
import '../data/exchange_repository.dart';

final exchangeableProvider = FutureProvider.autoDispose
    .family<Exchangeable, String>(
        (ref, orderId) => ref.watch(exchangeRepositoryProvider).exchangeable(orderId));

final exchangeDetailProvider = FutureProvider.autoDispose
    .family<ExchangeDetail, String>(
        (ref, id) => ref.watch(exchangeRepositoryProvider).get(id));

class ExchangeListState {
  const ExchangeListState({
    this.items = const [],
    this.page = 0,
    this.hasMore = false,
    this.isLoading = true,
    this.isLoadingMore = false,
    this.error,
    this.loadMoreError,
  });

  final List<ExchangeSummary> items;
  final int page;
  final bool hasMore;
  final bool isLoading;
  final bool isLoadingMore;
  final Object? error;
  final Object? loadMoreError;

  ExchangeListState copyWith({
    List<ExchangeSummary>? items,
    int? page,
    bool? hasMore,
    bool? isLoading,
    bool? isLoadingMore,
    Object? Function()? error,
    Object? Function()? loadMoreError,
  }) =>
      ExchangeListState(
        items: items ?? this.items,
        page: page ?? this.page,
        hasMore: hasMore ?? this.hasMore,
        isLoading: isLoading ?? this.isLoading,
        isLoadingMore: isLoadingMore ?? this.isLoadingMore,
        error: error != null ? error() : this.error,
        loadMoreError: loadMoreError != null ? loadMoreError() : this.loadMoreError,
      );
}

/// Danh sách yêu cầu đổi hàng, cuộn vô hạn. Đổi tài khoản thì tải lại.
class MyExchangesController extends Notifier<ExchangeListState> {
  int _generation = 0;

  ExchangeRepository get _repo => ref.read(exchangeRepositoryProvider);

  @override
  ExchangeListState build() {
    ref.watch(sessionProvider.select((s) => s.user?.id));
    Future.microtask(_loadFirst);
    return const ExchangeListState();
  }

  Future<void> _loadFirst() async {
    final gen = ++_generation;
    state = state.copyWith(
        isLoading: true, isLoadingMore: false, error: () => null, loadMoreError: () => null);
    try {
      final page = await _repo.list();
      if (gen != _generation) return;
      state = state.copyWith(
          items: page.items, page: 1, hasMore: page.hasMore, isLoading: false);
    } on ApiException catch (e) {
      if (gen != _generation) return;
      state = state.copyWith(isLoading: false, error: () => e, items: const []);
    }
  }

  Future<void> refresh() => _loadFirst();

  Future<void> loadMore() async {
    if (!state.hasMore || state.isLoading || state.isLoadingMore) return;
    final gen = _generation;
    state = state.copyWith(isLoadingMore: true, loadMoreError: () => null);
    try {
      final next = await _repo.list(page: state.page + 1);
      if (gen != _generation) return;
      final seen = state.items.map((r) => r.id).toSet();
      state = state.copyWith(
        items: [...state.items, ...next.items.where((r) => !seen.contains(r.id))],
        page: next.page,
        hasMore: next.hasMore,
        isLoadingMore: false,
      );
    } on ApiException catch (e) {
      if (gen != _generation) return;
      state = state.copyWith(isLoadingMore: false, loadMoreError: () => e);
    }
  }
}

final myExchangesProvider =
    NotifierProvider<MyExchangesController, ExchangeListState>(MyExchangesController.new);
