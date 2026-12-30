import 'dart:async';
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
import '../../orders/data/credit_plan.dart';
import '../../orders/data/order_models.dart';
import '../../orders/widgets/order_widgets.dart';
import '../data/debt_models.dart';
import '../providers/debt_providers.dart';
import '../../payment/providers/payment_providers.dart';
import '../../payment/widgets/payment_actions.dart';

/// Cách trả nợ.
enum RepayMode {
  /// Nhập một số tiền, backend trừ vào khoản đến hạn sớm nhất trước.
  oldestFirst,

  /// Nông dân tự chọn khoản và số tiền trả cho từng khoản.
  choose,
}

/// Trả nợ qua payOS, rồi sang màn quét QR. Hai cách: nhập một số tiền và xem trước
/// tiền sẽ trừ vào khoản nào (khoản đến hạn sớm nhất trước), hoặc tự chọn khoản và số
/// tiền cho từng khoản (tiền chỉ trừ vào đúng các khoản đó).
class DebtRepayScreen extends ConsumerStatefulWidget {
  const DebtRepayScreen({
    super.key,
    this.initialAmount,
    this.initialEntryId,
    @visibleForTesting this.previewDelay = const Duration(milliseconds: 500),
  });

  /// Số tiền gợi ý ban đầu cho cách "trừ khoản đến hạn trước".
  final int? initialAmount;

  /// Mở từ chi tiết một khoản nợ: chọn sẵn khoản này với toàn bộ số còn nợ.
  final String? initialEntryId;
  final Duration previewDelay;

  @override
  ConsumerState<DebtRepayScreen> createState() => _DebtRepayScreenState();
}

class _DebtRepayScreenState extends ConsumerState<DebtRepayScreen> {
  late final TextEditingController _controller;
  Timer? _debounce;
  Timer? _selectionTimer;
  bool _selectionReady = false;

  void _selectionChanged() {
    _selectionTimer?.cancel();
    setState(() => _selectionReady = false);
    _selectionTimer = Timer(widget.previewDelay, () {
      if (mounted) setState(() => _selectionReady = true);
    });
  }
  int? _previewAmount;
  late RepayMode _mode;

  /// Chế độ chọn khoản: số tiền nhập cho từng khoản (theo id khoản nợ).
  final Map<String, TextEditingController> _picked = {};
  bool _prefilled = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialAmount;
    _controller = TextEditingController(
        text: initial != null && initial > 0 ? formatMoneyInput(initial) : '');
    _previewAmount = initial != null && initial > 0 ? initial : null;
    _mode = widget.initialEntryId != null ? RepayMode.choose : RepayMode.oldestFirst;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _selectionTimer?.cancel();
    _controller.dispose();
    for (final c in _picked.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _pickedFor(String id) =>
      _picked.putIfAbsent(id, TextEditingController.new);

  void _setPicked(String id, int value) {
    final c = _pickedFor(id);
    c.text = formatMoneyInput(value);
    c.selection = TextSelection.collapsed(offset: c.text.length);
    _selectionChanged();
  }

  /// Mở từ chi tiết khoản nợ: điền sẵn toàn bộ số còn nợ của khoản đó, một lần.
  void _prefill(List<DebtEntrySummary> entries) {
    if (_prefilled) return;
    _prefilled = true;
    final id = widget.initialEntryId;
    if (id == null) return;
    for (final e in entries) {
      if (e.id == id && isWholeDong(e.outstandingAmount) && e.outstandingAmount > 0) {
        _pickedFor(id).text = formatMoneyInput(e.outstandingAmount.toInt());
      }
    }
  }

  List<_ChoiceRow> _rows(List<DebtEntrySummary> entries) => [
        for (final e in entries) _ChoiceRow.of(e, _picked[e.id]?.text ?? ''),
      ];

  int? get _amount => parseWholeDongInput(_controller.text);

  void _onChanged(String _) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(widget.previewDelay, () {
      if (!mounted) return;
      final a = _amount;
      setState(() => _previewAmount = a != null && a > 0 ? a : null);
    });
  }

  void _setAmount(int value) {
    _debounce?.cancel();
    _controller.text = formatMoneyInput(value);
    _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
    setState(() => _previewAmount = value);
  }

  String? _validate(int? amount, double balance) {
    if (_controller.text.isEmpty) return null;
    if (amount == null || amount <= 0) return 'Vui lòng nhập số tiền hợp lệ';
    if (amount > balance) {
      return 'Số tiền vượt quá tổng nợ (${formatVnd(balance)})';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(debtSyncProvider);
    final account = ref.watch(debtAccountProvider);

    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(
        title: const Text('Trả nợ'),
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: account.when(
        loading: () => ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: const [
            ShimmerLoadingWidget(height: 110, borderRadius: 18),
            SizedBox(height: 16),
            ShimmerLoadingWidget(height: 200, borderRadius: 18),
          ],
        ),
        error: (e, _) => ErrorRetryWidget(
            error: e, onRetry: () => ref.invalidate(debtAccountProvider)),
        data: (a) {
          if (a != null && !isWholeDong(a.currentBalance)) {
            return const EmptyDataWidget(
              message: 'Dư nợ cần được cửa hàng đối soát về số tiền nguyên đồng trước khi thanh toán.',
              fallbackIcon: Icons.info_outline,
            );
          }
          if (a == null || !a.hasDebt) {
            return const EmptyDataWidget(
              message: 'Bạn không còn khoản nợ nào cần thanh toán.',
              fallbackIcon: Icons.check_circle_outline,
            );
          }
          return _form(a);
        },
      ),
    );
  }

  Widget _form(DebtAccount account) {
    final balance = account.currentBalance;
    final amount = _amount;
    final error = _validate(amount, balance);
    final valid = amount != null && amount > 0 && error == null;
    final preview = valid && _mode != RepayMode.choose && _previewAmount == amount
        ? ref.watch(allocationPreviewProvider(amount)).asData?.value
        : null;
    final reconciled = preview != null &&
        preview.amount == amount &&
        preview.unallocatedAmount == 0 &&
        preview.allocations.every((a) => a.allocatedAmount > 0 &&
            isWholeDong(a.allocatedAmount) && a.allocatedAmount <= a.outstandingAmount) &&
        preview.allocations.fold<double>(0, (sum, a) => sum + a.allocatedAmount) == amount;
    final fullAmount = balance.toInt();

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              SectionCard(
                icon: Icons.account_balance_wallet_outlined,
                title: 'Tổng nợ hiện tại',
                child: Column(
                  children: [
                    InfoRow('Còn phải trả', formatVnd(balance),
                        bold: true, valueKey: const Key('repay_balance')),
                    if (account.hasOverdue)
                      InfoRow('Trong đó quá hạn', formatVnd(account.overdueAmount),
                          valueColor: AppColors.debtOverdue),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _ModeSwitch(
                mode: _mode,
                onChanged: (m) => setState(() => _mode = m),
              ),
              const SizedBox(height: 16),
              if (_mode == RepayMode.choose)
                ..._chooseSection()
              else ...[
              Container(
                padding: const EdgeInsets.all(16),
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: AppColors.primaryLight,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.payments_outlined,
                              size: 18, color: AppColors.primary),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('Số tiền muốn trả',
                              style: AppTextStyles.h4.copyWith(fontSize: 15)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      key: const Key('repay_amount'),
                      controller: _controller,
                      keyboardType: TextInputType.number,
                      inputFormatters: const [
                        WholeDongInputFormatter(maxDigits: 12),
                      ],
                      onChanged: _onChanged,
                      style: AppTextStyles.h3,
                      decoration: InputDecoration(
                        hintText: '0',
                        suffixText: 'đ',
                        errorMaxLines: 2,
                        errorText: error,
                      ),
                    ),
                    if (valid)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(formatVnd(amount),
                            key: const Key('repay_amount_text'),
                            style: AppTextStyles.bodySmall
                                .copyWith(color: AppColors.primary, fontWeight: FontWeight.w600)),
                      ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ActionChip(
                          key: const Key('repay_full'),
                          shape: const StadiumBorder(),
                          backgroundColor: AppColors.primaryLight,
                          side: BorderSide.none,
                          avatar: const Icon(Icons.done_all_rounded,
                              size: 18, color: AppColors.primary),
                          label: const Text('Trả hết nợ'),
                          onPressed: () => _setAmount(fullAmount),
                        ),
                        if (account.hasOverdue && isWholeDong(account.overdueAmount) && account.overdueAmount > 0)
                          ActionChip(
                            key: const Key('repay_overdue'),
                            shape: const StadiumBorder(),
                            backgroundColor: AppColors.statusErrorSurface,
                            side: BorderSide.none,
                            avatar: const Icon(Icons.warning_amber_rounded,
                                size: 18, color: AppColors.debtOverdue),
                            label: const Text('Trả khoản quá hạn'),
                            onPressed: () => _setAmount(account.overdueAmount.toInt()),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (preview != null && !reconciled)
                Text('Số dư có thể đã thay đổi. Vui lòng tải lại công nợ trước khi thanh toán.',
                    style: AppTextStyles.bodySmall.copyWith(color: AppColors.debtOverdue)),
              if (valid && _previewAmount == amount)
                _Preview(amount: amount)
              else if (valid)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(
                      child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2))),
                )
              else if (_controller.text.isEmpty)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.info_outline_rounded,
                          size: 20, color: AppColors.primaryDark),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Nhập số tiền để xem khoản nợ nào sẽ được trừ. Cách này trừ vào khoản đến hạn sớm nhất trước; muốn trả đúng khoản nào thì chọn "Chọn khoản nợ".',
                          style: AppTextStyles.bodySmall.copyWith(color: AppColors.primaryDark),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 20,
                  offset: const Offset(0, -6))
            ],
          ),
          child: SafeArea(
            top: false,
            child: _mode == RepayMode.choose
                ? _chooseSubmit()
                : SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                key: const Key('repay_submit'),
                onPressed: valid && reconciled
                    ? () => openPayosPayment(
                          router: GoRouter.of(context),
                          messenger: ScaffoldMessenger.of(context),
                          start: () => ref
                              .read(paymentLauncherProvider)
                              .startDebtRepayment(amount, expectedVersion: preview.accountVersion),
                        )
                    : null,
                icon: const Icon(Icons.qr_code_2),
                label: FittedBox(
                  child: Text(valid
                      ? 'Thanh toán ${formatVnd(amount)} qua payOS'
                      : 'Thanh toán qua payOS'),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Chế độ chọn khoản: danh sách khoản còn nợ, mỗi khoản một ô số tiền, và tổng trả.
  List<Widget> _chooseSection() {
    final entries = ref.watch(openDebtEntriesProvider);
    return [
      Text(
        'Nhập số tiền trả cho từng khoản. Tiền chỉ trừ vào đúng các khoản bạn chọn.',
        style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary),
      ),
      const SizedBox(height: 12),
      ...entries.when(
        loading: () => const [
          ShimmerLoadingWidget(height: 96, borderRadius: 18),
          SizedBox(height: 12),
          ShimmerLoadingWidget(height: 96, borderRadius: 18),
        ],
        error: (e, _) => [
          ErrorRetryWidget(
              error: e, onRetry: () => ref.invalidate(openDebtEntriesProvider)),
        ],
        data: (list) {
          _prefill(list);
          if (list.isEmpty) {
            return [
              Text('Bạn không còn khoản nợ nào để chọn.',
                  key: const Key('choose_empty'),
                  style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
            ];
          }
          final rows = _rows(list);
          final parts = {for (final r in rows) if (r.amount > 0) r.entry.id: r.amount};
          final eligible = rows.where((r) => r.amount > 0 &&
              (r.entry.interest.planType == CreditPlanType.installments ||
               r.entry.interest.planType == CreditPlanType.seasonEnd)).length;
          final joint = _selectionReady && parts.isNotEmpty && rows.every((r) => r.problem == null)
              ? ref.watch(selectedPreviewProvider(jsonEncode(parts))).asData?.value
              : null;
          final total = rows.fold<int>(0, (sum, r) => sum + r.amount);
          return [
            if (joint != null) _splitSummary(joint),
            for (final r in rows) ...[
              _ChoiceTile(
                showSaving: eligible == 1 && joint?.interestSaved == null,
                row: r,
                controller: _pickedFor(r.entry.id),
                onChanged: _selectionChanged,
                onFull: () => _setPicked(r.entry.id, r.cap),
              ),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text('Tổng trả lần này',
                      style: AppTextStyles.bodySmall
                          .copyWith(color: AppColors.textSecondary)),
                ),
                Text(formatVnd(total),
                    key: const Key('choose_total'),
                    style: AppTextStyles.h4.copyWith(color: AppColors.primaryDark)),
              ],
            ),
          ];
        },
      ),
    ];
  }

  Widget _chooseSubmit() {
    final list = ref.watch(openDebtEntriesProvider).valueOrNull ?? const [];
    final rows = _rows(list);
    final total = rows.fold<int>(0, (sum, r) => sum + r.amount);
    final valid = total > 0 && rows.every((r) => r.problem == null);
    final choices = [
      for (final r in rows)
        if (r.amount > 0) DebtChoice(debtEntryId: r.entry.id, amount: r.amount),
    ];
    final parts = {for (final choice in choices) choice.debtEntryId: choice.amount};
    final provider = selectedPreviewProvider(jsonEncode(parts));
    final preview = valid && choices.isNotEmpty && _selectionReady ? ref.watch(provider) : null;
    final data = preview?.asData?.value;
    final reconciled = (data != null && data.amount == total &&
        data.unallocatedAmount == 0 && data.allocations.length == parts.length &&
        data.allocations.every((a) => a.allocatedAmount > 0 && isWholeDong(a.allocatedAmount) &&
            a.allocatedAmount <= a.outstandingAmount && a.allocatedAmount == parts[a.debtEntryId]) &&
        data.allocations.map((a) => a.debtEntryId).toSet().length == parts.length &&
        data.allocations.fold<double>(0, (sum, a) => sum + a.allocatedAmount) == total);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (valid && choices.isNotEmpty && !reconciled)
        Padding(padding: const EdgeInsets.only(bottom: 8), child: preview?.hasError == true || data != null
            ? TextButton(key: const Key('choose_preview_retry'), onPressed: () => ref.invalidate(provider),
                child: const Text('Chưa đối soát được phân bổ. Thử lại'))
            : const Text('Đang đối soát phân bổ…', key: Key('choose_preview_pending'))),
      SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        key: const Key('choose_submit'),
        onPressed: valid && reconciled
            ? () => openPayosPayment(
                  router: GoRouter.of(context),
                  messenger: ScaffoldMessenger.of(context),
                  start: () => ref
                      .read(paymentLauncherProvider)
                      .startDebtRepayment(total, choices: choices, expectedVersion: data.accountVersion),
                )
            : null,
        icon: const Icon(Icons.qr_code_2),
        label: FittedBox(
          child: Text(valid
              ? 'Thanh toán ${formatVnd(total)} qua payOS'
              : 'Thanh toán qua payOS'),
        ),
      ),
      ),
    ]);
  }
}

/// Chuyển giữa hai cách trả nợ.
class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.mode, required this.onChanged});

  final RepayMode mode;
  final ValueChanged<RepayMode> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: SegmentedButton<RepayMode>(
          key: const Key('repay_mode'),
          showSelectedIcon: false,
          // Cách đang chọn phải nhìn ra ngay.
          style: SegmentedButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: AppColors.textSecondary,
            selectedBackgroundColor: AppColors.primary,
            selectedForegroundColor: Colors.white,
            side: const BorderSide(color: AppColors.borderSubtle),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          ),
          segments: const [
            ButtonSegment(
              value: RepayMode.oldestFirst,
              icon: Icon(Icons.schedule_rounded, size: 18),
              label: Text('Trừ khoản đến hạn trước',
                  key: Key('repay_mode_oldest'), textAlign: TextAlign.center),
            ),
            ButtonSegment(
              value: RepayMode.choose,
              icon: Icon(Icons.checklist_rounded, size: 18),
              label: Text('Chọn khoản nợ',
                  key: Key('repay_mode_choose'), textAlign: TextAlign.center),
            ),
          ],
          selected: {mode},
          onSelectionChanged: (s) => onChanged(s.first),
        ),
      );
}

/// Một khoản nợ ở chế độ chọn khoản, với số tiền đang nhập và lỗi nếu có.
class _ChoiceRow {
  const _ChoiceRow(this.entry, this.text, this.amount, this.problem);

  final DebtEntrySummary entry;
  final String text;

  /// Số tiền hợp lệ sẽ trả cho khoản này; 0 nếu bỏ trống hoặc sai.
  final int amount;

  /// Lỗi của số đang nhập; null = hợp lệ hoặc bỏ trống.
  final String? problem;

  /// A fractional backend balance requires reconciliation; never silently floor it.
  int get cap => isWholeDong(entry.outstandingAmount) ? entry.outstandingAmount.toInt() : 0;

  factory _ChoiceRow.of(DebtEntrySummary e, String text) {
    if (text.isEmpty) return _ChoiceRow(e, text, 0, null);
    if (!isWholeDong(e.outstandingAmount)) return _ChoiceRow(e, text, 0, 'Khoản nợ cần cửa hàng đối soát về số tiền nguyên đồng.');
    final n = parseWholeDongInput(text);
    final cap = e.outstandingAmount.toInt();
    if (n == null || n < 0) return _ChoiceRow(e, text, 0, 'Vui lòng nhập số tiền hợp lệ');
    if (n > cap) return _ChoiceRow(e, text, 0, 'Không trả quá ${formatVnd(cap)} cho khoản này');
    return _ChoiceRow(e, text, n, null);
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.showSaving,
    required this.row,
    required this.controller,
    required this.onChanged,
    required this.onFull,
  });

  final bool showSaving;
  final _ChoiceRow row;
  final TextEditingController controller;
  final VoidCallback onChanged;
  final VoidCallback onFull;

  @override
  Widget build(BuildContext context) {
    final e = row.entry;
    final overdue = e.isOverdue && !e.isClosed;
    final picked = row.amount > 0;
    return Container(
      key: Key('choose_entry_${e.id}'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: picked ? AppColors.primary : Colors.transparent,
          width: 1.5,
        ),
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        [e.orderNumber ?? e.entryNumber, e.interest.installmentText]
                            .whereType<String>()
                            .join(' · '),
                        style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      'Hạn ${formatDate(e.dueDate)}${overdue ? ' · quá hạn ${e.overdueDays} ngày' : ''}',
                      style: AppTextStyles.caption.copyWith(
                          color: overdue ? AppColors.debtOverdue : AppColors.textMuted,
                          fontWeight: overdue ? FontWeight.w600 : null),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Còn nợ',
                      style: AppTextStyles.caption.copyWith(color: AppColors.textMuted)),
                  Text(formatVnd(e.outstandingAmount),
                      style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
            ],
          ),
          if (!isWholeDong(e.outstandingAmount))
            const Text('Khoản nợ cần cửa hàng đối soát về số tiền nguyên đồng.'),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: Key('choose_amount_${e.id}'),
                  controller: controller,
                  keyboardType: TextInputType.number,
                  inputFormatters: const [
                    WholeDongInputFormatter(maxDigits: 12),
                  ],
                  onChanged: (_) => onChanged(),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Số tiền trả',
                    suffixText: 'đ',
                    // Ô chỉ nhận chữ số: đọc lại số có dấu chấm cho dễ nhìn.
                    helperText: row.amount > 0 ? formatVnd(row.amount) : null,
                    helperStyle: AppTextStyles.caption.copyWith(
                        color: AppColors.primary, fontWeight: FontWeight.w600),
                    errorMaxLines: 2,
                    errorText: row.problem,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: TextButton(
                  key: Key('choose_full_${e.id}'),
                  onPressed: row.cap > 0 ? onFull : null,
                  child: const Text('Trả hết'),
                ),
              ),
            ],
          ),
          if (showSaving && row.amount > 0 && row.problem == null) _PrepaySaving(entry: e, amount: row.amount),
        ],
      ),
    );
  }
}

/// "Trả bớt": với nợ trả cuối vụ hoặc trả góp, trả sớm một phần thì các tháng sau bớt lãi.
class _PrepaySaving extends ConsumerWidget {
  const _PrepaySaving({required this.entry, required this.amount});

  final DebtEntrySummary entry;
  final int amount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = entry.interest.planType;
    if (plan != CreditPlanType.seasonEnd && plan != CreditPlanType.installments) {
      return const SizedBox.shrink();
    }
    final p = ref.watch(prepayPreviewProvider((entryId: entry.id, amount: amount))).valueOrNull;
    if (p == null) return const SizedBox.shrink();
    final style = AppTextStyles.caption.copyWith(color: AppColors.textSecondary, height: 1.4);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text.rich(
        key: Key('prepay_saving_${entry.id}'),
        TextSpan(style: style, children: [
          if (p.toInterest > 0)
            TextSpan(
                text: '${formatVnd(p.toInterest)} trả lãi đã tính, '
                    '${formatVnd(p.toPrincipal)} trừ vào tiền hàng. '),
          if (p.remainingTotal != null && p.remainingPrincipal != null &&
              p.remainingInterest != null && p.upcomingInterestAfter != null)
            TextSpan(text: 'Kỳ này còn ${formatVnd(p.remainingTotal!)} '
                '(gốc ${formatVnd(p.remainingPrincipal!)}, lãi ${formatVnd(p.remainingInterest!)}). '
                'Lãi dự kiến cả khoản mua còn ${formatVnd(p.upcomingInterestAfter!)}. '),
          if (p.interestSaved > 0) ...[
            const TextSpan(text: 'Trả hôm nay, bạn bớt được khoảng '),
            TextSpan(
                text: formatVnd(p.interestSaved),
                style: style.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700)),
            const TextSpan(text: ' tiền lãi các tháng sau.'),
          ] else
            const TextSpan(
                text: 'Khoản trả này không làm giảm lãi các tháng sau (lãi tính theo tháng đã bắt đầu).'),
        ]),
      ),
    );
  }
}

Widget _splitSummary(AllocationPreview p) {
  if (p.toPrincipal == null || p.toInterest == null || p.interestSaved == null) {
    return const SizedBox.shrink();
  }
  final overdue = p.toOverdueInterest;
  final detail = overdue == null ? '' :
      'Trong đó lãi trong kỳ ${formatVnd(p.toInterest! - overdue)}, lãi quá hạn ${formatVnd(overdue)}. ';
  return Text('Trừ gốc ${formatVnd(p.toPrincipal!)}, trả lãi ${formatVnd(p.toInterest!)}. '
      '${detail}Lãi dự kiến tiết kiệm ${formatVnd(p.interestSaved!)}.');
}

class _Preview extends ConsumerWidget {
  const _Preview({required this.amount});

  final int amount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = ref.watch(allocationPreviewProvider(amount));
    // Bản xem trước chỉ có mã khoản nợ: thêm số kỳ để biết tiền trừ vào kỳ nào.
    final installments = {
      for (final e in ref.watch(openDebtEntriesProvider).valueOrNull ?? const <DebtEntrySummary>[])
        e.id: e.interest.installmentText,
    };
    return preview.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(16),
        child: Center(
            child: SizedBox(
                width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
      ),
      error: (e, _) => Container(
        key: const Key('repay_preview_error'),
        padding: const EdgeInsets.all(16),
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
        child: Column(
          children: [
            Text(ApiException.from(e).message,
                textAlign: TextAlign.center,
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary)),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => ref.invalidate(allocationPreviewProvider(amount)),
              child: const Text('Thử lại'),
            ),
          ],
        ),
      ),
      data: (p) => SectionCard(
        icon: Icons.list_alt,
        title: 'Tiền sẽ được trừ vào',
        child: Column(
          key: const Key('repay_preview'),
          children: [
            if (p.allocations.isNotEmpty) _splitSummary(p),
            for (final a in p.allocations)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              [a.entryNumber, installments[a.debtEntryId]]
                                  .whereType<String>()
                                  .join(' · '),
                              style: AppTextStyles.bodySmall
                                  .copyWith(fontWeight: FontWeight.w600)),
                          Text(
                              'Hạn ${formatDate(a.dueDate)} · nợ ${formatVnd(a.outstandingAmount)}',
                              style: AppTextStyles.caption
                                  .copyWith(color: AppColors.textMuted)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('−${formatVnd(a.allocatedAmount)}',
                            style: AppTextStyles.bodySmall.copyWith(
                                fontWeight: FontWeight.w700, color: AppColors.statusSuccess)),
                        Text(a.clearsEntry ? 'Trả hết' : 'Trả một phần',
                            style: AppTextStyles.caption
                                .copyWith(color: AppColors.textSecondary)),
                      ],
                    ),
                  ],
                ),
              ),
            if (p.unallocatedAmount > 0) ...[
              const Divider(height: 20, color: AppColors.borderSubtle),
              Text(
                'Còn dư ${formatVnd(p.unallocatedAmount)} không có khoản nợ nào để trừ.',
                key: const Key('repay_unallocated'),
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusWarning),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
