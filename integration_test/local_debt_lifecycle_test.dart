import 'package:farmer_mobile/app.dart';
import 'package:farmer_mobile/core/config/app_config.dart';
import 'package:farmer_mobile/core/network/token_storage.dart';
import 'package:farmer_mobile/core/storage/app_prefs.dart';
import 'package:farmer_mobile/features/auth/widgets/auth_widgets.dart';
import 'package:farmer_mobile/features/orders/widgets/payment_schedule.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Each stage uses the same real Local entry. Management reviews it between device runs.
// No repository, HTTP adapter, permission, token store or backend response is replaced.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const stage = String.fromEnvironment('LOCAL_DEBT_STAGE');
  testWidgets('Local debt lifecycle: $stage', (t) async {
    expect(AppConfig.apiBaseUrl, 'http://10.0.2.2:50950');
    expect(['request', 'approved-dispute', 'verify-keep', 'rescheduled'],
        contains(stage));
    const secret = String.fromEnvironment('LOCAL_DEMO_PASSWORD');
    const id = String.fromEnvironment('LOCAL_DEBT_ID');
    expect(secret, isNotEmpty);
    expect(id, isNotEmpty);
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
      await t.pump(const Duration(milliseconds: 400));
    }

    Future<void> tap(Finder target) async {
      await wait(target);
      await t.ensureVisible(target.first);
      await t.pump(const Duration(milliseconds: 250));
      await t.tap(target.first);
      await t.pump(const Duration(milliseconds: 400));
    }

    Future<void> reveal(Finder target) async {
      if (target.evaluate().isEmpty) {
        t
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .jumpTo(0);
        await t.pump(const Duration(milliseconds: 250));
      }
      for (var i = 0; i < 12 && target.evaluate().isEmpty; i++) {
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
    if (stage == 'rescheduled') {
      const order = String.fromEnvironment('LOCAL_INSTALLMENT_ORDER');
      const firstDue = String.fromEnvironment('LOCAL_EXPECTED_DUE');
      const expectedInterest = int.fromEnvironment('LOCAL_SCHEDULE_INTEREST');
      expect(order, isNotEmpty);
      expect(firstDue, isNotEmpty);
      GoRouter.of(t.element(key('home_greeting'))).go('/orders/$order');
      await wait(key('order_number'));
      await reveal(key('order_credit_plan'));
      await wait(find.byType(PaymentSchedule));
      final rows = t.widget<PaymentSchedule>(find.byType(PaymentSchedule)).rows;
      expect(rows, hasLength(3));
      final first = DateTime.parse(firstDue);
      for (var i = 0; i < rows.length; i++) {
        expect(rows[i].number, i + 1);
        expect(
            rows[i].dueDate, DateTime(first.year, first.month + i, first.day));
        expect(rows[i].principal, 200000);
      }
      expect(rows.fold<double>(0, (sum, row) => sum + row.interest),
          expectedInterest);
      await reveal(key('schedule_total'));
      expect(
          find.descendant(
              of: key('schedule_total'), matching: find.text('606.000 đ')),
          findsOneWidget);
      return;
    }
    GoRouter.of(t.element(key('home_greeting'))).go('/debt/$id');
    await wait(key('debt_amount'));
    expect(t.widget<Text>(key('debt_amount')).data, '600.000 đ');

    if (stage == 'request') {
      await reveal(key('debt_request_extension'));
      await tap(key('debt_request_extension'));
      await tap(key('extension_reason_MAT_MUA'));
      await t.enterText(key('extension_note'),
          'QA Local: mất mùa, xin dời hạn trả theo vụ sau.');
      FocusManager.instance.primaryFocus?.unfocus();
      await tap(key('extension_submit'));
      await reveal(key('extension_pending'));
      expect(key('debt_request_extension'), findsNothing);
    } else {
      await reveal(key('extension_approved'));
      const expectedDue = String.fromEnvironment('LOCAL_EXPECTED_DUE');
      expect(expectedDue, isNotEmpty);
      final due = DateTime.parse(expectedDue);
      final dueLabel = '${due.day.toString().padLeft(2, '0')}/'
          '${due.month.toString().padLeft(2, '0')}/${due.year}';
      expect(
          find.descendant(
              of: key('extension_approved'),
              matching: find.textContaining(dueLabel)),
          findsWidgets);
      if (stage == 'approved-dispute') {
        await reveal(key('debt_dispute'));
        await tap(key('debt_dispute'));
        await t.enterText(key('dispute_reason'),
            'QA Local: đề nghị đối chiếu hóa đơn và lịch trả.');
        FocusManager.instance.primaryFocus?.unfocus();
        await tap(key('dispute_submit'));
        await reveal(key('debt_disputed_note'));
      } else {
        expect(key('debt_disputed_note'), findsNothing);
        expect(key('debt_dispute'), findsWidgets);
      }
    }
  });
}
