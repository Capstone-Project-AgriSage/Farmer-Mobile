import 'package:farmer_mobile/core/network/api_exception.dart';
import 'package:farmer_mobile/features/exchanges/screens/exchange_detail_screen.dart';
import 'package:farmer_mobile/features/exchanges/screens/exchange_request_screen.dart';
import 'package:farmer_mobile/features/products/data/catalog_models.dart';
import 'package:farmer_mobile/features/orders/data/order_models.dart';
import 'package:farmer_mobile/features/returns/data/return_models.dart';
import 'package:farmer_mobile/features/products/data/catalog_repository.dart';
import 'package:farmer_mobile/features/exchanges/widgets/replacement_picker_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/catalog_fakes.dart';
import '../../helpers/exchange_fakes.dart';
import '../../helpers/order_fakes.dart';
import '../../helpers/profile_fakes.dart';
import '../../helpers/return_fakes.dart';

const _net = ApiException(
    kind: ApiErrorKind.network, message: 'Không kết nối được máy chủ. Kiểm tra mạng và thử lại.');

/// Thuốc trừ nấm: bán theo chai (450.000 đ) và thùng 20 chai; đơn vị ml không bán lẻ.
ProductDetail _fungicide() => ProductDetail.fromJson(detailJson(
      id: 'p2',
      name: 'Thuốc trừ nấm',
      packagings: [
        {
          'id': 'ml',
          'unitName': 'ml',
          'packagingName': null,
          'conversionToBase': 1,
          'isBaseUnit': true,
          'price': null,
        },
        {
          'id': 'chai',
          'unitName': 'Chai',
          'packagingName': 'Chai 500 ml',
          'conversionToBase': 500,
          'isBaseUnit': false,
          'price': 450000.0,
        },
        {
          'id': 'thung',
          'unitName': 'Thùng',
          'packagingName': 'Thùng 20 chai',
          'conversionToBase': 10000,
          'isBaseUnit': false,
          'price': 8500000.0,
        },
      ],
    ));

Future<AppHarness> open(WidgetTester tester, String route,
    {void Function(AppHarness)? setup}) async {
  final h = AppHarness()..signIn();
  h.orders.orders['o1'] = orderOf(id: 'o1', status: 'COMPLETED');
  h.exchanges.exchangeables['o1'] = returnableOf();
  h.catalog.all = [
    product('p2', name: 'Thuốc trừ nấm', fromPrice: 450000),
    product('p3', name: 'Phân bón lá', fromPrice: 120000),
  ];
  h.catalog.details['p2'] = _fungicide();
  // Exchanges from the app are at home (2026-12-07): the store needs an address.
  h.profile.addresses = [makeAddress('home', isDefault: true, name: 'Nhà', line: 'Số 1')];
  setup?.call(h);
  await h.pump(tester, initial: route);
  await tester.pumpAndSettle();
  return h;
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(Key(key));
  if (f.evaluate().isEmpty) {
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  }
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

String textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

ElevatedButton submitButton(WidgetTester tester) =>
    tester.widget<ElevatedButton>(find.byKey(const Key('exc_submit')));

/// Mở hộp chọn, chọn thuốc trừ nấm theo chai, [quantity] chai.
Future<void> addFungicide(WidgetTester tester, {int quantity = 2, String? search}) async {
  await tapKey(tester, 'exc_add_replacement');
  if (search != null) {
    await tester.enterText(find.byKey(const Key('exc_search')), search);
    await tester.tap(find.byKey(const Key('exc_search_go')));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byKey(const Key('exc_product_p2')));
  await tester.pumpAndSettle();
  for (var i = 1; i < quantity; i++) {
    await tester.tap(find.byKey(const Key('exc_pick_plus')));
    await tester.pump();
  }
  await tester.tap(find.byKey(const Key('exc_pick_add')));
  await tester.pumpAndSettle();
}

/// Chọn 2 bao lúa, 2 chai thuốc và nhập lý do.
Future<void> fillForm(WidgetTester tester, {String reason = '  Cần thuốc trị nấm  ', bool withPhoto = true}) async {
  await tapKey(tester, 'exc_oi1_plus');
  await tapKey(tester, 'exc_oi1_plus');
  await addFungicide(tester);
  if (withPhoto) await tapKey(tester, 'ret_evidence_camera');
  await tester.scrollUntilVisible(find.byKey(const Key('exc_reason')), 200,
      scrollable: find.byType(Scrollable).first);
  await tester.enterText(find.byKey(const Key('exc_reason')), reason);
  await tester.pump();
}

void main() {
  testWidgets('missing exchange photo blocks submission, selected photo is uploaded', (tester) async {
    final h = await open(tester, '/orders/o1/exchange');
    await fillForm(tester, withPhoto: false);
    await tapKey(tester, 'exc_submit');
    expect(h.exchanges.creates, isEmpty);
    await tapKey(tester, 'ret_evidence_camera');
    await tapKey(tester, 'exc_submit');
    expect(h.returns.lastEvidencePhoto, isNotNull);
    expect(h.exchanges.creates.single.evidenceImageUrl, 'https://proof.test/evidence.jpg');
  });

  testWidgets('stock rejection keeps the picker open and does not add a replacement', (tester) async {
    final h = await open(tester, '/orders/o1/exchange');
    h.exchanges.stockError = const ApiException(kind: ApiErrorKind.businessRule, message: 'Kho không đủ hàng thay thế.');
    await addFungicide(tester);
    expect(find.text('Kho không đủ hàng thay thế.'), findsOneWidget);
    expect(find.byKey(const Key('exc_pick_add')), findsOneWidget);
    h.exchanges.stockError = null;
    await tapKey(tester, 'exc_pick_add');
    expect(find.byKey(const Key('exc_pick_add')), findsNothing);
  });

  testWidgets('picker keeps its button just above the system navigation bar', (tester) async {
    const navBar = 48.0;
    tester.view.padding = FakeViewPadding(bottom: navBar * tester.view.devicePixelRatio);
    tester.view.viewPadding = FakeViewPadding(bottom: navBar * tester.view.devicePixelRatio);
    addTearDown(tester.view.reset);
    final catalog = FakeCatalogRepository()
      ..all = [product('p2')]
      ..details['p2'] = _fungicide();
    await tester.pumpWidget(ProviderScope(
      overrides: [catalogRepositoryProvider.overrideWithValue(catalog)],
      child: const MaterialApp(home: Scaffold(body: Align(
          alignment: Alignment.bottomCenter, // where a bottom sheet sits
          child: ReplacementPickerSheet(maxQuantity: 999, excludedProductIds: {})))),
    ));
    await tester.pumpAndSettle();
    await tapKey(tester, 'exc_product_p2');

    final screen = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    // 12 = the padding under the button; the navigation bar must be counted once, not twice.
    expect(tester.getRect(find.byKey(const Key('exc_pick_add'))).bottom, screen - navBar - 12);
  });

  testWidgets('picker invalidates an open product and ignores a stale add callback', (tester) async {
    final catalog = FakeCatalogRepository()
      ..all = [product('p2'), product('p3')]
      ..details['p2'] = _fungicide();
    var excluded = <String>{};
    late StateSetter update;
    await tester.pumpWidget(ProviderScope(
      overrides: [catalogRepositoryProvider.overrideWithValue(catalog)],
      child: MaterialApp(home: Scaffold(body: StatefulBuilder(builder: (context, setState) {
        update = setState;
        return ReplacementPickerSheet(maxQuantity: 999, excludedProductIds: excluded);
      }))),
    ));
    await tester.pumpAndSettle();
    await tapKey(tester, 'exc_product_p2');
    final staleAdd = tester.widget<ElevatedButton>(find.byKey(const Key('exc_pick_add'))).onPressed!;
    update(() => excluded = {'p2'});
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('exc_product_p2')), findsNothing);
    expect(find.byKey(const Key('exc_product_p3')), findsOneWidget);
    staleAdd();
    await tester.pumpAndSettle();
    expect(find.byType(ReplacementPickerSheet), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('Lối vào từ chi tiết đơn', () {
    testWidgets('đơn đã hoàn tất: có nút Yêu cầu đổi hàng, bấm mở màn tạo yêu cầu', (tester) async {
      await open(tester, '/orders/o1');
      // Đơn hoàn tất có thanh "Mua lại" ở dưới nên nút đổi hàng phải cuộn tới.
      await tester.ensureVisible(find.byKey(const Key('order_exchange')));
      await tester.pumpAndSettle();
      await tapKey(tester, 'order_exchange');
      expect(find.byType(ExchangeRequestScreen), findsOneWidget);
    });

    for (final s in ['PARTIALLY_FULFILLED', 'PENDING_CONFIRMATION', 'CANCELLED', 'PREPARING']) {
      testWidgets('đơn $s: KHÔNG có nút đổi hàng', (tester) async {
        await open(tester, '/orders/o1', setup: (h) {
          h.orders.orders['o1'] = orderOf(id: 'o1', status: s);
        });
        // Cuộn hết trang để mục cuối (nếu có) chắc chắn đã được dựng.
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -5000));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('order_exchange'), skipOffstage: false), findsNothing);
        if (s == 'PARTIALLY_FULFILLED') {
          expect(find.byKey(const Key('order_return')), findsOneWidget,
              reason: 'trả hàng vẫn được, chỉ đổi hàng thì không');
        }
      });
    }
  });

  group('Tạo yêu cầu đổi hàng', () {
    for (final legacy in [false, true]) {
      testWidgets('partial exchange excludes selected products and removes stale replacements (legacy: $legacy)', (tester) async {
        tester.view.physicalSize = const Size(1200, 2200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final h = await open(tester, '/orders/o1/exchange', setup: (h) {
          final json = returnableJson();
          final original = Map<String, dynamic>.from((json['items'] as List).first as Map);
          json['items'] = [
            for (var n = 1; n <= 3; n++)
              {...original, 'orderItemId': 'oi$n', 'productName': 'Product $n',
                if (!legacy) 'storeProductId': 'p$n'},
          ];
          h.exchanges.exchangeables['o1'] = Returnable.fromJson(json);
          final order = orderJson(status: 'COMPLETED');
          final line = Map<String, dynamic>.from((order['items'] as List).first as Map);
          order['items'] = [
            for (var n = 1; n <= 3; n++) {...line, 'id': 'oi$n', 'storeProductId': legacy ? 'p$n' : 'old$n'},
          ];
          h.orders.orders['o1'] = OrderDetail.fromJson(order);
          h.catalog.all = [for (var n = 1; n <= 3; n++) product('p$n', name: 'Product $n')];
          h.catalog.details['p3'] = ProductDetail.fromJson(detailJson(id: 'p3'));
        });
        await tapKey(tester, 'exc_oi1_plus');
        await tapKey(tester, 'exc_add_replacement');
        expect(find.byKey(const Key('exc_product_p1')), findsNothing);
        expect(find.byKey(const Key('exc_product_p2')), findsOneWidget);
        expect(find.byKey(const Key('exc_product_p3')), findsOneWidget);
        await tapKey(tester, 'exc_product_p2');
        await tapKey(tester, 'exc_pack_thung');
        await tapKey(tester, 'exc_pick_add');
        expect(find.byKey(const Key('exc_rep_p2:thung')), findsOneWidget);
        await tapKey(tester, 'exc_oi2_plus');
        expect(find.byKey(const Key('exc_rep_p2:thung')), findsNothing);
        expect(submitButton(tester).onPressed, isNull);
        await tapKey(tester, 'exc_add_replacement');
        expect(find.byKey(const Key('exc_product_p1')), findsNothing);
        expect(find.byKey(const Key('exc_product_p2')), findsNothing);
        expect(find.byKey(const Key('exc_product_p3')), findsOneWidget);
        await tapKey(tester, 'exc_pick_close');
        await tapKey(tester, 'exc_oi2_minus');
        await tapKey(tester, 'exc_add_replacement');
        expect(find.byKey(const Key('exc_product_p2')), findsOneWidget);
        await tapKey(tester, 'exc_pick_close');
        await tapKey(tester, 'exc_oi2_plus');
        await tapKey(tester, 'exc_add_replacement');
        await tapKey(tester, 'exc_product_p3');
        await tapKey(tester, 'exc_pick_add');
        await tapKey(tester, 'ret_evidence_camera');
        await tester.enterText(find.byKey(const Key('exc_reason')), 'Partial exchange');
        await tapKey(tester, 'exc_submit');
        expect(h.exchanges.creates.single.replacements.map((r) => r.toJson()), [
          {'storeProductId': 'p3', 'productPackagingId': 'kg', 'quantity': 1},
        ]);
      });
    }

    testWidgets('ban đầu: hiện món còn đổi được, nút gửi khoá, nhắc chọn hàng', (tester) async {
      await open(tester, '/orders/o1/exchange');
      expect(find.text('Lúa giống ST25'), findsOneWidget);
      expect(find.text('Phân NPK'), findsNothing, reason: 'đã trả hết');
      expect(find.textContaining('còn đổi được 2 Bao 25 kg'), findsOneWidget);
      expect(textOf(tester, 'exc_missing'), 'Chọn ít nhất một món muốn đổi lại.');
      expect(submitButton(tester).onPressed, isNull);
    });

    testWidgets('chọn hàng đổi nhưng chưa có hàng nhận: vẫn khoá, nhắc chọn hàng nhận', (tester) async {
      await open(tester, '/orders/o1/exchange');
      await tapKey(tester, 'exc_oi1_plus');
      expect(textOf(tester, 'exc_oi1_qty'), '1');
      expect(textOf(tester, 'exc_missing'), 'Chọn ít nhất một sản phẩm muốn nhận.');
      expect(submitButton(tester).onPressed, isNull);
    });

    testWidgets('+/− chặn ở 0 và số tối đa', (tester) async {
      await open(tester, '/orders/o1/exchange');
      final minus = find.byKey(const Key('exc_oi1_minus'));
      expect(tester.widget<IconButton>(minus).onPressed, isNull);
      await tapKey(tester, 'exc_oi1_plus');
      await tapKey(tester, 'exc_oi1_plus');
      expect(tester.widget<IconButton>(find.byKey(const Key('exc_oi1_plus'))).onPressed, isNull);
      await tapKey(tester, 'exc_oi1_minus');
      expect(textOf(tester, 'exc_oi1_qty'), '1');
    });

    testWidgets('hộp chọn: tìm, chọn quy cách đang bán, số lượng và thành tiền', (tester) async {
      final h = await open(tester, '/orders/o1/exchange');
      await tapKey(tester, 'exc_add_replacement');
      expect(find.byKey(const Key('exc_product_p3')), findsOneWidget, reason: 'mở ra là thấy sản phẩm');

      await tester.enterText(find.byKey(const Key('exc_search')), 'nấm');
      await tester.tap(find.byKey(const Key('exc_search_go')));
      await tester.pumpAndSettle();
      expect(h.catalog.productCalls.last.search, 'nấm');
      expect(find.byKey(const Key('exc_product_p3')), findsNothing);

      await tester.tap(find.byKey(const Key('exc_product_p2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('exc_pack_ml')), findsNothing, reason: 'không có giá thì không bán');
      expect(tester.widget<ChoiceChip>(find.byKey(const Key('exc_pack_chai'))).selected, isTrue);
      await tester.tap(find.byKey(const Key('exc_pack_thung')));
      await tester.tap(find.byKey(const Key('exc_pick_plus')));
      await tester.pump();
      expect(textOf(tester, 'exc_pick_total'), 'Thành tiền (ước tính): 17.000.000 đ');

      await tester.tap(find.byKey(const Key('exc_pick_back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('exc_product_p2')), findsOneWidget);
      await tester.tap(find.byKey(const Key('exc_pick_close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('exc_rep_p2:thung')), findsNothing, reason: 'đóng thì không thêm');
    });

    testWidgets('bàn phím mở: hộp chọn thấp lại, không tràn', (tester) async {
      await open(tester, '/orders/o1/exchange');
      await tapKey(tester, 'exc_add_replacement');
      tester.view.viewInsets = const FakeViewPadding(bottom: 700);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('exc_search')), findsOneWidget);
      await tester.tap(find.byKey(const Key('exc_product_p2')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('exc_pick_add')), findsOneWidget);
    });

    testWidgets('sản phẩm chưa có quy cách đang bán: báo, không thêm được', (tester) async {
      await open(tester, '/orders/o1/exchange', setup: (h) {
        h.catalog.details['p3'] = ProductDetail.fromJson(detailJson(id: 'p3', packagings: [
          {'id': 'kg', 'unitName': 'Kg', 'conversionToBase': 1, 'isBaseUnit': true, 'price': null},
        ]));
      });
      await tapKey(tester, 'exc_add_replacement');
      await tester.tap(find.byKey(const Key('exc_product_p3')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('exc_pick_none')), findsOneWidget);
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('exc_pick_add'))).onPressed, isNull);
    });

    testWidgets('tìm lỗi mạng: Thử lại', (tester) async {
      final h = await open(tester, '/orders/o1/exchange', setup: (h) => h.catalog.productsError = _net);
      await tapKey(tester, 'exc_add_replacement');
      expect(find.textContaining('Không kết nối được máy chủ'), findsOneWidget);
      h.catalog.productsError = null;
      await tester.tap(find.byKey(const Key('exc_search_retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('exc_product_p2')), findsOneWidget);
    });

    testWidgets('thêm trùng sản phẩm + quy cách thì cộng dồn; bỏ dòng thì mất', (tester) async {
      await open(tester, '/orders/o1/exchange');
      await addFungicide(tester, quantity: 2);
      await addFungicide(tester, quantity: 1);
      expect(find.byKey(const Key('exc_rep_p2:chai')), findsOneWidget);
      expect(textOf(tester, 'exc_rep_p2:chai_qty'), '3');

      await tapKey(tester, 'exc_rep_p2:chai_minus');
      expect(textOf(tester, 'exc_rep_p2:chai_qty'), '2');
      await tapKey(tester, 'exc_rep_remove_p2:chai');
      expect(find.byKey(const Key('exc_rep_p2:chai')), findsNothing);
    });

    testWidgets('tổng ước tính: hàng đổi lại, hàng nhận và chênh lệch', (tester) async {
      await open(tester, '/orders/o1/exchange');
      await fillForm(tester);
      expect(textOf(tester, 'exc_return_total'), '1.560.000 đ');
      expect(textOf(tester, 'exc_replacement_total'), '900.000 đ');
      expect(find.text('Cửa hàng hoàn lại cho bạn'), findsOneWidget);
      expect(textOf(tester, 'exc_difference'), '660.000 đ');
    });

    testWidgets('chưa nhập lý do: báo lỗi và KHÔNG gọi API', (tester) async {
      final h = await open(tester, '/orders/o1/exchange');
      await fillForm(tester, reason: '   ');
      await tester.tap(find.byKey(const Key('exc_submit')));
      await tester.pumpAndSettle();
      expect(find.text('Vui lòng nhập lý do đổi hàng'), findsOneWidget);
      expect(h.exchanges.creates, isEmpty);
    });

    testWidgets('gửi thành công: chia 2 lô, lý do OTHER, hàng nhận, mở chi tiết', (tester) async {
      final h = await open(tester, '/orders/o1/exchange');
      await fillForm(tester);
      await tester.tap(find.byKey(const Key('exc_submit')));
      await tester.pumpAndSettle();

      final c = h.exchanges.creates.single;
      expect(c.orderId, 'o1');
      expect(c.reason, 'Cần thuốc trị nấm');
      expect(c.requestKey, matches(RegExp(r'^[0-9a-f-]{36}$')));
      expect(c.lines.map((l) => (l.deliveryItemLotAllocationId, l.baseQuantity, l.reasonCode)), [
        ('al0', 30, 'OTHER'),
        ('al1', 20, 'OTHER'),
      ]);
      expect(c.replacements.map((r) => r.toJson()), [
        {'storeProductId': 'p2', 'productPackagingId': 'chai', 'quantity': 2},
      ]);
      expect(find.byType(ExchangeDetailScreen), findsOneWidget);
      expect(find.textContaining('Đã gửi yêu cầu đổi hàng'), findsOneWidget);
    });

    testWidgets('lỗi mạng rồi gửi lại cùng nội dung: dùng lại khoá; đổi nội dung: khoá mới', (tester) async {
      final h = await open(tester, '/orders/o1/exchange', setup: (h) => h.exchanges.createError = _net);
      await fillForm(tester);
      await tester.tap(find.byKey(const Key('exc_submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('exc_error')), findsOneWidget);
      await tester.tap(find.byKey(const Key('exc_submit')));
      await tester.pumpAndSettle();
      expect(h.exchanges.creates.length, 2);
      expect(h.exchanges.creates[1].requestKey, h.exchanges.creates[0].requestKey);

      await tapKey(tester, 'exc_oi1_minus');
      await tester.tap(find.byKey(const Key('exc_submit')));
      await tester.pumpAndSettle();
      expect(h.exchanges.creates.length, 3);
      expect(h.exchanges.creates[2].requestKey, isNot(h.exchanges.creates[0].requestKey));
    });

    testWidgets('đang gửi: nút khoá, không gửi đúp', (tester) async {
      final gate = gate0();
      final h = await open(tester, '/orders/o1/exchange',
          setup: (h) => h.exchanges.createGate = gate.future);
      await fillForm(tester);
      await tester.tap(find.byKey(const Key('exc_submit')));
      await tester.pump();
      expect(submitButton(tester).onPressed, isNull);
      expect(h.exchanges.creates.length, 1);
      gate.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('server từ chối (422): hiện lỗi, tải lại số liệu, vẫn ở màn tạo', (tester) async {
      final h = await open(tester, '/orders/o1/exchange', setup: (h) {
        h.exchanges.createError = const ApiException(
            kind: ApiErrorKind.businessRule,
            statusCode: 422,
            message: 'Cửa hàng không còn đủ hàng thay thế bạn chọn.');
      });
      await fillForm(tester);
      await tester.tap(find.byKey(const Key('exc_submit')));
      await tester.pumpAndSettle();
      expect(find.textContaining('không còn đủ hàng thay thế'), findsOneWidget);
      expect(h.exchanges.calls.where((c) => c == 'exchangeable:o1').length, 2, reason: 'đã tải lại');
      expect(find.byType(ExchangeRequestScreen), findsOneWidget);
    });

    testWidgets('lỗi ngoài dự kiến khi gửi: không kẹt ở trạng thái đang gửi', (tester) async {
      await open(tester, '/orders/o1/exchange', setup: (h) => h.exchanges.createError = StateError('boom'));
      await fillForm(tester);
      await tester.tap(find.byKey(const Key('exc_submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('exc_error')), findsOneWidget);
      expect(submitButton(tester).onPressed, isNotNull);
    });

    testWidgets('không còn món nào đổi được: thông báo', (tester) async {
      await open(tester, '/orders/o1/exchange', setup: (h) {
        h.exchanges.exchangeables['o1'] = returnableOf(fulfilled: 50, returned: 50);
      });
      expect(find.textContaining('không còn hàng nào có thể đổi'), findsOneWidget);
      expect(find.byKey(const Key('exc_submit')), findsNothing);
    });

    testWidgets('đơn đã đổi hàng thành công: hiện lý do của cửa hàng, không có form', (tester) async {
      await open(tester, '/orders/o1/exchange', setup: (h) {
        h.exchanges.blocked['o1'] =
            'Đơn hàng này đã đổi hàng thành công. Không thể tiếp tục đổi từ đơn gốc.';
      });
      expect(find.byKey(const Key('exc_blocked')), findsOneWidget);
      expect(find.textContaining('đã đổi hàng thành công'), findsOneWidget);
      expect(find.byKey(const Key('exc_submit')), findsNothing);
    });

    testWidgets('đơn chưa hoàn tất (422 khi tải): báo lỗi tiếng Việt', (tester) async {
      await open(tester, '/orders/o1/exchange', setup: (h) {
        h.exchanges.exchangeableError = const ApiException(
            kind: ApiErrorKind.businessRule,
            statusCode: 422,
            message: 'Chỉ đổi được hàng của đơn đã hoàn tất.');
      });
      expect(find.text('Chỉ đổi được hàng của đơn đã hoàn tất.'), findsOneWidget);
    });
  });

  group('Danh sách yêu cầu đổi hàng', () {
    testWidgets('trống: hướng dẫn cách đổi', (tester) async {
      await open(tester, '/exchanges');
      expect(find.textContaining('Bạn chưa có yêu cầu đổi hàng nào'), findsOneWidget);
    });

    testWidgets('hiện số phiếu, trạng thái, chênh lệch; bấm mở chi tiết', (tester) async {
      await open(tester, '/exchanges', setup: (h) {
        h.exchanges.list0 = [
          exchangeSummaryOf('a', status: 'REQUESTED'),
          exchangeSummaryOf('b', status: 'READY_TO_COMPLETE', difference: 120000),
        ];
        h.exchanges.details['a'] = exchangeOf('a');
      });
      expect(find.text('TH-a'), findsOneWidget);
      expect(find.text('Chờ cửa hàng duyệt'), findsOneWidget);
      expect(find.text('Hàng nhận 900.000 đ'), findsOneWidget);
      expect(find.text('Trả thêm 120.000 đ'), findsOneWidget);

      await tester.tap(find.byKey(const Key('exchange_a')));
      await tester.pumpAndSettle();
      expect(find.byType(ExchangeDetailScreen), findsOneWidget);
    });

    testWidgets('lỗi mạng: Thử lại', (tester) async {
      final h = await open(tester, '/exchanges', setup: (h) => h.exchanges.listError = _net);
      expect(find.textContaining('Không kết nối được máy chủ'), findsOneWidget);
      h.exchanges.listError = null;
      h.exchanges.list0 = [exchangeSummaryOf('a')];
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('TH-a'), findsOneWidget);
    });
  });

  group('Chi tiết yêu cầu đổi hàng', () {
    testWidgets('chờ duyệt: trạng thái, hàng đổi lại, hàng nhận, chênh lệch chờ kiểm tra, nút huỷ',
        (tester) async {
      await open(tester, '/exchanges/e1', setup: (h) => h.exchanges.details['e1'] = exchangeOf('e1'));
      expect(textOf(tester, 'exchange_status'), 'Chờ cửa hàng duyệt');
      expect(find.text('Lúa giống ST25'), findsOneWidget);
      expect(textOf(tester, 'exchange_returned_qty_ri1'), 'Số lượng: 1 Bao 25 kg');
      expect(find.text('Thuốc trừ nấm'), findsOneWidget);
      expect(find.text('2 × Chai 500 ml · 450.000 đ'), findsOneWidget);
      expect(textOf(tester, 'exchange_difference'), 'Chờ kiểm tra hàng');
      expect(textOf(tester, 'exchange_reason'), 'Cần thuốc trị nấm thay cho lúa giống');
      expect(find.byKey(const Key('exchange_cancel')), findsOneWidget);
      expect(find.byKey(const Key('exchange_debt')), findsNothing);
    });

    testWidgets('hoàn tất: kết quả kiểm tra, tiền hoàn lại, đơn hàng mới, không có nút huỷ',
        (tester) async {
      await open(tester, '/exchanges/e1', setup: (h) {
        h.exchanges.details['e1'] = exchangeOf('e1',
            status: 'COMPLETED',
            difference: -50000,
            debt: 300000,
            condition: 'RESELLABLE',
            replacementOrderId: 'o9');
      });
      expect(textOf(tester, 'exchange_status'), 'Hoàn tất');
      expect(textOf(tester, 'exchange_condition_ri1'), 'Kết quả kiểm tra: Còn bán được');
      expect(textOf(tester, 'exchange_debt'), '300.000 đ');
      expect(find.text('Cửa hàng hoàn lại cho bạn'), findsOneWidget);
      expect(textOf(tester, 'exchange_difference'), '50.000 đ');
      expect(find.text('Đơn hàng mới DH-o9 ›'), findsOneWidget);
      expect(find.byKey(const Key('exchange_cancel')), findsNothing);
      expect(find.textContaining('chính thức được tính sau'), findsNothing);
    });

    testWidgets('bị từ chối: tiến trình dừng ở bước đỏ có lý do, ẩn mục tiền', (tester) async {
      await open(tester, '/exchanges/e1',
          setup: (h) => h.exchanges.details['e1'] = exchangeOf('e1', status: 'REJECTED'));
      expect(textOf(tester, 'exchange_status'), 'Bị từ chối');
      expect(find.text('Cửa hàng từ chối'), findsOneWidget);
      expect(textOf(tester, 'exchange_end_reason'), 'Lý do: Hết hàng thay thế');
      expect(find.byKey(const Key('exchange_difference')), findsNothing);
      expect(find.byKey(const Key('exchange_cancel')), findsNothing);
    });

    testWidgets('huỷ: bỏ trống lý do thì báo lỗi, không gọi API', (tester) async {
      final h = await open(tester, '/exchanges/e1',
          setup: (h) => h.exchanges.details['e1'] = exchangeOf('e1'));
      await tester.tap(find.byKey(const Key('exchange_cancel')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('exchange_cancel_submit')));
      await tester.pumpAndSettle();
      expect(find.text('Vui lòng nhập lý do huỷ'), findsOneWidget);
      expect(h.exchanges.lastCancel, isNull);
    });

    testWidgets('huỷ thành công: gọi API với lý do, trạng thái đổi, hết nút huỷ', (tester) async {
      final h = await open(tester, '/exchanges/e1',
          setup: (h) => h.exchanges.details['e1'] = exchangeOf('e1'));
      await tester.tap(find.byKey(const Key('exchange_cancel')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('exchange_cancel_reason')), '  Đổi ý  ');
      await tester.tap(find.byKey(const Key('exchange_cancel_submit')));
      await tester.pumpAndSettle();

      expect(h.exchanges.lastCancel, (id: 'e1', reason: 'Đổi ý'));
      expect(textOf(tester, 'exchange_status'), 'Đã huỷ');
      expect(find.byKey(const Key('exchange_cancel')), findsNothing);
      expect(find.textContaining('Đã huỷ yêu cầu đổi hàng'), findsOneWidget);
    });

    testWidgets('huỷ khi cửa hàng vừa duyệt (422): báo lỗi, tải lại, hết nút huỷ', (tester) async {
      final h = await open(tester, '/exchanges/e1', setup: (h) {
        h.exchanges.details['e1'] = exchangeOf('e1');
        h.exchanges.cancelError = const ApiException(
            kind: ApiErrorKind.businessRule,
            statusCode: 422,
            message: 'Cửa hàng đã xử lý yêu cầu này nên không thể huỷ.');
      });
      await tester.tap(find.byKey(const Key('exchange_cancel')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('exchange_cancel_reason')), 'Đổi ý');
      h.exchanges.details['e1'] = exchangeOf('e1', status: 'APPROVED'); // server đã duyệt
      await tester.tap(find.byKey(const Key('exchange_cancel_submit')));
      await tester.pumpAndSettle();

      expect(find.textContaining('đã xử lý yêu cầu này'), findsOneWidget);
      expect(textOf(tester, 'exchange_status'), 'Đã duyệt');
      expect(find.byKey(const Key('exchange_cancel')), findsNothing);
    });

    testWidgets('không tìm thấy (404): báo lỗi tiếng Việt', (tester) async {
      await open(tester, '/exchanges/zzz');
      expect(find.text('Không tìm thấy yêu cầu đổi hàng.'), findsOneWidget);
    });

    testWidgets('bấm tên đơn mở chi tiết đơn', (tester) async {
      await open(tester, '/exchanges/e1', setup: (h) => h.exchanges.details['e1'] = exchangeOf('e1'));
      await tester.tap(find.byKey(const Key('exchange_open_order')));
      await tester.pumpAndSettle();
      expect(find.text('Chi tiết đơn hàng'), findsOneWidget);
    });
  });
}
