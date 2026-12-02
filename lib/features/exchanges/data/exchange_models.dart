import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/network/json_utils.dart';
import '../../products/data/catalog_models.dart';
import '../../returns/data/return_models.dart';

/// Trạng thái yêu cầu đổi hàng (`ExchangeStatus` của backend, docs EXCHANGES.md).
abstract class ExchangeStatus {
  static const requested = 'REQUESTED';
  static const approved = 'APPROVED';
  static const received = 'RECEIVED';
  static const readyToComplete = 'READY_TO_COMPLETE';
  static const completed = 'COMPLETED';
  static const rejected = 'REJECTED';
  static const cancelled = 'CANCELLED';

  static String label(String s) => switch (s) {
        requested => 'Chờ cửa hàng duyệt',
        approved => 'Đã duyệt',
        received => 'Cửa hàng đang kiểm tra hàng',
        readyToComplete => 'Chờ chốt tiền chênh lệch',
        completed => 'Hoàn tất',
        rejected => 'Bị từ chối',
        cancelled => 'Đã huỷ',
        _ => s,
      };

  /// Bước tiếp theo cho người dùng. Hàng đổi không có người đến lấy: khách mang đến cửa hàng.
  static String hint(String s) => switch (s) {
        requested => 'Yêu cầu đã gửi. Cửa hàng sẽ xem xét và phản hồi.',
        approved =>
          'Cửa hàng đã đồng ý. Vui lòng mang hàng cần đổi đến cửa hàng để kiểm tra.',
        received => 'Cửa hàng đã nhận hàng cần đổi và đang kiểm tra.',
        readyToComplete =>
          'Đã kiểm tra xong. Cửa hàng sẽ chốt tiền chênh lệch và giao hàng mới cho bạn tại cửa hàng.',
        completed => 'Đổi hàng đã hoàn tất.',
        rejected =>
          'Cửa hàng không chấp nhận yêu cầu này. Liên hệ cửa hàng nếu cần biết thêm.',
        cancelled => 'Yêu cầu đã được huỷ.',
        _ => '',
      };

  static (Color, Color) colors(String s) => switch (s) {
        requested => (AppColors.statusWarning, AppColors.statusWarningSurface),
        approved || received || readyToComplete =>
          (const Color(0xFF1565C0), const Color(0xFFE3F2FD)),
        completed => (AppColors.statusSuccess, AppColors.statusSuccessSurface),
        rejected => (AppColors.statusError, AppColors.statusErrorSurface),
        _ => (AppColors.textSecondary, AppColors.surfaceSubtle),
      };

  /// Nông dân chỉ huỷ được khi cửa hàng chưa duyệt.
  static bool canCancel(String s) => s == requested;

  static bool isFailed(String s) => s == rejected || s == cancelled;
}

/// Tên một dòng lịch sử (`EXCHANGE_*` của nhật ký).
String exchangeHistoryLabel(String action) => switch (action) {
      'EXCHANGE_REQUESTED' => 'Gửi yêu cầu đổi hàng',
      'EXCHANGE_APPROVE' => 'Cửa hàng đã duyệt',
      'EXCHANGE_REJECT' => 'Cửa hàng từ chối',
      'EXCHANGE_CANCEL' => 'Đã huỷ yêu cầu',
      'EXCHANGE_RECEIVE' => 'Cửa hàng đã nhận hàng cần đổi',
      'EXCHANGE_INSPECT' => 'Cửa hàng kiểm tra hàng',
      'EXCHANGE_COMPLETE_INSPECTION' => 'Kiểm tra xong, đã tính tiền chênh lệch',
      'EXCHANGE_COMPLETE' => 'Đổi hàng hoàn tất',
      _ => 'Cập nhật yêu cầu',
    };

/// Chênh lệch = giá trị hàng nhận − giá trị hàng đổi lại. Dương: bạn trả thêm; âm: cửa hàng hoàn lại.
String differenceText(double difference) => difference == 0
    ? 'Đổi ngang giá'
    : difference > 0
        ? 'Bạn trả thêm'
        : 'Cửa hàng hoàn lại cho bạn';

/// UUID v4 ngẫu nhiên làm `requestKey`: gửi lại cùng khoá thì backend trả về yêu cầu đã tạo.
String newRequestKey([Random? random]) {
  final r = random ?? Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

/// `GET /api/me/orders/{id}/exchangeable`: các món còn đổi được, hoặc lý do đơn không còn đổi được
/// (ví dụ đơn đã đổi hàng thành công một lần; backend gửi sẵn câu tiếng Việt).
class Exchangeable {
  const Exchangeable(this.returnable, {this.blockedReason});

  final Returnable returnable;
  final String? blockedReason;

  factory Exchangeable.fromJson(Map<String, dynamic> json) {
    final blocked = (json['exchangeBlockedReason'] as String?)?.trim();
    return Exchangeable(
      Returnable.fromJson(json),
      blockedReason: blocked == null || blocked.isEmpty ? null : blocked,
    );
  }
}

/// Một quy cách của một sản phẩm nông dân muốn nhận thay. Giá do cửa hàng chốt khi gửi;
/// [estimate] chỉ để hiển thị.
class ReplacementChoice {
  const ReplacementChoice({
    required this.storeProductId,
    required this.productName,
    required this.packaging,
    required this.quantity,
  });

  final String storeProductId;
  final String productName;
  final Packaging packaging;
  final int quantity;

  /// Một sản phẩm + một quy cách chỉ có một dòng (backend từ chối dòng trùng).
  String get key => '$storeProductId:${packaging.id}';

  double get estimate => (packaging.price ?? 0) * quantity;

  ReplacementChoice withQuantity(int q) => ReplacementChoice(
        storeProductId: storeProductId,
        productName: productName,
        packaging: packaging,
        quantity: q,
      );

  Map<String, dynamic> toJson() => {
        'storeProductId': storeProductId,
        'productPackagingId': packaging.id,
        'quantity': quantity,
      };
}

/// Dòng trong danh sách yêu cầu đổi hàng (`ExchangeListItem`).
class ExchangeSummary {
  const ExchangeSummary({
    required this.id,
    required this.orderId,
    required this.orderNumber,
    required this.returnNumber,
    required this.status,
    required this.replacementAmount,
    required this.createdAt,
    this.difference,
  });

  final String id;
  final String orderId;
  final String orderNumber;
  final String returnNumber;
  final String status;
  final double replacementAmount;

  /// Null cho đến khi cửa hàng kiểm tra xong hàng đổi lại.
  final double? difference;
  final DateTime createdAt;

  factory ExchangeSummary.fromJson(Map<String, dynamic> json) => ExchangeSummary(
        id: json['id'] as String,
        orderId: json['orderId'] as String? ?? '',
        orderNumber: json['orderNumber'] as String? ?? '',
        returnNumber: json['returnNumber'] as String? ?? '',
        status: json['status'] as String? ?? '',
        replacementAmount: asDoubleOr0(json['replacementAmount']),
        difference: asDouble(json['difference']),
        createdAt: asDate(json['createdAt']) ?? DateTime.now(),
      );
}

/// Hàng nhận thay, giá đã được cửa hàng chốt (`ExchangeLineResponse`).
class ExchangeReplacement {
  const ExchangeReplacement({
    required this.id,
    required this.productName,
    required this.packagingName,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
  });

  final String id;
  final String productName;
  final String packagingName;
  final int quantity;
  final double unitPrice;
  final double lineTotal;

  factory ExchangeReplacement.fromJson(Map<String, dynamic> json) => ExchangeReplacement(
        id: json['id'] as String,
        productName: json['productName'] as String? ?? '',
        packagingName: json['packagingName'] as String? ?? '',
        quantity: asInt(json['quantity']) ?? 0,
        unitPrice: asDoubleOr0(json['unitPrice']),
        lineTotal: asDoubleOr0(json['lineTotal']),
      );
}

class ExchangeHistoryEntry {
  const ExchangeHistoryEntry({required this.action, required this.occurredAt, this.reason});

  final String action;
  final DateTime occurredAt;
  final String? reason;

  factory ExchangeHistoryEntry.fromJson(Map<String, dynamic> json) => ExchangeHistoryEntry(
        action: json['action'] as String? ?? '',
        occurredAt: asDate(json['occurredAt']) ?? DateTime.now(),
        reason: json['reason'] as String?,
      );
}

/// Chi tiết yêu cầu đổi hàng (`ExchangeResponse`).
class ExchangeDetail {
  const ExchangeDetail({
    required this.id,
    required this.orderId,
    required this.orderNumber,
    required this.status,
    required this.reason,
    required this.replacementAmount,
    required this.createdAt,
    required this.returnDetail,
    required this.originalItems,
    required this.replacements,
    required this.history,
    this.difference,
    this.replacementOrderId,
    this.replacementOrderNumber,
    this.completedAt,
  });

  final String id;
  final String orderId;
  final String orderNumber;
  final String status;
  final String reason;
  final double replacementAmount;
  final double? difference;
  final String? replacementOrderId;
  final String? replacementOrderNumber;
  final DateTime createdAt;
  final DateTime? completedAt;

  /// Phiếu trả hàng của phần hàng đổi lại (số lượng, kết quả kiểm tra, giá trị).
  final ReturnDetail returnDetail;

  /// Tên sản phẩm và quy cách theo dòng của đơn gốc.
  final Map<String, ({String productName, String packagingName})> originalItems;
  final List<ExchangeReplacement> replacements;
  final List<ExchangeHistoryEntry> history;

  bool get canCancel => ExchangeStatus.canCancel(status);

  /// Lần gần nhất [action] xảy ra, theo nhật ký.
  ExchangeHistoryEntry? last(String action) {
    for (final h in history.reversed) {
      if (h.action == action) return h;
    }
    return null;
  }

  factory ExchangeDetail.fromJson(Map<String, dynamic> json) => ExchangeDetail(
        id: json['id'] as String,
        orderId: json['orderId'] as String? ?? '',
        orderNumber: json['orderNumber'] as String? ?? '',
        status: json['status'] as String? ?? '',
        reason: json['reason'] as String? ?? '',
        replacementAmount: asDoubleOr0(json['replacementAmount']),
        difference: asDouble(json['difference']),
        replacementOrderId: json['replacementOrderId'] as String?,
        replacementOrderNumber: json['replacementOrderNumber'] as String?,
        createdAt: asDate(json['createdAt']) ?? DateTime.now(),
        completedAt: asDate(json['completedAt']),
        returnDetail: ReturnDetail.fromJson(json['return'] as Map<String, dynamic>),
        originalItems: {
          for (final o in (json['originalItems'] as List? ?? const []))
            (o as Map<String, dynamic>)['orderItemId'] as String: (
              productName: o['productName'] as String? ?? '',
              packagingName: o['packagingName'] as String? ?? '',
            ),
        },
        replacements: [
          for (final r in (json['replacements'] as List? ?? const []))
            ExchangeReplacement.fromJson(r as Map<String, dynamic>),
        ],
        history: [
          for (final h in (json['history'] as List? ?? const []))
            ExchangeHistoryEntry.fromJson(h as Map<String, dynamic>),
        ],
      );
}
