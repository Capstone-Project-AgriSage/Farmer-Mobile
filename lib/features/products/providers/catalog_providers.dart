import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/session_provider.dart';
import '../../../core/network/api_exception.dart';
import '../data/catalog_models.dart';
import '../data/catalog_repository.dart';
import '../data/cart_plan.dart';

/// Danh mục gốc (lọc theo danh mục cha đã gồm danh mục con).
final categoriesProvider = FutureProvider<List<CategoryNode>>(
    (ref) => ref.watch(catalogRepositoryProvider).categories());

/// Giá theo nhóm khách, nên đổi người đăng nhập thì phải đọc lại giá.
final _priceOwner = sessionProvider.select((s) => s.user?.id);

final productDetailProvider =
    FutureProvider.autoDispose.family<ProductDetail, String>((ref, id) {
  ref.watch(_priceOwner);
  return ref.watch(catalogRepositoryProvider).product(id);
});

/// Sản phẩm cùng danh mục (bỏ chính nó), tối đa 6.
final relatedProductsProvider = FutureProvider.autoDispose
    .family<List<CatalogProduct>, ({String categoryId, String excludeId})>(
        (ref, key) async {
  ref.watch(_priceOwner);
  final page = await ref
      .watch(catalogRepositoryProvider)
      .products(categoryId: key.categoryId, pageSize: 7);
  return page.items.where((p) => p.id != key.excludeId).take(6).toList();
});

class ProductListState {
  const ProductListState({
    this.search = '',
    this.categoryId,
    this.items = const [],
    this.page = 0,
    this.totalCount = 0,
    this.hasMore = false,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.error,
    this.loadMoreError,
  });

  final String search;
  final String? categoryId;
  final List<CatalogProduct> items;
  final int page;
  final int totalCount;
  final bool hasMore;

  /// Đang tải trang đầu (đổi bộ lọc / lần đầu).
  final bool isLoading;
  final bool isLoadingMore;

  /// Lỗi trang đầu → hiện màn lỗi. Lỗi trang sau → hiện dòng "thử lại" cuối danh sách.
  final Object? error;
  final Object? loadMoreError;

  ProductListState copyWith({
    String? search,
    String? Function()? categoryId,
    List<CatalogProduct>? items,
    int? page,
    int? totalCount,
    bool? hasMore,
    bool? isLoading,
    bool? isLoadingMore,
    Object? Function()? error,
    Object? Function()? loadMoreError,
  }) =>
      ProductListState(
        search: search ?? this.search,
        categoryId: categoryId != null ? categoryId() : this.categoryId,
        items: items ?? this.items,
        page: page ?? this.page,
        totalCount: totalCount ?? this.totalCount,
        hasMore: hasMore ?? this.hasMore,
        isLoading: isLoading ?? this.isLoading,
        isLoadingMore: isLoadingMore ?? this.isLoadingMore,
        error: error != null ? error() : this.error,
        loadMoreError: loadMoreError != null ? loadMoreError() : this.loadMoreError,
      );
}

/// Danh sách sản phẩm: tìm kiếm, lọc danh mục, cuộn vô hạn. Phản hồi cũ (của
/// bộ lọc trước) bị bỏ qua để danh sách không bị lẫn khi gõ nhanh.
class ProductListController extends Notifier<ProductListState> {
  int _generation = 0;

  CatalogRepository get _repo => ref.read(catalogRepositoryProvider);

  @override
  ProductListState build() {
    ref.listen(_priceOwner, (_, __) => _loadFirst());
    Future.microtask(_loadFirst);
    return const ProductListState(isLoading: true);
  }

  Future<void> _loadFirst() async {
    final gen = ++_generation;
    state = state.copyWith(
        isLoading: true, isLoadingMore: false, error: () => null, loadMoreError: () => null);
    try {
      final page = await _repo.products(
          page: 1, categoryId: state.categoryId, search: state.search);
      if (gen != _generation) return;
      state = state.copyWith(
        items: page.items,
        page: 1,
        totalCount: page.totalCount,
        hasMore: page.hasMore,
        isLoading: false,
      );
    } on ApiException catch (e) {
      if (gen != _generation) return;
      state = state.copyWith(isLoading: false, error: () => e, items: const []);
    }
  }

  /// Đổi từ khoá (UI tự debounce). Không đổi thì không gọi lại.
  Future<void> setSearch(String value) {
    final term = value.trim();
    if (term == state.search) return Future.value();
    state = state.copyWith(search: term);
    return _loadFirst();
  }

  Future<void> setCategory(String? categoryId) {
    if (categoryId == state.categoryId) return Future.value();
    state = state.copyWith(categoryId: () => categoryId);
    return _loadFirst();
  }

  Future<void> refresh() => _loadFirst();

  Future<void> loadMore() async {
    if (!state.hasMore || state.isLoading || state.isLoadingMore) return;
    final gen = _generation;
    state = state.copyWith(isLoadingMore: true, loadMoreError: () => null);
    try {
      final next = await _repo.products(
          page: state.page + 1, categoryId: state.categoryId, search: state.search);
      if (gen != _generation) return;
      // Bỏ trùng phòng khi dữ liệu thay đổi giữa hai trang.
      final seen = state.items.map((p) => p.id).toSet();
      state = state.copyWith(
        items: [...state.items, ...next.items.where((p) => !seen.contains(p.id))],
        page: next.page,
        totalCount: next.totalCount,
        hasMore: next.hasMore,
        isLoadingMore: false,
      );
    } on ApiException catch (e) {
      if (gen != _generation) return;
      state = state.copyWith(isLoadingMore: false, loadMoreError: () => e);
    }
  }
}

final productListProvider =
    NotifierProvider<ProductListController, ProductListState>(
        ProductListController.new);

/// Giỏ hàng của người đang đăng nhập. Server là nguồn sự thật: mọi thao tác
/// thay state bằng giỏ server trả về (giá, tổng tiền đều do server tính).
class CartNotifier extends AsyncNotifier<Cart> {
  CartRepository get _repo => ref.read(cartRepositoryProvider);

  @override
  Future<Cart> build() async {
    final userId = ref.watch(sessionProvider.select((s) => s.user?.id));
    if (userId == null) return Cart.empty;
    return _repo.get();
  }

  Future<void> refresh() async {
    state = const AsyncLoading<Cart>().copyWithPrevious(state);
    state = await AsyncValue.guard(_repo.get);
  }

  Future<void> _apply(Future<Cart> Function() call) async {
    try {
      state = AsyncData(await call());
    } on ApiException catch (e) {
      // Dòng đã bị xoá/đặt hàng ở thiết bị khác: đồng bộ lại rồi báo lỗi.
      if (e.kind == ApiErrorKind.notFound || e.statusCode == 422) {
        state = await AsyncValue.guard(_repo.get);
      }
      rethrow;
    }
  }

  Future<void> add({
    required String storeProductId,
    required String packagingId,
    required int quantity,
  }) =>
      _apply(() => _repo.add(
          storeProductId: storeProductId,
          packagingId: packagingId,
          quantity: quantity));

  /// Thêm cả phác đồ tư vấn: hoặc mọi dòng vào giỏ, hoặc không dòng nào. Một dòng bị từ chối thì các dòng đã thêm
  /// được trả về số lượng cũ rồi ném lại lỗi của dòng đó; không trả lại được thì ném [CartPlanPartlyAdded].
  Future<void> addPlan({
    required String storeProductId,
    required List<CartPlanLine> lines,
  }) =>
      addPlans([(storeProductId: storeProductId, lines: lines)]);

  /// Thêm phác đồ của nhiều sản phẩm (bộ đề xuất) theo cùng luật "tất cả hoặc không" của [addPlan]: một dòng bị từ
  /// chối thì mọi dòng đã thêm của mọi sản phẩm trong bộ được trả về như cũ.
  Future<void> addPlans(List<CartPlanItem> items) async {
    final before = await _repo.get();
    var current = before;
    final added = <String, List<String>>{};
    for (final item in items) {
      for (final l in item.lines) {
        try {
          current = await _repo.add(
              storeProductId: item.storeProductId,
              packagingId: l.packagingId,
              quantity: l.quantity);
          (added[item.storeProductId] ??= []).add(l.packagingId);
        } on ApiException catch (refused) {
          var undone = true;
          undo:
          for (final entry in added.entries) {
            for (final step in cartUndoSteps(before, current, entry.key, entry.value)) {
              try {
                final quantity = step.quantity;
                current = quantity == null
                    ? await _repo.remove(step.itemId)
                    : await _repo.setQuantity(step.itemId, quantity);
              } on ApiException {
                undone = false;
                break undo;
              }
            }
          }
          try {
            current = await _repo.get();
          } on ApiException {
            // Giữ giỏ của lần gọi cuối cùng.
          }
          state = AsyncData(current);
          if (!undone) throw CartPlanPartlyAdded(refused);
          rethrow;
        }
      }
    }
    state = AsyncData(current);
  }

  /// "Mua lại" một đơn cũ: thêm từng dòng, dòng nào cửa hàng từ chối (422) thì bỏ qua và ghi lại lý do; lỗi khác (mất
  /// mạng, hết phiên) thì dừng.
  Future<ReorderResult> reorder(List<OrderedLine> lines) async {
    var added = 0;
    final refused = <String>[];
    String? stopped;
    for (final l in lines) {
      try {
        state = AsyncData(await _repo.add(
            storeProductId: l.storeProductId, packagingId: l.packagingId, quantity: l.quantity));
        added++;
      } on ApiException catch (e) {
        if (e.statusCode != 422) {
          stopped = e.message;
          break;
        }
        refused.add(refusedLineText(l, e));
      }
    }
    return (added: added, refused: refused, stopped: stopped);
  }

  /// Các dòng giỏ đang được cất đi trong lúc "Mua ngay" (null = không mua ngay).
  List<CartLine>? _held;

  /// Đang "Mua ngay" một sản phẩm, các dòng khác của giỏ đã được cất đi.
  bool get isBuyingNow => _held != null;

  /// "Mua ngay" chỉ một sản phẩm: server đặt hàng cả giỏ, nên giỏ được cất đi, chỉ để lại đúng dòng này. Gọi
  /// [endBuyNow] khi rời màn xác nhận (đã đặt hay chưa) để trả các dòng cũ về giỏ. Dòng bị từ chối thì giỏ được trả
  /// lại như cũ rồi ném lại lỗi.
  Future<void> startBuyNow({
    required String storeProductId,
    required String packagingId,
    required int quantity,
  }) async {
    if (_held != null) await endBuyNow();
    final before = await _repo.get();
    if (before.lines.isNotEmpty) await _repo.clear();
    _held = before.lines;
    try {
      state = AsyncData(await _repo.add(
          storeProductId: storeProductId, packagingId: packagingId, quantity: quantity));
    } on ApiException {
      await endBuyNow();
      rethrow;
    }
  }

  /// Bỏ dòng "Mua ngay" còn trong giỏ (nếu chưa đặt) và trả các dòng đã cất về giỏ. Trả về số dòng không trả lại
  /// được (sản phẩm ngừng bán, mất mạng...).
  Future<int> endBuyNow() async {
    final held = _held;
    if (held == null) return 0;
    _held = null;
    var failed = 0;
    try {
      await _repo.clear();
    } on ApiException {
      // Vẫn thử trả các dòng cũ.
    }
    for (final l in held) {
      try {
        await _repo.add(
            storeProductId: l.storeProductId,
            packagingId: l.productPackagingId,
            quantity: l.quantity);
      } on ApiException {
        failed++;
      }
    }
    state = await AsyncValue.guard(_repo.get);
    return failed;
  }

  Future<void> setQuantity(String itemId, int quantity) =>
      _apply(() => _repo.setQuantity(itemId, quantity));

  Future<void> remove(String itemId) => _apply(() => _repo.remove(itemId));

  Future<void> clear() async {
    await _repo.clear();
    state = const AsyncData(Cart.empty);
  }
}

final cartProvider = AsyncNotifierProvider<CartNotifier, Cart>(CartNotifier.new);

/// Số dòng trong giỏ (cho badge).
final cartCountProvider = Provider<int>(
    (ref) => ref.watch(cartProvider).valueOrNull?.lines.length ?? 0);
