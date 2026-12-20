import 'package:farmer_mobile/app.dart';
import 'package:farmer_mobile/core/config/app_config.dart';
import 'package:farmer_mobile/core/storage/app_prefs.dart';
import 'package:farmer_mobile/core/network/token_storage.dart';
import 'package:farmer_mobile/features/auth/widgets/auth_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // One device scenario covers each supported plan. Run against an isolated Local
  // fixture with enough stock/credit for three orders; never against Dev.
  for (final plan in ['SEASON_END', 'END_OF_MONTH', 'INSTALLMENTS']) {
    testWidgets('Local farmer checks out $plan credit for home delivery',
        (t) async {
      expect(AppConfig.apiBaseUrl, 'http://10.0.2.2:50950');
      const secret = String.fromEnvironment('LOCAL_DEMO_PASSWORD');
      expect(secret.isNotEmpty, true);
      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();
      await TokenStorage().clear();
      await t.pumpWidget(ProviderScope(overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
      ], child: const AgriSageApp()));

      Finder key(String name) => find.byKey(Key(name));
      Future<void> wait(Finder target) async {
        for (var i = 0; i < 120 && target.evaluate().isEmpty; i++) {
          await t.pump(const Duration(milliseconds: 250));
        }
        expect(target, findsWidgets);
        await t.pump(const Duration(milliseconds: 600));
      }

      Future<void> tap(Finder target) async {
        await wait(target);
        await t.ensureVisible(target.first);
        await t.pump(const Duration(milliseconds: 300));
        await t.tap(target.first);
        await t.pump(const Duration(milliseconds: 500));
      }

      if (key('home_greeting').evaluate().isEmpty) {
        await wait(find.text('Bỏ qua').evaluate().isNotEmpty
            ? find.text('Bỏ qua')
            : find.byWidgetPredicate((w) =>
                w is Text && (w.data == 'Đăng nhập' || w.data == 'Bỏ qua')));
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
      }
      const product = String.fromEnvironment('LOCAL_PRODUCT');
      const pack = String.fromEnvironment('LOCAL_PACK');
      expect(product, isNotEmpty);
      expect(pack, isNotEmpty);
      GoRouter.of(t.element(key('home_greeting'))).go('/products/$product');
      await tap(key('pack_$pack'));
      await wait(find.textContaining('600.000'));
      await tap(key('buy_now'));
      await wait(key('checkout_total'));
      expect(find.textContaining('600.000'), findsWidgets);
      await wait(key('address_selected'));
      await tap(key('opt_credit'));
      // A plan alone cannot submit a credit order: both consents are required.
      await tap(key('plan_$plan'));
      expect(
          t.widget<ElevatedButton>(key('checkout_submit')).onPressed, isNull);
      await tap(key('credit_terms_agree'));
      expect(
          t.widget<ElevatedButton>(key('checkout_submit')).onPressed, isNull);
      await tap(key('order_agree'));
      expect(t.widget<ElevatedButton>(key('checkout_submit')).onPressed,
          isNotNull);
      await tap(key('checkout_submit'));
      await wait(key('order_number'));
      expect(find.textContaining('600.000'), findsWidgets);
      expect(find.textContaining('OD-'), findsWidgets);
      await t.scrollUntilVisible(key('order_credit_plan'), 300,
          scrollable: find.byType(Scrollable).first);
      await t.pump(const Duration(milliseconds: 500));
      final label = switch (plan) {
        'SEASON_END' => 'Trả cuối vụ',
        'END_OF_MONTH' => 'Trả cuối tháng',
        _ => 'Trả góp',
      };
      expect(
          find.descendant(
              of: key('order_credit_plan'),
              matching: find.textContaining(label)),
          findsWidgets);
    });
  }
}
