import 'package:farmer_mobile/router/app_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  // Đẩy một route trong khung thanh tab chồng lên màn đặt hàng (nằm ngoài khung) làm
  // go_router dựng khung hai lần và app crash (thấy trên máy ảo 16/12/2026).
  test('trả nợ từ màn đặt hàng là route riêng, nằm ngoài khung thanh tab', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final routes = container.read(appRouterProvider).configuration.routes;
    expect(
        routes.whereType<GoRoute>().map((r) => r.path), contains(AppRoutes.checkoutRepay));
  });
}
