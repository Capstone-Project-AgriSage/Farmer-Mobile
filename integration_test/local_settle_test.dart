import 'package:farmer_mobile/app.dart';
import 'package:farmer_mobile/core/config/app_config.dart';
import 'package:farmer_mobile/core/storage/app_prefs.dart';
import 'package:farmer_mobile/core/network/token_storage.dart';
import 'package:farmer_mobile/features/auth/widgets/auth_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'Local farmer signs in and checks a multi-entry payment and submits only to local simulated payOS',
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
    await tap(key('repay_mode_oldest'));
    await tap(key('repay_full'));
    await wait(find.textContaining('Trừ gốc 3.600.000'));
    await tap(key('repay_submit'));
    await wait(find.text('Thanh toán thử'));
    await tap(find.text('Thanh toán nhanh (môi trường thử)'));
    await wait(find.text('Thanh toán thành công!'));
    await tap(find.text('Quay lại Sổ nợ'));
    await wait(key('debt_balance'));
    expect(t.widget<Text>(key('debt_balance')).data, startsWith('0'));
  });
}
