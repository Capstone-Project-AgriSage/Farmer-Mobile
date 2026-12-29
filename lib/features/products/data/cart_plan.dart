import '../../../core/network/api_exception.dart';
import 'catalog_models.dart';

// Thêm một phác đồ tư vấn (nhiều quy cách của một sản phẩm) là "tất cả hoặc không": server nhận từng dòng một, nên
// khi một dòng sau bị từ chối thì các dòng đã thêm được trả về đúng số lượng giỏ có trước đó.

/// Một dòng của phác đồ cần thêm.
typedef CartPlanLine = ({String packagingId, int quantity});

/// Phác đồ của một sản phẩm trong một bộ nhiều sản phẩm (bộ đề xuất của màn tư vấn).
typedef CartPlanItem = ({String storeProductId, List<CartPlanLine> lines});

/// Một bước trả giỏ về như cũ: [quantity] null là xoá dòng, có giá trị là đặt lại số lượng.
typedef CartUndoStep = ({String itemId, int? quantity});

/// Các bước đưa những dòng [packagingIds] của sản phẩm [storeProductId] trong [now] về số lượng của [before]
/// (không có trong [before] thì xoá).
List<CartUndoStep> cartUndoSteps(
  Cart before,
  Cart now,
  String storeProductId,
  Iterable<String> packagingIds,
) {
  final steps = <CartUndoStep>[];
  for (final packagingId in packagingIds.toSet()) {
    bool same(CartLine l) => l.storeProductId == storeProductId && l.productPackagingId == packagingId;
    final current = now.lines.where(same).firstOrNull;
    if (current == null) continue;
    final previous = before.lines.where(same).firstOrNull?.quantity ?? 0;
    if (previous == 0) {
      steps.add((itemId: current.id, quantity: null));
    } else if (current.quantity != previous) {
      steps.add((itemId: current.id, quantity: previous));
    }
  }
  return steps;
}

/// Một dòng của phác đồ bị từ chối và không trả lại được các dòng đã thêm: giỏ đang có một phần phác đồ.
class CartPlanPartlyAdded implements Exception {
  const CartPlanPartlyAdded(this.cause);

  /// Lỗi của dòng bị từ chối.
  final ApiException cause;

  @override
  String toString() => 'CartPlanPartlyAdded(${cause.message})';
}

// "Mua lại" đơn cũ thì không phải tất cả hoặc không: sản phẩm có thể đã ngừng bán hay hết hàng, nên thêm những món cửa
// hàng còn bán và nói rõ từng món còn thiếu.

/// Một dòng của đơn cũ.
typedef OrderedLine = ({String storeProductId, String packagingId, String productName, String packagingName, int quantity});

/// [refused]: mỗi dòng bị từ chối một câu. [stopped]: vì sao các dòng còn lại chưa được thử (mất mạng, hết phiên).
typedef ReorderResult = ({int added, List<String> refused, String? stopped});

/// Server nói dòng thiếu hàng bằng tiếng Việt; câu "không bán" của server là tiếng Anh nên thay bằng câu của ứng dụng.
String refusedLineText(OrderedLine line, ApiException error) =>
    error.fieldErrors.values
        .expand((notes) => notes)
        .where((note) => note.codeUnits.any((c) => c > 127))
        .firstOrNull ??
    '${line.productName} (${line.packagingName}): Cửa hàng hiện không bán quy cách này.';
