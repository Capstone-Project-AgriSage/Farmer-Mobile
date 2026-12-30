import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import '../../orders/providers/order_providers.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session_provider.dart';
import '../../../core/network/api_exception.dart';
import '../data/debt_models.dart';
import '../data/debt_repository.dart';
import '../data/debt_statement.dart';

/// Tài khoản công nợ; null = chưa có. Đổi tài khoản thì tải lại.
final debtAccountProvider = FutureProvider.autoDispose<DebtAccount?>((ref) {
  ref.watch(sessionProvider.select((s) => s.user?.id));
  return ref.watch(debtRepositoryProvider).account();
});

// A receipt recorded at the store never goes through this phone's payment
// controller. Share one foreground balance check across the debt routes.
final debtSyncProvider = Provider.autoDispose<void>((ref) {
  ref.watch(sessionProvider.select((s) => s.user?.id));
  ref.listen(debtAccountProvider, (_, __) {});
  var disposed = false;
  var busy = false;

  Future<void> check() async {
    if (busy || disposed ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final snapshot = ref.read(debtAccountProvider);
    if (snapshot.isLoading) return;
    busy = true;
    try {
      final fresh = await ref.read(debtRepositoryProvider).account();
      if (disposed || !identical(snapshot, ref.read(debtAccountProvider))) return;
      final old = snapshot.valueOrNull;
      if (!snapshot.hasError &&
          old?.currentBalance == fresh?.currentBalance &&
          old?.overdueAmount == fresh?.overdueAmount &&
          old?.openEntryCount == fresh?.openEntryCount &&
          old?.oldestDueDate == fresh?.oldestDueDate &&
          old?.status == fresh?.status) {
        return;
      }
      ref
        ..invalidate(debtAccountProvider)
        ..invalidate(myCreditProvider)
        ..invalidate(upcomingDebtsProvider)
        ..invalidate(openDebtEntriesProvider)
        ..invalidate(orderDebtsProvider)
        ..invalidate(debtEntryProvider)
        ..invalidate(debtExtensionProvider)
        ..invalidate(myDebtEntriesProvider)
        ..invalidate(debtRepaymentsProvider)
        ..invalidate(allocationPreviewProvider)
        ..invalidate(selectedPreviewProvider)
        ..invalidate(prepayPreviewProvider)
        ..invalidate(debtStatementProvider);
    } on ApiException {
      // Keep the last usable snapshot during a temporary loss of connectivity.
    } finally {
      busy = false;
    }
  }

  Timer? timer;
  AppLifecycleListener? lifecycle;
  void start() {
    timer = Timer.periodic(const Duration(seconds: 8), (_) => check());
    lifecycle = AppLifecycleListener(onResume: check);
  }

  void stop() {
    timer?.cancel();
    lifecycle?.dispose();
    timer = null;
    lifecycle = null;
  }

  start();
  ref.onCancel(stop);
  ref.onResume(start);
  ref.onDispose(() {
    disposed = true;
    stop();
  });
});

/// Có khoản nợ quá hạn không (chấm đỏ ở tab Công nợ). Lỗi/đang tải = không báo.
final hasOverdueDebtProvider = Provider.autoDispose<bool>(
    (ref) => ref.watch(debtAccountProvider).valueOrNull?.hasOverdue ?? false);

/// Vài khoản nợ chưa trả mới phát sinh nhất (màn tổng quan).
final upcomingDebtsProvider =
    FutureProvider.autoDispose<List<DebtEntrySummary>>((ref) {
  ref.watch(sessionProvider.select((s) => s.user?.id));
  return ref.watch(debtRepositoryProvider).upcoming();
});

final debtEntryProvider = FutureProvider.autoDispose
    .family<DebtEntryDetail, String>(
        (ref, id) => ref.watch(debtRepositoryProvider).entry(id));

/// Lời xin gia hạn mới nhất của một khoản nợ; null = chưa xin lần nào.
final debtExtensionProvider = FutureProvider.autoDispose
    .family<DebtExtensionRequest?, String>((ref, id) async {
  final list = await ref.watch(debtRepositoryProvider).extensionRequests(debtEntryId: id);
  if (list.isEmpty) return null;
  return list.reduce((a, b) => b.requestedAt.isAfter(a.requestedAt) ? b : a);
});

/// Các khoản còn nợ, đến hạn sớm nhất trước: để nông dân tự chọn khoản muốn trả.
final openDebtEntriesProvider =
    FutureProvider.autoDispose<List<DebtEntrySummary>>((ref) async {
  ref.watch(sessionProvider.select((s) => s.user?.id));
  final page = await ref
      .watch(debtRepositoryProvider)
      .entries(size: DebtRepository.choosablePageSize);
  return page.items.where((e) => !e.isClosed).toList()
    ..sort((a, b) {
      final byDue = a.dueDate.compareTo(b.dueDate);
      return byDue != 0 ? byDue : a.createdAt.compareTo(b.createdAt);
    });
});

/// Các khoản nợ của một đơn (mỗi kỳ trả góp là một khoản).
final orderDebtsProvider = FutureProvider.autoDispose
    .family<List<DebtEntrySummary>, String>((ref, orderId) async {
  final page = await ref
      .watch(debtRepositoryProvider)
      .entries(size: DebtRepository.choosablePageSize, orderId: orderId);
  return page.items;
});

/// Xem trước phân bổ cho một số tiền nguyên đồng.
final allocationPreviewProvider = FutureProvider.autoDispose
    .family<AllocationPreview, int>(
        (ref, amount) => ref.watch(debtRepositoryProvider).preview(amount.toDouble()));

/// Trả bớt một khoản nợ thì bớt được bao nhiêu lãi. Chờ người dùng ngừng gõ một chút rồi mới hỏi.
final selectedPreviewProvider = FutureProvider.autoDispose
    .family<AllocationPreview, String>((ref, key) async {
  final parts = Map<String, int>.from(jsonDecode(key) as Map);
  final total = parts.values.fold<int>(0, (sum, value) => sum + value);
  return ref.watch(debtRepositoryProvider).previewParts(total.toDouble(), parts);
});

final prepayPreviewProvider = FutureProvider.autoDispose
    .family<DebtPrepayPreview, ({String entryId, int amount})>((ref, key) async {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  await Future<void>.delayed(const Duration(milliseconds: 400));
  if (disposed) throw StateError('superseded');
  return ref.watch(debtRepositoryProvider).prepayPreview(key.entryId, key.amount);
});

/// Bảng đối chiếu công nợ của một khoảng ngày. Đổi tài khoản thì tải lại.
final debtStatementProvider = FutureProvider.autoDispose
    .family<DebtStatement, StatementPeriod>((ref, period) {
  ref.watch(sessionProvider.select((s) => s.user?.id));
  return ref.watch(debtRepositoryProvider).statement(period.from, period.to);
});

/// Làm mới mọi số liệu công nợ sau khi trả nợ / khiếu nại.
void invalidateDebt(WidgetRef ref) {
  ref
    ..invalidate(debtAccountProvider)
    ..invalidate(upcomingDebtsProvider)
    ..invalidate(openDebtEntriesProvider)
    ..invalidate(orderDebtsProvider)
    ..invalidate(myDebtEntriesProvider)
    ..invalidate(debtRepaymentsProvider);
}

class DebtListState {
  const DebtListState({
    this.status,
    this.items = const [],
    this.page = 0,
    this.hasMore = false,
    this.isLoading = true,
    this.isLoadingMore = false,
    this.error,
    this.loadMoreError,
  });

  /// null = tất cả; hoặc một giá trị của [DebtStatus.filters].
  final String? status;
  final List<DebtEntrySummary> items;
  final int page;
  final bool hasMore;
  final bool isLoading;
  final bool isLoadingMore;
  final Object? error;
  final Object? loadMoreError;

  DebtListState copyWith({
    String? Function()? status,
    List<DebtEntrySummary>? items,
    int? page,
    bool? hasMore,
    bool? isLoading,
    bool? isLoadingMore,
    Object? Function()? error,
    Object? Function()? loadMoreError,
  }) =>
      DebtListState(
        status: status != null ? status() : this.status,
        items: items ?? this.items,
        page: page ?? this.page,
        hasMore: hasMore ?? this.hasMore,
        isLoading: isLoading ?? this.isLoading,
        isLoadingMore: isLoadingMore ?? this.isLoadingMore,
        error: error != null ? error() : this.error,
        loadMoreError: loadMoreError != null ? loadMoreError() : this.loadMoreError,
      );
}

/// Danh sách khoản nợ: lọc trạng thái + cuộn vô hạn.
class MyDebtEntriesController extends Notifier<DebtListState> {
  int _generation = 0;

  DebtRepository get _repo => ref.read(debtRepositoryProvider);

  @override
  DebtListState build() {
    ref.watch(sessionProvider.select((s) => s.user?.id));
    Future.microtask(_loadFirst);
    return const DebtListState();
  }

  Future<void> _loadFirst() async {
    final gen = ++_generation;
    state = state.copyWith(
        isLoading: true, isLoadingMore: false, error: () => null, loadMoreError: () => null);
    try {
      final page = await _repo.entries(status: state.status);
      if (gen != _generation) return;
      state = state.copyWith(
          items: page.items, page: 1, hasMore: page.hasMore, isLoading: false);
    } on ApiException catch (e) {
      if (gen != _generation) return;
      state = state.copyWith(isLoading: false, error: () => e, items: const []);
    }
  }

  Future<void> setStatus(String? status) {
    if (status == state.status) return Future.value();
    state = state.copyWith(status: () => status, items: const []);
    return _loadFirst();
  }

  Future<void> refresh() => _loadFirst();

  Future<void> loadMore() async {
    if (!state.hasMore || state.isLoading || state.isLoadingMore) return;
    final gen = _generation;
    state = state.copyWith(isLoadingMore: true, loadMoreError: () => null);
    try {
      final next = await _repo.entries(page: state.page + 1, status: state.status);
      if (gen != _generation) return;
      final seen = state.items.map((e) => e.id).toSet();
      state = state.copyWith(
        items: [...state.items, ...next.items.where((e) => !seen.contains(e.id))],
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

final myDebtEntriesProvider =
    NotifierProvider<MyDebtEntriesController, DebtListState>(
        MyDebtEntriesController.new);

class RepaymentsState {
  const RepaymentsState({
    this.items = const [],
    this.page = 0,
    this.hasMore = false,
    this.isLoading = true,
    this.isLoadingMore = false,
    this.error,
    this.loadMoreError,
  });

  final List<DebtPayment> items;
  final int page;
  final bool hasMore;
  final bool isLoading;
  final bool isLoadingMore;
  final Object? error;
  final Object? loadMoreError;

  RepaymentsState copyWith({
    List<DebtPayment>? items,
    int? page,
    bool? hasMore,
    bool? isLoading,
    bool? isLoadingMore,
    Object? Function()? error,
    Object? Function()? loadMoreError,
  }) =>
      RepaymentsState(
        items: items ?? this.items,
        page: page ?? this.page,
        hasMore: hasMore ?? this.hasMore,
        isLoading: isLoading ?? this.isLoading,
        isLoadingMore: isLoadingMore ?? this.isLoadingMore,
        error: error != null ? error() : this.error,
        loadMoreError: loadMoreError != null ? loadMoreError() : this.loadMoreError,
      );
}

/// Lịch sử trả nợ. Backend trộn thanh toán đơn hàng và trả nợ trong một danh
/// sách nên trang gốc có thể không chứa lần trả nợ nào: tự lấy tiếp trang sau
/// (tối đa [_maxPagesPerLoad] trang mỗi lần) cho đến khi có dữ liệu.
class DebtRepaymentsController extends Notifier<RepaymentsState> {
  static const _maxPagesPerLoad = 5;
  int _generation = 0;

  DebtRepository get _repo => ref.read(debtRepositoryProvider);

  @override
  RepaymentsState build() {
    ref.watch(sessionProvider.select((s) => s.user?.id));
    Future.microtask(_loadFirst);
    return const RepaymentsState();
  }

  Future<void> _loadFirst() async {
    final gen = ++_generation;
    state = state.copyWith(
        isLoading: true, isLoadingMore: false, error: () => null, loadMoreError: () => null);
    try {
      final r = await _fetch(from: 1, existing: const []);
      if (gen != _generation) return;
      state = state.copyWith(
          items: r.items, page: r.page, hasMore: r.hasMore, isLoading: false);
    } on ApiException catch (e) {
      if (gen != _generation) return;
      state = state.copyWith(isLoading: false, error: () => e, items: const []);
    }
  }

  Future<({List<DebtPayment> items, int page, bool hasMore})> _fetch(
      {required int from, required List<DebtPayment> existing}) async {
    final items = [...existing];
    var page = from - 1;
    var hasMore = true;
    for (var i = 0; i < _maxPagesPerLoad && hasMore; i++) {
      final r = await _repo.repayments(page: page + 1);
      page = r.page;
      hasMore = r.hasMore;
      final seen = items.map((p) => p.id).toSet();
      items.addAll(r.items.where((p) => !seen.contains(p.id)));
      if (r.items.isNotEmpty) break;
    }
    return (items: items, page: page, hasMore: hasMore);
  }

  Future<void> refresh() => _loadFirst();

  Future<void> loadMore() async {
    if (!state.hasMore || state.isLoading || state.isLoadingMore) return;
    final gen = _generation;
    state = state.copyWith(isLoadingMore: true, loadMoreError: () => null);
    try {
      final r = await _fetch(from: state.page + 1, existing: state.items);
      if (gen != _generation) return;
      state = state.copyWith(
          items: r.items, page: r.page, hasMore: r.hasMore, isLoadingMore: false);
    } on ApiException catch (e) {
      if (gen != _generation) return;
      state = state.copyWith(isLoadingMore: false, loadMoreError: () => e);
    }
  }
}

final debtRepaymentsProvider =
    NotifierProvider<DebtRepaymentsController, RepaymentsState>(
        DebtRepaymentsController.new);
