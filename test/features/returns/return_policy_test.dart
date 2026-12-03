import 'package:dio/dio.dart';
import 'package:farmer_mobile/core/network/api_exception.dart';
import 'package:farmer_mobile/core/network/dio_client.dart';
import 'package:farmer_mobile/features/exchanges/data/exchange_models.dart';
import 'package:farmer_mobile/features/exchanges/data/exchange_repository.dart';
import 'package:farmer_mobile/features/returns/data/return_models.dart';
import 'package:farmer_mobile/features/returns/data/return_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/auth_fakes.dart';
import '../../helpers/order_fakes.dart';
import '../../helpers/return_fakes.dart';

// The store's return and exchange policy (FLOW_4 §6, 2026-12-03): within 30 days of receipt, in whole selling units.
// The server enforces it; the app says it up front and translates the refusals.

const _closed = 'Đã quá 30 ngày kể từ ngày nhận hàng nên đơn này không còn đổi hoặc trả được (chính sách đổi trả của cửa hàng).';

Future<AppHarness> open(WidgetTester tester, String route, {void Function(AppHarness)? setup}) async {
  final h = AppHarness()..signIn();
  h.orders.orders['o1'] = orderOf(id: 'o1', status: 'COMPLETED');
  setup?.call(h);
  await h.pump(tester, initial: route);
  await tester.pumpAndSettle();
  return h;
}

String textOf(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(Key(key))).data!;

void main() {
  group('Màn trả hàng', () {
    testWidgets('nói chính sách 30 ngày, nguyên quy cách và hạn của từng món', (tester) async {
      await open(tester, '/orders/o1/return',
          setup: (h) => h.returns.returnables['o1'] = returnableOf(deadline: '2026-12-31'));
      expect(find.textContaining('trong 30 ngày kể từ ngày nhận hàng, nguyên quy cách bán'), findsOneWidget);
      expect(textOf(tester, 'ret_deadline_oi1'), 'Trả đến hết ngày 31/12/2026');
    });

    testWidgets('quá 30 ngày: hiện câu của cửa hàng, không có form', (tester) async {
      await open(tester, '/orders/o1/return',
          setup: (h) => h.returns.returnables['o1'] =
              returnableOf(fulfilled: 50, returned: 50, blockedReason: _closed));
      expect(find.byKey(const Key('ret_blocked')), findsOneWidget);
      expect(find.text(_closed), findsOneWidget);
      expect(find.byKey(const Key('ret_submit')), findsNothing);
    });

    testWidgets('chỉ còn phần lẻ: nói cửa hàng chỉ nhận nguyên quy cách', (tester) async {
      await open(tester, '/orders/o1/return',
          setup: (h) => h.returns.returnables['o1'] = returnableOf(fulfilled: 50, returned: 40));
      expect(find.textContaining('Cửa hàng chỉ nhận trả nguyên quy cách bán'), findsOneWidget);
    });
  });

  group('Màn đổi hàng', () {
    testWidgets('nói chính sách và hạn đổi của từng món', (tester) async {
      await open(tester, '/orders/o1/exchange',
          setup: (h) => h.exchanges.exchangeables['o1'] = returnableOf(deadline: '2026-12-31'));
      expect(find.textContaining('Cửa hàng nhận đổi trong 30 ngày kể từ ngày nhận hàng'), findsOneWidget);
      expect(textOf(tester, 'exc_deadline_oi1'), 'Đổi đến hết ngày 31/12/2026');
    });
  });

  group('Đọc từ API', () {
    test('hạn và lý do chặn; bản API cũ không có thì để trống', () {
      final r = Returnable.fromJson(returnableJson(deadline: '2026-12-31', blockedReason: '  $_closed '));
      expect(r.items.first.deadline, DateTime(2026, 12, 31));
      expect(r.blockedReason, _closed);
      final old = Returnable.fromJson(returnableJson());
      expect(old.items.first.deadline, isNull);
      expect(old.blockedReason, isNull);
      expect(returnWindowDays, 30);
    });
  });

  group('Lỗi của chính sách → tiếng Việt', () {
    Dio dioWith(int status, String detail) => createApiDio(
          baseUrl: 'http://test',
          storage: MemoryTokenStorage(),
          onSessionExpired: () async {},
          adapter: FakeAdapter((o) => jsonBody(status, {'status': status, 'detail': detail})),
        );

    final cases = <String, String>{
      'The 30-day return window after receipt has passed (last day 2026-11-30).': 'Đã quá 30 ngày kể từ ngày nhận hàng',
      'Goods come back in whole selling units: the quantity of order item x must be a multiple of 25.':
          'nguyên quy cách bán',
    };
    cases.forEach((detail, expected) {
      test('trả hàng: "$detail"', () async {
        final repo = ReturnRepository(dioWith(422, detail));
        await expectLater(
          repo.create(
            orderId: 'o1',
            lines: const [
              ReturnLineRequest(orderItemId: 'oi1', baseQuantity: 25, reasonCode: 'OTHER', deliveryItemLotAllocationId: 'al0'),
            ],
            collectionMethod: ReturnCollection.storeDropOff,
          ),
          throwsA(isA<ApiException>().having((e) => e.message, 'message', contains(expected))),
        );
      });
      test('đổi hàng: "$detail"', () async {
        final repo = ExchangeRepository(dioWith(422, detail));
        await expectLater(
          repo.create(
            orderId: 'o1',
            requestKey: 'k1',
            reason: 'x',
            lines: const [
              ReturnLineRequest(orderItemId: 'oi1', baseQuantity: 25, reasonCode: 'OTHER', deliveryItemLotAllocationId: 'al0'),
            ],
            replacements: const [],
            method: ExchangeMethod.inStore,
          ),
          throwsA(isA<ApiException>().having((e) => e.message, 'message', contains(expected))),
        );
      });
    });
  });
}
