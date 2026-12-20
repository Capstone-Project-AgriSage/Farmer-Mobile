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

/// Đổi tại cửa hàng hay tại nhà (EXCHANGES.md, đổi tại nhà).
abstract class ExchangeMethod {
  static const inStore = 'IN_STORE';
  static const atHome = 'AT_HOME';

  static String label(String m) => m == atHome ? 'Đổi tại nhà' : 'Đổi tại cửa hàng';
}

/// Khi cửa hàng phải hoàn tiền chênh lệch (hàng mới rẻ hơn) của một lần đổi tại nhà.
abstract class ExchangeRefundMethod {
  static const cashOnDelivery = 'CASH_ON_DELIVERY';
  static const bankTransfer = 'BANK_TRANSFER';

  static String label(String m) =>
      m == bankTransfer ? 'Chuyển khoản' : 'Tiền mặt, nhân viên giao hàng mang đến';
}

/// Tài khoản nhận tiền hoàn khi chọn chuyển khoản. Chỉ dùng cho lần đổi này.
class ExchangeRefundBank {
  const ExchangeRefundBank({required this.bankName, required this.accountNumber, required this.accountHolder});

  final String bankName;
  final String accountNumber;
  final String accountHolder;

  /// Số tài khoản che bớt, chỉ hiện 4 số cuối.
  String get maskedAccount =>
      accountNumber.length <= 4 ? accountNumber : '•••• ${accountNumber.substring(accountNumber.length - 4)}';

  static ExchangeRefundBank? fromJson(Object? json) => json is Map<String, dynamic>
      ? ExchangeRefundBank(
          bankName: json['bankName'] as String? ?? '',
          accountNumber: json['accountNumber'] as String? ?? '',
          accountHolder: json['accountHolder'] as String? ?? '',
        )
      : null;

  Map<String, dynamic> toJson() =>
      {'bankName': bankName.trim(), 'accountNumber': accountNumber.trim(), 'accountHolder': accountHolder.trim()};
}

/// Đơn hàng thay thế sau khi chốt: đổi tại nhà thì còn chờ khách trả chênh lệch (payOS) và chờ giao.
class ExchangeReplacementOrder {
  const ExchangeReplacementOrder({
    required this.orderId,
    required this.orderNumber,
    required this.orderStatus,
    required this.fulfillmentType,
    required this.remainingToPay,
  });

  final String orderId;
  final String orderNumber;
  final String orderStatus;
  final String fulfillmentType;
  final double remainingToPay;

  static ExchangeReplacementOrder? fromJson(Object? json) => json is Map<String, dynamic>
      ? ExchangeReplacementOrder(
          orderId: json['orderId'] as String? ?? '',
          orderNumber: json['orderNumber'] as String? ?? '',
          orderStatus: json['orderStatus'] as String? ?? '',
          fulfillmentType: json['fulfillmentType'] as String? ?? '',
          remainingToPay: asDoubleOr0(json['remainingToPay']),
        )
      : null;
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
      'EXCHANGE_ASSIGN_PICKUP' => 'Cửa hàng hẹn người đến lấy hàng',
      'EXCHANGE_CANCEL_PICKUP' => 'Cửa hàng huỷ lượt đến lấy hàng',
      'EXCHANGE_CHANGE_METHOD' => 'Cửa hàng đổi cách đổi hàng',
      _ => 'Cập nhật yêu cầu',
    };

/// Chênh lệch = giá trị hàng nhận − giá trị hàng đổi lại. Dương: bạn trả thêm; âm: cửa hàng hoàn lại.
String differenceText(double difference, {bool onCredit = false}) {
  if (difference == 0) return 'Đổi ngang giá';
  if (onCredit) {
    return difference > 0 ? 'Hàng mới đắt hơn' : 'Hàng mới rẻ hơn';
  }
  return difference > 0 ? 'Bạn trả thêm' : 'Cửa hàng hoàn lại cho bạn';
}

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
    this.counterOutstanding,
  });

  final String id;
  final String orderId;
  final String orderNumber;
  final String returnNumber;
  final String status;
  final double replacementAmount;

  /// Null cho đến khi cửa hàng kiểm tra xong hàng đổi lại.
  final double? difference;
  final double? counterOutstanding;
  final DateTime createdAt;

  factory ExchangeSummary.fromJson(Map<String, dynamic> json) => ExchangeSummary(
        id: json['id'] as String,
        orderId: json['orderId'] as String? ?? '',
        orderNumber: json['orderNumber'] as String? ?? '',
        returnNumber: json['returnNumber'] as String? ?? '',
        status: json['status'] as String? ?? '',
        replacementAmount: asDoubleOr0(json['replacementAmount']),
        difference: asDouble(json['difference']),
        counterOutstanding: asDouble(json['counterOutstanding']),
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
/// Cách đơn gốc đã thanh toán (EXCHANGES.md, 2026-12-07): quyết định tiền chênh lệch khi đổi hàng.
abstract class ExchangeOriginal {
  /// Mua ghi nợ: chênh lệch cộng vào / trừ bớt nợ.
  static const credit = 'CREDIT';

  /// Đã trả qua payOS: đắt hơn thì trả thêm qua payOS, rẻ hơn thì cửa hàng chuyển khoản.
  static const online = 'ONLINE';

  /// Trả tiền mặt tại quầy.
  static const cash = 'CASH';

  static const _paid = {'PAID', 'PARTIALLY_REFUNDED', 'REFUNDED'};

  /// Đoán từ đơn và các lần thanh toán của đơn, như máy chủ tính; null khi chưa tải xong.
  static String? of({required bool? isCredit, required List<({String method, String status})>? payments}) {
    if (isCredit == null) return null;
    if (isCredit) return credit;
    if (payments == null) return null;
    return payments.any((p) => p.method == 'PAYOS' && _paid.contains(p.status)) ? online : cash;
  }
}

/// Đổi tại nhà một chuyến (`ExchangeResponse.settlement`): hạn trả chênh lệch và kết quả tại nhà.
class ExchangeSettlement {
  const ExchangeSettlement({
    required this.oneTrip,
    this.originalSettlement,
    this.paymentDueAt,
    this.doorDecidedByName,
    this.doorFailureReason,
    this.transferDue = 0,
    this.cashAtDoor = 0,
  });

  final bool oneTrip;
  final String? originalSettlement;

  /// Hạn trả phần chênh lệch qua payOS (3 ngày sau khi cửa hàng duyệt).
  final DateTime? paymentDueAt;

  /// Người của cửa hàng đã kiểm tra hàng cũ qua video khi giao.
  final String? doorDecidedByName;

  /// Lý do không đổi được tại nhà.
  final String? doorFailureReason;

  /// Tiền cửa hàng còn phải chuyển khoản hoàn cho bạn.
  final double transferDue;

  /// Tiền mặt nhân viên giao hàng đưa bạn khi đổi xong.
  final double cashAtDoor;

  static ExchangeSettlement? fromJson(Object? json) => json is Map<String, dynamic>
      ? ExchangeSettlement(
          oneTrip: json['oneTrip'] as bool? ?? false,
          originalSettlement: json['originalSettlement'] as String?,
          paymentDueAt: asDate(json['paymentDueAt']),
          doorDecidedByName: json['doorDecidedByName'] as String?,
          doorFailureReason: json['doorFailureReason'] as String?,
          transferDue: asDoubleOr0(json['transferDue']),
          cashAtDoor: asDoubleOr0(json['cashAtDoor']),
        )
      : null;
}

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
    this.method = ExchangeMethod.inStore,
    this.refundMethod,
    this.refundBank,
    this.replacementOrder,
    this.settlement,
    this.deferredCounterSettlement = false,
    this.counterOutstanding,
  });

  /// Đổi tại nhà một chuyến: null với yêu cầu cũ (hai chuyến) và đổi tại cửa hàng.
  final ExchangeSettlement? settlement;
  final bool deferredCounterSettlement;
  final double? counterOutstanding;

  bool get oneTrip => settlement?.oneTrip ?? false;

  /// [ExchangeMethod.inStore] hoặc [ExchangeMethod.atHome].
  final String method;
  final String? refundMethod;
  final ExchangeRefundBank? refundBank;
  final ExchangeReplacementOrder? replacementOrder;

  bool get atHome => method == ExchangeMethod.atHome;

  /// Đơn gốc mua ghi nợ: hàng mới đắt hơn thì chênh lệch cộng vào nợ khi đổi xong, không trả qua payOS.
  bool get onCredit => !deferredCounterSettlement && settlement?.originalSettlement == ExchangeOriginal.credit;

  /// Còn phải trả qua payOS cho đơn thay thế (đổi tại nhà, hàng mới đắt hơn). Đơn ghi nợ: 0, vì phần còn lại
  /// của đơn thay thế là nợ, không phải tiền phải trả trước.
  double get remainingToPay => onCredit || deferredCounterSettlement ? 0 : replacementOrder?.remainingToPay ?? 0;

  /// Phần chênh lệch sẽ cộng vào nợ (đơn ghi nợ, hàng mới đắt hơn); 0 khi không có.
  double get debtToAdd => onCredit ? (difference ?? 0).clamp(0, double.infinity).toDouble() : 0;

  /// Nhãn trạng thái: đổi tại nhà đã chốt thì nói tiếp đang chờ trả tiền hay đang giao (không có trạng thái riêng).
  String get progressLabel {
    final order = replacementOrder;
    if (oneTrip && status == ExchangeStatus.approved && order != null) {
      return remainingToPay > 0 ? 'Chờ bạn thanh toán chênh lệch' : 'Đang chuẩn bị giao đổi';
    }
    if (oneTrip && status == ExchangeStatus.rejected && settlement?.doorFailureReason != null) {
      return 'Không đổi được khi giao';
    }
    if (status == ExchangeStatus.completed && atHome && order != null) {
      if (remainingToPay > 0) return 'Chờ bạn thanh toán chênh lệch';
      if (order.orderStatus != 'COMPLETED') return 'Đang giao hàng mới';
    }
    return ExchangeStatus.label(status);
  }

  /// Bước tiếp theo, theo cách đổi.
  String get progressHint {
    if (counterOutstanding != null) {
      if (counterOutstanding == 0) {
        return difference == 0 ? 'Đổi ngang giá, không cần thanh toán.' : 'Đã thanh toán đủ chênh lệch.';
      }
      return (difference ?? 0) > 0 ? 'Chờ thanh toán tại cửa hàng.' : 'Chờ cửa hàng hoàn tiền.';
    }
    if (!atHome) return ExchangeStatus.hint(status);
    final order = replacementOrder;
    final one = settlement;
    if (one != null && one.oneTrip) {
      return switch (status) {
        ExchangeStatus.requested => 'Cửa hàng đang xem yêu cầu. Khi đồng ý, cửa hàng giao hàng mới và nhận hàng cũ trong cùng một chuyến.',
        ExchangeStatus.approved when order != null && remainingToPay > 0 =>
          'Hàng mới đắt hơn: vui lòng thanh toán phần chênh lệch trong 3 ngày để cửa hàng giao hàng. Quá hạn, yêu cầu tự huỷ.',
        ExchangeStatus.approved when debtToAdd > 0 =>
          'Hàng mới đắt hơn: phần chênh lệch được cộng vào nợ khi đổi xong, bạn không cần thanh toán trước. Cửa hàng sẽ '
              'giao hàng mới và nhận hàng cũ trong cùng một chuyến; khi giao, nhân viên gọi video để cửa hàng kiểm tra hàng cũ.',
        ExchangeStatus.approved =>
          'Cửa hàng sẽ giao hàng mới và nhận hàng cũ trong cùng một chuyến. Khi giao, nhân viên gọi video để cửa hàng '
              'kiểm tra hàng cũ; hàng cũ phải còn nguyên như lúc mua.',
        ExchangeStatus.completed => 'Đã đổi xong tại nhà.',
        ExchangeStatus.rejected when one.doorFailureReason != null && onCredit =>
          'Hàng cũ chưa đạt khi kiểm tra nên chưa đổi. Hàng mới đã mang về cửa hàng; nợ của bạn không thay đổi.',
        ExchangeStatus.rejected when one.doorFailureReason != null =>
          'Hàng cũ chưa đạt khi kiểm tra nên chưa đổi. Hàng mới đã mang về cửa hàng; tiền bạn đã trả qua payOS sẽ được '
              'cửa hàng chuyển khoản hoàn.',
        _ => ExchangeStatus.hint(status),
      };
    }
    return switch (status) {
      ExchangeStatus.approved => 'Cửa hàng đã đồng ý. Nhân viên cửa hàng sẽ đến lấy hàng cần đổi tại địa chỉ bạn chọn.',
      ExchangeStatus.readyToComplete =>
        'Đã kiểm tra xong. Cửa hàng sẽ chốt tiền chênh lệch rồi giao hàng mới tới bạn.',
      ExchangeStatus.completed when order != null && remainingToPay > 0 =>
        'Hàng mới đắt hơn hàng đổi lại. Vui lòng thanh toán phần chênh lệch để cửa hàng giao hàng.',
      ExchangeStatus.completed when order != null && order.orderStatus != 'COMPLETED' =>
        'Đã chốt đổi hàng. Cửa hàng đang chuẩn bị và giao hàng mới tới bạn.',
      _ => ExchangeStatus.hint(status),
    };
  }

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
        method: json['method'] as String? ?? ExchangeMethod.inStore,
        refundMethod: json['refundMethod'] as String?,
        refundBank: ExchangeRefundBank.fromJson(json['refundBank']),
        replacementOrder: ExchangeReplacementOrder.fromJson(json['replacement']),
        settlement: ExchangeSettlement.fromJson(json['settlement']),
        deferredCounterSettlement: json['deferredCounterSettlement'] == true,
        counterOutstanding: asDouble(json['counterOutstanding']),
      );
}
