import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/api_call.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/json_utils.dart';
import '../../../core/network/paged_result.dart';
import 'credit_plan.dart';
import 'delivery_tracking.dart';
import 'order_models.dart';

/// Đổi lý do từ chối khi đặt hàng (backend trả tiếng Anh) sang tiếng Việt.
/// Backend không có mã lỗi riêng nên phải dựa vào nội dung `detail`.
ApiException mapCheckoutError(ApiException e) {
  if (e.statusCode == 422) {
    final d = e.detail ?? '';
    String? msg;
    final plan = e.fieldErrors['creditPlan'];
    if (plan != null && plan.isNotEmpty) {
      msg = plan.first == 'TERMS_CHANGED'
          ? 'Cửa hàng vừa đổi điều khoản mua ghi nợ. Bạn xem lại lịch trả rồi đồng ý lại.'
          : 'Cách trả bạn chọn không còn áp dụng được cho đơn này. Vui lòng chọn lại cách trả.';
    } else if (d.contains('OVERDUE_DEBT')) {
      msg = 'Bạn đang có khoản nợ quá hạn lâu. Trả xong phần đó rồi mua ghi nợ tiếp, '
          'gọi cửa hàng để được xem xét, hoặc chọn trả ngay.';
    } else if (d.contains('INSUFFICIENT_CREDIT')) {
      msg = 'Hạn mức mua ghi nợ còn lại không đủ cho đơn này.';
    } else if (d.contains('CREDIT_DISABLED') ||
        d.contains('NO_CREDIT_LIMIT') ||
        d.contains('NO_CREDIT_TERM')) {
      msg = 'Bạn chưa được cửa hàng cấp hạn mức mua ghi nợ.';
    } else if (d.contains('Credit refused')) {
      msg = 'Không thể mua ghi nợ cho đơn này.';
    } else if (d.contains('stock')) {
      msg = 'Cửa hàng không đủ hàng cho đơn mua ghi nợ này. Vui lòng giảm số lượng hoặc chọn trả ngay.';
    } else if (d.contains('cart is empty')) {
      msg = 'Giỏ hàng đang trống.';
    } else if (d.contains('at most')) {
      msg = 'Đơn hàng có quá nhiều sản phẩm. Vui lòng tách thành nhiều đơn.';
    } else if (e.fieldErrors.keys.any((k) => k.startsWith('items'))) {
      msg = 'Có sản phẩm trong giỏ không còn đặt được. Vui lòng kiểm tra lại giỏ hàng.';
    } else if (d.toLowerCase().contains('address')) {
      msg = 'Địa chỉ giao hàng không hợp lệ hoặc đã bị xoá. Vui lòng chọn lại.';
    }
    // Lý do lạ: nếu backend đã trả tiếng Việt thì giữ, còn tiếng Anh thì dùng câu chung.
    if (msg == null && e.message == e.detail) return e;
    return e.withMessage(msg ??
        'Không đặt được đơn hàng này. Vui lòng kiểm tra lại giỏ hàng hoặc liên hệ cửa hàng.');
  }
  if (e.statusCode == 404) {
    return e.withMessage('Địa chỉ giao hàng không còn tồn tại. Vui lòng chọn lại.');
  }
  return e;
}

/// Đơn hàng của nông dân (`/api/me/orders`).
class OrderRepository {
  OrderRepository(this._dio);

  final Dio _dio;

  static const pageSize = 20;
  static const maxNoteLength = 1000;

  /// Đặt hàng từ giỏ hiện tại. [addressId] bắt buộc khi giao hàng.
  Future<OrderDetail> checkout({
    List<String>? cartItemIds,
    required String settlementType,
    required String fulfillmentType,
    String? addressId,
    String? note,
    CreditPlanChoice? creditPlan,
  }) =>
      apiCall(
        () async {
          final trimmed = note?.trim();
          final res = await _dio.post<Map<String, dynamic>>(
            '/api/me/orders',
            data: {
              'source': AppConfig.orderSource,
              if (cartItemIds != null) 'cartItemIds': cartItemIds,
              'settlementType': settlementType,
              'fulfillmentType': fulfillmentType,
              if (fulfillmentType == FulfillmentType.delivery)
                'addressId': addressId,
              if (trimmed != null && trimmed.isNotEmpty) 'note': trimmed,
              if (creditPlan != null) 'creditPlan': creditPlan.toJson(),
            },
          );
          return OrderDetail.fromJson(res.data!);
        },
        map: mapCheckoutError,
      );

  Future<PagedResult<OrderSummary>> list(
          {int page = 1, String? status, int size = pageSize}) =>
      apiCall(() async {
        final res = await _dio.get<Map<String, dynamic>>(
          '/api/me/orders',
          queryParameters:
              cleanQuery({'page': page, 'pageSize': size, 'status': status}),
        );
        return PagedResult.fromJson(res.data!, OrderSummary.fromJson);
      });

  Future<OrderDetail> get(String id) => apiCall(
        () async {
          final res = await _dio.get<Map<String, dynamic>>('/api/me/orders/$id');
          return OrderDetail.fromJson(res.data!);
        },
        messages: {404: 'Không tìm thấy đơn hàng.'},
      );

  /// Chỉ huỷ được khi đơn đang chờ xác nhận.
  Future<OrderDetail> cancel(String id, {String? reason}) => apiCall(
        () async {
          final r = reason?.trim();
          final res = await _dio.post<Map<String, dynamic>>(
            '/api/me/orders/$id/cancel',
            data: {if (r != null && r.isNotEmpty) 'reason': r},
          );
          return OrderDetail.fromJson(res.data!);
        },
        messages: {
          422: 'Cửa hàng đã xác nhận đơn nên không thể huỷ online. Vui lòng liên hệ cửa hàng.',
          404: 'Không tìm thấy đơn hàng.',
        },
      );

  Future<List<Delivery>> deliveries(String orderId) => apiCall(() async {
        final res =
            await _dio.get<List<dynamic>>('/api/me/orders/$orderId/deliveries');
        return [
          for (final d in res.data!) Delivery.fromJson(d as Map<String, dynamic>),
        ];
      });

  /// Tài xế đang ở đâu (chỉ trong lúc lượt giao đang chạy). FLOW_2 §9a.
  Future<DeliveryTracking> tracking(String orderId, String deliveryId) => apiCall(() async {
        final res = await _dio.get<Map<String, dynamic>>(
            '/api/me/orders/$orderId/deliveries/$deliveryId/tracking');
        return DeliveryTracking.fromJson(res.data!);
      });

  Future<OrderPayments> payments(String orderId) => apiCall(() async {
        final res = await _dio
            .get<Map<String, dynamic>>('/api/me/orders/$orderId/payments');
        return OrderPayments.fromJson(res.data!);
      });
}

/// Thanh toán payOS của nông dân.
class PaymentRepository {
  PaymentRepository(this._dio);

  final Dio _dio;

  static const _unavailable =
      'Thanh toán online đang gián đoạn. Vui lòng thử lại sau hoặc thanh toán tại cửa hàng.';

  /// Tạo link payOS trả phần còn lại của đơn. Server tự huỷ link cũ đang chờ.
  Future<PayOsLink> createForOrder(String orderId) => apiCall(
        () async {
          final res = await _dio.post<Map<String, dynamic>>(
            '/api/me/payments/payos',
            data: {'paymentContext': 'ORDER_PAYMENT', 'orderId': orderId},
          );
          return PayOsLink.fromJson(res.data!);
        },
        messages: {
          503: _unavailable,
          409: 'Đơn hàng vừa được thanh toán. Đang tải lại thông tin đơn.',
        },
        map: (e) {
          final d = e.detail ?? '';
          if (e.statusCode == 422 && d.contains('nothing left to pay')) {
            return e.withMessage('Đơn hàng đã được thanh toán đủ.');
          }
          if (e.statusCode == 422 && d.contains('cannot take a payment')) {
            return e.withMessage('Đơn hàng đã huỷ hoặc đã hoàn thành, không cần thanh toán.');
          }
          return e;
        },
      );

  /// Tạo link payOS trả nợ; payOS chỉ nhận số tiền nguyên đồng.
  ///
  /// Không có [choices]: tiền được trừ vào khoản đến hạn sớm nhất trước. Có [choices]:
  /// tiền chỉ trừ vào đúng các khoản đó, và tổng của chúng phải bằng [amount].
  Future<PayOsLink> createForDebt(double amount, {List<DebtChoice>? choices, int? expectedVersion}) => apiCall(
        () async {
          final res = await _dio.post<Map<String, dynamic>>(
            '/api/me/payments/payos',
            data: {
              'paymentContext': 'DEBT_REPAYMENT',
              if (expectedVersion != null) 'expectedVersion': expectedVersion,
              'amount': amount.round(),
              if (choices != null && choices.isNotEmpty)
                'allocations': [for (final c in choices) c.toJson()],
            },
          );
          return PayOsLink.fromJson(res.data!);
        },
        messages: {
          503: _unavailable,
          404: 'Bạn chưa có công nợ nào để thanh toán.',
        },
        map: (e) {
          final d = e.detail ?? '';
          if (e.statusCode == 422 && d.contains('owes')) {
            return e.withMessage(
                'Số tiền vượt quá số nợ hiện tại. Vui lòng tải lại và nhập lại.');
          }
          if (e.statusCode == 422 && d.contains('whole VND')) {
            return e.withMessage('Chỉ thanh toán online được số tiền nguyên đồng.');
          }
          if (e.statusCode == 422 && (d.contains('chosen debt') || d.contains('chosen debts'))) {
            return e.withMessage(
                'Khoản nợ bạn chọn đã thay đổi (có thể vừa được trả). Vui lòng tải lại và chọn lại.');
          }
          return e;
        },
      );

  /// Trạng thái thật của khoản thanh toán (chỉ tin cái này, không tin returnUrl).
  Future<Payment> get(String paymentId) => apiCall(() async {
        final res =
            await _dio.get<Map<String, dynamic>>('/api/me/payments/$paymentId');
        return Payment.fromJson(res.data!);
      });

  /// Hỏi payOS trực tiếp khi webhook chậm.
  Future<Payment> sync(String paymentId) => apiCall(
        () async {
          final res = await _dio
              .post<Map<String, dynamic>>('/api/payments/$paymentId/sync');
          return Payment.fromJson(res.data!);
        },
        messages: {503: _unavailable},
      );

  Future<Payment> cancel(String paymentId) => apiCall(
        () async {
          final res = await _dio.post<Map<String, dynamic>>(
              '/api/me/payments/$paymentId/cancel');
          return Payment.fromJson(res.data!);
        },
        messages: {
          422: 'Khoản thanh toán này không còn ở trạng thái chờ.',
          503: _unavailable,
        },
      );

  /// CHỈ môi trường dev (PayOS:Mode=Simulated): giả lập đã trả tiền.
  /// Môi trường thật trả 404.
  Future<Payment> simulatePaid(String paymentId) => apiCall(
        () async {
          final res = await _dio.post<Map<String, dynamic>>(
              '/api/payments/$paymentId/simulate-paid');
          return Payment.fromJson(res.data!);
        },
        messages: {404: 'Máy chủ không bật chế độ giả lập thanh toán.'},
      );
}

/// Hạn mức mua ghi nợ (`GET /api/me/credit`). null = chưa được cấp.
class CreditRepository {
  CreditRepository(this._dio);

  final Dio _dio;

  Future<CreditSummary?> mine() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/api/me/credit');
      return CreditSummary.fromJson(res.data!);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      throw ApiException.from(e);
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException.from(e);
    }
  }

  /// Các cách trả một đơn mua ghi nợ [amount] đồng, kèm ngày và lãi từng kỳ.
  Future<CreditPlanQuote> quotePlans(int amount) => apiCall(() async {
        final res = await _dio.post<Map<String, dynamic>>(
            '/api/me/credit-plans/quote',
            data: {'amount': amount});
        return CreditPlanQuote.fromJson(res.data!);
      });
}

final orderRepositoryProvider =
    Provider<OrderRepository>((ref) => OrderRepository(ref.watch(dioProvider)));
final paymentRepositoryProvider = Provider<PaymentRepository>(
    (ref) => PaymentRepository(ref.watch(dioProvider)));
final creditRepositoryProvider =
    Provider<CreditRepository>((ref) => CreditRepository(ref.watch(dioProvider)));
