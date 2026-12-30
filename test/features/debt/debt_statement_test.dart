import 'package:farmer_mobile/core/network/api_exception.dart';
import 'package:farmer_mobile/core/network/dio_client.dart';
import 'package:farmer_mobile/features/debt/data/debt_repository.dart';
import 'package:farmer_mobile/features/debt/data/debt_statement.dart';
import 'package:farmer_mobile/features/debt/screens/debt_statement_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/auth_fakes.dart';
import '../../helpers/debt_fakes.dart';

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

void main() {
  group('khoảng ngày', () {
    test('tháng trước của tháng 1 là cả tháng 12 năm ngoái', () {
      final p = statementPeriods(DateTime(2027, 1, 15, 9, 30));
      expect(p['Tháng này'], (from: DateTime(2027), to: DateTime(2027, 1, 15)));
      expect(p['Tháng trước'], (from: DateTime(2026, 12), to: DateTime(2026, 12, 31)));
      expect(p['6 tháng gần đây'], (from: DateTime(2026, 8), to: DateTime(2027, 1, 15)));
    });

    test('số ngày tính cả hai đầu', () {
      expect(statementDays((from: DateTime(2026, 12, 30), to: DateTime(2026, 12, 30))), 1);
      expect(statementDays((from: DateTime(2026), to: DateTime(2026, 12, 31))), 365);
    });
  });

  group('gọi API', () {
    late FakeAdapter adapter;
    DebtRepository repo(FakeHandler h) {
      adapter = FakeAdapter(h);
      return DebtRepository(createApiDio(
        baseUrl: 'http://test',
        storage: MemoryTokenStorage(),
        onSessionExpired: () async {},
        adapter: adapter,
      ));
    }

    test('gửi ngày dạng yyyy-MM-dd và đọc đủ số liệu', () async {
      final from = DateTime(2026, 12), to = DateTime(2026, 12, 30);
      final s = await repo((_) => jsonBody(200, statementJson(from, to))).statement(from, to);
      expect(adapter.requests.single.path, '/api/me/debt/statement');
      expect(adapter.requests.single.queryParameters,
          {'fromDate': '2026-12-01', 'toDate': '2026-12-30'});
      expect(s.opening.total + s.increases - s.decreases, s.closing.total);
      expect(s.lines.map((l) => l.label), [
        'Mua chịu đơn DH-1, trả 3 kỳ',
        'Lãi trả trễ tháng 12/2026',
        'Trả nợ, phiếu PM-1 (Tiền mặt)',
      ]);
    });

    test('chưa có sổ nợ: báo bằng tiếng Việt', () async {
      final r = repo((_) => jsonBody(404, {'title': 'Not found'}));
      await expectLater(
          r.statement(DateTime(2026, 12), DateTime(2026, 12, 30)),
          throwsA(isA<ApiException>()
              .having((e) => e.message, 'message', contains('chưa có sổ nợ'))));
    });
  });

  group('màn đối chiếu', () {
    testWidgets('mở từ Công nợ, hiện nợ đầu kỳ, phát sinh, nợ cuối kỳ', (tester) async {
      final h = await open(tester, '/debt');
      await tester.ensureVisible(find.byKey(const Key('debt_statement')));
      await tester.tap(find.byKey(const Key('debt_statement')));
      await tester.pumpAndSettle();

      expect(find.byType(DebtStatementScreen), findsOneWidget);
      expect(textOf(tester, 'statement_opening'), '500.000 đ');
      expect(textOf(tester, 'statement_increases'), '1.964.379 đ');
      expect(textOf(tester, 'statement_decreases'), '500.000 đ');
      expect(textOf(tester, 'statement_closing'), '1.964.379 đ');
      expect(find.text('Lãi trả trễ tháng 12/2026'), findsOneWidget);
      expect(h.debt.statementCalls.single.from.day, 1, reason: 'mở ra là tháng này');
    });

    testWidgets('đổi sang tháng trước thì hỏi lại đúng khoảng ngày', (tester) async {
      final h = await open(tester, '/debt/statement');
      await tester.tap(find.byKey(const Key('statement_Tháng trước')));
      await tester.pumpAndSettle();
      final p = h.debt.statementCalls.last;
      expect(p, statementPeriods(DateTime.now())['Tháng trước']);
    });

    testWidgets('không có phát sinh: nói rõ', (tester) async {
      await open(tester, '/debt/statement', setup: (h) {
        h.debt.statement0 = (from, to) => DebtStatement(
            fromDate: from,
            toDate: to,
            opening: const DebtStatementBalance(),
            closing: const DebtStatementBalance());
      });
      expect(find.byKey(const Key('statement_empty')), findsOneWidget);
      expect(textOf(tester, 'statement_closing'), '0 đ');
      expect(find.byKey(const Key('statement_overdue')), findsNothing);
    });

    testWidgets('lỗi mạng: báo lỗi, thử lại thì có số liệu', (tester) async {
      final h = await open(tester, '/debt/statement', setup: (h) {
        h.debt.statementError = const ApiException(
            kind: ApiErrorKind.network, message: 'Không kết nối được máy chủ.');
      });
      expect(find.text('Không kết nối được máy chủ.'), findsOneWidget);
      h.debt.statementError = null;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(textOf(tester, 'statement_closing'), '1.964.379 đ');
    });

    testWidgets('máy hẹp, số tiền lớn: không tràn', (tester) async {
      final h = AppHarness()..signIn();
      h.debt.statement0 = (from, to) => DebtStatement(
            fromDate: from,
            toDate: to,
            opening: const DebtStatementBalance(principal: 123456789),
            closing: const DebtStatementBalance(principal: 123456789),
            lines: [
              DebtStatementLine(
                  date: to,
                  kind: 'MANUAL_DEBT',
                  reference: 'DE-20261230-0001',
                  detail: 'Nợ cũ chuyển từ sổ giấy sang',
                  increase: 123456789,
                  balance: 246913578),
            ],
          );
      await h.pump(tester, initial: '/debt/statement');
      tester.view.physicalSize = const Size(390, 1400);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Nợ cũ chuyển từ sổ giấy'), findsOneWidget);
    });

    testWidgets('chưa có sổ nợ: không có nút đối chiếu', (tester) async {
      await open(tester, '/debt', setup: (h) => h.debt.account0 = null);
      expect(find.byKey(const Key('debt_statement')), findsNothing);
    });
  });
}
