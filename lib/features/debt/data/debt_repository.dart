import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/network/api_call.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/json_utils.dart';
import '../../../core/network/paged_result.dart';
import 'debt_models.dart';
import 'debt_statement.dart';

/// Công nợ của nông dân (`/api/me/debt*`).
class DebtRepository {
  DebtRepository(this._dio);

  final Dio _dio;

  static const pageSize = 20;

  /// Số khoản tải một lần khi nông dân tự chọn khoản để trả (như bản web).
  static const choosablePageSize = 100;
  static const maxReasonLength = 1000;
  static const paymentContext = 'DEBT_REPAYMENT';

  /// Tài khoản công nợ. null = chưa có (cửa hàng chưa cấp hạn mức nên chưa mở sổ nợ).
  Future<DebtAccount?> account() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/api/me/debt');
      return DebtAccount.fromJson(res.data!);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      throw ApiException.from(e);
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException.from(e);
    }
  }

  /// [status] là một trạng thái của backend, hoặc [DebtStatus.overdueFilter]
  /// để chỉ lấy khoản đã quá hạn.
  Future<PagedResult<DebtEntrySummary>> entries({
    int page = 1,
    int size = pageSize,
    String? status,
    String? orderId,
  }) =>
      // Mọi bộ lọc: khoản mới phát sinh lên đầu, để bác thấy ngay khoản vừa mua.
      _entries(
          page: page,
          size: size,
          status: status,
          orderId: orderId,
          sortBy: 'CreatedAt',
          descending: true);

  Future<PagedResult<DebtEntrySummary>> _entries({
    int page = 1,
    required int size,
    String? status,
    String? orderId,
    required String sortBy,
    required bool descending,
  }) =>
      apiCall(() async {
        final overdue = status == DebtStatus.overdueFilter;
        final res = await _dio.get<Map<String, dynamic>>(
          '/api/me/debt-entries',
          queryParameters: cleanQuery({
            'page': page,
            'pageSize': size,
            if (overdue) 'overdueOnly': true else 'status': status,
            'orderId': orderId,
            'sortBy': sortBy,
            'descending': descending,
          }),
        );
        return PagedResult.fromJson(res.data!, DebtEntrySummary.fromJson);
      });

  /// Các trạng thái của khoản còn phải trả. "Đã điều chỉnh" là khoản cửa hàng đã giảm bớt:
  /// thường vẫn còn tiền nợ, nên vẫn là khoản cần trả.
  static const unpaidStatuses = [
    DebtStatus.open,
    DebtStatus.partiallyPaid,
    DebtStatus.disputed,
    DebtStatus.adjusted,
  ];

  /// Vài khoản nợ chưa trả cho màn tổng quan: khoản quá hạn trước (trễ lâu nhất lên đầu),
  /// rồi tới khoản mới phát sinh. Khoản quá hạn được hỏi riêng: nó thường là khoản cũ, nên
  /// người có nhiều khoản nợ sẽ không thấy nó trong vài khoản mới nhất.
  Future<List<DebtEntrySummary>> upcoming({int limit = 5}) async {
    final pages = await Future.wait([
      _entries(
          size: limit,
          status: DebtStatus.overdueFilter,
          sortBy: 'DueDate',
          descending: false),
      for (final s in unpaidStatuses) entries(size: limit, status: s),
    ]);
    // Khoản quá hạn có mặt ở cả hai lần hỏi: chỉ giữ một.
    final all = {
      for (final p in pages)
        for (final e in p.items)
          if (!e.isClosed) e.id: e,
    }.values.toList()
      ..sort((a, b) {
        if (a.isOverdue != b.isOverdue) return a.isOverdue ? -1 : 1;
        if (a.isOverdue) {
          final byDue = a.dueDate.compareTo(b.dueDate);
          if (byDue != 0) return byDue;
        }
        // Các kỳ của một lần mua ghi nợ cùng lúc: kỳ đến hạn trước đứng trước.
        final byCreated = b.createdAt.compareTo(a.createdAt);
        return byCreated != 0 ? byCreated : a.dueDate.compareTo(b.dueDate);
      });
    return all.take(limit).toList();
  }

  Future<DebtEntryDetail> entry(String id) => apiCall(
        () async {
          final res =
              await _dio.get<Map<String, dynamic>>('/api/me/debt-entries/$id');
          return DebtEntryDetail.fromJson(res.data!);
        },
        messages: {404: 'Không tìm thấy khoản nợ.'},
      );

  /// Khiếu nại một khoản nợ. Khoản nợ vẫn phải trả trong lúc chờ cửa hàng xử lý.
  Future<DebtEntryDetail> dispute(String id, String reason) => apiCall(
        () async {
          final res = await _dio.post<Map<String, dynamic>>(
            '/api/me/debt-entries/$id/dispute',
            data: {'reason': reason.trim()},
          );
          return DebtEntryDetail.fromJson(res.data!);
        },
        messages: {
          404: 'Không tìm thấy khoản nợ.',
          400: 'Vui lòng nhập lý do khiếu nại (tối đa $maxReasonLength ký tự).',
        },
        map: (e) {
          final d = e.detail ?? '';
          if (e.statusCode == 422 && d.contains('already disputed')) {
            return e.withMessage('Khoản nợ này đã được khiếu nại, đang chờ cửa hàng xử lý.');
          }
          if (e.statusCode == 422) {
            return e.withMessage('Khoản nợ đã đóng nên không thể khiếu nại.');
          }
          return e;
        },
      );

  /// Xin cửa hàng gia hạn một khoản nợ. Mỗi khoản chỉ có một lời xin đang chờ.
  Future<DebtExtensionRequest> requestExtension(
          String id, String reasonCode, String note) =>
      apiCall(
        () async {
          final res = await _dio.post<Map<String, dynamic>>(
            '/api/me/debt-entries/$id/extension-requests',
            data: {'reasonCode': reasonCode, 'note': note.trim()},
          );
          return DebtExtensionRequest.fromJson(res.data!);
        },
        messages: {404: 'Không tìm thấy khoản nợ.'},
        map: (e) {
          if (e.statusCode != 422 && e.statusCode != 400) return e;
          final d = e.detail ?? '';
          if (d.contains('already an open extension')) {
            return e.withMessage('Bạn đã xin gia hạn khoản này rồi, cửa hàng đang xem xét.');
          }
          if (d.contains('under dispute')) {
            return e.withMessage(
                'Khoản nợ đang khiếu nại nên chưa xin gia hạn được. Chờ cửa hàng xử lý khiếu nại trước.');
          }
          if (d.contains('still has money owed')) {
            return e.withMessage('Khoản nợ đã trả xong nên không cần gia hạn.');
          }
          if (d.contains('season')) {
            return e.withMessage(
                'Chỉ khoản nợ trả cuối vụ mới xin gia hạn được. Với khoản này, hãy liên hệ cửa hàng.');
          }
          if (d.contains('note must be')) {
            return e.withMessage(
                'Vui lòng mô tả rõ hơn ($minExtensionNote đến $maxExtensionNote ký tự).');
          }
          return e.withMessage('Không gửi được yêu cầu gia hạn. Vui lòng thử lại.');
        },
      );

  static const minExtensionNote = 5;
  static const maxExtensionNote = 500;

  /// Các lời xin gia hạn của nông dân (mới nhất trước); [debtEntryId] để lấy của một khoản.
  Future<List<DebtExtensionRequest>> extensionRequests({String? debtEntryId}) =>
      apiCall(() async {
        final res = await _dio.get<List<dynamic>>(
          '/api/me/debt/extension-requests',
          queryParameters: cleanQuery({'debtEntryId': debtEntryId}),
        );
        return [
          for (final r in res.data ?? const [])
            DebtExtensionRequest.fromJson(r as Map<String, dynamic>),
        ];
      });

  /// Xem trước [amount] sẽ trừ vào những khoản nợ nào.
  Future<AllocationPreview> preview(double amount) => previewParts(amount, const {});

  Future<AllocationPreview> previewParts(double amount, Map<String, int> parts) => apiCall(
        () async {
          final res = await _dio.get<Map<String, dynamic>>(
            '/api/me/debt/allocation-preview',
            queryParameters: {
              'amount': _money(amount),
              if (parts.isNotEmpty) 'entryIds': parts.keys.toList(),
              if (parts.isNotEmpty) 'parts': parts.values.toList(),
            },
          );
          return AllocationPreview.fromJson(res.data!);
        },
        messages: {
          404: 'Bạn chưa có công nợ nào.',
          422: 'Số tiền không hợp lệ.',
        },
      );

  /// Trả [amount] cho khoản nợ [id] hôm nay thì bớt được bao nhiêu tiền lãi.
  Future<DebtPrepayPreview> prepayPreview(String id, int amount) => apiCall(
        () async {
          final res = await _dio.get<Map<String, dynamic>>(
            '/api/me/debt-entries/$id/prepay-preview',
            queryParameters: {'amount': amount},
          );
          return DebtPrepayPreview.fromJson(res.data!);
        },
        messages: {
          404: 'Không tìm thấy khoản nợ.',
          422: 'Số tiền không hợp lệ.',
        },
      );

  /// Bảng đối chiếu công nợ từ ngày đến ngày (tính cả hai đầu, tối đa 366 ngày).
  Future<DebtStatement> statement(DateTime from, DateTime to) => apiCall(
        () async {
          final res = await _dio.get<Map<String, dynamic>>(
            '/api/me/debt/statement',
            queryParameters: {'fromDate': _day(from), 'toDate': _day(to)},
          );
          return DebtStatement.fromJson(res.data!);
        },
        messages: {
          404: 'Bạn chưa có sổ nợ nào để đối chiếu.',
          400: 'Khoảng ngày không hợp lệ. Mỗi lần xem được nhiều nhất $maxStatementDays ngày.',
        },
      );

  static String _day(DateTime d) => d.toIso8601String().substring(0, 10);

  /// Lịch sử các lần trả nợ (mọi trạng thái), mới nhất trước.
  ///
  /// `/api/me/payments` trộn cả thanh toán đơn hàng và không lọc được theo loại
  /// nên ở đây lọc lại phía app; `page`/`totalPages` là của trang gốc.
  Future<PagedResult<DebtPayment>> repayments({int page = 1}) => apiCall(() async {
        final res = await _dio.get<Map<String, dynamic>>(
          '/api/me/payments',
          queryParameters: {'page': page, 'pageSize': 50},
        );
        final body = res.data!;
        final items = <DebtPayment>[
          for (final p in (body['items'] as List? ?? const []))
            if ((p as Map<String, dynamic>)['paymentContext'] == paymentContext)
              DebtPayment.fromJson(p),
        ];
        return PagedResult(
          items: items,
          page: asInt(body['page']) ?? page,
          pageSize: asInt(body['pageSize']) ?? 50,
          totalCount: asInt(body['totalCount']) ?? items.length,
          totalPages: asInt(body['totalPages']) ?? 1,
        );
      });

  /// Số nguyên thì gửi dạng số nguyên (`1500000`, không phải `1500000.0`).
  static Object _money(double v) => v == v.truncateToDouble() ? v.toInt() : v;
}

final debtRepositoryProvider =
    Provider<DebtRepository>((ref) => DebtRepository(ref.watch(dioProvider)));
