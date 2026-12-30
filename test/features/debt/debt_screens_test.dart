import 'dart:async';
import 'package:farmer_mobile/core/network/api_exception.dart';
import 'package:farmer_mobile/features/debt/data/debt_models.dart';
import 'package:farmer_mobile/features/debt/screens/debt_detail_screen.dart';
import 'package:farmer_mobile/features/debt/screens/debt_history_screen.dart';
import 'package:farmer_mobile/features/debt/screens/debt_list_screen.dart';
import 'package:farmer_mobile/features/debt/screens/debt_repay_screen.dart';
import 'package:farmer_mobile/features/orders/data/credit_plan.dart';
import 'package:farmer_mobile/features/orders/data/order_models.dart';
import 'package:farmer_mobile/features/payment/providers/payment_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/debt_fakes.dart';
import '../../helpers/order_fakes.dart';

const _net = ApiException(
    kind: ApiErrorKind.network, message: 'Không kết nối được máy chủ. Kiểm tra mạng và thử lại.');

Future<AppHarness> open(WidgetTester tester, String route,
    {void Function(AppHarness)? setup}) async {
  final h = AppHarness()..signIn();
  setup?.call(h);
  await h.pump(tester, initial: route);
  await tester.pumpAndSettle();
  return h;
}

String textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

/// Số tiền đang nhập cho một khoản ở chế độ chọn khoản.
String amountOf(WidgetTester tester, String entryId) =>
    tester.widget<TextField>(find.byKey(Key('choose_amount_$entryId'))).controller!.text;

void seed(AppHarness h, List<DebtEntrySummary> entries) {
  h.debt.entries0 = entries;
  for (final e in entries) {
    h.debt.details[e.id] = detailOf(e.id,
        status: e.status,
        original: e.originalAmount,
        paid: e.totalPaid,
        overdue: e.isOverdue,
        overdueDays: e.overdueDays);
  }
}

void main() {
  group('Tổng quan công nợ', () {
    testWidgets('chưa có hạn mức và chưa có sổ nợ: hướng dẫn liên hệ cửa hàng', (tester) async {
      await open(tester, '/debt', setup: (h) {
        h.credit.credit = null;
        h.debt.account0 = null;
      });

      expect(find.textContaining('Bạn chưa có hạn mức mua ghi nợ'), findsOneWidget);
      expect(find.byKey(const Key('debt_repay')), findsNothing);
      expect(find.byKey(const Key('credit_card')), findsNothing);
    });

    testWidgets('hiện hạn mức, dư nợ lấy từ sổ nợ, còn mua chịu được; không nói kỳ hạn chung', (tester) async {
      await open(tester, '/debt', setup: (h) {
        h.credit.credit = creditOf(available: 7000000, term: 30);
        h.debt.account0 = accountOf(balance: 3000000, open: 2);
        seed(h, [entryOf('a', due: DateTime(2026, 10, 25))]);
      });

      expect(textOf(tester, 'credit_limit'), '10.000.000 đ');
      expect(textOf(tester, 'credit_owing'), '3.000.000 đ',
          reason: 'ưu tiên số nợ từ sổ nợ');
      expect(textOf(tester, 'credit_available'), '7.000.000 đ');
      expect(find.textContaining('Kỳ hạn'), findsNothing, reason: 'hạn trả theo cách trả của từng đơn');
      expect(textOf(tester, 'debt_balance'), '3.000.000 đ');
      final usage = tester.widget<LinearProgressIndicator>(
          find.descendant(of: find.byKey(const Key('credit_usage')), matching: find.byType(LinearProgressIndicator)));
      expect(usage.value, closeTo(0.3, 0.001), reason: 'đã dùng = dư nợ / hạn mức');
      expect(find.byKey(const Key('debt_overdue_banner')), findsNothing);
      expect(find.byKey(const Key('debt_repay')), findsOneWidget);
      expect(find.text('CN-a'), findsOneWidget);
      expect(find.byKey(const Key('credit_reserved')), findsNothing,
          reason: 'không giữ gì thì không hiện dòng đang giữ');
    });

    testWidgets('có đơn mua chịu chưa giao: hiện số đang giữ và thanh tính cả phần giữ', (tester) async {
      await open(tester, '/debt', setup: (h) {
        h.credit.credit = creditOf(available: 6600000, reserved: 400000);
        h.debt.account0 = accountOf(balance: 3000000, open: 1);
        seed(h, [entryOf('a', due: DateTime(2026, 10, 25))]);
      });

      expect(find.byKey(const Key('credit_reserved')), findsOneWidget);
      expect(find.text('Đang giữ cho đơn mua chịu chưa giao'), findsOneWidget);
      expect(textOf(tester, 'credit_reserved_amount'), '400.000 đ');
      expect(textOf(tester, 'credit_owing'), '3.000.000 đ');
      expect(textOf(tester, 'credit_available'), '6.600.000 đ');
      final usage = tester.widget<LinearProgressIndicator>(
          find.descendant(of: find.byKey(const Key('credit_usage')), matching: find.byType(LinearProgressIndicator)));
      expect(usage.value, closeTo(0.34, 0.001), reason: '(đang nợ + đang giữ) / hạn mức');
    });

    testWidgets('Thu tại quầy khi đang mở sổ, lỗi mạng tạm thời giữ số cũ rồi tự cập nhật', (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final h = await open(tester, '/debt', setup: (h) {
        h.credit.credit = creditOf(available: 7000000);
        h.debt.account0 = accountOf(balance: 3000000, open: 1);
      });
      expect(textOf(tester, 'debt_balance'), '3.000.000 đ');
      h.debt.accountError = _net;
      await tester.pump(const Duration(seconds: 8));
      expect(textOf(tester, 'debt_balance'), '3.000.000 đ');
      h.debt.accountError = null;
      h.credit.credit = creditOf(available: 7250000);
      h.debt.account0 = accountOf(balance: 2750000, open: 1);
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(textOf(tester, 'debt_balance'), '2.750.000 đ');
      expect(textOf(tester, 'credit_available'), '7.250.000 đ');
    });

    testWidgets('Lãi vẫn phải thu nhưng không chiếm hạn mức gốc', (tester) async {
      await open(tester, '/debt', setup: (h) {
        h.credit.credit = creditOf(available: 6600000, reserved: 400000);
        h.debt.account0 = accountOf(balance: 3100000, open: 1);
        seed(h, [entryOf('a', due: DateTime(2026, 10, 25))]);
      });
      expect(textOf(tester, 'credit_owing'), '3.100.000 đ');
      final usage = tester.widget<LinearProgressIndicator>(
          find.descendant(of: find.byKey(const Key('credit_usage')), matching: find.byType(LinearProgressIndicator)));
      expect(usage.value, closeTo(0.34, 0.001));
    });

    test('đọc reservedCredit từ API', () {
      final c = CreditSummary.fromJson({
        'status': 'ACTIVE',
        'creditLimit': 20000000,
        'availableCredit': 13055000,
        'outstandingReceivable': 6600000,
        'reservedCredit': 345000,
      });
      expect(c.reserved, 345000);
      expect(CreditSummary.fromJson({'status': 'ACTIVE'}).reserved, 0);
    });

    testWidgets('có nợ quá hạn: banner đỏ với số tiền quá hạn', (tester) async {
      await open(tester, '/debt', setup: (h) {
        h.credit.credit = creditOf();
        h.debt.account0 = accountOf(balance: 3000000, overdue: 1200000);
        seed(h, [entryOf('a', overdue: true, overdueDays: 4)]);
      });

      expect(find.byKey(const Key('debt_overdue_banner')), findsOneWidget);
      expect(find.textContaining('1.200.000 đ đã quá hạn'), findsOneWidget);
      expect(find.text('Quá hạn 4 ngày'), findsOneWidget);
      expect(find.textContaining('trễ quá số ngày cửa hàng quy định'), findsOneWidget);
      expect(find.textContaining('Trả xong phần này mới'), findsNothing);
    });

    testWidgets('hạn mức bị khoá: cảnh báo và còn mua chịu = 0', (tester) async {
      await open(tester, '/debt', setup: (h) {
        h.credit.credit = creditOf(status: 'SUSPENDED', available: 5000000);
        h.debt.account0 = accountOf(balance: 0, open: 0);
      });

      expect(find.text('Hạn mức đang tạm khoá'), findsOneWidget);
      expect(find.textContaining('chưa được kích hoạt'), findsNothing);
      expect(textOf(tester, 'credit_available'), '0 đ');
      final usage = tester.widget<LinearProgressIndicator>(
          find.descendant(of: find.byKey(const Key('credit_usage')), matching: find.byType(LinearProgressIndicator)));
      expect(usage.value, 0);
    });

    testWidgets('không còn nợ: ẩn nút Trả nợ, báo không có khoản nào', (tester) async {
      await open(tester, '/debt', setup: (h) {
        h.credit.credit = creditOf(available: 10000000);
        h.debt.account0 = accountOf(balance: 0, open: 0);
      });

      expect(find.byKey(const Key('debt_repay')), findsNothing);
      expect(find.byKey(const Key('debt_none')), findsOneWidget);
    });

    testWidgets('có hạn mức nhưng chưa có sổ nợ vẫn hiện thẻ hạn mức', (tester) async {
      await open(tester, '/debt', setup: (h) {
        h.credit.credit = creditOf(available: 10000000);
        h.debt.account0 = null;
      });

      expect(find.byKey(const Key('credit_card')), findsOneWidget);
      expect(find.byKey(const Key('debt_balance')), findsNothing);
    });

    testWidgets('lỗi mạng: Thử lại tải được dữ liệu', (tester) async {
      final h = await open(tester, '/debt', setup: (h) => h.debt.accountError = _net);
      expect(find.textContaining('Không kết nối được máy chủ'), findsOneWidget);

      h.debt.accountError = null;
      h.credit.credit = creditOf();
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('credit_card')), findsOneWidget);
    });

    testWidgets('bấm Trả nợ mở màn trả nợ; bấm khoản nợ mở chi tiết; Xem tất cả mở danh sách',
        (tester) async {
      final h = await open(tester, '/debt', setup: (h) {
        h.credit.credit = creditOf();
        h.debt.account0 = accountOf();
        seed(h, [entryOf('a')]);
      });

      await tester.tap(find.byKey(const Key('debt_view_all')));
      await tester.pumpAndSettle();
      expect(find.byType(DebtListScreen), findsOneWidget);
      h.router.pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('CN-a'));
      await tester.pumpAndSettle();
      expect(find.byType(DebtDetailScreen), findsOneWidget);
      h.router.pop();
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('debt_repay')));
      await tester.tap(find.byKey(const Key('debt_repay')));
      await tester.pumpAndSettle();
      expect(find.byType(DebtRepayScreen), findsOneWidget);
    });

    testWidgets('nút lịch sử mở màn lịch sử (không bị nhầm là mã khoản nợ)', (tester) async {
      await open(tester, '/debt', setup: (h) {
        h.credit.credit = creditOf();
        h.debt.account0 = accountOf();
      });
      await tester.tap(find.byKey(const Key('debt_history')));
      await tester.pumpAndSettle();
      expect(find.byType(DebtHistoryScreen), findsOneWidget);
      expect(find.byType(DebtDetailScreen), findsNothing);
    });
  });

  group('Danh sách khoản nợ', () {
    testWidgets('hiện số khoản nợ, trạng thái, còn phải trả, đã trả một phần', (tester) async {
      await open(tester, '/debt/list', setup: (h) {
        seed(h, [
          entryOf('a', status: 'OPEN', original: 2000000),
          entryOf('b', status: 'PARTIALLY_PAID', original: 1000000, paid: 400000),
          entryOf('c', status: 'PAID', original: 500000, paid: 500000, outstanding: 0),
        ]);
      });

      expect(find.text('CN-a'), findsOneWidget);
      expect(find.text('Chưa trả'), findsWidgets);
      expect(find.text('Đã trả một phần'), findsWidgets);
      expect(find.text('Đã thanh toán'), findsWidgets);
      expect(find.text('2.000.000 đ'), findsOneWidget);
      expect(find.text('600.000 đ'), findsOneWidget, reason: 'còn phải trả của khoản trả một phần');
      expect(find.text('Đã trả 400.000 đ'), findsOneWidget);
      expect(find.byKey(const Key('debt_entry_progress')), findsOneWidget,
          reason: 'chỉ khoản trả một phần có thanh tiến độ');
    });

    testWidgets('lọc Quá hạn gọi API đúng; khoản quá hạn hiện nhãn số ngày', (tester) async {
      final h = await open(tester, '/debt/list', setup: (h) {
        seed(h, [
          entryOf('a'),
          entryOf('b', overdue: true, overdueDays: 5),
        ]);
      });

      await tester.ensureVisible(find.byKey(const Key('debt_filter_OVERDUE')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('debt_filter_OVERDUE')));
      await tester.pumpAndSettle();

      expect(h.debt.entryCalls.last, (page: 1, status: 'OVERDUE'));
      expect(find.byKey(const Key('debt_b')), findsOneWidget);
      expect(find.byKey(const Key('debt_a')), findsNothing);
      expect(find.text('Quá hạn 5 ngày'), findsOneWidget);
    });

    testWidgets('trống: thông báo theo bộ lọc', (tester) async {
      await open(tester, '/debt/list');
      expect(find.text('Bạn chưa có khoản nợ nào.'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('debt_filter_DISPUTED')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('debt_filter_DISPUTED')));
      await tester.pumpAndSettle();
      expect(find.text('Không có khoản nợ "Đang khiếu nại".'), findsOneWidget);
    });

    testWidgets('lỗi mạng: Thử lại', (tester) async {
      final h = await open(tester, '/debt/list', setup: (h) => h.debt.entriesError = _net);
      expect(find.textContaining('Không kết nối được máy chủ'), findsOneWidget);

      h.debt.entriesError = null;
      seed(h, [entryOf('a')]);
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('debt_a')), findsOneWidget);
    });

    testWidgets('nhiều trang: Xem thêm nối thêm, không trùng', (tester) async {
      final h = await open(tester, '/debt/list', setup: (h) {
        h.debt.pageSize0 = 2;
        seed(h, [for (var i = 1; i <= 3; i++) entryOf('e$i')]);
      });
      expect(find.byKey(const Key('debt_e1')), findsOneWidget);
      expect(find.byKey(const Key('debt_e3')), findsNothing);

      await tester.ensureVisible(find.byKey(const Key('debts_load_more')));
      await tester.tap(find.byKey(const Key('debts_load_more')));
      await tester.pumpAndSettle();

      expect(h.debt.entryCalls.last.page, 2);
      expect(find.byKey(const Key('debt_e3')), findsOneWidget);
      expect(find.byKey(const Key('debts_load_more')), findsNothing);
    });

    testWidgets('các kỳ trả góp: số kỳ, phần lãi, số phải trả khi đến hạn', (tester) async {
      await open(tester, '/debt/list', setup: (h) => seed(h, [
            entryOf('k1', order: 'x', original: 1666666, overdue: true, overdueDays: 30,
                interest: const DebtInterestInfo(
                    planType: 'INSTALLMENTS', installmentNumber: 1, installmentCount: 6, overdueInterestAmount: 25000)),
            entryOf('k2', order: 'x', original: 1666666,
                interest: const DebtInterestInfo(
                    planType: 'INSTALLMENTS', installmentNumber: 2, installmentCount: 6, upcomingInterest: 50000)),
          ]));
      expect(find.text('Kỳ 1/6'), findsOneWidget);
      expect(find.text('Kỳ 2/6'), findsOneWidget);
      expect(find.text('Đơn hàng DH-x'), findsNWidgets(2));
      expect(find.text('Trả góp 6 kỳ'), findsNWidgets(2));
      expect(find.text('1.691.666 đ'), findsOneWidget);
      expect(textOf(tester, 'debt_entry_interest'), 'Tiền hàng 1.666.666 đ, lãi trả trễ 25.000 đ');
      expect(textOf(tester, 'debt_entry_upcoming'),
          'Đến hạn bạn trả 1.716.666 đ, gồm 50.000 đ lãi chưa tới ngày tính.');
    });

    testWidgets('khoản được giảm (trả hàng, giảm nợ): hiện số đã giảm', (tester) async {
      await open(tester, '/debt/list',
          setup: (h) => seed(h, [entryOf('a', status: 'PARTIALLY_PAID', paid: 500000, reduced: 300000), entryOf('b')]));
      expect(find.text('Đã giảm 300.000 đ (trả hàng, giảm nợ, xóa nợ)'), findsOneWidget);
      expect(find.byKey(const Key('debt_entry_reduced')), findsOneWidget, reason: 'khoản b không được giảm');
    });

    testWidgets('bấm khoản nợ mở chi tiết', (tester) async {
      await open(tester, '/debt/list', setup: (h) => seed(h, [entryOf('a')]));
      await tester.tap(find.byKey(const Key('debt_a')));
      await tester.pumpAndSettle();
      expect(find.byType(DebtDetailScreen), findsOneWidget);
    });
  });

  group('Chi tiết khoản nợ', () {
    testWidgets('hiện số tiền còn phải trả, hạn, sản phẩm, biến động', (tester) async {
      await open(tester, '/debt/a', setup: (h) {
        h.debt.details['a'] = detailOf('a', status: 'PARTIALLY_PAID', original: 2000000, paid: 500000);
      });

      expect(textOf(tester, 'debt_amount'), '1.500.000 đ');
      expect(find.text('CN-a'), findsOneWidget);
      expect(find.text('DH-a'), findsOneWidget);
      expect(find.text('30/10/2026'), findsOneWidget);
      expect(find.text('Phân NPK 20-20-15'), findsOneWidget);
      expect(find.text('Bao 50 kg × 2'), findsOneWidget);
      expect(find.text('Ghi nợ'), findsOneWidget);
      expect(find.text('Thanh toán'), findsOneWidget);
      expect(find.text('+2.000.000 đ'), findsOneWidget);
      expect(find.text('−500.000 đ'), findsOneWidget);
      expect(find.byKey(const Key('debt_dispute')), findsOneWidget);
      expect(find.byKey(const Key('debt_pay')), findsOneWidget);
    });

    testWidgets('nợ gốc = đã trả + đã giảm + còn nợ', (tester) async {
      await open(tester, '/debt/a', setup: (h) {
        h.debt.details['a'] = DebtEntryDetail.fromJson(entryDetailJson('a', status: 'PARTIALLY_PAID', paid: 500000)
          ..['reducedAmount'] = 300000
          ..['outstandingAmount'] = 1200000);
      });
      expect(textOf(tester, 'debt_amount'), '1.200.000 đ');
      expect(find.text('Đã giảm (trả hàng, giảm nợ, xóa nợ)'), findsOneWidget);
      expect(find.text('300.000 đ'), findsOneWidget);
      expect(find.text('Còn nợ'), findsOneWidget);
    });

    testWidgets('không được giảm: không có dòng đã giảm', (tester) async {
      await open(tester, '/debt/a', setup: (h) {
        h.debt.details['a'] = detailOf('a', status: 'PARTIALLY_PAID', paid: 500000);
      });
      expect(find.byKey(const Key('debt_reduced')), findsNothing);
    });

    testWidgets('đơn nhận khi đổi hàng: nói rõ giá trị hàng đổi lại được trừ trước rồi mới ghi nợ', (tester) async {
      await open(tester, '/debt/a', setup: (h) {
        h.debt.details['a'] = detailOf('a', original: 270500);
        h.orders.paymentsByOrder['o-a'] = paymentsOf(
            total: 313500, paid: 43000, items: [paymentItem('x', method: 'EXCHANGE_CREDIT', amount: 43000)]);
      });
      await tester.scrollUntilVisible(find.byKey(const Key('debt_breakdown_exchange')), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('Vì sao ghi nợ 270.500 đ'), findsOneWidget);
      expect(find.text('313.500 đ'), findsWidgets);
      expect(find.text('Trừ giá trị hàng bạn đổi lại'), findsOneWidget);
      expect(find.text('−43.000 đ'), findsOneWidget);
      expect(find.textContaining('hàng bạn nhận khi đổi hàng'), findsOneWidget);
    });

    testWidgets('một kỳ trả góp: cách trả, tiền hàng, lãi, lãi trễ, số phải trả khi tới hạn; không có xin gia hạn',
        (tester) async {
      await open(tester, '/debt/a', setup: (h) {
        h.debt.details['a'] = DebtEntryDetail.fromJson(entryDetailJson('a',
            original: 1666666,
            outstanding: 1741666,
            overdue: true,
            overdueDays: 30,
            interest: {
              'planType': 'INSTALLMENTS',
              'installmentNumber': 2,
              'installmentCount': 6,
              'interestAmount': 50000,
              'overdueInterestAmount': 25000,
              'upcomingInterest': 0,
            },
            extraTransactions: [
              for (final (type, amount) in [('INTEREST', 50000), ('OVERDUE_INTEREST', 25000)])
                {
                  'transactionType': type,
                  'amountDelta': amount,
                  'balanceAfter': 1741666,
                  'occurredAt': '2026-10-06T02:00:00Z',
                },
            ]));
        // Đơn 10 triệu, ghi nợ cả đơn thành 6 khoản: không có gì phải giải thích.
        h.orders.paymentsByOrder['o-a'] = paymentsOf(
            total: 10000000, paid: 1666666, items: [paymentItem('r', amount: 1666666)]);
        h.debt.debtsByOrder['o-a'] = [
          for (var i = 1; i <= 6; i++) entryOf('k$i', original: i == 6 ? 1666670 : 1666666),
        ];
      });
      expect(find.text('Trả góp 6 kỳ · Kỳ 2/6'), findsOneWidget);
      expect(find.text('Tiền hàng'), findsOneWidget);
      expect(textOf(tester, 'debt_amount'), '1.741.666 đ');
      expect(find.descendant(of: find.byKey(const Key('debt_interest')), matching: find.text('50.000 đ')),
          findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const Key('debt_overdue_interest')), matching: find.text('25.000 đ')),
          findsOneWidget);
      expect(find.byKey(const Key('debt_reduced')), findsNothing, reason: 'lãi không phải phần giảm');
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.text('+50.000 đ'), findsOneWidget);
      expect(find.text('Lãi trong kỳ'), findsWidgets);
      expect(find.text('Lãi trả trễ'), findsWidgets);
      expect(find.text('OVERDUE_INTEREST'), findsNothing);
      expect(find.byKey(const Key('debt_request_extension')), findsNothing);
      expect(find.text('Gia hạn khoản nợ'), findsNothing);
      expect(find.byKey(const Key('debt_breakdown')), findsNothing);
    });

    testWidgets('trả góp có trả trước khi mua: giải thích theo tổng các kỳ', (tester) async {
      await open(tester, '/debt/a', setup: (h) {
        h.debt.details['a'] = DebtEntryDetail.fromJson(entryDetailJson('a', original: 500000, interest: {
          'planType': 'INSTALLMENTS',
          'installmentNumber': 1,
          'installmentCount': 2,
        }));
        h.orders.paymentsByOrder['o-a'] = paymentsOf(
            total: 1200000, paid: 200000, items: [paymentItem('c', method: 'CASH', amount: 200000)]);
        h.debt.debtsByOrder['o-a'] = [
          entryOf('a', original: 500000),
          entryOf('b', original: 500000),
        ];
      });
      await tester.scrollUntilVisible(find.byKey(const Key('debt_breakdown')), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('Vì sao ghi nợ 1.000.000 đ'), findsOneWidget);
    });

    testWidgets('nợ cuối vụ chưa tới ngày tính lãi: nói trước số phải trả khi đến hạn, vẫn xin gia hạn được',
        (tester) async {
      await open(tester, '/debt/a', setup: (h) {
        h.debt.details['a'] = DebtEntryDetail.fromJson(entryDetailJson('a', interest: {
          'planType': 'SEASON_END',
          'installmentNumber': 1,
          'installmentCount': 1,
          'interestAmount': 0,
          'overdueInterestAmount': 0,
          'upcomingInterest': 60000,
        }));
      });
      expect(textOf(tester, 'debt_upcoming'), contains('Đến hạn bạn trả 2.060.000 đ, gồm 60.000 đ lãi'));
      await tester.scrollUntilVisible(find.byKey(const Key('debt_request_extension')), 200,
          scrollable: find.byType(Scrollable).first);
    });

    testWidgets('trả trước một phần khi mua: nêu phần đã trả, không nói về đổi hàng', (tester) async {
      await open(tester, '/debt/a', setup: (h) {
        h.debt.details['a'] = detailOf('a', original: 1500000);
        h.orders.paymentsByOrder['o-a'] = paymentsOf(
            total: 2000000, paid: 500000, items: [paymentItem('c', method: 'CASH', amount: 500000)]);
      });
      await tester.scrollUntilVisible(find.byKey(const Key('debt_breakdown')), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('Đã trả khi mua (Tiền mặt)'), findsOneWidget);
      expect(find.byKey(const Key('debt_breakdown_exchange')), findsNothing);
    });

    testWidgets('ghi nợ cả đơn: không có thẻ giải thích', (tester) async {
      await open(tester, '/debt/a', setup: (h) {
        h.debt.details['a'] = detailOf('a', original: 2000000);
        h.orders.paymentsByOrder['o-a'] = paymentsOf(total: 2000000);
      });
      expect(find.byKey(const Key('debt_breakdown')), findsNothing);
    });

    testWidgets('chưa trả đồng nào: không có thanh tiến độ đã trả', (tester) async {
      await open(tester, '/debt/a', setup: (h) {
        h.debt.details['a'] = detailOf('a', original: 2000000, paid: 0);
      });
      expect(find.byKey(const Key('debt_progress')), findsNothing);
    });

    testWidgets('quá hạn: banner nêu số ngày', (tester) async {
      await open(tester, '/debt/a', setup: (h) {
        h.debt.details['a'] = detailOf('a', overdue: true, overdueDays: 7);
      });
      expect(find.textContaining('quá hạn 7 ngày'), findsOneWidget);
    });

    testWidgets('đã thanh toán đủ: không còn nút Trả nợ / Khiếu nại', (tester) async {
      await open(tester, '/debt/a', setup: (h) {
        h.debt.details['a'] = detailOf('a', status: 'PAID', original: 2000000, paid: 2000000);
      });
      expect(find.byKey(const Key('debt_pay')), findsNothing);
      expect(find.byKey(const Key('debt_dispute')), findsNothing);
      expect(find.text('Giá trị khoản nợ'), findsOneWidget);
    });

    testWidgets('đang khiếu nại: ẩn nút Khiếu nại, vẫn trả nợ được, có ghi chú', (tester) async {
      await open(tester, '/debt/a', setup: (h) {
        h.debt.details['a'] = DebtEntryDetail.fromJson(entryDetailJson('a', status: 'DISPUTED', actions: [
          {'actionType': 'DISPUTE', 'reason': 'Sai số lượng', 'createdAt': '2026-10-06T02:00:00Z'}
        ]));
      });
      expect(find.byKey(const Key('debt_dispute')), findsNothing);
      expect(find.byKey(const Key('debt_pay')), findsOneWidget);
      expect(find.byKey(const Key('debt_disputed_note')), findsOneWidget);
      expect(find.text('Bạn khiếu nại khoản nợ'), findsOneWidget);
      expect(find.text('"Sai số lượng"'), findsOneWidget);
    });

    testWidgets('khiếu nại: bỏ trống lý do thì báo lỗi, không gọi API', (tester) async {
      final h = await open(tester, '/debt/a',
          setup: (h) => h.debt.details['a'] = detailOf('a'));

      await tester.tap(find.byKey(const Key('debt_dispute')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dispute_submit')));
      await tester.pumpAndSettle();

      expect(find.text('Vui lòng nhập lý do khiếu nại'), findsOneWidget);
      expect(h.debt.disputes, isEmpty);
    });

    testWidgets('khiếu nại thành công: gọi API với lý do, hiện trạng thái mới', (tester) async {
      final h = await open(tester, '/debt/a',
          setup: (h) => h.debt.details['a'] = detailOf('a'));

      await tester.tap(find.byKey(const Key('debt_dispute')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('dispute_reason')), '  Chưa nhận đủ hàng ');
      await tester.tap(find.byKey(const Key('dispute_submit')));
      await tester.pumpAndSettle();

      expect(h.debt.disputes.single, (id: 'a', reason: 'Chưa nhận đủ hàng'));
      expect(find.textContaining('Đã gửi khiếu nại'), findsOneWidget);
      expect(find.byKey(const Key('debt_disputed_note')), findsOneWidget);
      expect(find.byKey(const Key('debt_dispute')), findsNothing);
    });

    testWidgets('khiếu nại: đóng hộp thoại thì không gọi API', (tester) async {
      final h = await open(tester, '/debt/a',
          setup: (h) => h.debt.details['a'] = detailOf('a'));

      await tester.tap(find.byKey(const Key('debt_dispute')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dispute_cancel')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('dispute_reason')), findsNothing);
      expect(h.debt.disputes, isEmpty);
    });

    testWidgets('khiếu nại thất bại: giữ nguyên màn, hiện lỗi', (tester) async {
      final h = await open(tester, '/debt/a', setup: (h) {
        h.debt.details['a'] = detailOf('a');
        h.debt.disputeError = const ApiException(
            kind: ApiErrorKind.businessRule,
            statusCode: 422,
            message: 'Khoản nợ này đã được khiếu nại, đang chờ cửa hàng xử lý.');
      });

      await tester.tap(find.byKey(const Key('debt_dispute')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('dispute_reason')), 'Sai');
      await tester.tap(find.byKey(const Key('dispute_submit')));
      await tester.pumpAndSettle();

      expect(find.textContaining('đã được khiếu nại'), findsOneWidget);
      expect(find.byKey(const Key('debt_dispute')), findsOneWidget);
      expect(h.debt.disputes.length, 1);
    });

    testWidgets('bấm Trả nợ: mở chế độ chọn khoản, chọn sẵn đúng khoản này với số còn nợ',
        (tester) async {
      await open(tester, '/debt/a', setup: (h) {
        seed(h, [
          entryOf('a', original: 2000000, paid: 500000, status: 'PARTIALLY_PAID',
              due: DateTime(2026, 11, 20)),
          // Khoản khác đến hạn sớm hơn: KHÔNG được trừ vào nó.
          entryOf('b', original: 1000000, due: DateTime(2026, 10, 20)),
        ]);
        h.debt.account0 = accountOf(balance: 2500000);
      });

      await tester.tap(find.byKey(const Key('debt_pay')));
      await tester.pumpAndSettle();

      expect(find.byType(DebtRepayScreen), findsOneWidget);
      expect(find.byKey(const Key('repay_amount')), findsNothing,
          reason: 'không mở kiểu trừ khoản đến hạn trước');
      expect(amountOf(tester, 'a'), '1.500.000');
      expect(amountOf(tester, 'b'), '');
      expect(textOf(tester, 'choose_total'), '1.500.000 đ');
    });

    group('xin gia hạn', () {
      Future<AppHarness> detail(WidgetTester tester,
              {String status = 'OPEN', List<DebtExtensionRequest> ext = const []}) =>
          open(tester, '/debt/a', setup: (h) {
            seed(h, [entryOf('a', status: status)]);
            if (ext.isNotEmpty) h.debt.extensions['a'] = [...ext];
          });

      Future<void> openSheet(WidgetTester tester) async {
        await tester.ensureVisible(find.byKey(const Key('debt_request_extension')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('debt_request_extension')));
        await tester.pumpAndSettle();
      }

      testWidgets('chưa xin lần nào: có nút Xin gia hạn và lời giải thích', (tester) async {
        final h = await detail(tester);
        expect(find.byKey(const Key('debt_request_extension')), findsOneWidget);
        expect(find.text('Xin gia hạn'), findsOneWidget);
        expect(find.byKey(const Key('extension_pending')), findsNothing);
        expect(h.debt.calls, contains('extensions:a'), reason: 'hỏi lời xin của đúng khoản này');
      });

      testWidgets('chưa chọn lý do hoặc mô tả quá ngắn: báo lỗi, không gọi API', (tester) async {
        final h = await detail(tester);
        await openSheet(tester);

        await tester.tap(find.byKey(const Key('extension_submit')));
        await tester.pump();
        expect(find.text('Vui lòng chọn lý do xin gia hạn.'), findsOneWidget);

        await tester.tap(find.byKey(const Key('extension_reason_THIEN_TAI')));
        await tester.enterText(find.byKey(const Key('extension_note')), ' ab ');
        await tester.tap(find.byKey(const Key('extension_submit')));
        await tester.pump();
        expect(find.textContaining('ít nhất 5 ký tự'), findsOneWidget);
        expect(h.debt.extensionCalls, isEmpty);
      });

      testWidgets('gửi được: đúng lý do + mô tả, rồi hiện đang chờ và ẩn nút', (tester) async {
        final h = await detail(tester);
        await openSheet(tester);

        expect(find.text('Hạn trả hiện tại: 30/10/2026'), findsOneWidget);
        for (final code in ['MAT_MUA', 'THIEN_TAI', 'KHO_KHAN', 'KHAC']) {
          expect(find.byKey(Key('extension_reason_$code')), findsOneWidget);
        }
        await tester.tap(find.byKey(const Key('extension_reason_MAT_MUA')));
        await tester.enterText(find.byKey(const Key('extension_note')), '  Lúa bị ngập nặng  ');
        await tester.tap(find.byKey(const Key('extension_submit')));
        await tester.pumpAndSettle();

        expect(h.debt.extensionCalls.single,
            (id: 'a', reason: 'MAT_MUA', note: 'Lúa bị ngập nặng'));
        expect(find.textContaining('Đã gửi yêu cầu gia hạn'), findsOneWidget);
        expect(find.byKey(const Key('extension_pending')), findsOneWidget);
        expect(find.textContaining('(Mất mùa)'), findsOneWidget);
        expect(find.byKey(const Key('debt_request_extension')), findsNothing,
            reason: 'mỗi khoản chỉ một lời xin đang chờ');
      });

      testWidgets('nút Gửi yêu cầu nằm trên thanh điều hướng của máy', (tester) async {
        const navBar = 48.0;
        final h = await detail(tester);
        tester.view.padding = FakeViewPadding(bottom: navBar * tester.view.devicePixelRatio);
        tester.view.viewPadding = FakeViewPadding(bottom: navBar * tester.view.devicePixelRatio);
        addTearDown(tester.view.reset);
        await tester.pumpAndSettle();
        await openSheet(tester);

        final screen = tester.view.physicalSize.height / tester.view.devicePixelRatio;
        final submit = find.byKey(const Key('extension_submit'));
        await tester.ensureVisible(submit);
        expect(tester.getRect(submit).bottom, lessThanOrEqualTo(screen - navBar));
        expect(h.debt.extensionCalls, isEmpty);
      });

      testWidgets('đóng bảng thì không gửi gì', (tester) async {
        final h = await detail(tester);
        await openSheet(tester);
        await tester.tap(find.byKey(const Key('extension_cancel')));
        await tester.pumpAndSettle();
        expect(h.debt.extensionCalls, isEmpty);
        expect(find.byKey(const Key('debt_request_extension')), findsOneWidget);
      });

      testWidgets('đang chờ cửa hàng xem: ghi chú đang chờ, không có nút', (tester) async {
        await detail(tester, ext: [extensionOf('a', reason: 'KHO_KHAN')]);
        expect(find.byKey(const Key('extension_pending')), findsOneWidget);
        expect(find.textContaining('ngày 01/12/2026 (Gia đình khó khăn)'), findsOneWidget);
        expect(find.byKey(const Key('debt_request_extension')), findsNothing);
      });

      testWidgets('bị từ chối: nêu lý do của cửa hàng, cho xin lại', (tester) async {
        await detail(tester, ext: [
          extensionOf('a',
              status: DebtExtensionRequest.rejected, decisionNote: 'Đã gia hạn hai lần rồi'),
        ]);
        expect(find.byKey(const Key('extension_rejected')), findsOneWidget);
        expect(find.textContaining('Lý do: Đã gia hạn hai lần rồi'), findsOneWidget);
        expect(find.text('Xin gia hạn lại'), findsOneWidget);
      });

      testWidgets('kéo xuống tải lại: thấy ngay cửa hàng vừa từ chối', (tester) async {
        final h = await detail(tester, ext: [extensionOf('a')]);
        expect(find.byKey(const Key('extension_pending')), findsOneWidget);

        h.debt.extensions['a'] = [
          extensionOf('a',
              status: DebtExtensionRequest.rejected, decisionNote: 'Trả trước một phần'),
        ];
        await tester.fling(
            find.descendant(
                of: find.byType(RefreshIndicator), matching: find.byType(Scrollable)).first,
            const Offset(0, 500),
            1200);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('extension_pending')), findsNothing);
        expect(find.textContaining('Lý do: Trả trước một phần'), findsOneWidget);
        expect(find.text('Xin gia hạn lại'), findsOneWidget);
      });

      testWidgets('lần xin mới nhất quyết định trạng thái', (tester) async {
        await detail(tester, ext: [
          extensionOf('a',
              status: DebtExtensionRequest.rejected, requestedAt: DateTime.utc(2026, 11, 1)),
          extensionOf('a', requestedAt: DateTime.utc(2026, 12, 1)),
        ]);
        expect(find.byKey(const Key('extension_pending')), findsOneWidget);
        expect(find.byKey(const Key('extension_rejected')), findsNothing);
      });

      testWidgets('đã được đồng ý: báo hạn mới, vẫn xin tiếp được', (tester) async {
        await detail(tester, ext: [extensionOf('a', status: DebtExtensionRequest.approved)]);
        expect(find.byKey(const Key('extension_approved')), findsOneWidget);
        expect(find.textContaining('Hạn trả mới: 30/10/2026'), findsOneWidget);
        expect(find.byKey(const Key('debt_request_extension')), findsOneWidget);
      });

      testWidgets('đang khiếu nại: không cho xin, nói rõ vì sao', (tester) async {
        await detail(tester, status: DebtStatus.disputed);
        expect(find.byKey(const Key('extension_blocked_dispute')), findsOneWidget);
        expect(find.byKey(const Key('debt_request_extension')), findsNothing);
      });

      testWidgets('đã trả xong: không có mục gia hạn', (tester) async {
        await detail(tester, status: DebtStatus.paid);
        expect(find.text('Gia hạn khoản nợ'), findsNothing);
        expect(find.byKey(const Key('debt_request_extension')), findsNothing);
      });

      testWidgets('gửi bị từ chối (đã có lời xin đang chờ): báo lỗi tiếng Việt', (tester) async {
        final h = await detail(tester);
        h.debt.extensionError = const ApiException(
            kind: ApiErrorKind.businessRule,
            statusCode: 422,
            message: 'Bạn đã xin gia hạn khoản này rồi, cửa hàng đang xem xét.');
        await openSheet(tester);
        await tester.tap(find.byKey(const Key('extension_reason_KHAC')));
        await tester.enterText(find.byKey(const Key('extension_note')), 'Cần thêm thời gian');
        await tester.tap(find.byKey(const Key('extension_submit')));
        await tester.pumpAndSettle();

        expect(find.text('Bạn đã xin gia hạn khoản này rồi, cửa hàng đang xem xét.'),
            findsOneWidget);
        expect(h.debt.extensionCalls, hasLength(1));
      });

      testWidgets('không tải được lời xin: vẫn xem được khoản nợ, chưa cho xin', (tester) async {
        await open(tester, '/debt/a', setup: (h) {
          seed(h, [entryOf('a')]);
          h.debt.extensionListError = _net;
        });
        expect(find.byKey(const Key('debt_amount')), findsOneWidget);
        expect(find.byKey(const Key('debt_request_extension')), findsNothing);
      });

      testWidgets('cửa hàng gia hạn sang vụ sau: hiện nhãn và hạn mới', (tester) async {
        await open(tester, '/debt/a', setup: (h) {
          seed(h, [entryOf('a')]);
          h.debt.details['a'] = detailOf('a', actions: [
            {
              'actionType': 'ROLLOVER',
              'reason': 'Mất mùa',
              'newDueDate': '2027-04-30',
              'createdAt': '2026-12-02T03:00:00Z',
            }
          ]);
        });
        expect(find.text('Cửa hàng gia hạn sang vụ sau'), findsOneWidget);
        expect(find.text('Hạn mới: 30/04/2027'), findsOneWidget);
        expect(find.text('ROLLOVER'), findsNothing);
      });
    });

    testWidgets('không tìm thấy (404): báo lỗi tiếng Việt', (tester) async {
      await open(tester, '/debt/zzz');
      expect(find.text('Không tìm thấy khoản nợ.'), findsOneWidget);
    });
  });

  group('Trả nợ', () {
    Future<AppHarness> repay(WidgetTester tester,
        {String route = '/debt/repay', double balance = 3000000, double overdue = 0}) =>
        open(tester, route, setup: (h) {
          h.debt.account0 = accountOf(balance: balance, overdue: overdue);
          seed(h, [
            entryOf('a', original: 2000000, due: DateTime(2026, 10, 20)),
            entryOf('b', original: 1000000, due: DateTime(2026, 11, 20)),
          ]);
        });

    testWidgets('không có nợ: báo không còn khoản nào, không có nút thanh toán', (tester) async {
      await open(tester, '/debt/repay', setup: (h) => h.debt.account0 = accountOf(balance: 0));
      expect(find.text('Bạn không còn khoản nợ nào cần thanh toán.'), findsOneWidget);
      expect(find.byKey(const Key('repay_submit')), findsNothing);
    });

    testWidgets('chưa nhập: nút thanh toán bị khoá, có hướng dẫn', (tester) async {
      await repay(tester);
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('repay_submit'))).onPressed, isNull);
      expect(find.textContaining('Nhập số tiền để xem khoản nợ nào'), findsOneWidget);
      expect(textOf(tester, 'repay_balance'), '3.000.000 đ');
    });

    testWidgets('nhập số tiền: sau khi dừng gõ mới xem trước, trừ khoản sớm nhất trước', (tester) async {
      final h = await repay(tester);

      await tester.enterText(find.byKey(const Key('repay_amount')), '2500000');
      await tester.pump();
      expect(h.debt.previews, isEmpty, reason: 'chưa hết thời gian chờ gõ');
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('repay_submit'))).onPressed, isNull);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      expect(h.debt.previews, [2500000]);
      expect(find.byKey(const Key('repay_preview')), findsOneWidget);
      expect(find.text('CN-a'), findsOneWidget);
      expect(find.text('−2.000.000 đ'), findsOneWidget);
      expect(find.text('Trả hết'), findsOneWidget);
      expect(find.text('CN-b'), findsOneWidget);
      expect(find.text('−500.000 đ'), findsOneWidget);
      expect(find.text('Trả một phần'), findsOneWidget);
      expect(textOf(tester, 'repay_amount_text'), '2.500.000 đ');
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('repay_submit'))).onPressed,
          isNotNull);
    });

    testWidgets('các kỳ của cùng một đơn: bản xem trước và danh sách chọn đều ghi số kỳ', (tester) async {
      await open(tester, '/debt/repay', setup: (h) {
        h.debt.account0 = accountOf(balance: 1000000, open: 2);
        seed(h, [
          for (var i = 1; i <= 2; i++)
            entryOf('k$i', order: 'x', original: 500000, due: DateTime(2027, i, 16),
                interest: DebtInterestInfo(
                    planType: 'INSTALLMENTS', installmentNumber: i, installmentCount: 2)),
        ]);
      });
      await tester.tap(find.byKey(const Key('repay_full')));
      await tester.pumpAndSettle();
      expect(find.text('CN-k1 · Kỳ 1/2'), findsOneWidget);
      expect(find.text('CN-k2 · Kỳ 2/2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('repay_mode_choose')));
      await tester.pumpAndSettle();
      expect(find.text('DH-x · Kỳ 1/2'), findsOneWidget);
      expect(find.text('DH-x · Kỳ 2/2'), findsOneWidget);
    });

    testWidgets('gõ liên tục chỉ xem trước cho giá trị cuối', (tester) async {
      final h = await repay(tester);
      await tester.enterText(find.byKey(const Key('repay_amount')), '1');
      await tester.pump(const Duration(milliseconds: 20));
      await tester.enterText(find.byKey(const Key('repay_amount')), '10');
      await tester.pump(const Duration(milliseconds: 20));
      await tester.enterText(find.byKey(const Key('repay_amount')), '100000');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(h.debt.previews, [100000]);
    });

    testWidgets('vượt tổng nợ: báo lỗi, khoá nút, không xem trước', (tester) async {
      final h = await repay(tester);
      await tester.enterText(find.byKey(const Key('repay_amount')), '3000001');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      expect(find.textContaining('vượt quá tổng nợ (3.000.000 đ)'), findsOneWidget);
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('repay_submit'))).onPressed, isNull);
      expect(h.debt.previews, isEmpty);
    });

    testWidgets('dán số tiền sai không được biến thành số tiền khác', (tester) async {
      await repay(tester);
      await tester.enterText(find.byKey(const Key('repay_amount')), '1.5a00');
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(const Key('repay_amount'))).controller!.text, '');
    });

    testWidgets('dư nợ có phần lẻ từ backend cần đối soát, không làm tròn để trả hết', (tester) async {
      final h = await repay(tester, balance: 3000000.5);
      expect(find.text('Dư nợ cần được cửa hàng đối soát về số tiền nguyên đồng trước khi thanh toán.'), findsOneWidget);
      expect(find.byKey(const Key('repay_submit')), findsNothing);
      expect(h.debt.previews, isEmpty);
    });

    testWidgets('số 0 không hợp lệ', (tester) async {
      await repay(tester);
      await tester.enterText(find.byKey(const Key('repay_amount')), '0');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(find.text('Vui lòng nhập số tiền hợp lệ'), findsOneWidget);
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('repay_submit'))).onPressed, isNull);
    });

    testWidgets('chip "Trả hết nợ" điền tổng nợ và xem trước ngay', (tester) async {
      final h = await repay(tester);
      await tester.tap(find.byKey(const Key('repay_full')));
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(find.byKey(const Key('repay_amount'))).controller!.text,
          '3.000.000');
      expect(h.debt.previews, [3000000]);
      expect(find.text('Trả hết'), findsNWidgets(2));
    });

    testWidgets('chip "Trả khoản quá hạn" chỉ hiện khi có nợ quá hạn', (tester) async {
      await repay(tester);
      expect(find.byKey(const Key('repay_overdue')), findsNothing);
    });

    testWidgets('có nợ quá hạn: chip điền đúng số quá hạn', (tester) async {
      await repay(tester, overdue: 1200000);
      await tester.tap(find.byKey(const Key('repay_overdue')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(const Key('repay_amount'))).controller!.text,
          '1.200.000');
    });

    testWidgets('mở với số gợi ý (từ chi tiết) thì xem trước ngay, không cần gõ', (tester) async {
      final h = await repay(tester, route: '/debt/repay?amount=2000000');
      expect(h.debt.previews, [2000000]);
      expect(find.byKey(const Key('repay_preview')), findsOneWidget);
    });

    testWidgets('không mở payOS khi số tiền chưa phân bổ hết', (tester) async {
      final h = await repay(tester, balance: 4000000);
      await tester.tap(find.byKey(const Key('repay_full')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('repay_unallocated')), findsOneWidget);
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('repay_submit'))).onPressed, isNull);
      expect(h.payments.calls, isEmpty);
    });

    testWidgets('lỗi xem trước: Thử lại', (tester) async {
      final h = await repay(tester, route: '/debt/repay?amount=1000000');
      h.debt.previewError = _net;
      await tester.tap(find.byKey(const Key('repay_full')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Không kết nối được máy chủ'), findsOneWidget);

      expect(tester.widget<ElevatedButton>(find.byKey(const Key('repay_submit'))).onPressed, isNull);
      h.debt.previewError = null;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('repay_preview')), findsOneWidget);
    });

    testWidgets('bấm Thanh toán: tạo link trả nợ đúng số tiền, lưu khoản dở, mở trang payOS', (tester) async {
      final h = await repay(tester);
      await tester.enterText(find.byKey(const Key('repay_amount')), '1200000');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      expect(find.textContaining('Thanh toán 1.200.000 đ qua payOS'), findsOneWidget);
      await tester.tap(find.byKey(const Key('repay_submit')));
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const Key('payos_stub')), findsOneWidget);
      expect(find.text('PAYOS pay1'), findsOneWidget);
      expect(h.payments.calls, contains('createDebt:1200000'));
      // Khoản thanh toán dở đã được nhớ TRƯỚC khi trang payOS mở.
      final saved = h.container.read(pendingPaymentProvider);
      expect(saved?.paymentId, 'pay1');
      expect(saved?.isDebtRepayment, isTrue);
      expect(saved?.amount, 1200000);
      expect(saved?.choices, isEmpty, reason: 'kiểu cũ: không gửi khoản tự chọn');
      expect(h.payments.lastDebtChoices, isNull);
    });

    group('chọn khoản nợ', () {
      Future<AppHarness> choose(WidgetTester tester) async {
        final h = await open(tester, '/debt/repay', setup: (h) {
          h.debt.account0 = accountOf(balance: 3600000);
          seed(h, [
            entryOf('late', original: 1000000, due: DateTime(2026, 11, 20)),
            entryOf('early', original: 2000000, paid: 400000, status: 'PARTIALLY_PAID',
                due: DateTime(2026, 10, 20), overdue: true, overdueDays: 12),
            entryOf('paid', original: 900000, paid: 900000, status: 'PAID'),
            entryOf('half', original: 1000000.5, due: DateTime(2026, 12, 5)),
          ]);
        });
        await tester.tap(find.byKey(const Key('repay_mode_choose')));
        await tester.pumpAndSettle();
        return h;
      }

      ElevatedButton submit(WidgetTester tester) =>
          tester.widget<ElevatedButton>(find.byKey(const Key('choose_submit')));

      testWidgets('liệt kê khoản còn nợ, đến hạn sớm nhất trước; bỏ khoản đã trả', (tester) async {
        final h = await choose(tester);

        expect(h.debt.entryCalls.last, (page: 1, status: null));
        expect(find.byKey(const Key('choose_entry_paid')), findsNothing);
        final early = tester.getTopLeft(find.byKey(const Key('choose_entry_early'))).dy;
        final late = tester.getTopLeft(find.byKey(const Key('choose_entry_late'))).dy;
        expect(early, lessThan(late));
        expect(find.text('Hạn 20/10/2026 · quá hạn 12 ngày'), findsOneWidget);
        expect(find.text('1.600.000 đ'), findsWidgets, reason: 'còn nợ của khoản trả một phần');
        expect(textOf(tester, 'choose_total'), '0 đ');
        expect(submit(tester).onPressed, isNull, reason: 'chưa chọn khoản nào');
        expect(find.byKey(const Key('repay_amount')), findsNothing);
      });

      testWidgets('hiện phân bổ chung, ẩn ngay khi thay đổi số tiền', (tester) async {
        final h = await choose(tester);
        h.debt.jointPreview = const AllocationPreview(
          amount: 1900000, allocations: [], unallocatedAmount: 0,
          toPrincipal: 1880000, toInterest: 20000, interestSaved: 7000,
        );
        await tester.tap(find.byKey(const Key('choose_full_early')));
        await tester.enterText(find.byKey(const Key('choose_amount_late')), '300000');
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
        expect(find.textContaining('Trừ gốc 1.880.000 đ, trả lãi 20.000 đ'), findsOneWidget);
        expect(find.textContaining('tiết kiệm 7.000 đ'), findsOneWidget);
        await tester.enterText(find.byKey(const Key('choose_amount_late')), '1');
        await tester.pump();
        expect(find.textContaining('tiết kiệm 7.000 đ'), findsNothing);
      });

      testWidgets('nhập từng khoản + Trả hết: tổng đúng, gửi đúng các khoản đã chọn', (tester) async {
        final h = await choose(tester);

        await tester.tap(find.byKey(const Key('choose_full_early')));
        await tester.pump();
        expect(amountOf(tester, 'early'), '1.600.000');
        await tester.enterText(find.byKey(const Key('choose_amount_late')), '300000');
        await tester.pump();

        expect(textOf(tester, 'choose_total'), '1.900.000 đ');
        expect(find.text('300.000 đ'), findsOneWidget, reason: 'đọc lại số vừa gõ, có dấu chấm');
        expect(find.text('Thanh toán 1.900.000 đ qua payOS'), findsOneWidget);

        expect(tester.widget<ElevatedButton>(find.byKey(const Key('choose_submit'))).onPressed, isNull,
            reason: 'Chờ đối soát phân bổ sau khi thay đổi số tiền');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(tester.widget<ElevatedButton>(find.byKey(const Key('choose_submit'))).onPressed, isNotNull);

        await tester.tap(find.byKey(const Key('choose_submit')));
        await tester.pump();
        await tester.pump();

        expect(h.payments.calls, contains('createDebt:1900000'));
        expect(h.payments.lastDebtChoices, const [
          DebtChoice(debtEntryId: 'early', amount: 1600000),
          DebtChoice(debtEntryId: 'late', amount: 300000),
        ]);
        expect(find.byKey(const Key('payos_stub')), findsOneWidget);
        final saved = h.container.read(pendingPaymentProvider);
        expect(saved?.choices, h.payments.lastDebtChoices,
            reason: 'nhớ các khoản để "Thanh toán lại" trừ đúng chỗ');
      });

      testWidgets('hai khoản: chờ, lỗi và lệch phân bổ đều khóa trả; thử lại đúng mới mở', (tester) async {
        final h = await choose(tester);
        final pending = Completer<AllocationPreview>();
        h.debt.jointPending = pending;
        await tester.enterText(find.byKey(const Key('choose_amount_early')), '500000');
        await tester.enterText(find.byKey(const Key('choose_amount_late')), '300000');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
        ElevatedButton button() => tester.widget<ElevatedButton>(find.byKey(const Key('choose_submit')));
        expect(button().onPressed, isNull);
        expect(find.byKey(const Key('choose_preview_pending')), findsOneWidget);
        pending.completeError(_net);
        await tester.pumpAndSettle();
        expect(button().onPressed, isNull);
        expect(h.payments.calls, isEmpty);

        h.debt.jointPending = null;
        h.debt.jointPreview = const AllocationPreview(amount: 800000, allocations: [], unallocatedAmount: 0);
        await tester.tap(find.byKey(const Key('choose_preview_retry')));
        await tester.pumpAndSettle();
        expect(button().onPressed, isNull, reason: 'Tổng khớp nhưng thiếu dòng phân bổ vẫn phải chặn');

        h.debt.jointPreview = null;
        await tester.tap(find.byKey(const Key('choose_preview_retry')));
        await tester.pumpAndSettle();
        expect(button().onPressed, isNotNull);
        await tester.enterText(find.byKey(const Key('choose_amount_late')), '400000');
        await tester.pump();
        expect(button().onPressed, isNull, reason: 'Đổi số tiền không được dùng kết quả cũ');
        expect(h.payments.calls, isEmpty);
      });

      testWidgets('vượt số còn nợ của khoản: báo lỗi, khoá nút', (tester) async {
        await choose(tester);
        await tester.enterText(find.byKey(const Key('choose_amount_late')), '1000001');
        await tester.pump();

        expect(find.text('Không trả quá 1.000.000 đ cho khoản này'), findsOneWidget);
        expect(submit(tester).onPressed, isNull);
        expect(textOf(tester, 'choose_total'), '0 đ');
      });

      testWidgets('một khoản sai thì khoá nút dù khoản khác đúng', (tester) async {
        await choose(tester);
        await tester.enterText(find.byKey(const Key('choose_amount_early')), '500000');
        await tester.enterText(find.byKey(const Key('choose_amount_late')), '2000000');
        await tester.pump();
        expect(submit(tester).onPressed, isNull);
      });

      testWidgets('số lẻ đồng cần đối soát, không âm thầm làm tròn xuống', (tester) async {
        await choose(tester);
        await tester.ensureVisible(find.byKey(const Key('choose_full_half')));
        expect(tester.widget<TextButton>(find.byKey(const Key('choose_full_half'))).onPressed, isNull);
        expect(amountOf(tester, 'half'), '');
        expect(find.text('Khoản nợ cần cửa hàng đối soát về số tiền nguyên đồng.'), findsOneWidget);
        expect(find.text('Không trả quá 1.000.000 đ cho khoản này'), findsNothing);
      });

      testWidgets('chỉ nhận chữ số; số 0 coi như không chọn', (tester) async {
        await choose(tester);
        await tester.enterText(find.byKey(const Key('choose_amount_late')), '1.2a0');
        await tester.pump();
        expect(amountOf(tester, 'late'), '');

        await tester.enterText(find.byKey(const Key('choose_amount_late')), '0');
        await tester.pump();
        expect(textOf(tester, 'choose_total'), '0 đ');
        expect(submit(tester).onPressed, isNull);
      });

      testWidgets('chuyển qua lại giữ số đã nhập', (tester) async {
        await choose(tester);
        await tester.enterText(find.byKey(const Key('choose_amount_late')), '250000');
        await tester.pump();
        await tester.tap(find.byKey(const Key('repay_mode_oldest')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('repay_amount')), findsOneWidget);

        await tester.tap(find.byKey(const Key('repay_mode_choose')));
        await tester.pumpAndSettle();
        expect(amountOf(tester, 'late'), '250.000');
      });

      testWidgets('lỗi tải danh sách: Thử lại', (tester) async {
        final h = await open(tester, '/debt/repay', setup: (h) {
          h.debt.account0 = accountOf();
          seed(h, [entryOf('a')]);
          h.debt.entriesError = _net;
        });
        await tester.tap(find.byKey(const Key('repay_mode_choose')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Không kết nối được máy chủ'), findsOneWidget);

        h.debt.entriesError = null;
        await tester.tap(find.text('Thử lại'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('choose_entry_a')), findsOneWidget);
      });

      testWidgets('trả bớt khoản trả cuối vụ: hiện số lãi bớt được; khoản trả cuối tháng thì không hỏi', (tester) async {
        final h = await open(tester, '/debt/repay', setup: (h) {
          h.debt.account0 = accountOf(balance: 3000000);
          seed(h, [
            entryOf('season', original: 2000000, due: DateTime(2027, 2, 5),
                interest: const DebtInterestInfo(planType: CreditPlanType.seasonEnd)),
            entryOf('month', original: 1000000, due: DateTime(2026, 12, 31),
                interest: const DebtInterestInfo(planType: CreditPlanType.endOfMonth)),
          ]);
        });
        await tester.tap(find.byKey(const Key('repay_mode_choose')));
        await tester.pumpAndSettle();

        await tester.enterText(find.byKey(const Key('choose_amount_season')), '500000');
        await tester.enterText(find.byKey(const Key('choose_amount_month')), '500000');
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();

        expect(h.debt.prepays, [(id: 'season', amount: 500000)]);
        expect(find.byKey(const Key('prepay_saving_season')), findsOneWidget);
        expect(find.textContaining('bớt được khoảng 5.000 đ', findRichText: true), findsOneWidget);
        expect(find.byKey(const Key('prepay_saving_month')), findsNothing);
      });

      testWidgets('tạo link lỗi: báo lỗi, ở lại màn', (tester) async {
        final h = await choose(tester);
        h.payments.createError = const ApiException(
            kind: ApiErrorKind.businessRule,
            statusCode: 422,
            message: 'Khoản nợ bạn chọn đã thay đổi (có thể vừa được trả). Vui lòng tải lại và chọn lại.');
        await tester.tap(find.byKey(const Key('choose_full_late')));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();
        expect(h.debt.calls, contains('previewParts'));
        await tester.tap(find.byKey(const Key('choose_submit')));
        await tester.pumpAndSettle();

        expect(find.textContaining('Khoản nợ bạn chọn đã thay đổi'), findsOneWidget);
        expect(find.byType(DebtRepayScreen), findsOneWidget);
        expect(h.container.read(pendingPaymentProvider), isNull);
      });
    });
  });

  group('Lịch sử trả nợ', () {
    testWidgets('hiện các lần trả với trạng thái và số tiền', (tester) async {
      await open(tester, '/debt/history', setup: (h) {
        h.debt.repayments0 = [
          repaymentOf('1', amount: 1000000),
          repaymentOf('2', status: 'PENDING', amount: 300000),
          repaymentOf('3', status: 'CANCELLED', amount: 200000),
        ];
      });

      expect(find.text('Trả nợ PM-1'), findsOneWidget);
      expect(find.text('1.000.000 đ'), findsOneWidget);
      expect(find.text('Đã thanh toán'), findsOneWidget);
      expect(find.text('Chờ thanh toán'), findsOneWidget);
      expect(find.text('Đã huỷ'), findsOneWidget);
      expect(find.text('payOS (VietQR)'), findsNWidgets(3));
    });

    testWidgets('trống: thông báo chưa có lần trả nợ nào', (tester) async {
      await open(tester, '/debt/history');
      expect(find.text('Chưa có lần trả nợ nào.'), findsOneWidget);
    });

    testWidgets('lỗi mạng: Thử lại', (tester) async {
      final h = await open(tester, '/debt/history', setup: (h) => h.debt.repaymentsError = _net);
      expect(find.textContaining('Không kết nối được máy chủ'), findsOneWidget);
      h.debt.repaymentsError = null;
      h.debt.repayments0 = [repaymentOf('1')];
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('repayment_1')), findsOneWidget);
    });

    testWidgets('nhiều trang: Xem thêm', (tester) async {
      final h = await open(tester, '/debt/history', setup: (h) {
        h.debt.pageSize0 = 2;
        h.debt.repayments0 = [for (var i = 1; i <= 3; i++) repaymentOf('$i')];
      });
      expect(find.byKey(const Key('repayment_3')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('repayments_load_more')));
      await tester.tap(find.byKey(const Key('repayments_load_more')));
      await tester.pumpAndSettle();
      expect(h.debt.calls, contains('repayments:2'));
      expect(find.byKey(const Key('repayment_3')), findsOneWidget);
    });
  });
}
