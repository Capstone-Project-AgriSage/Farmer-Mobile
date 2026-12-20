import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_call.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/json_utils.dart';
import '../../../core/network/paged_result.dart';
import 'return_models.dart';

/// Trả hàng của nông dân (`/api/me/returns`, `/api/me/orders/{id}/returnable`).
class ReturnRepository {
  ReturnRepository(this._dio);

  final Dio _dio;

  // One upload per selected photo. A failed transfer leaves no cached response.
  final _uploads = Expando<Future<String>>();
  final _attempts = Expando<({String payload, String key})>();

  Future<String> _proof(XFile photo) async {
    final upload = _uploads[photo] ??= uploadEvidence(photo);
    try {
      return await upload;
    } catch (_) {
      if (identical(_uploads[photo], upload)) _uploads[photo] = null;
      rethrow;
    }
  }

  String _operation(XFile photo, String payload) {
    final previous = _attempts[photo];
    if (previous?.payload == payload) return previous!.key;
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
    final key = [
      hex.substring(0, 8),
      hex.substring(8, 12),
      hex.substring(12, 16),
      hex.substring(16, 20),
      hex.substring(20)
    ].join('-');
    _attempts[photo] = (payload: payload, key: key);
    return key;
  }

  static const pageSize = 20;
  static const maxTextLength = 1000;
  static const maxEvidenceBytes = 5 * 1024 * 1024;

  /// Uploads the required photo before creating the request. The backend accepts only
  /// JPEG, PNG and WebP files and returns a URL bound to its proof-photo storage.
  Future<String> uploadEvidence(XFile photo) => apiCall(
        () async {
          final res = await _dio.post<Map<String, dynamic>>(
            '/api/files/return-evidence',
            data: FormData.fromMap({
              'file': await MultipartFile.fromFile(photo.path,
                  filename: photo.name),
            }),
            options: Options(
              sendTimeout: AppConfig.uploadTimeout,
              receiveTimeout: AppConfig.uploadTimeout,
            ),
          );
          return res.data!['url'] as String;
        },
        messages: {413: 'Ảnh quá lớn (tối đa 5 MB).'},
        map: (e) => e.statusCode == 400
            ? e.withMessage(
                'Ảnh chưa hợp lệ. Chỉ nhận ảnh JPEG, PNG hoặc WebP, tối đa 5 MB.')
            : e,
      );

  /// Những món của đơn còn có thể trả.
  Future<Returnable> returnable(String orderId) => apiCall(
        () async {
          final res = await _dio
              .get<Map<String, dynamic>>('/api/me/orders/$orderId/returnable');
          return Returnable.fromJson(res.data!);
        },
        messages: {404: 'Không tìm thấy đơn hàng.'},
      );

  /// Gửi yêu cầu trả hàng. [lines] đã được chia theo nguồn (xem [ReturnLineRequest.allocate]).
  Future<ReturnDetail> create({
    required String orderId,
    required List<ReturnLineRequest> lines,
    XFile? evidencePhoto,
    String? note,
    // FLOW_4 §6: cửa hàng cử nhân viên đến lấy tại [pickupAddressId] (một địa chỉ trong sổ địa chỉ của bác),
    // hoặc bác tự mang đến (STORE_DROP_OFF, không có địa chỉ).
    String collectionMethod = ReturnCollection.staffPickup,
    String? pickupAddressId,
  }) =>
      apiCall(
        () async {
          final n = note?.trim();
          final evidenceImageUrl =
              evidencePhoto == null ? null : await _proof(evidencePhoto);
          final payload = <String, dynamic>{
            'orderId': orderId,
            'items': [for (final l in lines) l.toJson()],
            if (n != null && n.isNotEmpty) 'note': n,
            if (evidenceImageUrl != null) 'evidenceImageUrl': evidenceImageUrl,
            'collectionMethod': collectionMethod,
            if (collectionMethod == ReturnCollection.staffPickup)
              'pickupAddressId': pickupAddressId,
          };
          if (evidencePhoto != null) {
            payload['operationKey'] =
                _operation(evidencePhoto, jsonEncode(payload));
          }
          final res = await _dio.post<Map<String, dynamic>>('/api/me/returns',
              data: payload);
          return ReturnDetail.fromJson(res.data!);
        },
        messages: {404: 'Không tìm thấy đơn hàng.'},
        map: (e) {
          final d = e.detail ?? '';
          if (e.statusCode == 422) {
            if (d.contains('return window')) {
              return e.withMessage(
                  'Đã quá $returnWindowDays ngày kể từ ngày nhận hàng nên không còn trả được (chính sách cửa hàng).');
            }
            if (d.contains('whole selling units')) {
              return e.withMessage(
                  'Cửa hàng chỉ nhận trả nguyên quy cách bán (nguyên bao, chai…). Vui lòng chọn lại số lượng.');
            }
            if (d.contains('exceeds')) {
              return e.withMessage(
                  'Số lượng trả vượt quá số lượng có thể trả. Vui lòng tải lại và chọn lại.');
            }
            if (d.contains('fulfillment source')) {
              return e.withMessage(
                  'Hàng này chưa được giao hoặc đã trả hết, không thể yêu cầu trả.');
            }
          }
          if (d.contains('saved addresses') || d.contains('pickup address')) {
            return e.withMessage(
                'Địa chỉ lấy hàng không còn trong sổ địa chỉ. Vui lòng chọn lại địa chỉ.');
          }
          if (e.statusCode == 400) {
            return e.withMessage(
                'Yêu cầu trả hàng chưa hợp lệ. Vui lòng kiểm tra số lượng, lý do và ghi chú.');
          }
          return e;
        },
      );

  Future<PagedResult<ReturnSummary>> list({int page = 1}) => apiCall(() async {
        final res = await _dio.get<Map<String, dynamic>>(
          '/api/me/returns',
          queryParameters: cleanQuery({'page': page, 'pageSize': pageSize}),
        );
        return PagedResult.fromJson(res.data!, ReturnSummary.fromJson);
      });

  Future<ReturnDetail> get(String id) => apiCall(
        () async {
          final res =
              await _dio.get<Map<String, dynamic>>('/api/me/returns/$id');
          return ReturnDetail.fromJson(res.data!);
        },
        messages: {404: 'Không tìm thấy yêu cầu trả hàng.'},
      );

  /// Chỉ huỷ được khi cửa hàng chưa duyệt.
  Future<ReturnDetail> cancel(String id, String reason) => apiCall(
        () async {
          final res = await _dio.post<Map<String, dynamic>>(
            '/api/me/returns/$id/cancel',
            data: {'reason': reason.trim()},
          );
          return ReturnDetail.fromJson(res.data!);
        },
        messages: {
          404: 'Không tìm thấy yêu cầu trả hàng.',
          400: 'Vui lòng nhập lý do huỷ (tối đa $maxTextLength ký tự).',
        },
        map: (e) => e.statusCode == 422
            ? e.withMessage('Cửa hàng đã xử lý yêu cầu này nên không thể huỷ.')
            : e,
      );
}

final returnRepositoryProvider = Provider<ReturnRepository>(
    (ref) => ReturnRepository(ref.watch(dioProvider)));
