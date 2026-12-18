import 'dart:async';

import 'package:farmer_mobile/core/network/api_exception.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:farmer_mobile/features/orders/data/credit_plan.dart';
import 'package:farmer_mobile/features/products/screens/order_detail_screen.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/catalog_fakes.dart';
import '../../helpers/order_fakes.dart';
import '../../helpers/profile_fakes.dart';

Future<AppHarness> openCheckout(WidgetTester tester,
    {void Function(AppHarness)? setup}) async {
  final h = AppHarness()..signIn();
  h.cart.cart = cartOf([line('a', quantity: 2)]);
  h.profile.addresses = [
    makeAddress('home', isDefault: true, name: 'Trần Văn Hải', line: 'Ấp 3'),
    makeAddress('farm', name: 'Lê Văn Tư', line: 'Ruộng lô 5', type: 'FARM'),
  ];
  setup?.call(h);
  await h.pump(tester, initial: '/order-confirm');
  await tester.pumpAndSettle();
  return h;
}

Finder get _submit => find.byKey(const Key('checkout_submit'));

bool submitEnabled(WidgetTester tester) =>
    tester.widget<ElevatedButton>(_submit).onPressed != null;

Future<void> agree(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('order_agree')));
  await tester.tap(find.byKey(const Key('order_agree')));
  await tester.pump();
}

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  // Cuộn xong phải dựng lại thì vị trí mới đúng, rồi mới bấm.
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

String hint(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('credit_plan_hint'))).data!;

/// Chữ của một dòng lịch trả, nối bằng " | ".
String scheduleText(WidgetTester tester, int number) => tester
    .widgetList<Text>(
        find.descendant(of: find.byKey(Key('schedule_$number')), matching: find.byType(Text)))
    .map((t) => t.data)
    .join(' | ');

void main() {
  testWidgets('mở màn chỉ tải lại giỏ một lần; có thanh bước Giỏ hàng → Xác nhận → Thanh toán',
      (tester) async {
    final h = await openCheckout(tester);
    // 1 lần khi provider giỏ khởi tạo + 1 lần làm mới khi mở màn (trước đây bị gọi 2 lần).
    expect(h.cart.calls.where((c) => c == 'get').length, lessThanOrEqualTo(2));
    for (final step in ['Giỏ hàng', 'Xác nhận', 'Thanh toán']) {
      expect(find.text(step), findsWidgets, reason: step);
    }
  });

  testWidgets('hiện sản phẩm, tổng tiền từ giỏ, địa chỉ mặc định được chọn sẵn', (tester) async {
    final h = await openCheckout(tester);

    expect(find.text('Lúa giống ST25'), findsOneWidget);
    expect(find.text('Bao 25 kg × 2'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('checkout_total'))).data, '1.560.000 đ');
    expect(find.text('Trần Văn Hải · 0912345678'), findsOneWidget);
    // Mở màn luôn tải lại giỏ (giá mới nhất).
    expect(h.cart.calls.where((c) => c == 'get').length, greaterThanOrEqualTo(1));
  });

  testWidgets('phải tick "đã kiểm tra" mới đặt được', (tester) async {
    await openCheckout(tester);
    expect(submitEnabled(tester), isFalse);
    await agree(tester);
    expect(submitEnabled(tester), isTrue);
  });

  testWidgets('đổi địa chỉ qua bảng chọn', (tester) async {
    final h = await openCheckout(tester);

    await tapKey(tester, 'address_change');
    expect(find.text('Chọn địa chỉ nhận hàng'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pick_farm')));
    await tester.pumpAndSettle();

    expect(find.text('Lê Văn Tư · 0912345678'), findsOneWidget);
    await agree(tester);
    await tester.tap(_submit);
    await tester.pump();
    await tester.pump();
    expect(h.orders.lastCheckout?.addressId, 'farm');
  });

  testWidgets('chưa có địa chỉ: nút Thêm địa chỉ; không đặt được (giao hàng)', (tester) async {
    final h = await openCheckout(tester, setup: (h) => h.profile.addresses = []);

    expect(find.text('Bạn chưa có địa chỉ nhận hàng.'), findsOneWidget);
    await agree(tester);
    expect(submitEnabled(tester), isFalse);

    await tapKey(tester, 'address_add_first');
    expect(find.byKey(const Key('addr_name')), findsOneWidget); // form địa chỉ
    expect(h.profile.addresses, isEmpty);
  });

  testWidgets('thêm địa chỉ mới rồi quay lại: địa chỉ đầu tiên tự được chọn', (tester) async {
    final h = await openCheckout(tester, setup: (h) => h.profile.addresses = []);

    await tapKey(tester, 'address_add_first');
    await tester.enterText(find.byKey(const Key('addr_name')), 'Nguyễn A');
    await tester.enterText(find.byKey(const Key('addr_phone')), '0912345678');
    await tester.enterText(find.byKey(const Key('addr_province')), 'Cần Thơ');
    await tester.enterText(find.byKey(const Key('addr_line')), 'Số 1');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Lưu địa chỉ'));
    await tester.pumpAndSettle();

    expect(find.text('Xác nhận đặt hàng'), findsOneWidget);
    expect(find.text('Nguyễn A · 0912345678'), findsOneWidget);
    await agree(tester);
    expect(submitEnabled(tester), isTrue);
    expect(h.profile.addresses.single.isDefault, isTrue);
  });

  testWidgets('không có địa chỉ mặc định (đã xoá): bắt chọn trước khi đặt', (tester) async {
    await openCheckout(tester, setup: (h) => h.profile.addresses = [makeAddress('x')]);

    expect(find.byKey(const Key('address_none')), findsOneWidget);
    await agree(tester);
    expect(submitEnabled(tester), isFalse);

    await tapKey(tester, 'address_change');
    await tester.tap(find.byKey(const Key('pick_x')));
    await tester.pumpAndSettle();
    expect(submitEnabled(tester), isTrue);
  });

  testWidgets('đặt online luôn là giao tận nơi: không có lựa chọn nhận tại cửa hàng, gửi DELIVERY + địa chỉ',
      (tester) async {
    final h = await openCheckout(tester);

    expect(find.byKey(const Key('opt_delivery')), findsOneWidget);
    expect(find.byKey(const Key('opt_pickup')), findsNothing);
    expect(find.text('Nhận tại cửa hàng'), findsNothing);
    expect(find.text('Địa chỉ nhận hàng'), findsOneWidget);

    await agree(tester);
    await tester.tap(_submit);
    await tester.pumpAndSettle();

    expect(h.orders.lastCheckout?.fulfillment, 'DELIVERY');
    expect(h.orders.lastCheckout?.addressId, 'home');
  });

  testWidgets('chưa có địa chỉ thì không đặt được (giao tận nơi bắt buộc có địa chỉ)', (tester) async {
    await openCheckout(tester, setup: (h) => h.profile.addresses = []);

    await agree(tester);
    expect(submitEnabled(tester), isFalse);
  });

  group('mua ghi nợ', () {
    testWidgets('chưa được cấp hạn mức: lựa chọn bị khoá kèm lý do', (tester) async {
      await openCheckout(tester, setup: (h) => h.credit.credit = null);
      expect(find.text('Bạn chưa được cửa hàng cấp hạn mức mua ghi nợ.'), findsOneWidget);
      await tapKey(tester, 'opt_credit');
      // Bấm không có tác dụng: vẫn là trả ngay.
      await agree(tester);
      expect(submitEnabled(tester), isTrue);
    });

    testWidgets('hạn mức bị khoá', (tester) async {
      await openCheckout(tester, setup: (h) => h.credit.credit = creditOf(status: 'SUSPENDED'));
      expect(find.text('Hạn mức mua ghi nợ của bạn đang tạm khoá.'), findsOneWidget);
    });

    testWidgets('hạn mức còn lại không đủ cho tổng đơn', (tester) async {
      await openCheckout(tester, setup: (h) => h.credit.credit = creditOf(available: 1000000));
      expect(find.text('Hạn mức còn lại 1.000.000 đ không đủ cho đơn này.'), findsOneWidget);
    });

    testWidgets('trả góp: xem lịch từng kỳ, phải đồng ý điều khoản, đặt gửi đúng cách trả', (tester) async {
      final h = await openCheckout(tester, setup: (h) => h.credit.credit = creditOf());

      expect(find.textContaining('Hạn mức còn lại 5.000.000 đ.'), findsOneWidget);
      expect(find.byKey(const Key('credit_plan_picker')), findsNothing, reason: 'đang trả ngay');
      await agree(tester);
      await tapKey(tester, 'opt_credit');
      expect(h.credit.quoteCalls, [1560000]);
      expect(hint(tester), 'Chọn cách trả để đặt đơn mua ghi nợ.');
      expect(submitEnabled(tester), isFalse);
      expect(find.text('Một lần, ngày 31/12/2026, không lãi.'), findsOneWidget);
      expect(find.text('Trả dần lúc nào cũng được, hạn chót ngày 14/04/2027 (Đông Xuân 2026–2027). Trả đủ vào hạn chót thì lãi 46.800 đ.'), findsOneWidget);

      await tapKey(tester, 'plan_INSTALLMENTS');
      expect(find.text('3 kỳ, lãi 15.600 đ'), findsOneWidget);
      await tapKey(tester, 'plan_installments_6');
      expect(scheduleText(tester, 1), contains('Kỳ 1: 16/01/2027 | Không lãi | 260.000 đ'));
      for (var i = 2; i <= 6; i++) {
        expect(scheduleText(tester, i), contains('Tiền hàng 260.000 đ, lãi 7.800 đ | 267.800 đ'));
      }
      expect(find.text('Tiền hàng 1.560.000 đ, lãi 39.000 đ'), findsOneWidget);
      expect(find.text('1.599.000 đ'), findsOneWidget);
      expect(find.textContaining('Tháng đầu không tính lãi. Các tháng sau lãi 1% một tháng'), findsOneWidget);
      expect(find.textContaining('chịu lãi 1,5% một tháng'), findsOneWidget);
      expect(hint(tester), contains('đồng ý điều khoản'));
      expect(submitEnabled(tester), isFalse);

      await tapKey(tester, 'credit_terms_agree');
      expect(find.byKey(const Key('credit_plan_hint')), findsNothing);
      expect(submitEnabled(tester), isTrue);
      await tester.tap(_submit);
      await tester.pumpAndSettle();

      expect(h.orders.lastCheckout?.settlement, 'CREDIT');
      expect(h.orders.lastPlan?.toJson(),
          {'plan': 'INSTALLMENTS', 'installments': 6, 'termsAccepted': true, 'termsKey': 'k1'});
      expect(h.location, '/orders/new');
      expect(h.payments.calls, isEmpty);
    });

    testWidgets('đổi cách trả hoặc số kỳ thì phải đồng ý lại', (tester) async {
      await openCheckout(tester, setup: (h) => h.credit.credit = creditOf());
      await agree(tester);
      await tapKey(tester, 'opt_credit');
      await tapKey(tester, 'plan_INSTALLMENTS');
      await tapKey(tester, 'credit_terms_agree');
      expect(submitEnabled(tester), isTrue);

      await tapKey(tester, 'plan_installments_6');
      expect(submitEnabled(tester), isFalse);
      await tapKey(tester, 'credit_terms_agree');
      expect(submitEnabled(tester), isTrue);

      await tapKey(tester, 'plan_END_OF_MONTH');
      expect(submitEnabled(tester), isFalse);
      expect(find.textContaining('Trả đúng hạn thì không mất lãi'), findsOneWidget);
      expect(find.text('Kỳ 1: 31/12/2026'), findsNothing, reason: 'trả một lần thì không gọi là kỳ');
    });

    testWidgets('không có vụ mở, đơn nhỏ: hai cách kia bị khoá kèm lý do', (tester) async {
      await openCheckout(tester, setup: (h) {
        h.credit.credit = creditOf();
        h.credit.quote =
            (a) => CreditPlanQuote.fromJson(quoteJson(amount: a, season: false, installments: false));
      });
      await tapKey(tester, 'opt_credit');
      expect(find.text('Hiện chưa có vụ nào đang nhận đơn.'), findsOneWidget);
      expect(find.text('Đơn từ 200.000 đ mới trả góp được.'), findsOneWidget);
      await tapKey(tester, 'plan_SEASON_END');
      await tapKey(tester, 'plan_INSTALLMENTS');
      expect(find.text('Lịch trả dự kiến'), findsNothing);
      await tapKey(tester, 'plan_END_OF_MONTH');
      expect(find.text('Lịch trả dự kiến'), findsOneWidget);
    });

    testWidgets('đang có nợ quá hạn: khoá mua ghi nợ, nói số tiền, có lối đi trả nợ', (tester) async {
      final h = await openCheckout(tester, setup: (h) {
        h.credit.credit = creditOf();
        h.credit.quote = (a) => CreditPlanQuote.fromJson(quoteJson(
            amount: a, eligible: false, reasonCode: 'OVERDUE_DEBT', overdueAmount: 1691666));
      });
      expect(find.textContaining('1.691.666 đ nợ quá hạn'), findsOneWidget);
      await tapKey(tester, 'opt_credit');
      expect(find.byKey(const Key('credit_plan_picker')), findsNothing);
      // Trả ngay vẫn đặt được.
      await agree(tester);
      expect(submitEnabled(tester), isTrue);
      await tapKey(tester, 'credit_pay_overdue');
      expect(find.text('Tổng nợ hiện tại'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Xác nhận đặt hàng'), findsOneWidget);
      expect(h.credit.quoteCalls.length, greaterThan(1), reason: 'quay lại thì hỏi lại cách trả');
    });

    testWidgets('không tải được cách trả: báo lỗi, chưa đặt được, Thử lại thì chọn được', (tester) async {
      final h = await openCheckout(tester, setup: (h) {
        h.credit.credit = creditOf();
        h.credit.quoteError = const ApiException(kind: ApiErrorKind.network, message: 'mạng');
      });
      await agree(tester);
      await tapKey(tester, 'opt_credit');
      expect(find.text('Chưa tải được các cách trả.'), findsOneWidget);
      expect(submitEnabled(tester), isFalse);
      h.credit.quoteError = null;
      await tapKey(tester, 'credit_plans_retry');
      expect(find.byKey(const Key('credit_plan_picker')), findsOneWidget);
    });

    testWidgets('cửa hàng vừa đổi điều khoản (422): tải bản mới, bỏ chọn, phải đồng ý lại', (tester) async {
      final h = await openCheckout(tester, setup: (h) => h.credit.credit = creditOf());
      await agree(tester);
      await tapKey(tester, 'opt_credit');
      await tapKey(tester, 'plan_INSTALLMENTS');
      await tapKey(tester, 'credit_terms_agree');
      h.orders.checkoutError = const ApiException(
          kind: ApiErrorKind.businessRule,
          statusCode: 422,
          message: 'Cửa hàng vừa đổi điều khoản mua ghi nợ. Bạn xem lại lịch trả rồi đồng ý lại.',
          fieldErrors: {
            'creditPlan': ['TERMS_CHANGED']
          });
      h.credit.quote = (a) => CreditPlanQuote.fromJson(quoteJson(amount: a, termsKey: 'k2'));
      await tester.tap(_submit);
      await tester.pumpAndSettle();

      expect(h.credit.quoteCalls, hasLength(2));
      expect(submitEnabled(tester), isFalse);
      expect(hint(tester), contains('Chọn cách trả'));
      await tester.scrollUntilVisible(find.textContaining('vừa đổi điều khoản'), 200,
          scrollable: find.byType(Scrollable).first);

      h.orders.checkoutError = null;
      await tapKey(tester, 'plan_INSTALLMENTS');
      await tapKey(tester, 'credit_terms_agree');
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      expect(h.orders.lastPlan?.termsKey, 'k2');
    });

    testWidgets('giá đổi ngay lúc bấm đặt: không tạo đơn theo lịch trả cũ', (tester) async {
      final h = await openCheckout(tester, setup: (h) => h.credit.credit = creditOf());
      await agree(tester);
      await tapKey(tester, 'opt_credit');
      await tapKey(tester, 'plan_END_OF_MONTH');
      await tapKey(tester, 'credit_terms_agree');
      h.cart.cart = cartOf([line('a', quantity: 3)]);
      await tester.tap(_submit);
      await tester.pumpAndSettle();

      expect(h.orders.calls, isNot(contains('checkout')));
      expect(submitEnabled(tester), isFalse);
      expect(h.credit.quoteCalls, [1560000, 2340000], reason: 'báo giá lại theo tổng mới');
    });

    testWidgets('lỗi kiểm tra hạn mức: khoá ghi nợ, vẫn trả ngay được', (tester) async {
      await openCheckout(tester, setup: (h) => h.credit.error =
          const ApiException(kind: ApiErrorKind.network, message: 'mạng'));
      expect(find.textContaining('Không kiểm tra được hạn mức'), findsOneWidget);
      await agree(tester);
      expect(submitEnabled(tester), isTrue);
    });
  });

  testWidgets('trả ngay + giao hàng: đặt xong mở chi tiết đơn rồi màn thanh toán; giỏ được làm mới',
      (tester) async {
    final h = await openCheckout(tester);
    await tester.enterText(find.byKey(const Key('order_note')), 'Giao buổi sáng');
    await agree(tester);
    await tester.tap(_submit);
    await tester.pump();
    await tester.pump();

    expect(h.orders.lastCheckout?.settlement, 'FULL_PAYMENT');
    expect(h.orders.lastCheckout?.fulfillment, 'DELIVERY');
    expect(h.orders.lastCheckout?.addressId, 'home');
    expect(h.orders.lastCheckout?.note, 'Giao buổi sáng');
    expect(find.byKey(const Key('payos_stub')), findsOneWidget);
    expect(h.payments.calls, contains('create:new'));
    expect(find.text('Đặt hàng thành công: DH-new'), findsOneWidget);
    // Màn thanh toán đè lên chi tiết đơn: quay lại sẽ thấy đơn.
    // Đóng trang thanh toán (quay lại) thì thấy đơn vừa đặt.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(OrderDetailScreen), findsOneWidget);
  });

  testWidgets('đang đặt: nút khoá, bấm đúp chỉ tạo một đơn', (tester) async {
    final gate = Completer<void>();
    final h = await openCheckout(tester, setup: (h) => h.orders.checkoutGate = gate.future);
    await agree(tester);

    await tester.tap(_submit);
    await tester.pump();
    expect(submitEnabled(tester), isFalse);
    await tester.tap(_submit, warnIfMissed: false);
    await tester.pump();
    expect(h.orders.calls.where((c) => c == 'checkout'), hasLength(1));

    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('đặt lỗi (422): hiện lý do, ở lại màn, tải lại giỏ', (tester) async {
    final h = await openCheckout(tester, setup: (h) => h.orders.checkoutError = const ApiException(
        kind: ApiErrorKind.businessRule,
        statusCode: 422,
        message: 'Có sản phẩm trong giỏ không còn đặt được. Vui lòng kiểm tra lại giỏ hàng.'));
    final getsBefore = h.cart.calls.where((c) => c == 'get').length;

    await agree(tester);
    await tester.tap(_submit);
    await tester.pumpAndSettle();

    expect(find.textContaining('không còn đặt được'), findsOneWidget);
    expect(find.text('Xác nhận đặt hàng'), findsOneWidget);
    expect(h.cart.calls.where((c) => c == 'get').length, greaterThan(getsBefore));
  });

  testWidgets('đặt bị timeout: KHÔNG mời đặt lại, cảnh báo có thể đã tạo đơn, dẫn tới Đơn hàng',
      (tester) async {
    final h = await openCheckout(tester, setup: (h) => h.orders.checkoutError = const ApiException(
        kind: ApiErrorKind.timeout,
        message: 'Máy chủ phản hồi quá lâu. Vui lòng thử lại.'));

    await agree(tester);
    await tester.tap(_submit);
    await tester.pumpAndSettle();

    expect(find.text('Chưa nhận được phản hồi'), findsOneWidget);
    expect(find.textContaining('tránh tạo đơn trùng'), findsOneWidget);
    expect(find.textContaining('quá lâu'), findsNothing);
    expect(h.orders.calls.where((c) => c == 'checkout'), hasLength(1));

    await tester.tap(find.byKey(const Key('maybe_created_orders')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(h.location, '/orders');
  });

  testWidgets('giỏ có dòng không đặt được: cảnh báo, khoá nút Đặt hàng', (tester) async {
    await openCheckout(tester, setup: (h) => h.cart.cart = cartOf([
          line('a'),
          line('b', packagingId: 'k', available: false, reason: 'NO_PRICE'),
        ]));
    await agree(tester);
    expect(find.textContaining('không còn đặt được'), findsOneWidget);
    expect(submitEnabled(tester), isFalse);
  });

  testWidgets('giỏ trống: thông báo + nút xem sản phẩm, không có nút đặt', (tester) async {
    await openCheckout(tester, setup: (h) => h.cart.cart = cartOf([]));
    expect(find.text('Giỏ hàng đang trống, chưa có gì để đặt.'), findsOneWidget);
    expect(_submit, findsNothing);
  });

  testWidgets('tồn vừa hết khi đang xác nhận: không tạo đơn hoặc mở thanh toán', (tester) async {
    final h = await openCheckout(tester);
    await agree(tester);
    h.cart.cart = cartOf([line('a', quantity: 2, availableQuantity: 0, stockStatus: 'OUT_OF_STOCK')]);
    await tester.tap(_submit);
    await tester.pumpAndSettle();
    expect(h.orders.calls, isNot(contains('checkout')));
    expect(h.payments.calls, isEmpty);
    expect(find.text('Xác nhận đặt hàng'), findsOneWidget);
    expect(find.textContaining('Giỏ có sản phẩm hết hàng hoặc vượt tồn'), findsOneWidget);
  });
}
