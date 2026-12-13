import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/money.dart';
import '../../../router/app_router.dart';
import '../../../shared/widgets/error_retry_widget.dart';
import '../../ai_doctor/data/diagnosis_models.dart' show Treatment, treatmentTypeLabel;
import '../../orders/widgets/order_widgets.dart' show SectionCard, StatusChip;
import '../../products/data/cart_plan.dart' show CartPlanPartlyAdded;
import '../../products/providers/catalog_providers.dart';
import '../../products/widgets/product_widgets.dart' show CartIconButton;
import '../data/advisory_models.dart';
import '../data/advisory_repository.dart';
import '../providers/advisory_providers.dart';
import '../widgets/advisory_product_card.dart';

/// Sản phẩm gợi ý cho một vấn đề: nhập diện tích và giai đoạn lúa để biết cần bao nhiêu, thêm vào giỏ bằng một lần
/// bấm. Danh sách chỉ gồm sản phẩm cửa hàng đã duyệt; giá, số lượng, tình trạng hàng do server tính.
class AdvisoryResultScreen extends ConsumerStatefulWidget {
  const AdvisoryResultScreen({super.key, required this.diseaseId, this.diagnosisCaseId});

  final String diseaseId;

  /// Có khi nông dân đi từ kết quả chẩn đoán AI sang.
  final String? diagnosisCaseId;

  @override
  ConsumerState<AdvisoryResultScreen> createState() => _AdvisoryResultScreenState();
}

class _AdvisoryResultScreenState extends ConsumerState<AdvisoryResultScreen> {
  final _areaCtrl = TextEditingController();
  AreaUnit _unit = AreaUnit.cong;
  String? _stage;

  /// Cây của vấn đề, biết khi có kết quả đầu tiên. Chỉ lúa có giai đoạn sinh trưởng (ADVISORY.md 1.1); chưa biết thì
  /// coi là lúa như trước.
  String? _crop;
  String? _areaError;
  late AdvisoryQuery _query;

  /// Sản phẩm đang được thêm vào giỏ, hoặc [_bundleId] khi đang thêm cả bộ đề xuất.
  String? _addingId;
  static const _bundleId = '__bundle__';

  @override
  void initState() {
    super.initState();
    // Diện tích lần trước nằm sẵn trong ô, và dùng ngay cho lần tư vấn đầu (không gọi hai lần).
    final remembered = ref.read(advisoryAreaProvider);
    double? sqm;
    if (remembered != null && remembered.sqm <= AdvisoryRepository.maxAreaSqm) {
      _areaCtrl.text = remembered.valueText;
      _unit = remembered.unit;
      sqm = remembered.sqm;
    }
    _query = AdvisoryQuery(diseaseId: widget.diseaseId, areaSqm: sqm, diagnosisCaseId: widget.diagnosisCaseId);
  }

  @override
  void dispose() {
    _areaCtrl.dispose();
    super.dispose();
  }

  /// Đọc ô diện tích: rỗng = chưa nhập (hợp lệ); khác thì phải là số lớn hơn 0 và không vượt giới hạn của server.
  ({bool ok, double? value}) _parseArea() {
    final text = _areaCtrl.text.trim().replaceAll(',', '.');
    if (text.isEmpty) return (ok: true, value: null);
    final v = double.tryParse(text);
    if (v == null || v <= 0 || v * _unit.sqm > AdvisoryRepository.maxAreaSqm) return (ok: false, value: null);
    return (ok: true, value: v);
  }

  void _apply() {
    FocusScope.of(context).unfocus();
    final parsed = _parseArea();
    if (!parsed.ok) {
      // The limit in hectares comes from the server's limit in m² (10,000 m² = 1 ha), so the text cannot drift from it.
      setState(() => _areaError =
          'Nhập diện tích là số lớn hơn 0 (tối đa ${(AdvisoryRepository.maxAreaSqm / 10000).round()} ha).');
      return;
    }
    final value = parsed.value;
    ref.read(advisoryAreaProvider.notifier).save(value == null ? null : AreaInput(value, _unit));
    setState(() {
      _areaError = null;
      _query = AdvisoryQuery(
        diseaseId: widget.diseaseId,
        areaSqm: value == null ? null : value * _unit.sqm,
        growthStage: _crop == null || _crop == 'RICE' ? _stage : null,
        diagnosisCaseId: widget.diagnosisCaseId,
      );
    });
  }

  void _pickStage(String? stage) {
    _stage = stage;
    _apply();
  }

  /// Thêm cả bộ đề xuất bằng một lần bấm: hoặc mọi sản phẩm của bộ vào giỏ, hoặc không sản phẩm nào.
  Future<void> _addBundle(List<AdvisoryProduct> bundle) async {
    if (bundle.isEmpty || _addingId != null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _addingId = _bundleId);
    try {
      await ref.read(cartProvider.notifier).addPlans([
        for (final p in bundle)
          (
            storeProductId: p.storeProductId,
            lines: [for (final line in p.plan!.lines) (packagingId: line.packagingId, quantity: line.quantity)],
          ),
      ]);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('Đã thêm bộ đề xuất (${bundle.length} sản phẩm) vào giỏ hàng.'),
          action: SnackBarAction(label: 'Xem giỏ', onPressed: () => context.push(AppRoutes.cart)),
        ));
    } on CartPlanPartlyAdded catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('Chỉ thêm được một phần bộ đề xuất: ${e.cause.message} Bác xem lại giỏ hàng.'),
          action: SnackBarAction(label: 'Xem giỏ', onPressed: () => context.push(AppRoutes.cart)),
        ));
    } on ApiException catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Chưa thêm bộ đề xuất vào giỏ hàng: ${e.message}')));
    } finally {
      if (mounted) setState(() => _addingId = null);
    }
  }

  Future<void> _addToCart(AdvisoryProduct p) async {
    final plan = p.plan;
    if (plan == null || _addingId != null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _addingId = p.storeProductId);
    try {
      await ref.read(cartProvider.notifier).addPlan(
            storeProductId: p.storeProductId,
            lines: [for (final line in plan.lines) (packagingId: line.packagingId, quantity: line.quantity)],
          );
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('Đã thêm ${p.name} vào giỏ hàng.'),
          action: SnackBarAction(label: 'Xem giỏ', onPressed: () => context.push(AppRoutes.cart)),
        ));
    } on CartPlanPartlyAdded catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('Chỉ thêm được một phần ${p.name}: ${e.cause.message} Bác xem lại giỏ hàng.'),
          action: SnackBarAction(label: 'Xem giỏ', onPressed: () => context.push(AppRoutes.cart)),
        ));
    } on ApiException catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Chưa thêm ${p.name} vào giỏ hàng: ${e.message}')));
    } finally {
      if (mounted) setState(() => _addingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(advisoryRecommendationProvider(_query));
    final crop = result.valueOrNull?.problem.cropType;
    if (crop != null && crop != _crop) {
      // Ghi nhớ ngay trong lần dựng này để lần đổi diện tích sau không gửi giai đoạn cho cây không phải lúa.
      _crop = crop;
    }

    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: Text('Tư vấn vật tư', style: AppTextStyles.h3),
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 12),
            decoration: BoxDecoration(color: AppColors.surfaceSubtle, borderRadius: BorderRadius.circular(14)),
            child: const CartIconButton(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          result.when(
            loading: () => const SizedBox(height: 120, child: Center(child: CircularProgressIndicator())),
            error: (e, _) => SizedBox(
              height: 260,
              child: ErrorRetryWidget(error: e, onRetry: () => ref.invalidate(advisoryRecommendationProvider(_query))),
            ),
            data: (r) => _ProblemHeader(problem: r.problem, fromAi: widget.diagnosisCaseId != null),
          ),
          const SizedBox(height: 12),
          _FieldCard(
            controller: _areaCtrl,
            unit: _unit,
            stage: _stage,
            showStage: _crop == null || _crop == 'RICE',
            error: _areaError,
            onUnit: (u) => setState(() => _unit = u),
            onStage: _pickStage,
            onApply: _apply,
          ),
          const SizedBox(height: 12),
          if (result.hasValue) ..._sections(result.requireValue),
        ],
      ),
    );
  }

  List<Widget> _sections(AdvisoryRecommendation r) {
    final reason = emptyReasonText(r.emptyReason);
    final hasArea = r.areaSqm != null;
    Widget cards(String title, IconData icon, List<AdvisoryProduct> items, String key) => SectionCard(
          icon: icon,
          title: title,
          child: Column(
            key: Key(key),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final p in items)
                AdvisoryProductCard(
                  product: p,
                  hasArea: hasArea,
                  adding: _addingId == p.storeProductId,
                  onAdd: () => _addToCart(p),
                  onOpen: () => context.push('${AppRoutes.products}/${p.storeProductId}'),
                ),
            ],
          ),
        );

    return [
      if (r.hasProducts) ...[
        _BundleCard(
          bundle: r.suggestedBundle,
          hasArea: hasArea,
          adding: _addingId == _bundleId,
          onAdd: () => _addBundle(r.suggestedBundle),
        ),
        const SizedBox(height: 12),
      ],
      if (r.careGuidance.isNotEmpty) ...[
        SectionCard(
          icon: Icons.agriculture_outlined,
          title: 'Cách chăm sóc',
          child: Column(
            key: const Key('advisory_care'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < r.careGuidance.length; i++) ...[
                if (i > 0) const Divider(height: 20, color: AppColors.borderSubtle),
                _CareTile(t: r.careGuidance[i]),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      if (!r.hasProducts)
        SectionCard(
          icon: Icons.info_outline,
          title: 'Sản phẩm gợi ý',
          child: Text(reason ?? 'Chưa có sản phẩm gợi ý.',
              key: const Key('advisory_empty_reason'),
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
        ),
      if (r.protection.isNotEmpty) ...[
        cards('Thuốc bảo vệ thực vật', Icons.medical_services_outlined, r.protection, 'advisory_protection'),
        const SizedBox(height: 12),
      ],
      if (r.nutrition.isNotEmpty) ...[
        cards('Phân bón', Icons.grass_rounded, r.nutrition, 'advisory_nutrition'),
        const SizedBox(height: 12),
      ],
      Container(
        key: const Key('advisory_disclaimer'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: const Color(0xFFFFF8E1), borderRadius: BorderRadius.circular(14)),
        child: Text(
          r.safetyNote.isNotEmpty
              ? r.safetyNote
              : 'Đọc kỹ nhãn trước khi dùng, mang đồ bảo hộ, tuân thủ thời gian cách ly. Gợi ý chỉ mang tính tham khảo.',
          style: AppTextStyles.caption.copyWith(color: const Color(0xFF5D4037), height: 1.4),
        ),
      ),
    ];
  }
}

/// Bộ đề xuất: sản phẩm xếp đầu của mỗi nhóm, thêm vào giỏ bằng một lần bấm. Chưa có diện tích thì nhắc nhập.
class _BundleCard extends StatelessWidget {
  const _BundleCard({required this.bundle, required this.hasArea, required this.adding, required this.onAdd});

  final List<AdvisoryProduct> bundle;
  final bool hasArea;
  final bool adding;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final total = bundle.fold<double>(0, (sum, p) => sum + p.plan!.totalAmount);
    return SectionCard(
      icon: Icons.shopping_basket_outlined,
      title: 'Bộ đề xuất',
      child: Column(
        key: const Key('advisory_bundle'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (bundle.isEmpty)
            Text(
              hasArea
                  ? 'Chưa có sản phẩm nào vừa còn hàng vừa có số lượng cho ruộng của bạn. Bạn chọn từng sản phẩm bên dưới.'
                  : 'Có diện tích ruộng (bấm "Tính số lượng cần mua") thì thêm được cả bộ đề xuất vào giỏ bằng một lần bấm.',
              key: const Key('advisory_bundle_hint'),
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
            )
          else ...[
            Text('Sản phẩm được gợi ý đầu tiên của mỗi nhóm, đủ cho ruộng của bạn:',
                style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            for (final p in bundle)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• ${p.name}: ${p.plan!.lines.map((l) => '${l.quantity} × ${l.packagingName}').join(', ')}'
                  '  (${formatVnd(p.plan!.totalAmount)})',
                  style: AppTextStyles.bodySmall,
                ),
              ),
            const SizedBox(height: 4),
            Text('Các sản phẩm khác bên dưới dùng thay thế, không cần mua hết.',
                style: AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              key: const Key('advisory_add_bundle'),
              onPressed: adding ? null : onAdd,
              style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
              icon: adding
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.add_shopping_cart_rounded, size: 20),
              label: Text('Thêm bộ đề xuất vào giỏ · ${formatVnd(total)}'),
            ),
          ],
        ],
      ),
    );
  }
}

class _ProblemHeader extends StatelessWidget {
  const _ProblemHeader({required this.problem, required this.fromAi});

  final AdvisoryProblemDetail problem;
  final bool fromAi;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('advisory_problem_header'),
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusChip(text: ProblemType.label(problem.problemType), fg: AppColors.primaryDark, bg: AppColors.surface),
              if (fromAi) const StatusChip(text: 'Từ kết quả AI', fg: AppColors.primaryDark, bg: AppColors.surface),
            ],
          ),
          const SizedBox(height: 8),
          Text(problem.displayName, key: const Key('advisory_problem_name'), style: AppTextStyles.h2.copyWith(color: AppColors.primaryDark)),
          if (problem.symptoms != null && problem.symptoms!.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(problem.symptoms!, maxLines: 4, overflow: TextOverflow.ellipsis, style: AppTextStyles.bodySmall.copyWith(color: AppColors.primaryDark)),
          ],
        ],
      ),
    );
  }
}

/// Diện tích ruộng và giai đoạn lúa: hai điều kiện để tính số lượng và lọc sản phẩm. Cây khác lúa không có giai đoạn.
class _FieldCard extends StatelessWidget {
  const _FieldCard({
    required this.controller,
    required this.unit,
    required this.stage,
    this.showStage = true,
    required this.error,
    required this.onUnit,
    required this.onStage,
    required this.onApply,
  });

  final TextEditingController controller;
  final AreaUnit unit;
  final String? stage;
  final bool showStage;
  final String? error;
  final ValueChanged<AreaUnit> onUnit;
  final ValueChanged<String?> onStage;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      icon: Icons.crop_square_rounded,
      title: 'Ruộng của bạn',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Diện tích ruộng', style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          TextField(
            key: const Key('advisory_area'),
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => onApply(),
            maxLength: 12,
            decoration: InputDecoration(
              hintText: 'Ví dụ: 3',
              counterText: '',
              errorText: error,
              filled: true,
              fillColor: AppColors.surfaceSubtle,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final u in AreaUnit.values)
                ChoiceChip(
                  key: Key('advisory_unit_${u.name}'),
                  label: Text(u.label),
                  selected: unit == u,
                  showCheckmark: false,
                  selectedColor: AppColors.primaryLight,
                  onSelected: (_) => onUnit(u),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text('1 công = 1.000 m², 1 sào = 360 m².', style: AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
          if (showStage) ...[
          const SizedBox(height: 14),
          Text('Lúa đang ở giai đoạn', style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ChoiceChip(
                key: const Key('advisory_stage_any'),
                label: const Text('Chưa rõ'),
                selected: stage == null,
                showCheckmark: false,
                selectedColor: AppColors.primaryLight,
                onSelected: (_) => onStage(null),
              ),
              for (final s in GrowthStage.values)
                ChoiceChip(
                  key: Key('advisory_stage_$s'),
                  label: Text(GrowthStage.label(s)),
                  selected: stage == s,
                  showCheckmark: false,
                  selectedColor: AppColors.primaryLight,
                  onSelected: (_) => onStage(s),
                ),
            ],
          ),
          ],
          const SizedBox(height: 14),
          ElevatedButton(
            key: const Key('advisory_apply'),
            onPressed: onApply,
            style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
            child: const Text('Tính số lượng cần mua'),
          ),
        ],
      ),
    );
  }
}

class _CareTile extends StatelessWidget {
  const _CareTile({required this.t});

  final Treatment t;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            StatusChip(text: treatmentTypeLabel(t.type), fg: AppColors.primaryDark, bg: AppColors.primaryLight),
            Text(t.title, style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w700)),
          ],
        ),
        const SizedBox(height: 6),
        Text(t.instructions, style: AppTextStyles.bodySmall),
        if (t.precautions != null && t.precautions!.trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('Lưu ý: ${t.precautions}', style: AppTextStyles.caption.copyWith(color: AppColors.statusWarning)),
        ],
      ],
    );
  }
}
