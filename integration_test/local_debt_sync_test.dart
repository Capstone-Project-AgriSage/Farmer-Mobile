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
  const secret = String.fromEnvironment('LOCAL_DEMO_PASSWORD');
  testWidgets(
      'Cash collected by Management automatically updates the open farmer screen',
      (t) async {
    expect(AppConfig.apiBaseUrl, 'http://10.0.2.2:50950');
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
    String? amount(String id) => t.widget<Text>(key(id)).data;
    expect(amount('debt_balance'), '3.000.000 đ');
    expect(amount('credit_available'), '17.000.000 đ');
    debugPrint('SYNC_READY balance=3000000 available=17000000');
    for (var i = 0; i < 360; i++) {
      await t.pump(const Duration(milliseconds: 250));
      if (key('debt_balance').evaluate().isNotEmpty &&
          amount('debt_balance') == '2.750.000 đ' &&
          amount('credit_available') == '17.250.000 đ') {
        break;
      }
    }
    expect(amount('debt_balance'), '2.750.000 đ');
    expect(amount('credit_available'), '17.250.000 đ');
    debugPrint('SYNC_UPDATED balance=2750000 available=17250000');
    await tap(key('debt_history'));
    await wait(find.text('250.000 đ'));
    await wait(find.text('Tiền mặt'));
    debugPrint('SYNC_RECEIPT cash=250000');
  }, skip: secret.isEmpty);
}
