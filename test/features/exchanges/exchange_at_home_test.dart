import 'package:farmer_mobile/core/network/api_exception.dart';
import 'package:farmer_mobile/core/network/dio_client.dart';
import 'package:farmer_mobile/features/exchanges/data/exchange_models.dart';
import 'package:farmer_mobile/features/exchanges/data/exchange_repository.dart';
import 'package:farmer_mobile/features/payment/providers/payment_providers.dart';
import 'package:farmer_mobile/features/products/data/catalog_models.dart';
import 'package:farmer_mobile/features/returns/data/return_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/auth_fakes.dart';
import '../../helpers/catalog_fakes.dart';
import '../../helpers/exchange_fakes.dart';
import '../../helpers/order_fakes.dart';
import '../../helpers/profile_fakes.dart';
import '../../helpers/return_fakes.dart';

// EXCHANGES.md, exchange at home (2026-12-02): the store collects the old goods at one of the Farmer's addresses,
// then delivers the new goods there. Dearer → the Farmer pays the difference through payOS; cheaper → cash brought
// by the driver or a bank transfer to the account the Farmer typed.

const _bottle = Packaging(
  id: 'chai',
  unitName: 'Chai',
  packagingName: 'Chai 500 ml',
  conversionToBase: 500,
  isBaseUnit: false,
  price: 450000,
);

ProductDetail _fungicide() => ProductDetail.fromJson(detailJson(id: 'p2', name: 'Thuốc trừ nấm', packagings: [
      {
        'id': 'chai',
        'unitName': 'Chai',
        'packagingName': 'Chai 500 ml',
        'conversionToBase': 500,
        'isBaseUnit': false,
        'price': 450000.0,
      },
    ]));

Future<AppHarness> open(WidgetTester tester, String route, {void Function(AppHarness)? setup}) async {
  final h = AppHarness()..signIn();
  h.orders.orders['o1'] = orderOf(id: 'o1', status: 'COMPLETED');
  h.exchanges.exchangeables['o1'] = returnableOf();
  h.catalog.all = [product('p2', name: 'Thuốc trừ nấm', fromPrice: 450000)];
  h.catalog.details['p2'] = _fungicide();
  h.profile.addresses = [
    makeAddress('home', isDefault: true, name: 'Nhà', line: 'Số 1'),
    makeAddress('farm', name: 'Rẫy', line: 'Ấp 7'),
  ];
  setup?.call(h);
  await h.pump(tester, initial: route);
  await tester.pumpAndSettle();
  return h;
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(Key(key));
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  }
  await tester.ensureVisible(f);
  await tester.pump(); // lay out the new scroll offset before hit-testing
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> typeKey(WidgetTester tester, String key, String text) async {
  final f = find.byKey(Key(key));
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  }
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.enterText(f, text);
  await tester.pump();
}

String textOf(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(Key(key))).data!;

/// [bags] bao lúa đổi lại (780.000 đ/bao), 2 chai thuốc (900.000 đ), lý do.
Future<void> fillForm(WidgetTester tester, {int bags = 2}) async {
  for (var i = 0; i < bags; i++) {
    await tapKey(tester, 'exc_oi1_plus');
  }
  await tapKey(tester, 'exc_add_replacement');
  await tester.tap(find.byKey(const Key('exc_product_p2')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('exc_pick_plus')));
  await tester.pump();
  await tester.tap(find.byKey(const Key('exc_pick_add')));
  await tester.pumpAndSettle();
  await tapKey(tester, 'ret_evidence_camera');
  await typeKey(tester, 'exc_reason', 'Cần thuốc trị nấm');
}

Future<void> submit(WidgetTester tester) => tapKey(tester, 'exc_submit');

/// The error box sits under the form; scroll to it and read it.
Future<String> errorText(WidgetTester tester) async {
  final box = find.byKey(const Key('exc_error'));
  await tester.scrollUntilVisible(box, 200, scrollable: find.byType(Scrollable).first);
  return tester.widget<Text>(find.descendant(of: box, matching: find.byType(Text))).data!;
}

/// Đổi tại nhà đã chốt: đơn thay thế giao tận nhà, còn [remaining] phải trả.
/// One-trip exchange at home (2026-12-07): the replacement exists from approval; the money waits or the goods go out.
ExchangeDetail oneTrip({
  String status = 'APPROVED',
  double remaining = 120000,
  String orderStatus = 'PENDING_CONFIRMATION',
  Map<String, dynamic> settlement = const {},
}) {
  final json = exchangeJson('e1',
      status: status,
      difference: 120000,
      replacementOrderId: 'o9',
      method: 'AT_HOME',
      refundMethod: 'CASH_ON_DELIVERY',
      replacement: {
        'orderId': 'o9',
        'orderNumber': 'DH-o9',
        'orderStatus': orderStatus,
        'fulfillmentType': 'DELIVERY',
        'remainingToPay': remaining,
      });
  json['settlement'] = {
    'oneTrip': true,
    'originalSettlement': 'CASH',
    'paymentDueAt': '2026-12-11T03:00:00Z',
    'transferDue': 0,
    'cashAtDoor': 0,
    ...settlement,
  };
  return ExchangeDetail.fromJson(json);
}

ExchangeDetail completedAtHome({
  double difference = 120000,
  double remaining = 120000,
  String orderStatus = 'PENDING_CONFIRMATION',
  String refundMethod = 'CASH_ON_DELIVERY',
  Map<String, dynamic>? bank,
  List<Map<String, dynamic>> refunds = const [],
}) =>
    ExchangeDetail.fromJson(exchangeJson('e1',
        status: 'COMPLETED',
        difference: difference,
        condition: 'RESELLABLE',
        replacementOrderId: 'o9',
        method: 'AT_HOME',
        refundMethod: refundMethod,
        refundBank: bank,
        refunds: refunds,
        collection: pickupCollectionJson(pickups: [pickupAttemptJson('PICKED_UP')]),
        replacement: {
          'orderId': 'o9',
          'orderNumber': 'DH-o9',
          'orderStatus': orderStatus,
          'fulfillmentType': 'DELIVERY',
          'remainingToPay': remaining,
        }));

void main() {
  test('Đổi tại quầy không tự cộng chênh lệch vào nợ hoặc mở payOS', () {
    ExchangeDetail counter(double difference, double balance) =>
        ExchangeDetail.fromJson({
          ...exchangeJson('counter', status: 'COMPLETED', difference: difference),
          'settlement': {'originalSettlement': 'CREDIT', 'oneTrip': false},
          'deferredCounterSettlement': true,
          'counterOutstanding': balance,
        });
    final partial = counter(40000, 15000);
    expect(partial.counterOutstanding, 15000);
    expect(partial.debtToAdd, 0);
    expect(partial.remainingToPay, 0);
    expect(partial.progressHint, contains('Chờ thanh toán'));
    expect(counter(-60000, 60000).progressHint, contains('Chờ cửa hàng hoàn'));
    expect(counter(-60000, 0).progressHint, contains('Đã thanh toán đủ'));
    expect(counter(0, 0).progressHint, contains('Đổi ngang giá'));
  });

  group('Gửi yêu cầu: chọn cách đổi', () {
    testWidgets('chỉ còn đổi tại nhà (2026-12-07): không có lựa chọn mang đến cửa hàng, gửi AT_HOME', (tester) async {
      final h = await open(tester, '/orders/o1/exchange');
      expect(find.byKey(const Key('exc_method_drop_off')), findsNothing);
      await fillForm(tester);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.textContaining('trong cùng một chuyến'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('trong cùng một chuyến'), findsOneWidget);
      expect(find.textContaining('nhân viên làm thủ tục tại quầy'), findsOneWidget);
      await submit(tester);

      final c = h.exchanges.creates.single;
      expect(c.method, ExchangeMethod.atHome);
      expect(c.pickupAddressId, 'home');
      expect(c.refundMethod, ExchangeRefundMethod.cashOnDelivery);
      expect(c.refundBank, isNull);
    });

    testWidgets('đổi tại nhà: địa chỉ mặc định, tiền mặt qua tài xế', (tester) async {
      final h = await open(tester, '/orders/o1/exchange');
      await fillForm(tester);
      await tapKey(tester, 'exc_method_pickup');
      await tester.ensureVisible(find.byKey(const Key('exc_pickup_address')));
      expect(find.textContaining('Nhà · Số 1'), findsOneWidget);
      await submit(tester);

      final c = h.exchanges.creates.single;
      expect(c.method, ExchangeMethod.atHome);
      expect(c.pickupAddressId, 'home');
      expect(c.refundMethod, ExchangeRefundMethod.cashOnDelivery);
      expect(c.refundBank, isNull);
    });

    testWidgets('chọn địa chỉ khác thì gửi địa chỉ đó', (tester) async {
      final h = await open(tester, '/orders/o1/exchange');
      await fillForm(tester);
      await tapKey(tester, 'exc_method_pickup');
      await tapKey(tester, 'exc_pickup_address');
      await tester.tap(find.textContaining('Rẫy · Ấp 7').last);
      await tester.pumpAndSettle();
      await submit(tester);
      expect(h.exchanges.creates.single.pickupAddressId, 'farm');
    });

    testWidgets('chưa có địa chỉ: nhắc thêm địa chỉ, KHÔNG gọi API', (tester) async {
      final h = await open(tester, '/orders/o1/exchange', setup: (h) => h.profile.addresses = []);
      await fillForm(tester);
      await tapKey(tester, 'exc_method_pickup');
      expect(find.byKey(const Key('exc_no_address')), findsOneWidget);
      expect(find.byKey(const Key('exc_add_address')), findsOneWidget);
      await submit(tester);
      expect(await errorText(tester), 'Thêm hoặc chọn địa chỉ để cửa hàng đến lấy hàng.');
      expect(h.exchanges.creates, isEmpty);
    });

    testWidgets('chuyển khoản: thiếu thông tin hoặc số tài khoản sai thì báo, đủ thì gửi', (tester) async {
      final h = await open(tester, '/orders/o1/exchange');
      await fillForm(tester);
      await tapKey(tester, 'exc_method_pickup');
      await tapKey(tester, 'exc_refund_transfer');

      await submit(tester);
      expect(await errorText(tester), 'Nhập tên ngân hàng và tên chủ tài khoản để nhận tiền hoàn.');

      await typeKey(tester, 'exc_bank_name', ' Vietcombank ');
      await typeKey(tester, 'exc_bank_holder', ' NGUYEN VAN HUNG ');
      await typeKey(tester, 'exc_bank_account', '12a45');
      await submit(tester);
      expect(await errorText(tester), 'Số tài khoản gồm 6 đến 30 chữ số.');
      expect(h.exchanges.creates, isEmpty);

      await typeKey(tester, 'exc_bank_account', ' 0123456789 ');
      await submit(tester);
      final c = h.exchanges.creates.single;
      expect(c.refundMethod, ExchangeRefundMethod.bankTransfer);
      expect(c.refundBank!.toJson(),
          {'bankName': 'Vietcombank', 'accountNumber': '0123456789', 'accountHolder': 'NGUYEN VAN HUNG'});
    });

    testWidgets('đơn đã trả qua payOS: chỉ hoàn bằng chuyển khoản, phải nhập ngân hàng', (tester) async {
      final h = await open(tester, '/orders/o1/exchange',
          setup: (h) => h.orders.paymentsByOrder['o1'] =
              paymentsOf(paid: 1560000, items: [paymentItem('p1', method: 'PAYOS', status: 'PAID')]));
      await fillForm(tester);
      expect(find.byKey(const Key('exc_refund_cash')), findsNothing);
      expect(textOf(tester, 'exc_refund_hint'), contains('Đơn đã trả qua payOS'));
      await submit(tester);
      expect(await errorText(tester), 'Nhập tên ngân hàng và tên chủ tài khoản để nhận tiền hoàn.');
      expect(h.exchanges.creates, isEmpty);

      await typeKey(tester, 'exc_bank_name', 'Vietcombank');
      await typeKey(tester, 'exc_bank_holder', 'NGUYEN VAN HUNG');
      await typeKey(tester, 'exc_bank_account', '0123456789');
      await submit(tester);
      expect(h.exchanges.creates.single.refundMethod, ExchangeRefundMethod.bankTransfer);
    });

    testWidgets('đơn mua ghi nợ: hàng rẻ hơn thì trừ vào nợ, hàng đắt hơn thì cộng vào nợ', (tester) async {
      await open(tester, '/orders/o1/exchange',
          setup: (h) => h.orders.orders['o1'] = orderOf(id: 'o1', status: 'COMPLETED', settlement: 'CREDIT'));
      await fillForm(tester);
      expect(textOf(tester, 'exc_refund_hint'), contains('trừ vào nợ'));
      expect(find.text('Trừ vào nợ'), findsOneWidget);
      expect(textOf(tester, 'exc_money_rule'), contains('cộng vào hoặc trừ bớt nợ'));
    });

    testWidgets('hàng mới ước tính đắt hơn: nhắc trả chênh lệch qua payOS', (tester) async {
      await open(tester, '/orders/o1/exchange');
      await fillForm(tester, bags: 1); // 780.000 đ đổi lấy 900.000 đ
      await tapKey(tester, 'exc_method_pickup');
      expect(textOf(tester, 'exc_refund_hint'), contains('ước tính đắt hơn'));
    });
  });

  testWidgets('payOS hàng mới đắt hơn không hỏi tài khoản và gửi không kèm thông tin hoàn', (tester) async {
    final h = await open(tester, '/orders/o1/exchange', setup: (h) => h.orders.paymentsByOrder['o1'] = paymentsOf(paid: 1560000, items: [paymentItem('p1', method: 'PAYOS', status: 'PAID')]));
    await fillForm(tester, bags: 1);
    expect(find.byKey(const Key('exc_bank_name')), findsNothing);
    expect(find.byKey(const Key('exc_refund')), findsNothing);
    await submit(tester);
    expect(h.exchanges.creates.single.refundMethod, isNull);
    expect(h.exchanges.creates.single.refundBank, isNull);
  });

  testWidgets('payOS đổi ngang giá không hỏi tài khoản', (tester) async {
    final h = await open(tester, '/orders/o1/exchange', setup: (h) {
      h.orders.paymentsByOrder['o1'] = paymentsOf(paid: 1560000, items: [paymentItem('p1', method: 'PAYOS', status: 'PAID')]);
      h.catalog.details['p2'] = ProductDetail.fromJson(detailJson(id: 'p2', packagings: [{'id': 'chai', 'unitName': 'Chai', 'packagingName': 'Chai', 'conversionToBase': 1, 'isBaseUnit': true, 'price': 390000.0}]));
    });
    await fillForm(tester, bags: 1);
    expect(find.byKey(const Key('exc_refund')), findsNothing);
    await submit(tester);
    expect(h.exchanges.creates.single.refundBank, isNull);
  });

  group('Chi tiết đổi tại nhà một chuyến', () {
    testWidgets('đã duyệt, chờ trả chênh lệch: hạn 3 ngày, nút thanh toán mở payOS', (tester) async {
      final h = await open(tester, '/exchanges/e1', setup: (h) => h.exchanges.details['e1'] = oneTrip());
      expect(textOf(tester, 'exchange_status'), 'Chờ bạn thanh toán chênh lệch');
      expect(textOf(tester, 'exchange_pay_hint'), contains('trong cùng một chuyến'));
      expect(textOf(tester, 'exchange_pay_hint'), contains('11/12/2026'));
      expect(find.text('Cửa hàng đến lấy hàng đổi'), findsNothing);
      await tapKey(tester, 'exchange_pay_difference');
      expect(h.payments.calls, ['create:o9']);
    });

    testWidgets('đơn gốc ghi nợ, hàng mới đắt hơn: không bắt trả payOS, chênh lệch cộng vào nợ khi đổi xong', (tester) async {
      final h = await open(tester, '/exchanges/e1',
          setup: (h) => h.exchanges.details['e1'] = oneTrip(
              orderStatus: 'CONFIRMED', settlement: {'originalSettlement': 'CREDIT', 'paymentDueAt': null}));
      expect(textOf(tester, 'exchange_status'), 'Đang chuẩn bị giao đổi');
      expect(find.byKey(const Key('exchange_pay_card')), findsNothing);
      expect(find.byKey(const Key('exchange_pay_difference')), findsNothing);
      expect(find.textContaining('cộng vào nợ khi đổi xong'), findsOneWidget);
      expect(find.text('Bạn trả thêm'), findsNothing);
      expect(h.payments.calls, isEmpty);
    });

    testWidgets('đơn gốc ghi nợ, không đổi được khi giao: nợ không đổi, không nhắc hoàn tiền payOS', (tester) async {
      await open(tester, '/exchanges/e1',
          setup: (h) => h.exchanges.details['e1'] = oneTrip(status: 'REJECTED', orderStatus: 'CANCELLED', settlement: {
                'originalSettlement': 'CREDIT',
                'doorDecidedByName': 'Chủ Cửa Hàng',
                'doorFailureReason': 'Hàng cũ đã mở nắp',
              }));
      expect(find.textContaining('nợ của bạn không thay đổi'), findsOneWidget);
      expect(find.textContaining('payOS'), findsNothing);
    });

    testWidgets('đã trả: đang chuẩn bị giao đổi, nói về cuộc gọi video', (tester) async {
      await open(tester, '/exchanges/e1',
          setup: (h) => h.exchanges.details['e1'] = oneTrip(remaining: 0, orderStatus: 'CONFIRMED'));
      expect(textOf(tester, 'exchange_status'), 'Đang chuẩn bị giao đổi');
      expect(find.textContaining('gọi video'), findsOneWidget);
      expect(find.byKey(const Key('exchange_pay_card')), findsNothing);
    });

    testWidgets('không đổi được khi giao: người kiểm tra, lý do, không còn nút thanh toán', (tester) async {
      await open(tester, '/exchanges/e1',
          setup: (h) => h.exchanges.details['e1'] = oneTrip(status: 'REJECTED', settlement: {
                'doorDecidedByName': 'Chủ Cửa Hàng',
                'doorFailureReason': 'Bao đã mở',
              }));
      expect(textOf(tester, 'exchange_status'), 'Không đổi được khi giao');
      expect(find.byKey(const Key('exchange_pay_card')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('exchange_door_result')));
      expect(find.text('Người kiểm tra hàng cũ: Chủ Cửa Hàng'), findsOneWidget);
      expect(textOf(tester, 'exchange_door_reason'), 'Lý do: Bao đã mở');
    });

    testWidgets('đổi xong, đơn ghi nợ, cửa hàng còn phải chuyển khoản: nói rõ', (tester) async {
      await open(tester, '/exchanges/e1',
          setup: (h) => h.exchanges.details['e1'] = oneTrip(status: 'COMPLETED', remaining: 0, orderStatus: 'COMPLETED', settlement: {
                'originalSettlement': 'CREDIT',
                'doorDecidedByName': 'Nhân Viên Bán',
                'transferDue': 50000,
              }));
      await tester.ensureVisible(find.byKey(const Key('exchange_transfer_due')));
      expect(textOf(tester, 'exchange_transfer_due'), contains('50.000 đ'));
      expect(find.byKey(const Key('exchange_refund_credit')), findsOneWidget);
      expect(find.text('Đã đổi tại nhà'), findsOneWidget);
    });
  });

  group('Chi tiết đổi tại nhà', () {
    testWidgets('đã duyệt: nói nhân viên sẽ đến lấy, hiện lượt lấy hàng và cách nhận tiền hoàn', (tester) async {
      await open(tester, '/exchanges/e1', setup: (h) {
        h.exchanges.details['e1'] = ExchangeDetail.fromJson(exchangeJson('e1',
            status: 'APPROVED',
            method: 'AT_HOME',
            refundMethod: 'BANK_TRANSFER',
            refundBank: {'bankName': 'Vietcombank', 'accountNumber': '0123456789', 'accountHolder': 'NGUYEN VAN HUNG'},
            collection: pickupCollectionJson(pickups: [pickupAttemptJson('ASSIGNED')])));
      });
      expect(textOf(tester, 'exchange_number'), 'TH-e1 · Đổi tại nhà');
      expect(textOf(tester, 'exchange_status'), 'Đã duyệt');
      expect(find.textContaining('Nhân viên cửa hàng sẽ đến lấy hàng cần đổi'), findsOneWidget);
      expect(find.text('Cửa hàng đến lấy hàng đổi'), findsOneWidget);
      expect(textOf(tester, 'exchange_refund_method'), 'Chuyển khoản');
      expect(textOf(tester, 'exchange_refund_bank'), 'Vietcombank · •••• 6789 · NGUYEN VAN HUNG');
      expect(find.textContaining('0123456789'), findsNothing, reason: 'số tài khoản che bớt');
      expect(find.byKey(const Key('exchange_pay_card')), findsNothing);
    });

    testWidgets('đã chốt, hàng mới đắt hơn: chờ trả chênh lệch; bấm thanh toán mở payOS cho đơn thay thế',
        (tester) async {
      final h = await open(tester, '/exchanges/e1', setup: (h) => h.exchanges.details['e1'] = completedAtHome());
      expect(textOf(tester, 'exchange_status'), 'Chờ bạn thanh toán chênh lệch');
      expect(textOf(tester, 'exchange_pay_amount'), '120.000 đ');

      await tapKey(tester, 'exchange_pay_difference');
      expect(h.payments.calls, ['create:o9']);
      expect(find.text('PAYOS pay1'), findsOneWidget);
      expect(h.container.read(pendingPaymentProvider)?.orderId, 'o9');
    });

    testWidgets('đã trả đủ, đơn đang giao: nhãn Đang giao hàng mới, không còn nút thanh toán', (tester) async {
      await open(tester, '/exchanges/e1',
          setup: (h) => h.exchanges.details['e1'] = completedAtHome(remaining: 0, orderStatus: 'SHIPPING'));
      expect(textOf(tester, 'exchange_status'), 'Đang giao hàng mới');
      expect(find.byKey(const Key('exchange_pay_card')), findsNothing);
    });

    testWidgets('hàng mới rẻ hơn, tiền mặt: báo tài xế mang tiền đến và cần ký nhận', (tester) async {
      await open(tester, '/exchanges/e1', setup: (h) {
        h.exchanges.details['e1'] = completedAtHome(difference: -50000, remaining: 0, orderStatus: 'CONFIRMED', refunds: [
          {
            'refundNumber': 'RF-1',
            'refundMethod': 'CASH',
            'amount': 50000,
            'status': 'PENDING',
            'requestedAt': '2026-12-02T04:00:00Z',
          }
        ]);
      });
      expect(textOf(tester, 'exchange_status'), 'Đang giao hàng mới');
      expect(textOf(tester, 'exchange_refund_method'), 'Tiền mặt, nhân viên giao hàng mang đến');
      expect(textOf(tester, 'exchange_refund_cash_pending'), contains('50.000 đ'));
    });

    testWidgets('đơn thay thế đã giao xong: Hoàn tất', (tester) async {
      await open(tester, '/exchanges/e1',
          setup: (h) => h.exchanges.details['e1'] = completedAtHome(remaining: 0, orderStatus: 'COMPLETED'));
      expect(textOf(tester, 'exchange_status'), 'Hoàn tất');
    });

    testWidgets('đổi tại cửa hàng: không có mục lấy hàng, hoàn tiền hay thanh toán', (tester) async {
      await open(tester, '/exchanges/e1', setup: (h) => h.exchanges.details['e1'] = exchangeOf('e1'));
      expect(textOf(tester, 'exchange_number'), 'TH-e1');
      expect(find.text('Cửa hàng đến lấy hàng đổi'), findsNothing);
      expect(find.byKey(const Key('exchange_refund_method')), findsNothing);
      expect(find.byKey(const Key('exchange_pay_card')), findsNothing);
    });
  });

  group('Body gửi lên và lỗi', () {
    const lines = [
      ReturnLineRequest(orderItemId: 'oi1', baseQuantity: 25, reasonCode: 'OTHER', deliveryItemLotAllocationId: 'al0'),
    ];
    const replacements = [
      ReplacementChoice(storeProductId: 'p2', productName: 'Thuốc trừ nấm', packaging: _bottle, quantity: 2),
    ];
    const bank = ExchangeRefundBank(bankName: ' VCB ', accountNumber: ' 0123456789 ', accountHolder: ' A ');

    Map<String, dynamic> body({String method = ExchangeMethod.atHome, String? refund, ExchangeRefundBank? b}) =>
        ExchangeRepository.body(
          orderId: 'o1',
          requestKey: 'k1',
          reason: 'x',
          lines: lines,
          replacements: replacements,
          method: method,
          pickupAddressId: 'home',
          refundMethod: refund,
          refundBank: b,
        );

    test('tại cửa hàng: không có trường nào của đổi tại nhà', () {
      final b = body(method: ExchangeMethod.inStore, refund: ExchangeRefundMethod.bankTransfer, b: bank);
      expect(b.keys, ['orderId', 'requestKey', 'reason', 'items', 'replacements']);
    });

    test('tại nhà, tiền mặt: địa chỉ + cách hoàn, bỏ ngân hàng', () {
      final b = body(refund: ExchangeRefundMethod.cashOnDelivery, b: bank);
      expect(b['method'], 'AT_HOME');
      expect(b['pickupAddressId'], 'home');
      expect(b['refundMethod'], 'CASH_ON_DELIVERY');
      expect(b.containsKey('refundBank'), isFalse);
    });

    test('tại nhà, chưa chọn cách hoàn: mặc định tiền mặt', () {
      expect(body()['refundMethod'], 'CASH_ON_DELIVERY');
    });

    test('tại nhà, chuyển khoản: gửi ngân hàng đã trim', () {
      final b = body(refund: ExchangeRefundMethod.bankTransfer, b: bank);
      expect(b['refundBank'], {'bankName': 'VCB', 'accountNumber': '0123456789', 'accountHolder': 'A'});
    });

    test('đọc chi tiết từ API: cách đổi, ngân hàng, đơn thay thế', () {
      final d = completedAtHome(bank: {'bankName': 'VCB', 'accountNumber': '123', 'accountHolder': 'A'});
      expect(d.atHome, isTrue);
      expect(d.remainingToPay, 120000);
      expect(d.replacementOrder!.fulfillmentType, 'DELIVERY');
      expect(d.refundBank!.maskedAccount, '123', reason: 'số ngắn thì không che');
      final old = ExchangeDetail.fromJson(exchangeJson('e2')..remove('method'));
      expect(old.atHome, isFalse, reason: 'bản API cũ không có method');
      expect(old.replacementOrder, isNull);
    });

    final cases = <String, String>{
      'An exchange at home needs a registered customer; a walk-in customer exchanges at the store.':
          'chỉ dành cho khách có tài khoản',
      'Bank details: name up to 100 characters, account number of 6 to 30 digits, holder up to 150 characters.':
          '6 đến 30 chữ số',
      'An exchange at home needs the pickup address.': 'Địa chỉ lấy hàng không hợp lệ',
    };
    cases.forEach((detail, expected) {
      test('422 "$detail" → tiếng Việt', () async {
        final adapter = FakeAdapter((o) => jsonBody(422, {'status': 422, 'detail': detail}));
        final repo = ExchangeRepository(createApiDio(
          baseUrl: 'http://test',
          storage: MemoryTokenStorage(),
          onSessionExpired: () async {},
          adapter: adapter,
        ));
        await expectLater(
          repo.create(
            orderId: 'o1',
            requestKey: 'k1',
            reason: 'x',
            lines: lines,
            replacements: replacements,
            method: ExchangeMethod.atHome,
            pickupAddressId: 'home',
          ),
          throwsA(isA<ApiException>().having((e) => e.message, 'message', contains(expected))),
        );
      });
    });
  });
}
