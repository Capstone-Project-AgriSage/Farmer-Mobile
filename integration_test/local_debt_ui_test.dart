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
  const stage =
      String.fromEnvironment('LOCAL_DEBT_STAGE', defaultValue: 'allocation');
  testWidgets(
      stage == 'overdue'
          ? 'Local overdue debt blocks credit checkout and opens repayment without posting'
          : 'Local farmer signs in and checks a multi-entry payment without submitting',
      (t) async {
    expect(['allocation', 'overdue'], contains(stage));
    expect(AppConfig.apiBaseUrl, 'http://10.0.2.2:50950');
    const secret = String.fromEnvironment('LOCAL_DEMO_PASSWORD');
    expect(secret.isNotEmpty, true);
    final prefs = await SharedPreferences.getInstance();
    await prefs
        .clear(); // A previous emulator run must not supply a token or a half-finished payment.
    await TokenStorage().clear();
    await t.pumpWidget(ProviderScope(overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
    ], child: const AgriSageApp()));

    Finder key(String name) => find.byKey(Key(name));
    Future<void> wait(Finder target) async {
      for (var i = 0; i < 120 && target.evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 250));
      }
      if (target.evaluate().isEmpty) {
        debugPrint(
            'Visible labels at timeout: ${find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>().where((s) => s != secret).join(" | ")}');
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

    await wait(find.text('Bỏ qua').evaluate().isNotEmpty
        ? find.text('Bỏ qua')
        : find.byWidgetPredicate(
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
    await tap(key('home_qa_debt'));
    await wait(key('debt_balance'));
    if (stage == 'overdue') {
      expect(t.widget<Text>(key('debt_balance')).data, '600.000 đ');
      await wait(key('debt_overdue_banner'));
      expect(
          find.descendant(
              of: key('debt_overdue_banner'),
              matching: find.textContaining('600.000 đ')),
          findsWidgets);
      const product = String.fromEnvironment('LOCAL_PRODUCT');
      const pack = String.fromEnvironment('LOCAL_PACK');
      expect(product, isNotEmpty);
      expect(pack, isNotEmpty);
      GoRouter.of(t.element(key('debt_balance'))).go('/products/$product');
      await tap(key('pack_$pack'));
      await tap(key('buy_now'));
      await wait(key('checkout_total'));
      await wait(key('credit_pay_overdue'));
      expect(find.textContaining('600.000 đ nợ quá hạn'), findsWidgets);
      await tap(key('opt_credit'));
      expect(key('credit_plan_picker'), findsNothing);
      await tap(key('order_agree'));
      expect(
          t.widget<ElevatedButton>(key('checkout_submit')).onPressed, isNotNull,
          reason: 'Full payment remains available; credit is blocked');
      await tap(key('credit_pay_overdue'));
      await wait(key('repay_amount'));
      expect(find.text('Tổng nợ hiện tại'), findsWidgets);
      debugPrint('LOCAL_OVERDUE_READ_ONLY_COMPLETE');
      return;
    }
    expect(find.textContaining('3.600.000'), findsWidgets);
    await tap(key('debt_repay'));
    await tap(key('repay_amount'));
    await t.enterText(key('repay_amount'), '400000');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump(const Duration(milliseconds: 900));
    await t.drag(find.byType(ListView).last, const Offset(0, -300));
    await t.pump(const Duration(milliseconds: 600));
    await wait(key('repay_preview'));
    await t.ensureVisible(key('repay_preview'));
    await wait(find.textContaining('−300.000'));
    await wait(find.textContaining('−100.000'));
    await wait(find.textContaining('Trừ gốc 400.000'));
    await tap(key('repay_mode_choose'));
    await t.drag(find.byType(ListView).last, const Offset(0, -400));
    await wait(key('choose_total'));
    expect(find.textContaining('Trừ gốc 400.000'), findsNothing);
  });
}
