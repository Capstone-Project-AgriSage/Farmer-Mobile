import 'package:farmer_mobile/app.dart';
import 'package:farmer_mobile/core/config/app_config.dart';
import 'package:farmer_mobile/core/network/token_storage.dart';
import 'package:farmer_mobile/core/storage/app_prefs.dart';
import 'package:farmer_mobile/features/auth/widgets/auth_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The OS gallery is operated by the Local ADB harness. No picker/repository/HTTP response is replaced.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const stage =
      String.fromEnvironment('LOCAL_EXCHANGE_STAGE', defaultValue: 'request');
  testWidgets('Local credit exchange at home: $stage with real backend',
      (t) async {
    expect(['request', 'completed'], contains(stage));
    expect(AppConfig.apiBaseUrl, 'http://10.0.2.2:50950');
    const secret = String.fromEnvironment('LOCAL_DEMO_PASSWORD');
    const order = String.fromEnvironment('LOCAL_EXCHANGE_ORDER');
    const item = String.fromEnvironment('LOCAL_EXCHANGE_ITEM');
    expect(secret, isNotEmpty);
    expect(order, isNotEmpty);
    expect(item, isNotEmpty);
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    await TokenStorage().clear();
    await t.pumpWidget(ProviderScope(overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
    ], child: const AgriSageApp()));
    Finder key(String name) => find.byKey(Key(name));
    Future<void> wait(Finder target, {int seconds = 30}) async {
      for (var i = 0; i < seconds * 4 && target.evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 250));
      }
      expect(target, findsWidgets);
      await t.pump(const Duration(milliseconds: 350));
    }

    Future<void> tap(Finder target) async {
      await wait(target);
      await t.ensureVisible(target.first);
      await t.pump(const Duration(milliseconds: 250));
      await t.tap(target.first);
      await t.pump(const Duration(milliseconds: 350));
    }

    Future<void> reveal(Finder target) async {
      if (target.evaluate().isEmpty) {
        t
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .jumpTo(0);
        await t.pump(const Duration(milliseconds: 250));
      }
      for (var i = 0; i < 14 && target.evaluate().isEmpty; i++) {
        await t.drag(find.byType(ListView).first, const Offset(0, -350));
        await t.pump(const Duration(milliseconds: 250));
      }
      await wait(target);
      await t.ensureVisible(target.first);
    }

    await wait(find.byWidgetPredicate(
        (w) => w is Text && (w.data == 'Đăng nhập' || w.data == 'Bỏ qua')));
    if (find.text('Bỏ qua').evaluate().isNotEmpty) {
      await tap(find.text('Bỏ qua'));
    }
    await tap(find.text('Đăng nhập'));
    await tap(key('login_identifier'));
    await t.enterText(key('login_identifier'), '0900000001');
    await tap(key('login_password'));
    await t.enterText(key('login_password'), secret);
    await tap(find.byType(AuthSubmitButton));
    await wait(key('home_greeting'));
    final router = GoRouter.of(t.element(key('home_greeting')));
    if (stage == 'completed') {
      const exchangeId = String.fromEnvironment('LOCAL_EXCHANGE_ID');
      expect(exchangeId, isNotEmpty);
      router.go('/exchanges/$exchangeId');
      await wait(key('exchange_status'));
      expect(t.widget<Text>(key('exchange_status')).data, 'Hoàn tất');
      expect(key('exchange_pay_card'), findsNothing);
      await reveal(key('exchange_return_total'));
      expect(t.widget<Text>(key('exchange_return_total')).data, '600.000 đ');
      expect(
          t.widget<Text>(key('exchange_replacement_total')).data, '640.000 đ');
      expect(key('exchange_debt'), findsNothing);
      await reveal(key('exchange_open_replacement_order'));
      await tap(key('exchange_open_replacement_order'));
      await wait(key('order_number'));
      expect(find.text('Hoàn thành'), findsWidgets);
      return;
    }
    const product = String.fromEnvironment('LOCAL_EXCHANGE_PRODUCT');
    const packaging = String.fromEnvironment('LOCAL_EXCHANGE_PACKAGING');
    expect(product, isNotEmpty);
    expect(packaging, isNotEmpty);
    router.go('/orders/$order/exchange');
    await wait(key('exc_${item}_plus'));
    await tap(key('exc_${item}_plus'));
    await reveal(key('exc_add_replacement'));
    await tap(key('exc_add_replacement'));
    await wait(key('exc_product_$product'));
    await tap(key('exc_product_$product'));
    await tap(key('exc_pack_$packaging'));
    await tap(key('exc_pick_add'));
    await reveal(key('ret_evidence_gallery'));
    debugPrint('LOCAL_EXCHANGE_PICKER_OPENING');
    await tap(key('ret_evidence_gallery'));
    await wait(find.text('Bỏ ảnh'), seconds: 120);
    await reveal(key('exc_reason'));
    await t.enterText(key('exc_reason'),
        'QA Local: đổi nguyên bao sang loại vật tư phù hợp; ảnh mẫu, không phải giao dịch thật.');
    FocusManager.instance.primaryFocus?.unfocus();
    await reveal(key('exc_pickup_address'));
    expect(key('exc_no_address'), findsNothing);
    await reveal(key('exc_return_total'));
    expect(t.widget<Text>(key('exc_return_total')).data, '600.000 đ');
    expect(t.widget<Text>(key('exc_replacement_total')).data, '640.000 đ');
    await tap(key('exc_submit'));
    await wait(key('exchange_status'));
    expect(find.text('Chờ cửa hàng duyệt'), findsWidgets);
    expect(key('exchange_pay_card'), findsNothing);
  });
}
