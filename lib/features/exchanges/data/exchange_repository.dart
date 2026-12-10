import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_call.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/json_utils.dart';
import '../../../core/network/paged_result.dart';
import '../../returns/data/return_models.dart';
import 'exchange_models.dart';

/// Đổi hàng của nông dân (`/api/me/exchanges`, `/api/me/orders/{id}/exchangeable`).
class ExchangeRepository {
  ExchangeRepository(this._dio);

  final Dio _dio;

  static const pageSize = 20;
  static const maxTextLength = 1000;

  static const _notCompleted = 'Chỉ đổi được hàng của đơn đã hoàn tất.';

  /// Những món của đơn còn có thể đổi (đã trừ các yêu cầu trả/đổi đang xử lý).
  Future<Exchangeable> exchangeable(String orderId) => apiCall(
        () async {
          final res = await _dio
              .get<Map<String, dynamic>>('/api/me/orders/$orderId/exchangeable');
          return Exchangeable.fromJson(res.data!);
        },
        messages: {404: 'Không tìm thấy đơn hàng.'},
        map: (e) => e.statusCode == 422 ? e.withMessage(_notCompleted) : e,
      );

  /// Gửi yêu cầu đổi hàng. [lines] đã chia theo nguồn (xem [ReturnLineRequest.allocate]).
  /// Gửi lại cùng [requestKey] với cùng nội dung thì nhận lại yêu cầu đã tạo.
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
  }) =>
      apiCall(
        () async {
          final res = await _dio.post<Map<String, dynamic>>(
            '/api/me/exchanges',
            data: body(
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
            ),
          );
          return ExchangeDetail.fromJson(res.data!);
        },
        messages: {404: 'Không tìm thấy đơn hàng hoặc sản phẩm thay thế.'},
        map: _createError,
      );

  /// Body của `POST /api/me/exchanges`; màn hình dùng để biết nội dung có đổi hay không. Đổi tại cửa hàng gửi như
  /// trước; đổi tại nhà thêm địa chỉ trong sổ địa chỉ và cách nhận tiền hoàn (EXCHANGES.md, đổi tại nhà).
  static Map<String, dynamic> body({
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
  }) {
    final atHome = method == ExchangeMethod.atHome;
    final bank = atHome && refundMethod == ExchangeRefundMethod.bankTransfer ? refundBank : null;
    return {
      'orderId': orderId,
      'requestKey': requestKey,
      'reason': reason.trim(),
      if (evidenceImageUrl != null) 'evidenceImageUrl': evidenceImageUrl,
      'items': [for (final l in lines) l.toJson()],
      'replacements': [for (final r in replacements) r.toJson()],
      if (atHome) 'method': ExchangeMethod.atHome,
      if (atHome) 'pickupAddressId': pickupAddressId,
      if (atHome) 'refundMethod': refundMethod ?? ExchangeRefundMethod.cashOnDelivery,
      if (bank != null) 'refundBank': bank.toJson(),
    };
  }

  Future<void> checkReplacements(String orderId, List<ReplacementChoice> replacements) => apiCall(
    () async { await _dio.post<void>('/api/me/exchanges/check-replacements', data: {
      'orderId': orderId, 'replacements': [for (final r in replacements) r.toJson()],
    }); }, map: _createError,
  );

  static ApiException _createError(ApiException e) {
    final d = e.detail ?? '';
    if (e.statusCode == 422) {
      if (d.contains('return window')) {
        return e.withMessage(
            'Đã quá $returnWindowDays ngày kể từ ngày nhận hàng nên không còn đổi được (chính sách cửa hàng).');
      }
      if (d.contains('whole selling units')) {
        return e.withMessage(
            'Cửa hàng chỉ nhận đổi nguyên quy cách bán (nguyên bao, chai…). Vui lòng chọn lại số lượng.');
      }
      if (d.contains('exceeds')) {
        return e.withMessage(
            'Số lượng đổi vượt quá số lượng còn đổi được. Vui lòng tải lại và chọn lại.');
      }
      if (d.contains('fulfillment source')) {
        return e.withMessage('Hàng này chưa được giao hoặc đã trả hết, không thể đổi.');
      }
      if (d.contains('replacement stock')) {
        return e.withMessage(
            'Cửa hàng không còn đủ hàng thay thế bạn chọn. Vui lòng giảm số lượng hoặc chọn sản phẩm khác.');
      }
      if (d.contains('cannot be ordered')) {
        return e.withMessage(
            'Có sản phẩm thay thế hiện không bán (chưa có giá hoặc ngừng bán). Vui lòng chọn lại.');
      }
      if (d.contains('completed order')) return e.withMessage(_notCompleted);
      if (d.contains('registered customer')) {
        return e.withMessage('Đổi tại nhà chỉ dành cho khách có tài khoản. Vui lòng mang hàng đến cửa hàng.');
      }
      if (d.contains('Bank details') || d.contains('bank transfer')) {
        return e.withMessage('Thông tin ngân hàng chưa hợp lệ: số tài khoản gồm 6 đến 30 chữ số.');
      }
      if (d.contains('address')) {
        return e.withMessage('Địa chỉ lấy hàng không hợp lệ. Vui lòng chọn lại trong sổ địa chỉ.');
      }
    }
    if (e.statusCode == 409) {
      return e.withMessage(
          'Yêu cầu này đã được gửi trước đó với nội dung khác. Vui lòng mở lại danh sách đổi hàng để kiểm tra.');
    }
    if (e.statusCode == 400) {
      return e.withMessage(
          'Yêu cầu đổi hàng chưa hợp lệ. Vui lòng kiểm tra hàng đổi, hàng nhận và lý do.');
    }
    return e;
  }

  Future<PagedResult<ExchangeSummary>> list({int page = 1}) => apiCall(() async {
        final res = await _dio.get<Map<String, dynamic>>(
          '/api/me/exchanges',
          queryParameters: cleanQuery({'page': page, 'pageSize': pageSize}),
        );
        return PagedResult.fromJson(res.data!, ExchangeSummary.fromJson);
      });

  Future<ExchangeDetail> get(String id) => apiCall(
        () async {
          final res = await _dio.get<Map<String, dynamic>>('/api/me/exchanges/$id');
          return ExchangeDetail.fromJson(res.data!);
        },
        messages: {404: 'Không tìm thấy yêu cầu đổi hàng.'},
      );

  /// Chỉ huỷ được khi cửa hàng chưa duyệt.
  Future<ExchangeDetail> cancel(String id, String reason) => apiCall(
        () async {
          final res = await _dio.post<Map<String, dynamic>>(
            '/api/me/exchanges/$id/cancel',
            data: {'reason': reason.trim()},
          );
          return ExchangeDetail.fromJson(res.data!);
        },
        messages: {
          404: 'Không tìm thấy yêu cầu đổi hàng.',
          400: 'Vui lòng nhập lý do huỷ (tối đa $maxTextLength ký tự).',
        },
        map: (e) => e.statusCode == 422
            ? e.withMessage('Cửa hàng đã xử lý yêu cầu này nên không thể huỷ.')
            : e,
      );
}

final exchangeRepositoryProvider =
    Provider<ExchangeRepository>((ref) => ExchangeRepository(ref.watch(dioProvider)));
