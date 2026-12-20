import 'dart:convert';
import 'package:image_picker/image_picker.dart';
import '../../ai_doctor/data/diagnosis_repository.dart';
import '../../returns/data/return_repository.dart';
import '../../returns/widgets/evidence_photo_field.dart';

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
import '../../profile/providers/profile_providers.dart';
import '../../orders/widgets/order_widgets.dart' show formatDate;
import '../../returns/data/return_models.dart';
import '../../returns/providers/return_providers.dart';
import '../../returns/widgets/collection_method_field.dart';
import '../data/exchange_models.dart';
import '../data/refund_banks.dart';
import '../widgets/refund_bank_fields.dart';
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
  XFile? _evidencePhoto;
  String? _evidenceUrl;
  bool _showEvidenceError = false;
  String? _error;

  /// Lần gửi trước: cùng nội dung thì dùng lại khoá, để bấm gửi lại sau lỗi mạng không tạo yêu cầu thứ hai.
  ({String signature, String key})? _attempt;

  /// Đổi tại nhà một chuyến (EXCHANGES.md, 2026-12-07): ứng dụng chỉ còn cách này; muốn đổi tại cửa hàng thì bác mang
  /// hàng đến, nhân viên tạo yêu cầu tại quầy.
  String _collection = ReturnCollection.staffPickup;
  String? _pickupAddressId;
  String _refundMethod = ExchangeRefundMethod.cashOnDelivery;
  final _bankName = TextEditingController();
  final _bankAccount = TextEditingController();
  final _bankHolder = TextEditingController();

  bool get _atHome => _collection == ReturnCollection.staffPickup;

  /// Cách đơn gốc đã thanh toán ([ExchangeOriginal]); null khi chưa tải xong.
  /// [watch] in build, read in a callback.
  String? _original({bool watch = false}) {
    final order = (watch ? ref.watch(orderDetailProvider(widget.orderId)) : ref.read(orderDetailProvider(widget.orderId))).valueOrNull;
    final payments =
        (watch ? ref.watch(orderPaymentsProvider(widget.orderId)) : ref.read(orderPaymentsProvider(widget.orderId))).valueOrNull;
    return ExchangeOriginal.of(
      isCredit: order?.isCredit,
      payments: payments == null ? null : [for (final p in payments.payments) (method: p.method, status: p.status)],
    );
  }

  /// Đơn đã trả qua payOS: cửa hàng chỉ hoàn bằng chuyển khoản.
  String _refundFor(String? original) =>
      original == ExchangeOriginal.online ? ExchangeRefundMethod.bankTransfer : _refundMethod;

  @override
  void dispose() {
    _reason.dispose();
    _bankName.dispose();
    _bankAccount.dispose();
    _bankHolder.dispose();
    super.dispose();
  }

  /// Địa chỉ đang chọn trong sổ địa chỉ (mặc định nếu chưa chọn).
  String? _chosenAddressId() {
    final addresses = ref.read(addressesProvider).valueOrNull ?? const [];
    return (addresses.where((a) => a.id == _pickupAddressId).firstOrNull ?? defaultPickupAddress(addresses))?.id;
  }

  bool _needsRefund() {
    final r = ref.read(exchangeableProvider(widget.orderId)).valueOrNull?.returnable;
    if (r == null || _replacements.isEmpty) return false;
    final selected = _selections(r);
    return selected.isNotEmpty && selected.fold<double>(0, (sum, s) => sum + s.value) >
        _replacements.fold<double>(0, (sum, c) => sum + c.estimate);
  }

  /// Điều còn thiếu của phần đổi tại nhà, bằng lời cho người dùng; null khi đủ.
  String? _atHomeProblem() {
    if (!_atHome) return null;
    if (_chosenAddressId() == null) return 'Thêm hoặc chọn địa chỉ để cửa hàng đến lấy hàng.';
    if (!_needsRefund() || _refundFor(_original()) != ExchangeRefundMethod.bankTransfer) return null;
    if (_bankName.text.trim().isEmpty || _bankHolder.text.trim().isEmpty) {
      return 'Nhập tên ngân hàng và tên chủ tài khoản để nhận tiền hoàn.';
    }
    if (!refundBanks.any((b) => b.name.toLowerCase() == _bankName.text.trim().toLowerCase())) return 'Chọn ngân hàng trong danh sách.';
    if (!RegExp(r'^[0-9]{6,30}$').hasMatch(_bankAccount.text.trim())) {
      return 'Số tài khoản gồm 6 đến 30 chữ số.';
    }
    return null;
  }

  List<ReturnSelection> _selections(Returnable r) => [
        for (final i in r.available)
          if ((_units[i.orderItemId] ?? 0) > 0)
            ReturnSelection(i, _units[i.orderItemId]!, 'OTHER'),
      ];

  // Legacy responses need order details; wait for IDs before allowing replacements.
  Set<String>? _excludedProducts() {
    final r = ref.read(exchangeableProvider(widget.orderId)).valueOrNull?.returnable;
    if (r == null) return null;
    final order = ref.read(orderDetailProvider(widget.orderId)).valueOrNull;
    final ids = <String>{};
    for (final selection in _selections(r)) {
      final item = selection.item;
      final id = item.storeProductId ??
          order?.items.where((line) => line.id == item.orderItemId).firstOrNull?.storeProductId;
      if (id == null || id.isEmpty) return null;
      ids.add(id);
    }
    return ids;
  }

  void _removeExcludedReplacements() {
    final excluded = _excludedProducts();
    _replacements.removeWhere((choice) => excluded == null || excluded.contains(choice.storeProductId));
  }

  Future<void> _addReplacement() async {
    final choice = await showModalBottomSheet<ReplacementChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => Consumer(builder: (context, ref, child) {
        ref.watch(exchangeableProvider(widget.orderId));
        ref.watch(orderDetailProvider(widget.orderId));
        final excluded = _excludedProducts();
        return ReplacementPickerSheet(
          validate: (choice) async {
            final candidate = List<ReplacementChoice>.of(_replacements);
            final at = candidate.indexWhere((r) => r.key == choice.key);
            if (at < 0) { candidate.add(choice); }
            else { candidate[at] = candidate[at].withQuantity(candidate[at].quantity + choice.quantity); }
            if (candidate.any((r) => r.quantity > maxReplacementQuantity)) {
              throw const ApiException(kind: ApiErrorKind.validation, message: 'Số lượng vượt giới hạn. Vui lòng giảm số lượng.');
            }
            await ref.read(exchangeRepositoryProvider).checkReplacements(widget.orderId, candidate);
          },
          maxQuantity: maxReplacementQuantity,
          excludedProductIds: excluded ?? const {},
          selectionAllowed: excluded != null,
        );
      }),
    );
    if (choice == null || !mounted) return;
    final excluded = _excludedProducts();
    if (excluded == null || excluded.contains(choice.storeProductId)) return;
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

  Future<void> _pickEvidence(PhotoSource source) async {
    try {
      final photo = await ref.read(photoPickerProvider).pick(source);
      if (photo == null || !mounted) return;
      final problem = DiagnosisRepository.validatePhoto(photo);
      if (problem != null) {
        setState(() => _error = problem);
        return;
      }
      setState(() {
        _evidencePhoto = XFile(photo.path, name: photo.name);
        _evidenceUrl = null;
        _showEvidenceError = false;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() =>
            _error = 'Không mở được máy ảnh hoặc thư viện. Vui lòng thử lại.');
      }
    }
  }

  Future<void> _submit(Returnable r) async {
    if (_submitting) return;
    setState(_removeExcludedReplacements);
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
    if (_evidencePhoto == null) {
      setState(() { _showEvidenceError = true; _error = 'Vui lòng chụp hoặc chọn ảnh tình trạng hàng đổi.'; });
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
    final atHomeProblem = _atHomeProblem();
    if (atHomeProblem != null) {
      setState(() => _error = atHomeProblem);
      return;
    }
    final replacements = List<ReplacementChoice>.of(_replacements);
    final method = _atHome ? ExchangeMethod.atHome : ExchangeMethod.inStore;
    final addressId = _atHome ? _chosenAddressId() : null;
    final refundMethod = _atHome && _needsRefund() ? _refundFor(_original()) : null;
    final bank = _atHome && refundMethod == ExchangeRefundMethod.bankTransfer
        ? ExchangeRefundBank(bankName: _bankName.text, accountNumber: _bankAccount.text, accountHolder: _bankHolder.text)
        : null;

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      _evidenceUrl ??= await ref.read(returnRepositoryProvider).uploadEvidence(_evidencePhoto!);
      final signature = jsonEncode(ExchangeRepository.body(
        orderId: widget.orderId,
        requestKey: '',
        evidenceImageUrl: _evidenceUrl,
        reason: reason,
        lines: lines,
        replacements: replacements,
        method: method,
        pickupAddressId: addressId,
        refundMethod: refundMethod,
        refundBank: bank,
      ));
      if (_attempt?.signature != signature) {
        _attempt = (signature: signature, key: newRequestKey());
      }

      final created = await ref.read(exchangeRepositoryProvider).create(
            orderId: widget.orderId,
            requestKey: _attempt!.key,
            evidenceImageUrl: _evidenceUrl,
            reason: reason,
            lines: lines,
            replacements: replacements,
            method: method,
            pickupAddressId: addressId,
            refundMethod: refundMethod,
            refundBank: bank,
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
    _removeExcludedReplacements();
    String? packaging(String itemId) {
      for (final l in names?.items ?? const []) {
        if (l.id == itemId) return l.packagingName;
      }
      return null;
    }

    final original = _original(watch: true);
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
                  'Đơn ${r.orderNumber}. Chọn hàng muốn đổi lại và hàng muốn nhận. Sau khi cửa hàng duyệt, nhân viên '
                  'giao hàng mới và nhận hàng cũ trong cùng một chuyến. Khi giao, nhân viên gọi video để cửa hàng kiểm tra '
                  'hàng cũ: đạt hết thì đổi, có món không đạt thì chưa đổi lần này.\n'
                  'Muốn đổi tại cửa hàng: bác mang hàng đến, nhân viên làm thủ tục tại quầy.\n'
                  'Cửa hàng nhận đổi trong $returnWindowDays ngày kể từ ngày nhận hàng, nguyên quy cách bán (nguyên bao, chai…).',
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
                    _removeExcludedReplacements();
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
              EvidencePhotoField(
                action: 'đổi', photo: _evidencePhoto, enabled: !_submitting,
                showError: _showEvidenceError,
                onCamera: () => _pickEvidence(PhotoSource.camera),
                onGallery: () => _pickEvidence(PhotoSource.gallery),
                onRemove: () => setState(() { _evidencePhoto = null; _evidenceUrl = null; }),
              ),
              const SizedBox(height: 16),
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
              const SizedBox(height: 8),
              const _StepTitle('4. Cách đổi hàng'),
              CollectionMethodField(
                method: _collection,
                pickupOnly: true,
                selectedId: _pickupAddressId,
                enabled: !_submitting,
                text: CollectionFieldText.exchange,
                keyPrefix: 'exc',
                onMethod: (m) => setState(() {
                  _collection = m;
                  _error = null;
                }),
                onAddress: (id) => setState(() => _pickupAddressId = id),
              ),
              if (_atHome && picked.isNotEmpty && _replacements.isNotEmpty && difference < 0) ...[
                const SizedBox(height: 12),
                _RefundChoice(
                  original: original,
                  method: _refundFor(original),
                  enabled: !_submitting,
                  bankName: _bankName,
                  bankAccount: _bankAccount,
                  bankHolder: _bankHolder,
                  dearer: picked.isNotEmpty && _replacements.isNotEmpty && difference > 0,
                  onMethod: (m) => setState(() {
                    _refundMethod = m;
                    _error = null;
                  }),
                  onChanged: () => setState(() => _error = null),
                ),
              ],
              if (_atHome && picked.isNotEmpty && _replacements.isNotEmpty && difference >= 0)
                Padding(padding: const EdgeInsets.only(top: 12), child: Text(
                  difference == 0 ? 'Đổi ngang giá, không cần thông tin nhận tiền hoàn.' :
                  (original == ExchangeOriginal.credit ? 'Phần chênh lệch được cộng vào nợ nếu còn đủ hạn mức.' : 'Hàng mới ước tính đắt hơn: bạn trả chênh lệch qua payOS sau khi cửa hàng duyệt.'),
                  key: const Key('exc_refund_hint'))),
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
                  _TotalRow(differenceText(difference, onCredit: original == ExchangeOriginal.credit), formatVnd(difference.abs()),
                      bold: true, valueKey: const Key('exc_difference')),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Cửa hàng chốt giá khi nhận yêu cầu. Giá trị hàng đổi lại trả cho hàng mới trước; '
                      '${original == ExchangeOriginal.credit ? 'đơn mua ghi nợ thì phần chênh lệch cộng vào hoặc trừ bớt nợ (phải còn hạn mức).' : 'hàng mới đắt hơn thì bạn trả thêm qua payOS trước khi giao.'}',
                      key: const Key('exc_money_rule'),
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

/// Đổi tại nhà: nếu cửa hàng phải hoàn tiền (hàng mới rẻ hơn) thì nhận thế nào. Hàng mới đắt hơn thì trả qua payOS.
class _RefundChoice extends StatelessWidget {
  const _RefundChoice({
    required this.original,
    required this.method,
    required this.enabled,
    required this.bankName,
    required this.bankAccount,
    required this.bankHolder,
    required this.dearer,
    required this.onMethod,
    required this.onChanged,
  });

  /// [ExchangeOriginal] của đơn gốc; null khi chưa biết (hiện như đơn trả tiền mặt).
  final String? original;
  final String method;
  final bool enabled;
  final TextEditingController bankName;
  final TextEditingController bankAccount;
  final TextEditingController bankHolder;

  /// Ước tính hàng mới đắt hơn: nhắc trả chênh lệch qua payOS.
  final bool dearer;
  final ValueChanged<String> onMethod;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final transfer = method == ExchangeRefundMethod.bankTransfer;
    final credit = original == ExchangeOriginal.credit;
    final online = original == ExchangeOriginal.online;
    // A Material (not a coloured Container) so the radio tiles keep their ink.
    return Material(
      key: const Key('exc_refund'),
      color: AppColors.surfaceSecondary,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Nhận tiền hoàn chênh lệch', style: AppTextStyles.labelLarge),
            const SizedBox(height: 4),
            Text(
              credit
                  ? (dearer
                      ? 'Đơn mua ghi nợ: hàng mới đắt hơn thì phần chênh lệch được cộng vào nợ (phải còn đủ hạn mức).'
                      : 'Đơn mua ghi nợ: hàng mới rẻ hơn thì phần chênh lệch trừ vào nợ còn lại của đơn. Nếu nợ còn ít hơn, '
                          'cửa hàng chuyển khoản phần dư: khi đó chọn Chuyển khoản.')
                  : online
                      ? (dearer
                          ? 'Đơn đã trả qua payOS: hàng mới đắt hơn thì bạn trả thêm phần chênh lệch qua payOS sau khi cửa hàng '
                              'duyệt (trong 3 ngày). Nếu cửa hàng phải hoàn tiền thì chuyển khoản vào tài khoản dưới đây.'
                          : 'Đơn đã trả qua payOS: cửa hàng chuyển khoản phần chênh lệch vào tài khoản của bạn.')
                      : dearer
                          ? 'Hàng mới ước tính đắt hơn: bạn thanh toán phần chênh lệch qua payOS sau khi cửa hàng duyệt '
                              '(trong 3 ngày). Lựa chọn dưới đây chỉ dùng nếu cửa hàng phải hoàn tiền.'
                          : 'Chỉ dùng khi hàng mới rẻ hơn hàng đổi lại. Nếu hàng mới đắt hơn, bạn thanh toán phần chênh lệch qua payOS.',
              key: const Key('exc_refund_hint'),
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
            ),
            RadioGroup<String>(
              groupValue: method,
              onChanged: (v) {
                if (enabled && v != null) onMethod(v);
              },
              child: Column(
                children: [
                  // An online original is refunded by transfer only; a credit one first reduces the debt.
                  if (!online)
                    RadioListTile<String>(
                      key: const Key('exc_refund_cash'),
                      contentPadding: EdgeInsets.zero,
                      enabled: enabled,
                      value: ExchangeRefundMethod.cashOnDelivery,
                      title: Text(credit ? 'Trừ vào nợ' : 'Tiền mặt'),
                      subtitle: Text(credit
                          ? 'Phần chênh lệch trừ vào nợ còn lại của đơn này'
                          : 'Nhân viên giao hàng đưa tiền khi đổi xong, bạn ký nhận'),
                    ),
                  RadioListTile<String>(
                    key: const Key('exc_refund_transfer'),
                    contentPadding: EdgeInsets.zero,
                    enabled: enabled,
                    value: ExchangeRefundMethod.bankTransfer,
                    title: const Text('Chuyển khoản'),
                    subtitle: const Text('Cửa hàng chuyển vào tài khoản của bạn và gửi ảnh chuyển khoản'),
                  ),
                ],
              ),
            ),
            if (transfer) ...[
              const SizedBox(height: 8),
              RefundBankFields(bankName: bankName, account: bankAccount, holder: bankHolder, enabled: enabled, onChanged: onChanged),
              const SizedBox(height: 4),
              Text('Thông tin này chỉ dùng để cửa hàng hoàn tiền cho lần đổi hàng này.',
                  style: AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
            ],
          ],
        ),
      ),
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
          if (item.deadline != null)
            Text('Đổi đến hết ngày ${formatDate(item.deadline!)}',
                key: Key('exc_deadline_$id'),
                style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          if (item.onlyFraction)
            Text(
              'Chỉ còn phần lẻ, không đủ một ${packaging ?? 'đơn vị bán'}. Cửa hàng chỉ nhận đổi nguyên quy cách bán.',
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
