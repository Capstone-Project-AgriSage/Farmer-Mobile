import 'dart:io';

import 'package:dio/dio.dart';
import 'package:farmer_mobile/features/debt/data/debt_repository.dart';
import 'package:farmer_mobile/features/orders/data/credit_plan.dart';
import 'package:farmer_mobile/features/orders/data/order_repository.dart';
import 'package:farmer_mobile/features/orders/widgets/credit_plan_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Host-side test against the two independent POS fixtures. No production URL or external payment gateway.
void main() => registerDebtCheck();

void registerDebtCheck({bool android = false}) {
  testWidgets('Local POS receipts match the farmer account and the live quote',
      (tester) async {
    final password = android
        ? const String.fromEnvironment('LOCAL_DEMO_PASSWORD')
        : Platform.environment['DebtDemo__Password'];
    expect(password, isNotEmpty);
    final quote = await tester.runAsync(() async {
      final previous = HttpOverrides.current;
      if (!android) HttpOverrides.global = null;
      try {
        for (final port in [50951, 50950]) {
          final dio = Dio(BaseOptions(
              baseUrl:
                  android ? 'http://10.0.2.2:$port' : 'http://127.0.0.1:$port',
              followRedirects: false));
          try {
            final login = await dio.post<Map<String, dynamic>>(
                '/api/auth/login',
                data: {'identifier': '0900000001', 'password': password});
            dio.options.headers['Authorization'] =
                'Bearer ${login.data!['accessToken']}';
            final debt = DebtRepository(dio);
            final account = await debt.account();
            expect(account!.currentBalance, port == 50951 ? 2750000 : 3600000);
            final entries = (await debt.entries()).items;
            expect(
                entries.fold<double>(0, (sum, e) => sum + e.outstandingAmount),
                account.currentBalance);
            if (port == 50950) {
              final payment =
                  entries.firstWhere((e) => e.outstandingAmount == 300000);
              final installments =
                  entries.where((e) => e.outstandingAmount == 300000).toList();
              expect(installments, hasLength(2));
              final split = await debt.previewParts(400000, {
                for (final entry in installments) entry.id: 200000,
              });
              expect(split.allocations, hasLength(2));
              expect(split.toPrincipal, 400000);
              expect(split.toInterest, 0);
              expect(split.interestSaved, greaterThanOrEqualTo(0));
              final preview = await debt.prepayPreview(payment.id, 100000);
              expect(preview.remainingTotal, 200000);
              expect(preview.toPrincipal, 100000);
              return await CreditRepository(dio)
                  .quotePlans(600000)
                  .timeout(const Duration(seconds: 15));
            }
          } finally {
            dio.close();
          }
        }
        throw StateError('Missing sale fixture');
      } finally {
        if (!android) HttpOverrides.global = previous;
      }
    });
    expect(quote!.cutoffDay, 15);
    expect(quote.minInstallmentPrincipal, 200000);
    expect(quote.available(CreditPlanType.installments).single.installments, 3);
    final choice = CreditPlanChoice(
        plan: CreditPlanType.installments,
        installments: 3,
        termsKey: quote.termsKey);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: CreditPlanPicker(
                    quote: quote, choice: choice, onChanged: (_) {})))));
    expect(find.text('Lịch trả dự kiến'), findsOneWidget);
    expect(find.byKey(const Key('credit_terms_agree')), findsOneWidget);
    expect(choice.termsAccepted, isFalse);
  });
}
