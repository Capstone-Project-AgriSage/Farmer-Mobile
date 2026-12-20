import 'package:farmer_mobile/app.dart';
import 'package:farmer_mobile/core/config/app_config.dart';
import 'package:farmer_mobile/core/network/token_storage.dart';
import 'package:farmer_mobile/core/storage/app_prefs.dart';
import 'package:farmer_mobile/features/auth/widgets/auth_widgets.dart';
import 'package:farmer_mobile/features/returns/data/return_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The OS gallery is operated by the Local ADB harness. No picker/repository/HTTP response is replaced.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const stage = String.fromEnvironment('LOCAL_RETURN_STAGE', defaultValue: 'request');
  testWidgets('Local paid order return: $stage with real backend', (t) async {
    expect(['request', 'completed'], contains(stage));
    expect(AppConfig.apiBaseUrl, 'http://10.0.2.2:50950');
    const secret = String.fromEnvironment('LOCAL_DEMO_PASSWORD');
    const order = String.fromEnvironment('LOCAL_RETURN_ORDER');
    const item = String.fromEnvironment('LOCAL_RETURN_ITEM');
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
        t.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
        await t.pump(const Duration(milliseconds: 250));
      }
      for (var i = 0; i < 14 && target.evaluate().isEmpty; i++) {
        await t.drag(find.byType(ListView).first, const Offset(0, -350));
        await t.pump(const Duration(milliseconds: 250));
      }
      await wait(target);
      await t.ensureVisible(target.first);
    }
    await wait(find.byWidgetPredicate((w) => w is Text && (w.data == 'Đăng nhập' || w.data == 'Bỏ qua')));
    if (find.text('Bỏ qua').evaluate().isNotEmpty) await tap(find.text('Bỏ qua'));
    await tap(find.text('Đăng nhập'));
    await tap(key('login_identifier'));
    await t.enterText(key('login_identifier'), '0900000001');
    await tap(key('login_password'));
    await t.enterText(key('login_password'), secret);
    await tap(find.byType(AuthSubmitButton));
    await wait(key('home_greeting'));
    final router = GoRouter.of(t.element(key('home_greeting')));
    if (stage == 'completed') {
      const returnId = String.fromEnvironment('LOCAL_RETURN_ID');
      expect(returnId, isNotEmpty);
      router.go('/returns/$returnId');
      await wait(key('return_status'));
      expect(t.widget<Text>(key('return_status')).data, 'Hoàn tất');
      await reveal(key('return_total'));
      expect(t.widget<Text>(key('return_total')).data, '600.000 đ');
      expect(t.widget<Text>(key('return_refund')).data, '600.000 đ');
      expect(key('return_debt'), findsNothing);
      router.go('/debt');
      await wait(key('debt_balance'));
      expect(t.widget<Text>(key('debt_balance')).data, '600.000 đ');
      return;
    }
    router.go('/orders/$order');
    await wait(key('order_number'));
    await reveal(key('order_return'));
    await tap(key('order_return'));
    await reveal(key('ret_plus_$item'));
    await tap(key('ret_plus_$item'));
    await tap(key('ret_reason_$item'));
    await tap(find.text(ReturnReason.label('OTHER')).last);
    expect(t.widget<Text>(key('ret_total')).data, '600.000 đ');
    await reveal(key('ret_evidence_gallery'));
    debugPrint('LOCAL_RETURN_PICKER_OPENING');
    await tap(key('ret_evidence_gallery'));
    await wait(find.text('Bỏ ảnh'), seconds: 120);
    await reveal(key('ret_note'));
    await t.enterText(key('ret_note'), 'QA Local: ảnh vật tư mẫu, kiểm tra đổi trả và hoàn tiền, không phải giao dịch thật.');
    FocusManager.instance.primaryFocus?.unfocus();
    await tap(key('ret_submit'));
    await wait(key('return_status'));
    expect(find.text('Chờ cửa hàng duyệt'), findsWidgets);
  });
}
