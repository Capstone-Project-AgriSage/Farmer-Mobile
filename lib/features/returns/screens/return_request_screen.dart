import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import '../../ai_doctor/data/diagnosis_repository.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/money.dart';
import '../../../shared/widgets/empty_data_widget.dart';
import '../../../shared/widgets/error_retry_widget.dart';
import '../../../shared/widgets/shimmer_loading_widget.dart';
import '../../../data/models/address.dart';
import '../../orders/providers/order_providers.dart';
import '../../profile/providers/profile_providers.dart';
import '../../orders/widgets/order_widgets.dart' show formatDate;
import '../data/return_models.dart';
import '../data/return_repository.dart';
import '../providers/return_providers.dart';
import '../widgets/collection_method_field.dart';

export '../widgets/collection_method_field.dart' show defaultPickupAddress;

/// Chọn hàng, số lượng và lý do để gửi yêu cầu trả hàng cho một đơn.
class ReturnRequestScreen extends ConsumerStatefulWidget {
  const ReturnRequestScreen({super.key, required this.orderId});

  final String orderId;

  @override
  ConsumerState<ReturnRequestScreen> createState() =>
      _ReturnRequestScreenState();
}

class _ReturnRequestScreenState extends ConsumerState<ReturnRequestScreen> {
  final _note = TextEditingController();
  // FLOW_4 §6: mặc định cửa hàng cử nhân viên đến lấy; bác có thể chọn tự mang đến.
  String _method = ReturnCollection.staffPickup;
  // Địa chỉ bác chọn; null = địa chỉ mặc định trong sổ địa chỉ.
  String? _pickupAddressId;
  final Map<String, int> _units = {};
  final Map<String, String?> _reasons = {};
  bool _submitting = false;
  bool _showReasonErrors = false;
  XFile? _evidencePhoto;
  bool _showEvidenceError = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  List<ReturnSelection> _selections(Returnable r) => [
        for (final i in r.available)
          if ((_units[i.orderItemId] ?? 0) > 0)
            ReturnSelection(
                i, _units[i.orderItemId]!, _reasons[i.orderItemId] ?? ''),
      ];

  Future<void> _submit(Returnable r) async {
    final picked = _selections(r);
    if (picked.isEmpty) return;
    if (picked.any((s) => s.reasonCode.isEmpty)) {
      setState(() {
        _showReasonErrors = true;
        _error = null;
      });
      return;
    }
    if (_evidencePhoto == null) {
      setState(() {
        _showEvidenceError = true;
        _error = null;
      });
      return;
    }
    final lines = <ReturnLineRequest>[];
    for (final s in picked) {
      final part = ReturnLineRequest.allocate(s);
      if (part.isEmpty) {
        setState(() => _error =
            'Số lượng trả của "${s.item.productName}" không còn khả dụng. Vui lòng tải lại.');
        return;
      }
      lines.addAll(part);
    }

    final pickupAddress =
        _method == ReturnCollection.staffPickup ? _chosenAddress()?.id : null;
    if (_method == ReturnCollection.staffPickup && pickupAddress == null) {
      setState(() => _error =
          'Vui lòng thêm địa chỉ để cửa hàng đến lấy hàng, hoặc chọn tự mang đến.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final created = await ref.read(returnRepositoryProvider).create(
            orderId: widget.orderId,
            lines: lines,
            evidencePhoto: _evidencePhoto!,
            note: _note.text,
            collectionMethod: _method,
            pickupAddressId: pickupAddress,
          );
      if (!mounted) return;
      ref
        ..invalidate(returnableProvider(widget.orderId))
        ..invalidate(myReturnsProvider)
        ..invalidate(orderDetailProvider(widget.orderId));
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Đã gửi yêu cầu trả hàng cho cửa hàng.')));
      context.pushReplacement('/returns/${created.id}');
    } catch (error) {
      // Cả lỗi ngoài dự kiến (dữ liệu sai dạng...) cũng phải mở lại nút gửi.
      final e = ApiException.from(error);
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = e.message;
      });
      // Số liệu có thể đã đổi (vừa có yêu cầu khác): tải lại.
      if (e.statusCode == 422) {
        ref.invalidate(returnableProvider(widget.orderId));
      }
    }
  }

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

  Address? _chosenAddress() {
    final addresses =
        ref.read(addressesProvider).valueOrNull ?? const <Address>[];
    return addresses.where((a) => a.id == _pickupAddressId).firstOrNull ??
        defaultPickupAddress(addresses);
  }

  @override
  Widget build(BuildContext context) {
    final returnable = ref.watch(returnableProvider(widget.orderId));

    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(title: const Text('Yêu cầu trả hàng')),
      body: returnable.when(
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
            onRetry: () => ref.invalidate(returnableProvider(widget.orderId))),
        data: (r) => _content(r),
      ),
    );
  }

  Widget _content(Returnable r) {
    final items = r.available;
    if (items.isEmpty) {
      return EmptyDataWidget(
        key: Key(r.blockedReason != null ? 'ret_blocked' : 'ret_empty'),
        message: r.blockedReason ??
            'Đơn hàng này chưa có hàng nào có thể trả.\nChỉ trả được hàng đã giao hoặc đã nhận, và chưa trả hết.',
        fallbackIcon: Icons.assignment_return_outlined,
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
    final total = picked.fold<double>(0, (a, s) => a + s.value);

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
                  'Đơn ${r.orderNumber}. Chọn hàng muốn trả. Yêu cầu cần cửa hàng duyệt; sau khi duyệt, cửa hàng đến lấy hàng '
                  '(hoặc bạn mang đến) để kiểm tra và hoàn lại.\n'
                  'Cửa hàng nhận trả trong $returnWindowDays ngày kể từ ngày nhận hàng, nguyên quy cách bán (nguyên bao, chai…).',
                  style: AppTextStyles.bodySmall
                      .copyWith(color: AppColors.primaryDark),
                ),
              ),
              const SizedBox(height: 16),
              for (final i in items) ...[
                _ItemCard(
                  item: i,
                  packaging: packaging(i.orderItemId),
                  units: _units[i.orderItemId] ?? 0,
                  reason: _reasons[i.orderItemId],
                  showReasonError: _showReasonErrors,
                  onUnits: (v) => setState(() {
                    _units[i.orderItemId] = v;
                    _error = null;
                  }),
                  onReason: (v) => setState(() => _reasons[i.orderItemId] = v),
                ),
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 4),
              CollectionMethodField(
                method: _method,
                pickupOnly: true,
                selectedId: _pickupAddressId,
                enabled: !_submitting,
                onMethod: (m) => setState(() {
                  _method = m;
                  _error = null;
                }),
                onAddress: (id) => setState(() => _pickupAddressId = id),
              ),
              const SizedBox(height: 12),
              _EvidencePhotoField(
                photo: _evidencePhoto,
                enabled: !_submitting,
                showError: _showEvidenceError,
                onCamera: () => _pickEvidence(PhotoSource.camera),
                onGallery: () => _pickEvidence(PhotoSource.gallery),
                onRemove: () => setState(() => _evidencePhoto = null),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('ret_note'),
                controller: _note,
                maxLines: 3,
                maxLength: ReturnRepository.maxTextLength,
                decoration: const InputDecoration(
                  labelText: 'Ghi chú cho cửa hàng (tuỳ chọn)',
                  alignLabelWithHint: true,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Container(
                  key: const Key('ret_error'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.statusErrorSurface,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(_error!,
                      style: AppTextStyles.bodySmall
                          .copyWith(color: AppColors.statusError)),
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
                if (picked.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('Giá trị hàng trả (ước tính)',
                              style: AppTextStyles.bodySmall
                                  .copyWith(color: AppColors.textSecondary)),
                        ),
                        Text(formatVnd(total),
                            key: const Key('ret_total'),
                            style: AppTextStyles.bodyMedium
                                .copyWith(fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    key: const Key('ret_submit'),
                    onPressed:
                        picked.isEmpty || _submitting ? null : () => _submit(r),
                    child: _submitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : const Text('Gửi yêu cầu trả hàng'),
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

class _EvidencePhotoField extends StatelessWidget {
  const _EvidencePhotoField(
      {required this.photo,
      required this.enabled,
      required this.showError,
      required this.onCamera,
      required this.onGallery,
      required this.onRemove});

  final XFile? photo;
  final bool enabled;
  final bool showError;
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color:
                  showError ? AppColors.statusError : AppColors.borderSubtle),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Ảnh tình trạng hàng trả *',
              style: AppTextStyles.bodyMedium
                  .copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
              'Chụp rõ sản phẩm, lỗi hoặc hư hỏng để cửa hàng xem trước khi duyệt.',
              style: AppTextStyles.bodySmall
                  .copyWith(color: AppColors.textSecondary)),
          if (photo != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.file(File(photo!.path),
                    height: 140,
                    width: 140,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stack) => const SizedBox(
                        height: 140,
                        width: 140,
                        child: Icon(Icons.image_outlined)))),
            const SizedBox(height: 6),
            TextButton.icon(
                onPressed: enabled ? onRemove : null,
                icon: const Icon(Icons.close),
                label: const Text('Bỏ ảnh')),
          ] else ...[
            const SizedBox(height: 10),
            // The theme makes outlined buttons full width; side by side they need a finite minimum width.
            Row(children: [
              Expanded(
                  child: OutlinedButton.icon(
                      key: const Key('ret_evidence_camera'),
                      onPressed: enabled ? onCamera : null,
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Chụp ảnh'))),
              const SizedBox(width: 10),
              Expanded(
                  child: OutlinedButton.icon(
                      key: const Key('ret_evidence_gallery'),
                      onPressed: enabled ? onGallery : null,
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Chọn từ máy'))),
            ]),
          ],
          if (showError)
            Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Vui lòng chụp hoặc chọn ảnh tình trạng hàng.',
                    style: AppTextStyles.caption
                        .copyWith(color: AppColors.statusError))),
        ]),
      );
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.item,
    required this.packaging,
    required this.units,
    required this.reason,
    required this.showReasonError,
    required this.onUnits,
    required this.onReason,
  });

  final ReturnableItem item;
  final String? packaging;
  final int units;
  final String? reason;
  final bool showReasonError;
  final ValueChanged<int> onUnits;
  final ValueChanged<String?> onReason;

  @override
  Widget build(BuildContext context) {
    final id = item.orderItemId;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border:
            units > 0 ? Border.all(color: AppColors.primary, width: 1.5) : null,
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.045),
              blurRadius: 14,
              offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(item.productName,
              style: AppTextStyles.bodyMedium
                  .copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
            'Đã nhận ${formatReturnQty(item.fulfilled, item.conversion, packaging)} · '
            'có thể trả ${formatReturnQty(item.returnable, item.conversion, packaging)}',
            style:
                AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
          ),
          Text(
              'Đơn giá ${formatVnd(item.unitPrice)}${packaging != null ? ' / $packaging' : ''}',
              style:
                  AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
          if (item.deadline != null)
            Text('Trả đến hết ngày ${formatDate(item.deadline!)}',
                key: Key('ret_deadline_$id'),
                style: AppTextStyles.caption
                    .copyWith(color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          if (item.onlyFraction)
            Text(
              'Chỉ còn phần lẻ, không đủ một ${packaging ?? 'đơn vị bán'}. Cửa hàng chỉ nhận trả nguyên quy cách bán.',
              key: Key('ret_fraction_$id'),
              style: AppTextStyles.bodySmall
                  .copyWith(color: AppColors.statusWarning),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: Text('Số lượng trả',
                      style: AppTextStyles.bodySmall
                          .copyWith(color: AppColors.textSecondary)),
                ),
                IconButton.outlined(
                  key: Key('ret_minus_$id'),
                  tooltip: 'Giảm',
                  onPressed: units > 0 ? () => onUnits(units - 1) : null,
                  icon: const Icon(Icons.remove),
                ),
                SizedBox(
                  width: 44,
                  child: Text('$units',
                      key: Key('ret_qty_$id'),
                      textAlign: TextAlign.center,
                      style: AppTextStyles.bodyMedium
                          .copyWith(fontWeight: FontWeight.bold)),
                ),
                IconButton.outlined(
                  key: Key('ret_plus_$id'),
                  tooltip: 'Tăng',
                  onPressed:
                      units < item.maxUnits ? () => onUnits(units + 1) : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            if (units > 0) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: Key('ret_reason_$id'),
                initialValue: reason,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'Lý do trả',
                  errorText:
                      showReasonError && (reason == null || reason!.isEmpty)
                          ? 'Vui lòng chọn lý do'
                          : null,
                ),
                items: [
                  for (final c in ReturnReason.all)
                    DropdownMenuItem(
                        value: c, child: Text(ReturnReason.label(c))),
                ],
                onChanged: onReason,
              ),
            ],
          ],
        ],
      ),
    );
  }
}
