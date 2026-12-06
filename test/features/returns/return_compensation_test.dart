import 'package:farmer_mobile/features/returns/data/return_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('customer sees rejected inspection instead of a promised refund', () {
    final item = ReturnItem.fromJson({
      'id': 'line', 'conditionStatus': 'DAMAGED', 'inventoryDisposition': 'NONE', 'returnValue': 0,
    });
    expect(item.inspected, isTrue);
    expect(item.refused, isTrue);
    expect(item.value, 0);
  });

  test('store responsibility is readable and historical write-offs stay accepted', () {
    expect(conditionLabel('STORE_FAULT'), 'Lỗi cửa hàng — được nhận trả/đổi');
    for (final condition in ['STORE_FAULT', 'DAMAGED']) {
      final item = ReturnItem.fromJson({
        'id': 'line', 'conditionStatus': condition, 'inventoryDisposition': 'WRITE_OFF', 'returnValue': 100000,
      });
      expect(item.refused, isFalse);
      expect(item.value, 100000);
    }
  });
}
