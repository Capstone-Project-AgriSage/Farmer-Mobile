import 'dart:async';
import 'package:dio/dio.dart';
import 'package:farmer_mobile/core/network/api_exception.dart';
import 'package:farmer_mobile/core/network/paged_result.dart';
import 'package:farmer_mobile/features/debt/data/debt_models.dart';
import 'package:farmer_mobile/features/debt/data/debt_repository.dart';
import 'package:farmer_mobile/features/debt/data/debt_statement.dart';
import 'package:farmer_mobile/features/orders/data/credit_plan.dart';

DebtAccount accountOf({
  double balance = 3000000,
  double overdue = 0,
  int open = 2,
  DateTime? oldest,
}) =>
    DebtAccount(
      status: 'ACTIVE',
      currentBalance: balance,
      overdueAmount: overdue,
      openEntryCount: open,
      oldestDueDate: oldest ?? DateTime(2026, 10, 20),
    );

DebtEntrySummary entryOf(
  String id, {
  String status = 'OPEN',
  double original = 2000000,
  double paid = 0,
  double? outstanding,
  DateTime? due,
  bool overdue = false,
  int overdueDays = 0,
  double? reduced,
  DebtInterestInfo interest = const DebtInterestInfo(),
  String? order,
}) =>
    DebtEntrySummary(
      id: id,
      entryNumber: 'CN-$id',
      orderNumber: 'DH-${order ?? id}',
      interest: interest,
      originalAmount: original,
      totalPaid: paid,
      reducedAmount: reduced,
      outstandingAmount: outstanding ?? original + interest.charged - paid - (reduced ?? 0),
      dueDate: due ?? DateTime(2026, 10, 30),
      isOverdue: overdue,
      overdueDays: overdueDays,
      status: status,
      createdAt: DateTime(2026, 10, 1),
    );

Map<String, dynamic> entryDetailJson(
  String id, {
  String status = 'OPEN',
  double original = 2000000,
  double paid = 0,
  bool overdue = false,
  int overdueDays = 0,
  bool withOrder = true,
  Map<String, dynamic>? interest,
  double? outstanding,
  List<Map<String, dynamic>> extraTransactions = const [],
  List<Map<String, dynamic>> actions = const [],
  List<Map<String, dynamic>> payments = const [],
}) =>
    {
      'id': id,
      'entryNumber': 'CN-$id',
      'sourceType': 'DELIVERY',
      'orderId': 'o-$id',
      'orderNumber': 'DH-$id',
      'originalAmount': original,
      'totalPaid': paid,
      'outstandingAmount': outstanding ?? original - paid,
      if (interest != null) 'interest': interest,
      'dueDate': '2026-10-30',
      'isOverdue': overdue,
      'overdueDays': overdueDays,
      'status': status,
      'createdAt': '2026-10-01T02:00:00Z',
      'order': withOrder
          ? {
              'items': [
                {
                  'id': 'oi1',
                  'productName': 'Phân NPK 20-20-15',
                  'packagingName': 'Bao 50 kg',
                  'quantity': 2,
                  'unitPrice': 1000000,
                  'lineTotalAmount': 2000000,
                  'status': 'OPEN',
                }
              ]
            }
          : null,
      'actions': actions,
      'transactions': [
        {
          'transactionType': 'CREDIT_SALE',
          'amountDelta': original,
          'balanceAfter': original,
          'occurredAt': '2026-10-01T02:00:00Z',
          'note': null,
        },
        if (paid > 0)
          {
            'transactionType': 'PAYMENT',
            'amountDelta': -paid,
            'balanceAfter': original - paid,
            'occurredAt': '2026-10-05T02:00:00Z',
            'note': null,
          },
        ...extraTransactions,
      ],
      'payments': payments,
    };

DebtEntryDetail detailOf(
  String id, {
  String status = 'OPEN',
  double original = 2000000,
  double paid = 0,
  bool overdue = false,
  int overdueDays = 0,
  List<Map<String, dynamic>> actions = const [],
}) =>
    DebtEntryDetail.fromJson(entryDetailJson(id,
        status: status,
        original: original,
        paid: paid,
        overdue: overdue,
        overdueDays: overdueDays,
        actions: actions));

DebtPayment repaymentOf(String id,
        {String status = 'PAID', double amount = 1000000}) =>
    DebtPayment(
      id: id,
      paymentNumber: 'PM-$id',
      method: 'PAYOS',
      amount: amount,
      status: status,
      initiatedAt: DateTime.utc(2026, 10, 12, 2, 31),
      confirmedAt: status == 'PAID' ? DateTime.utc(2026, 10, 12, 2, 35) : null,
    );

class FakeDebtRepository extends DebtRepository {
  FakeDebtRepository() : super(Dio());

  final List<String> calls = [];
  DebtAccount? account0 = accountOf();
  List<DebtEntrySummary> entries0 = [];

  /// Các khoản nợ của từng đơn (lọc theo `orderId`).
  Map<String, List<DebtEntrySummary>> debtsByOrder = {};
  Map<String, DebtEntryDetail> details = {};
  List<DebtPayment> repayments0 = [];

  Object? accountError;
  Object? entriesError;
  Object? entryError;
  Object? disputeError;
  Object? previewError;
  Object? repaymentsError;
  Future<void>? entriesGate;
  int pageSize0 = 20;

  final List<({int page, String? status})> entryCalls = [];
  final List<({String id, String reason})> disputes = [];
  final List<double> previews = [];

  @override
  Future<DebtAccount?> account() async {
    calls.add('account');
    if (accountError != null) throw accountError!;
    return account0;
  }

  @override
  Future<PagedResult<DebtEntrySummary>> entries({
    int page = 1,
    int size = DebtRepository.pageSize,
    String? status,
    String? orderId,
  }) async {
    if (orderId != null) {
      calls.add('orderDebts:$orderId');
      if (entriesError != null) throw entriesError!;
      final items = debtsByOrder[orderId] ?? const <DebtEntrySummary>[];
      return PagedResult(
          items: items, page: 1, pageSize: size, totalCount: items.length, totalPages: 1);
    }
    calls.add('entries');
    entryCalls.add((page: page, status: status));
    await entriesGate;
    if (entriesError != null) throw entriesError!;
    final filtered = entries0.where((e) {
      if (status == null) return true;
      if (status == DebtStatus.overdueFilter) return e.isOverdue && !e.isClosed;
      return e.status == status;
    }).toList();
    final per = size == DebtRepository.pageSize ? pageSize0 : size;
    return PagedResult(
      items: filtered.skip((page - 1) * per).take(per).toList(),
      page: page,
      pageSize: per,
      totalCount: filtered.length,
      totalPages: (filtered.length + per - 1) ~/ per,
    );
  }

  @override
  Future<List<DebtEntrySummary>> upcoming({int limit = 5}) async {
    calls.add('upcoming');
    if (entriesError != null) throw entriesError!;
    final open = entries0.where((e) => !e.isClosed).toList()
      ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
    return open.take(limit).toList();
  }

  @override
  Future<DebtEntryDetail> entry(String id) async {
    calls.add('entry:$id');
    if (entryError != null) throw entryError!;
    final d = details[id];
    if (d == null) {
      throw const ApiException(
          kind: ApiErrorKind.notFound, statusCode: 404, message: 'Không tìm thấy khoản nợ.');
    }
    return d;
  }

  @override
  Future<DebtEntryDetail> dispute(String id, String reason) async {
    calls.add('dispute:$id');
    disputes.add((id: id, reason: reason.trim()));
    if (disputeError != null) throw disputeError!;
    final old = details[id]!;
    final updated = DebtEntryDetail.fromJson(entryDetailJson(
      id,
      status: DebtStatus.disputed,
      original: old.originalAmount,
      paid: old.totalPaid,
      actions: [
        {
          'actionType': 'DISPUTE',
          'reason': reason.trim(),
          'createdAt': '2026-10-12T03:00:00Z',
        }
      ],
    ));
    details[id] = updated;
    return updated;
  }

  /// "Trả bớt": các lần hỏi (khoản, số tiền); mỗi đồng trả bớt được 1 % lãi.
  final List<({String id, int amount})> prepays = [];

  @override
  Future<DebtPrepayPreview> prepayPreview(String id, int amount) async {
    calls.add('prepayPreview');
    prepays.add((id: id, amount: amount));
    return DebtPrepayPreview(
        amount: amount.toDouble(), toInterest: 0, toPrincipal: amount.toDouble(), interestSaved: amount / 100);
  }

  AllocationPreview? jointPreview;
  Completer<AllocationPreview>? jointPending;
  Object? jointError;

  @override
  Future<AllocationPreview> previewParts(double amount, Map<String, int> parts) async {
    calls.add('previewParts');
    if (jointPending != null) return jointPending!.future;
    if (jointError != null) throw jointError!;
    if (jointPreview != null) return jointPreview!;
    return AllocationPreview(amount: amount, allocations: [
      for (final part in parts.entries)
        AllocationItem(debtEntryId: part.key, entryNumber: 'CN-${part.key}',
          dueDate: entries0.firstWhere((e) => e.id == part.key).dueDate,
          outstandingAmount: entries0.firstWhere((e) => e.id == part.key).outstandingAmount,
          allocatedAmount: part.value.toDouble()),
    ], unallocatedAmount: 0);
  }

  @override
  Future<AllocationPreview> preview(double amount) async {
    calls.add('preview');
    previews.add(amount);
    if (previewError != null) throw previewError!;
    var left = amount;
    final items = <AllocationItem>[];
    final open = entries0.where((e) => !e.isClosed).toList()
      ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
    for (final e in open) {
      if (left <= 0) break;
      final take = left < e.outstandingAmount ? left : e.outstandingAmount;
      items.add(AllocationItem(
        debtEntryId: e.id,
        entryNumber: e.entryNumber,
        dueDate: e.dueDate,
        outstandingAmount: e.outstandingAmount,
        allocatedAmount: take,
      ));
      left -= take;
    }
    return AllocationPreview(amount: amount, allocations: items, unallocatedAmount: left);
  }

  @override
  Future<PagedResult<DebtPayment>> repayments({int page = 1}) async {
    calls.add('repayments:$page');
    if (repaymentsError != null) throw repaymentsError!;
    final per = pageSize0;
    final items = repayments0.skip((page - 1) * per).take(per).toList();
    return PagedResult(
      items: items,
      page: page,
      pageSize: per,
      totalCount: repayments0.length,
      totalPages: (repayments0.length + per - 1) ~/ per,
    );
  }

  final List<StatementPeriod> statementCalls = [];
  Object? statementError;
  DebtStatement Function(DateTime from, DateTime to) statement0 = statementOf;

  @override
  Future<DebtStatement> statement(DateTime from, DateTime to) async {
    calls.add('statement');
    statementCalls.add((from: from, to: to));
    if (statementError != null) throw statementError!;
    return statement0(from, to);
  }

  /// Lời xin gia hạn theo khoản nợ (mới nhất cuối danh sách).
  final Map<String, List<DebtExtensionRequest>> extensions = {};
  final List<({String id, String reason, String note})> extensionCalls = [];
  Object? extensionError;
  Object? extensionListError;

  @override
  Future<DebtExtensionRequest> requestExtension(
      String id, String reasonCode, String note) async {
    calls.add('extension:$id');
    extensionCalls.add((id: id, reason: reasonCode, note: note.trim()));
    if (extensionError != null) throw extensionError!;
    final r = extensionOf(id, reason: reasonCode, note: note.trim());
    (extensions[id] ??= []).add(r);
    return r;
  }

  @override
  Future<List<DebtExtensionRequest>> extensionRequests({String? debtEntryId}) async {
    calls.add('extensions:${debtEntryId ?? '*'}');
    if (extensionListError != null) throw extensionListError!;
    final all = debtEntryId == null
        ? [for (final l in extensions.values) ...l]
        : [...?extensions[debtEntryId]];
    return all.reversed.toList();
  }
}

String _iso(DateTime d) => d.toIso8601String().substring(0, 10);

Map<String, dynamic> statementJson(DateTime from, DateTime to) => {
      'fromDate': _iso(from),
      'toDate': _iso(to),
      'store': {'name': 'Cửa hàng A', 'phoneNumber': '02963000000', 'address': null},
      'opening': {'principal': 500000, 'interest': 0, 'overdueInterest': 0, 'total': 500000},
      'closing': {'principal': 1898000, 'interest': 0, 'overdueInterest': 66379, 'total': 1964379},
      'overdueAmount': 1964379,
      'lines': [
        {'date': _iso(from), 'kind': 'PURCHASE', 'reference': 'DH-1', 'detail': '3', 'increase': 1898000, 'decrease': 0, 'balance': 2398000},
        {'date': _iso(to), 'kind': 'OVERDUE_INTEREST', 'reference': null, 'detail': '12/2026', 'increase': 66379, 'decrease': 0, 'balance': 2464379},
        {'date': _iso(to), 'kind': 'PAYMENT', 'reference': 'PM-1', 'detail': 'CASH', 'increase': 0, 'decrease': 500000, 'balance': 1964379},
      ],
    };

DebtStatement statementOf(DateTime from, DateTime to) =>
    DebtStatement.fromJson(statementJson(from, to));

DebtExtensionRequest extensionOf(
  String entryId, {
  String status = DebtExtensionRequest.pending,
  String reason = 'MAT_MUA',
  String note = 'Lúa bị ngập',
  DateTime? requestedAt,
  String? decisionNote,
}) =>
    DebtExtensionRequest(
      id: 'ext-$entryId-$status',
      debtEntryId: entryId,
      reasonCode: reason,
      note: note,
      status: status,
      requestedAt: requestedAt ?? DateTime.utc(2026, 12, 1, 3),
      decidedAt: status == DebtExtensionRequest.pending ? null : DateTime.utc(2026, 12, 2, 3),
      decisionNote: decisionNote,
    );
