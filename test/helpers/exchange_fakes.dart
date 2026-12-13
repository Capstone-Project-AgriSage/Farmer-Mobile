import 'package:dio/dio.dart';
import 'package:farmer_mobile/core/network/api_exception.dart';
import 'package:farmer_mobile/core/network/paged_result.dart';
import 'package:farmer_mobile/features/exchanges/data/exchange_models.dart';
import 'package:farmer_mobile/features/exchanges/data/exchange_repository.dart';
import 'package:farmer_mobile/features/returns/data/return_models.dart';

import 'return_fakes.dart';

/// Phản hồi `GET /api/me/exchanges/{id}`. Mặc định: đổi 1 bao lúa ST25 (780.000 đ) lấy
/// 2 chai thuốc (2 × 450.000 đ), chưa kiểm tra nên chưa có chênh lệch.
Map<String, dynamic> exchangeJson(
  String id, {
  String status = 'REQUESTED',
  String orderId = 'o1',
  double replacementAmount = 900000,
  double? difference,
  double returnTotal = 780000,
  double debt = 0,
  String condition = 'PENDING_INSPECTION',
  String? replacementOrderId,
  List<Map<String, dynamic>>? history,
  String method = 'IN_STORE',
  String? refundMethod,
  Map<String, dynamic>? refundBank,
  Map<String, dynamic>? replacement,
  Map<String, dynamic>? collection,
  List<Map<String, dynamic>> refunds = const [],
}) {
  final returnStatus = switch (status) {
    'READY_TO_COMPLETE' => 'INSPECTED',
    'COMPLETED' => 'COMPLETED',
    'RECEIVED' => 'RECEIVED',
    'APPROVED' => 'APPROVED',
    'REJECTED' => 'REJECTED',
    'CANCELLED' => 'CANCELLED',
    _ => 'REQUESTED',
  };
  return {
    'id': id,
    'orderId': orderId,
    'orderNumber': 'DH-$orderId',
    'status': status,
    'reason': 'Cần thuốc trị nấm thay cho lúa giống',
    'replacementAmount': replacementAmount,
    'difference': difference,
    'replacementOrderId': replacementOrderId,
    'replacementOrderNumber': replacementOrderId == null ? null : 'DH-$replacementOrderId',
    'settlementReference': null,
    'createdAt': '2026-12-01T02:00:00Z',
    'completedAt': status == 'COMPLETED' ? '2026-12-02T04:00:00Z' : null,
    'method': method,
    'refundMethod': refundMethod,
    'refundBank': refundBank,
    'replacement': replacement,
    'return': {
      ...returnJson('rt-$id',
          status: returnStatus,
          orderId: orderId,
          total: returnTotal,
          debt: debt,
          condition: condition,
          collection: collection,
          refunds: refunds),
      'returnNumber': 'TH-$id',
    },
    'originalItems': [
      {'orderItemId': 'oi1', 'productName': 'Lúa giống ST25', 'packagingName': 'Bao 25 kg'},
      {'orderItemId': 'oi2', 'productName': 'Phân NPK', 'packagingName': 'Kg'},
    ],
    'replacements': [
      {
        'id': 'el1',
        'storeProductId': 'p2',
        'productPackagingId': 'chai',
        'productName': 'Thuốc trừ nấm',
        'packagingName': 'Chai 500 ml',
        'quantity': 2,
        'baseQuantity': 2,
        'unitPrice': 450000,
        'lineTotal': 900000,
      }
    ],
    'history': history ??
        [
          {'action': 'EXCHANGE_REQUESTED', 'occurredAt': '2026-12-01T02:00:00Z', 'reason': null},
          if (status != 'REQUESTED' && status != 'REJECTED' && status != 'CANCELLED')
            {'action': 'EXCHANGE_APPROVE', 'occurredAt': '2026-12-01T03:00:00Z', 'reason': null},
          if (status == 'REJECTED')
            {'action': 'EXCHANGE_REJECT', 'occurredAt': '2026-12-01T03:00:00Z', 'reason': 'Hết hàng thay thế'},
          if (status == 'CANCELLED')
            {'action': 'EXCHANGE_CANCEL', 'occurredAt': '2026-12-01T03:00:00Z', 'reason': 'Đổi ý'},
        ],
  };
}

ExchangeDetail exchangeOf(String id,
        {String status = 'REQUESTED',
        double? difference,
        double debt = 0,
        String condition = 'PENDING_INSPECTION',
        String? replacementOrderId}) =>
    ExchangeDetail.fromJson(exchangeJson(id,
        status: status,
        difference: difference,
        debt: debt,
        condition: condition,
        replacementOrderId: replacementOrderId));

ExchangeSummary exchangeSummaryOf(String id,
        {String status = 'REQUESTED', double? difference, double replacementAmount = 900000}) =>
    ExchangeSummary(
      id: id,
      orderId: 'o1',
      orderNumber: 'DH-o1',
      returnNumber: 'TH-$id',
      status: status,
      replacementAmount: replacementAmount,
      difference: difference,
      createdAt: DateTime.utc(2026, 12, 1, 2),
    );

class FakeExchangeRepository extends ExchangeRepository {
  FakeExchangeRepository() : super(Dio());

  final List<String> calls = [];
  Map<String, Returnable> exchangeables = {};

  /// `exchangeBlockedReason` theo đơn (đơn đã đổi hàng thành công...).
  Map<String, String> blocked = {};
  Map<String, ExchangeDetail> details = {};
  List<ExchangeSummary> list0 = [];
  int pageSize0 = 20;

  Object? exchangeableError;
  Object? createError;
  Object? listError;
  Object? getError;
  Object? cancelError;
  Future<void>? createGate;

  final List<
      ({
        String orderId,
        String requestKey,
        String reason,
        List<ReturnLineRequest> lines,
        List<ReplacementChoice> replacements,
        String method,
        String? evidenceImageUrl,
    String? pickupAddressId,
        String? refundMethod,
        ExchangeRefundBank? refundBank,
      })> creates = [];
  ({String id, String reason})? lastCancel;

  @override
  Future<Exchangeable> exchangeable(String orderId) async {
    calls.add('exchangeable:$orderId');
    if (exchangeableError != null) throw exchangeableError!;
    final r = exchangeables[orderId];
    if (r == null) {
      throw const ApiException(
          kind: ApiErrorKind.notFound, statusCode: 404, message: 'Không tìm thấy đơn hàng.');
    }
    return Exchangeable(r, blockedReason: blocked[orderId]);
  }

  ApiException? stockError;
  @override
  Future<void> checkReplacements(String orderId, List<ReplacementChoice> replacements) async {
    if (stockError != null) throw stockError!;
  }

  @override
  Future<ExchangeDetail> create({
    required String orderId,
    required String requestKey,
    required String reason,
    required List<ReturnLineRequest> lines,
    required List<ReplacementChoice> replacements,
    String method = ExchangeMethod.inStore,
    String? evidenceImageUrl,
    String? pickupAddressId,
    String? refundMethod,
    ExchangeRefundBank? refundBank,
  }) async {
    calls.add('create');
    creates.add((
      orderId: orderId,
      requestKey: requestKey,
      reason: reason,
      lines: lines,
      replacements: replacements,
      method: method,
      evidenceImageUrl: evidenceImageUrl,
      pickupAddressId: pickupAddressId,
      refundMethod: refundMethod,
      refundBank: refundBank,
    ));
    await createGate;
    if (createError != null) throw createError!;
    final d = exchangeOf('new');
    details['new'] = d;
    return d;
  }

  @override
  Future<PagedResult<ExchangeSummary>> list({int page = 1}) async {
    calls.add('list:$page');
    if (listError != null) throw listError!;
    final items = list0.skip((page - 1) * pageSize0).take(pageSize0).toList();
    return PagedResult(
      items: items,
      page: page,
      pageSize: pageSize0,
      totalCount: list0.length,
      totalPages: (list0.length + pageSize0 - 1) ~/ pageSize0,
    );
  }

  @override
  Future<ExchangeDetail> get(String id) async {
    calls.add('get:$id');
    if (getError != null) throw getError!;
    final d = details[id];
    if (d == null) {
      throw const ApiException(
          kind: ApiErrorKind.notFound,
          statusCode: 404,
          message: 'Không tìm thấy yêu cầu đổi hàng.');
    }
    return d;
  }

  @override
  Future<ExchangeDetail> cancel(String id, String reason) async {
    calls.add('cancel:$id');
    lastCancel = (id: id, reason: reason.trim());
    if (cancelError != null) throw cancelError!;
    final d = exchangeOf(id, status: 'CANCELLED');
    details[id] = d;
    return d;
  }
}
