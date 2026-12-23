import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/money.dart';
import '../../products/data/catalog_models.dart';
import '../../products/data/catalog_repository.dart';
import '../data/exchange_models.dart';

/// Tìm một sản phẩm đang bán, chọn quy cách và số lượng; đóng lại với [ReplacementChoice].
class ReplacementPickerSheet extends ConsumerStatefulWidget {
  const ReplacementPickerSheet({
    super.key,
    required this.maxQuantity,
    this.excludedProductIds = const {},
    this.selectionAllowed = true,
    this.validate,
  });

  final int maxQuantity;
  final Set<String> excludedProductIds;
  final bool selectionAllowed;
  final Future<void> Function(ReplacementChoice)? validate;

  @override
  ConsumerState<ReplacementPickerSheet> createState() => _ReplacementPickerSheetState();
}

class _ReplacementPickerSheetState extends ConsumerState<ReplacementPickerSheet> {
  final _search = TextEditingController();

  /// Lần tìm mới nhất: bỏ qua phản hồi của lần tìm cũ về muộn.
  int _searchGen = 0;
  List<CatalogProduct> _results = const [];
  bool _searching = true;
  String? _searchError;

  CatalogProduct? _product;
  ProductDetail? _detail;
  int _detailGen = 0;
  String? _detailError;
  Packaging? _packaging;
  int _quantity = 1;
  bool _adding = false;
  String? _addError;

  @override
  void initState() {
    super.initState();
    Future.microtask(_runSearch);
  }

  @override
  void didUpdateWidget(covariant ReplacementPickerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_product != null &&
        (!widget.selectionAllowed || widget.excludedProductIds.contains(_product!.id))) {
      _back();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final gen = ++_searchGen;
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final page = await ref
          .read(catalogRepositoryProvider)
          .products(search: _search.text.trim().isEmpty ? null : _search.text);
      if (!mounted || gen != _searchGen) return;
      setState(() {
        _results = page.items;
        _searching = false;
      });
    } catch (error) {
      if (!mounted || gen != _searchGen) return;
      setState(() {
        _searching = false;
        _searchError = ApiException.from(error).message;
      });
    }
  }

  Future<void> _open(CatalogProduct p) async {
    if (!widget.selectionAllowed || widget.excludedProductIds.contains(p.id)) return;
    final gen = ++_detailGen;
    setState(() {
      _product = p;
      _detail = null;
      _detailError = null;
      _packaging = null;
      _quantity = 1;
    });
    try {
      final d = await ref.read(catalogRepositoryProvider).product(p.id);
      if (!mounted || gen != _detailGen || widget.excludedProductIds.contains(p.id)) return;
      final buyable = d.purchasable;
      setState(() {
        _detail = d;
        _packaging = buyable.isEmpty ? null : buyable.first;
      });
    } catch (error) {
      if (!mounted || gen != _detailGen) return;
      setState(() => _detailError = ApiException.from(error).message);
    }
  }

  void _back() => setState(() {
        _detailGen++;
        _product = null;
        _detail = null;
        _detailError = null;
      });

  @override
  Widget build(BuildContext context) {
    // Bàn phím mở: khung của sheet giới hạn chiều cao, SizedBox tự thấp lại (có test).
    return Padding(
      // useSafeArea của bảng trượt không chừa cạnh dưới, nên tự chừa thanh điều hướng của máy.
      padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom +
              MediaQuery.paddingOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.85,
        child: _product == null ? _list() : _packagingStep(_product!),
      ),
    );
  }

  Widget _header(String title, {VoidCallback? onBack}) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
        child: Row(
          children: [
            if (onBack != null)
              IconButton(
                key: const Key('exc_pick_back'),
                tooltip: 'Quay lại',
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back),
              )
            else
              const SizedBox(width: 12),
            Expanded(child: Text(title, style: AppTextStyles.h3)),
            IconButton(
              key: const Key('exc_pick_close'),
              tooltip: 'Đóng',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      );

  Widget _list() {
    return Column(
      children: [
        _header('Chọn sản phẩm muốn nhận'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            key: const Key('exc_search'),
            controller: _search,
            maxLength: CatalogRepository.maxSearchLength,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _runSearch(),
            decoration: InputDecoration(
              hintText: 'Tìm tên sản phẩm',
              counterText: '',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                key: const Key('exc_search_go'),
                tooltip: 'Tìm',
                onPressed: _runSearch,
                icon: const Icon(Icons.arrow_forward),
              ),
            ),
          ),
        ),
        Expanded(child: _resultsView()),
      ],
    );
  }

  Widget _resultsView() {
    final results = _results.where((p) =>
        widget.selectionAllowed && !widget.excludedProductIds.contains(p.id)).toList();
    if (_searching) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_searchError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_searchError!,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusError)),
              TextButton(
                key: const Key('exc_search_retry'),
                onPressed: _runSearch,
                child: const Text('Thử lại'),
              ),
            ],
          ),
        ),
      );
    }
    if (results.isEmpty) {
      return Center(
        child: Text('Không tìm thấy sản phẩm phù hợp.',
            key: const Key('exc_search_empty'),
            style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      itemCount: results.length,
      separatorBuilder: (_, __) => const Divider(height: 1, color: AppColors.borderSubtle),
      itemBuilder: (_, i) {
        final p = results[i];
        return ListTile(
          key: Key('exc_product_${p.id}'),
          title: Text(p.name, style: AppTextStyles.bodyMedium),
          subtitle: Text(
            p.fromPrice != null ? 'Từ ${formatVnd(p.fromPrice!)}' : 'Chưa có giá',
            style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _open(p),
        );
      },
    );
  }

  Widget _packagingStep(CatalogProduct p) {
    final d = _detail;
    final Widget body;
    if (_detailError != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_detailError!,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusError)),
              TextButton(
                key: const Key('exc_pick_retry'),
                onPressed: () => _open(p),
                child: const Text('Thử lại'),
              ),
            ],
          ),
        ),
      );
    } else if (d == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (d.purchasable.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Sản phẩm này chưa có quy cách đang bán. Vui lòng chọn sản phẩm khác.',
              key: const Key('exc_pick_none'),
              textAlign: TextAlign.center,
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
        ),
      );
    } else {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        children: [
          Text('Quy cách', style: AppTextStyles.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final pk in d.purchasable)
                ChoiceChip(
                  key: Key('exc_pack_${pk.id}'),
                  label: Text('${pk.label} · ${formatVnd(pk.price!)}'),
                  selected: _packaging?.id == pk.id,
                  onSelected: (_) => setState(() => _packaging = pk),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: Text('Số lượng', style: AppTextStyles.labelLarge)),
              IconButton.outlined(
                key: const Key('exc_pick_minus'),
                tooltip: 'Giảm',
                onPressed: _quantity > 1 ? () => setState(() => _quantity--) : null,
                icon: const Icon(Icons.remove),
              ),
              SizedBox(
                width: 44,
                child: Text('$_quantity',
                    key: const Key('exc_pick_qty'),
                    textAlign: TextAlign.center,
                    style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.bold)),
              ),
              IconButton.outlined(
                key: const Key('exc_pick_plus'),
                tooltip: 'Tăng',
                onPressed: _quantity < widget.maxQuantity
                    ? () => setState(() => _quantity++)
                    : null,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          if (_packaging != null) ...[
            const SizedBox(height: 12),
            Text('Thành tiền (ước tính): ${formatVnd(_packaging!.price! * _quantity)}',
                key: const Key('exc_pick_total'),
                style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
          ],
        ],
      );
    }

    return Column(
      children: [
        _header(p.name, onBack: _adding ? null : _back),
        if (_addError != null) Padding(padding: const EdgeInsets.all(12), child: Text(_addError!, style: const TextStyle(color: AppColors.statusError))),
        Expanded(child: body),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const Key('exc_pick_add'),
                onPressed: _adding || d == null || _packaging == null || !widget.selectionAllowed ||
                        widget.excludedProductIds.contains(p.id) || widget.excludedProductIds.contains(d.id)
                    ? null
                    : () async {
                        if (!widget.selectionAllowed || widget.excludedProductIds.contains(p.id) ||
                            widget.excludedProductIds.contains(d.id)) {
                          return;
                        }
                        final choice = ReplacementChoice(
                          storeProductId: d.id,
                          productName: d.name,
                          packaging: _packaging!,
                          quantity: _quantity,
                        );
                        setState(() { _adding = true; _addError = null; });
                        try {
                          await widget.validate?.call(choice);
                          if (!context.mounted || !mounted) return;
                          if (!widget.selectionAllowed || widget.excludedProductIds.contains(choice.storeProductId)) return;
                          Navigator.of(context).pop(choice);
                        } catch (e) {
                          if (mounted) setState(() => _addError = ApiException.from(e).message);
                        } finally { if (mounted) setState(() => _adding = false); }
                      },
                child: Text(_adding ? 'Đang kiểm tra tồn...' : 'Thêm vào hàng muốn nhận'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
