import 'dart:async';

import 'package:farmer_mobile/core/auth/session_provider.dart';
import 'package:farmer_mobile/core/network/api_exception.dart';
import 'package:farmer_mobile/features/products/data/catalog_models.dart';
import 'package:farmer_mobile/features/products/screens/product_list_screen.dart';
import 'package:farmer_mobile/features/products/widgets/product_widgets.dart';
import 'package:farmer_mobile/shared/widgets/shimmer_loading_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/auth_fakes.dart';
import '../../helpers/catalog_fakes.dart';
import '../../helpers/profile_fakes.dart';

const _net = ApiException(
    kind: ApiErrorKind.network,
    message: 'Không kết nối được máy chủ. Kiểm tra mạng và thử lại.');

Future<AppHarness> open(WidgetTester tester, String route,
    {void Function(AppHarness)? setup}) async {
  final h = AppHarness()..signIn();
  setup?.call(h);
  await h.pump(tester, initial: route);
  await tester.pumpAndSettle();
  if (route == '/cart' && find.byKey(const Key('cart_select_all')).evaluate().isNotEmpty) {
    await tester.tap(find.byKey(const Key('cart_select_all')));
    await tester.pumpAndSettle();
  }
  return h;
}

/// Vùng cuộn chính của danh sách sản phẩm (bên cạnh thanh danh mục cuộn ngang).
Finder get _mainScroll => find.descendant(
    of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first;

int _qty(WidgetTester tester, Finder within) => int.parse(tester
    .widget<Text>(find.descendant(of: within, matching: find.byKey(const Key('qty_value'))))
    .data!);

void main() {
  group('Danh sách sản phẩm', () {
    void seed(AppHarness h, {int n = 5}) {
      h.catalog.all = [
        for (var i = 0; i < n; i++)
          product('p$i',
              name: i == 1 ? 'Phân hữu cơ (chưa có giá)' : 'Phân NPK số $i',
              fromPrice: i == 1 ? null : 100000.0 + i * 1000,
              categoryId: i < 3 ? 'c1' : 'c2',
              categoryName: i < 3 ? 'Phân bón' : 'Thuốc bảo vệ thực vật'),
      ];
    }

    testWidgets('đang tải: khung xương; xong: thẻ sản phẩm, số lượng, giá', (tester) async {
      final h = AppHarness()..signIn();
      seed(h);
      final gate = Completer<void>();
      h.catalog.productsDelay = (_) => gate.future;
      await h.pump(tester, initial: '/products');
      await tester.pump();

      expect(find.byType(ShimmerLoadingWidget), findsWidgets);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byType(ShimmerLoadingWidget), findsNothing);
      expect(find.text('5 sản phẩm'), findsOneWidget);
      expect(find.text('Phân NPK số 0'), findsOneWidget);
      expect(find.text('Từ 100.000 đ', findRichText: true), findsOneWidget);
      // Sản phẩm chưa có giá hiển thị rõ ràng.
      expect(find.text('Chưa có giá'), findsOneWidget);
    });

    testWidgets('giá theo nhóm khách: thẻ hiện cả giá niêm yết; đổi người đăng nhập thì tải lại giá', (tester) async {
      final h = await open(tester, '/products', setup: (h) => h.catalog.all = [
            product('p1', name: 'Amitage 200EC', fromPrice: 43500, fromListPrice: 45000),
            product('p2', name: 'Javitin 36EC', fromPrice: 35000),
          ]);

      expect(find.text('Từ 43.500 đ', findRichText: true), findsOneWidget);
      expect(find.text('45.000 đ'), findsOneWidget);
      expect(find.byType(ListPriceText), findsOneWidget);
      expect(tester.takeException(), isNull);
      final before = h.catalog.productCalls.length;

      h.catalog.all = [product('p1', name: 'Amitage 200EC', fromPrice: 45000)];
      h.signIn(user: SessionUser.fromJson({...meJson(), 'id': 'nguoi-khac'}));
      await tester.pumpAndSettle();
      expect(h.catalog.productCalls.length, greaterThan(before));
      expect(find.text('Từ 45.000 đ', findRichText: true), findsOneWidget);
      expect(find.byType(ListPriceText), findsNothing);
    });

    testWidgets('danh mục từ API; chọn danh mục lọc danh sách', (tester) async {
      final h = await open(tester, '/products', setup: seed);

      expect(find.byKey(const Key('category_all')), findsOneWidget);
      expect(find.text('Thuốc bảo vệ thực vật'), findsWidgets);

      await tester.tap(find.byKey(const Key('category_c2')));
      await tester.pumpAndSettle();

      expect(h.catalog.productCalls.last.categoryId, 'c2');
      expect(find.text('2 sản phẩm'), findsOneWidget);
      expect(find.text('Phân NPK số 0'), findsNothing);

      await tester.tap(find.byKey(const Key('category_all')));
      await tester.pumpAndSettle();
      expect(find.text('5 sản phẩm'), findsOneWidget);
    });

    testWidgets('tìm kiếm có debounce: gõ nhiều ký tự chỉ gọi API một lần', (tester) async {
      final h = await open(tester, '/products', setup: seed);
      final before = h.catalog.productCalls.length;

      await tester.enterText(find.byKey(const Key('product_search')), 'N');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(find.byKey(const Key('product_search')), 'NP');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(find.byKey(const Key('product_search')), 'NPK số 2');
      expect(h.catalog.productCalls.length, before);

      await tester.pump(ProductListScreen.searchDebounce);
      await tester.pumpAndSettle();

      expect(h.catalog.productCalls.length, before + 1);
      expect(h.catalog.productCalls.last.search, 'NPK số 2');
      expect(find.text('1 sản phẩm'), findsOneWidget);
    });

    testWidgets('không có kết quả: thông báo + nút xoá tìm kiếm', (tester) async {
      final h = await open(tester, '/products', setup: seed);

      await tester.enterText(find.byKey(const Key('product_search')), 'xyz');
      await tester.pump(ProductListScreen.searchDebounce);
      await tester.pumpAndSettle();

      expect(find.textContaining('Không tìm thấy sản phẩm phù hợp'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Xoá tìm kiếm'));
      await tester.pumpAndSettle();

      expect(find.text('5 sản phẩm'), findsOneWidget);
      expect(h.catalog.productCalls.last.search, '');
    });

    testWidgets('nút X trong ô tìm kiếm xoá ngay, không chờ debounce', (tester) async {
      final h = await open(tester, '/products', setup: seed);
      await tester.enterText(find.byKey(const Key('product_search')), 'số 3');
      await tester.pump(ProductListScreen.searchDebounce);
      await tester.pumpAndSettle();
      expect(find.text('1 sản phẩm'), findsOneWidget);

      await tester.tap(find.byTooltip('Xoá tìm kiếm'));
      await tester.pumpAndSettle();

      expect(find.text('5 sản phẩm'), findsOneWidget);
      expect(h.catalog.productCalls.last.search, '');
    });

    testWidgets('lỗi mạng: thông báo + Thử lại', (tester) async {
      final h = await open(tester, '/products', setup: (h) {
        seed(h);
        h.catalog.productsError = _net;
      });
      expect(find.textContaining('Không kết nối được máy chủ'), findsOneWidget);

      h.catalog.productsError = null;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('5 sản phẩm'), findsOneWidget);
    });

    testWidgets('không tải được danh mục: vẫn xem sản phẩm, có chip tải lại', (tester) async {
      final h = await open(tester, '/products', setup: (h) {
        seed(h);
        h.catalog.categoriesError = _net;
      });
      expect(find.text('5 sản phẩm'), findsOneWidget);
      expect(find.byKey(const Key('category_retry')), findsOneWidget);

      h.catalog.categoriesError = null;
      await tester.tap(find.byKey(const Key('category_retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('category_c1')), findsOneWidget);
    });

    testWidgets('cuộn tới cuối tự tải trang tiếp; lỗi thì có nút thử lại', (tester) async {
      final h = await open(tester, '/products', setup: (h) => seed(h, n: 25));
      expect(find.text('25 sản phẩm'), findsOneWidget);
      expect(find.text('Phân NPK số 24'), findsNothing); // chỉ có trang 1 (20)

      h.catalog.nextPageError = _net;
      // Cuộn gần cuối → app tự gọi trang 2 (lỗi) → hiện nút thử lại.
      await tester.scrollUntilVisible(find.byKey(const Key('load_more_retry')), 300,
          scrollable: _mainScroll);
      expect(h.catalog.productCalls.where((c) => c.page == 2), hasLength(1));
      expect(find.text('Không tải thêm được. Thử lại'), findsOneWidget);

      h.catalog.nextPageError = null;
      await tester.tap(find.byKey(const Key('load_more_retry')));
      await tester.pumpAndSettle();
      expect(h.catalog.productCalls.where((c) => c.page == 2), hasLength(2));
      await tester.scrollUntilVisible(find.text('Phân NPK số 24'), 300,
          scrollable: _mainScroll);
      expect(find.text('Phân NPK số 24'), findsOneWidget);
      // Đã hết trang: không còn nút tải thêm, không gọi trang 3.
      expect(find.byKey(const Key('load_more')), findsNothing);
      expect(h.catalog.productCalls.where((c) => c.page == 3), isEmpty);
    });

    testWidgets('màn hình dài hơn nội dung: nút "Xem thêm" tải trang tiếp', (tester) async {
      final h = AppHarness()..signIn();
      seed(h, n: 25);
      await h.pump(tester, initial: '/products');
      // Màn rất cao: 20 sản phẩm không lấp đầy nên không cuộn được.
      tester.view.physicalSize = const Size(900, 4000);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('load_more')), findsOneWidget);
      await tester.tap(find.byKey(const Key('load_more')));
      await tester.pumpAndSettle();

      expect(find.text('Phân NPK số 24'), findsOneWidget);
      expect(find.byKey(const Key('load_more')), findsNothing);
    });

    testWidgets('bấm thẻ mở chi tiết đúng sản phẩm', (tester) async {
      final h = await open(tester, '/products', setup: (h) {
        seed(h);
        h.catalog.details['p2'] = ProductDetail.fromJson(detailJson(id: 'p2', name: 'Phân NPK số 2'));
      });

      await tester.tap(find.byKey(const Key('product_p2')));
      await tester.pumpAndSettle();

      expect(h.catalog.detailCalls, ['p2']);
      expect(find.text('Chi tiết sản phẩm'), findsOneWidget);
    });

    testWidgets('badge giỏ hàng hiện số dòng và mở giỏ', (tester) async {
      await open(tester, '/products', setup: (h) {
        seed(h);
        h.cart.cart = cartOf([line('a'), line('b', packagingId: 'kg')]);
      });

      expect(find.descendant(of: find.byKey(const Key('cart_button')), matching: find.text('2')),
          findsOneWidget);
      await tester.tap(find.byKey(const Key('cart_button')));
      await tester.pumpAndSettle();
      expect(find.text('Giỏ hàng'), findsOneWidget);
    });
  });

  group('Chi tiết sản phẩm', () {
    void seedDetail(AppHarness h, {Map<String, dynamic>? json}) {
      h.catalog.details['p1'] = ProductDetail.fromJson(json ??
          detailJson(
            ingredients: [
              {'name': 'Difenoconazole', 'concentration': '150 g/L'}
            ],
            brand: 'Syngenta',
          ));
      h.catalog.all = [
        product('p1', categoryId: 'c1'),
        product('p9', name: 'Sản phẩm liên quan A', categoryId: 'c1'),
      ];
    }

    testWidgets('hiện thông tin thật: tên, mã, danh mục, thương hiệu, giá rẻ nhất, mô tả, HDSD, hoạt chất',
        (tester) async {
      await open(tester, '/products/p1', setup: seedDetail);

      expect(find.text('Lúa giống ST25 (bao 25 kg)'), findsOneWidget);
      expect(find.text('Mã: SKU-p1'), findsOneWidget);
      expect(find.text('Giống cây trồng'), findsOneWidget);
      expect(find.text('Syngenta'), findsOneWidget);
      // Quy cách rẻ nhất được chọn sẵn: kg 32.000 đ.
      expect(find.byKey(const Key('detail_price')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('detail_price'))).data, '32.000 đ');
      expect(find.text('Lúa giống xác nhận ST25.'), findsOneWidget);
      expect(find.text('Gieo sạ 80-100 kg/ha.'), findsOneWidget);
      expect(find.text('Difenoconazole'), findsOneWidget);
      expect(find.text('150 g/L'), findsOneWidget);
      // Không còn dữ liệu giả (đánh giá, tồn kho).
      expect(find.textContaining('đánh giá'), findsNothing);
      expect(find.text('Còn hàng'), findsNothing);
    });

    testWidgets('giá ưu đãi của nhóm: hiện giá niêm yết đúng quy cách đang chọn', (tester) async {
      Map<String, dynamic> pack(String id, String name, int conversion, double price, double? listPrice) => {
            'id': id, 'unitName': name, 'packagingName': name, 'conversionToBase': conversion,
            'isBaseUnit': conversion == 1, 'price': price, 'listPrice': listPrice,
          };
      await open(tester, '/products/p1', setup: (h) => h.catalog.details['p1'] = ProductDetail.fromJson(detailJson(
          packagings: [pack('chai', 'Chai', 1, 43500, 45000), pack('hop', 'Hộp', 6, 262000, null)])));

      expect(tester.widget<Text>(find.byKey(const Key('detail_price'))).data, '43.500 đ');
      expect(find.byKey(const Key('detail_group_price')), findsOneWidget);
      expect(find.text('45.000 đ'), findsOneWidget);

      await tester.tap(find.byKey(const Key('pack_hop')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('detail_group_price')), findsNothing);
    });

    testWidgets('đổi quy cách: giá và quy đổi cập nhật', (tester) async {
      await open(tester, '/products/p1', setup: seedDetail);

      expect(find.byKey(const Key('detail_conversion')), findsNothing); // kg là đơn vị cơ sở
      await tester.tap(find.byKey(const Key('pack_bao')));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('detail_price'))).data, '780.000 đ');
      expect(find.text('/ Bao 25 kg'), findsOneWidget);
      expect(find.text('1 Bao 25 kg = 25 kg'), findsOneWidget);
    });

    testWidgets('tạm tính = giá quy cách đang chọn × số lượng', (tester) async {
      await open(tester, '/products/p1', setup: seedDetail);
      String subtotal() =>
          tester.widget<Text>(find.byKey(const Key('detail_subtotal'))).data!;

      expect(subtotal(), '32.000 đ');
      await tester.tap(find.byKey(const Key('pack_bao')));
      await tester.pumpAndSettle();
      expect(subtotal(), '780.000 đ');
      await tester.tap(find.byKey(const Key('qty_plus')));
      await tester.pumpAndSettle();
      expect(subtotal(), '1.560.000 đ');
    });

    testWidgets('chưa có giá: không hiện tạm tính', (tester) async {
      await open(tester, '/products/p1', setup: (h) => seedDetail(h,
          json: detailJson(packagings: [
            {'id': 'kg', 'unitName': 'Kilogram', 'symbol': 'kg', 'conversionToBase': 1, 'isBaseUnit': true, 'price': null},
          ])));
      expect(find.byKey(const Key('detail_subtotal')), findsNothing);
    });

    testWidgets('thêm vào giỏ: gửi đúng quy cách + số lượng, badge tăng, có nút "Xem giỏ"',
        (tester) async {
      final h = await open(tester, '/products/p1', setup: seedDetail);

      await tester.tap(find.byKey(const Key('pack_bao')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('qty_plus')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('qty_plus')));
      await tester.pump();
      expect(_qty(tester, find.byType(Scaffold).first), 3);

      await tester.tap(find.byKey(const Key('add_to_cart')));
      await tester.pumpAndSettle();

      expect(h.cart.calls, contains('add:p1:bao:3'));
      expect(find.text('Đã thêm 3 Bao 25 kg vào giỏ hàng.'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('cart_button')), matching: find.text('1')),
          findsOneWidget);
      // Số lượng về 1 sau khi thêm.
      expect(_qty(tester, find.byType(Scaffold).first), 1);

      await tester.tap(find.text('Xem giỏ'));
      await tester.pumpAndSettle();
      expect(find.text('Giỏ hàng'), findsOneWidget);
    });

    testWidgets('nút giảm bị khoá ở 1', (tester) async {
      await open(tester, '/products/p1', setup: seedDetail);
      expect(tester.widget<IconButton>(find.byKey(const Key('qty_minus'))).onPressed, isNull);
    });

    testWidgets('hiện số còn mua theo quy cách; không tăng quá tồn và hết hàng thì khoá mua', (tester) async {
      await open(tester, '/products/p1', setup: (h) => seedDetail(h,
          json: detailJson(packagings: [
            {'id': 'kg', 'unitName': 'Kilogram', 'symbol': 'kg', 'conversionToBase': 1, 'isBaseUnit': true, 'price': 32000, 'availableQuantity': 2},
            {'id': 'bao', 'unitName': 'Bao', 'packagingName': 'Bao 25 kg', 'conversionToBase': 25, 'isBaseUnit': false, 'price': 780000, 'availableQuantity': 0},
          ])));
      expect(find.textContaining('Còn 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('qty_plus')));
      await tester.pumpAndSettle();
      expect(_qty(tester, find.byType(Scaffold).first), 2);
      expect(tester.widget<IconButton>(find.byKey(const Key('qty_plus'))).onPressed, isNull);
      await tester.tap(find.byKey(const Key('pack_bao')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Hết hàng'), findsOneWidget);
      expect(tester.widget<OutlinedButton>(find.byKey(const Key('add_to_cart'))).onPressed, isNull);
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('buy_now'))).onPressed, isNull);
    });

    testWidgets('đang thêm: nút khoá, bấm đúp chỉ gửi một lần', (tester) async {
      final gate = Completer<void>();
      final h = await open(tester, '/products/p1', setup: (h) {
        seedDetail(h);
        h.cart.gate = gate.future;
      });

      await tester.tap(find.byKey(const Key('add_to_cart')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('add_to_cart')), warnIfMissed: false);
      await tester.pump();

      expect(h.cart.calls.where((c) => c.startsWith('add')), hasLength(1));
      gate.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('thêm lỗi (422): báo lỗi, không đổi badge', (tester) async {
      final h = await open(tester, '/products/p1', setup: (h) {
        seedDetail(h);
        h.cart.writeError = const ApiException(
            kind: ApiErrorKind.businessRule,
            statusCode: 422,
            message: 'Sản phẩm hoặc quy cách này hiện không thể đặt mua.');
      });

      await tester.tap(find.byKey(const Key('add_to_cart')));
      await tester.pumpAndSettle();

      expect(find.text('Sản phẩm hoặc quy cách này hiện không thể đặt mua.'), findsOneWidget);
      expect(h.cart.cart.isEmpty, isTrue);
    });

    testWidgets('sản phẩm chưa có giá: không chọn quy cách, nút "Chưa có giá" bị khoá',
        (tester) async {
      final h = await open(tester, '/products/p1', setup: (h) => seedDetail(h,
          json: detailJson(packagings: [
            {'id': 'bao', 'unitName': 'Bao', 'packagingName': 'Bao 20 kg', 'conversionToBase': 20, 'isBaseUnit': false, 'price': null},
            {'id': 'kg', 'unitName': 'Kilogram', 'symbol': 'kg', 'conversionToBase': 1, 'isBaseUnit': true, 'price': null},
          ])));

      expect(find.byKey(const Key('detail_no_price')), findsOneWidget);
      expect(find.textContaining('liên hệ cửa hàng'), findsOneWidget);
      final btn = tester.widget<OutlinedButton>(find.byKey(const Key('add_to_cart')));
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('buy_now'))).onPressed, isNull);
      expect(btn.onPressed, isNull);
      expect(find.descendant(of: find.byKey(const Key('add_to_cart')), matching: find.text('Chưa có giá')),
          findsOneWidget);
      expect(h.cart.calls.where((c) => c.startsWith('add')), isEmpty);
    });

    testWidgets('sản phẩm liên quan: cùng danh mục, không có chính nó', (tester) async {
      await open(tester, '/products/p1', setup: seedDetail);
      await tester.scrollUntilVisible(find.text('Sản phẩm liên quan A'), 300,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('Sản phẩm cùng danh mục'), findsOneWidget);
      expect(find.byKey(const Key('product_p1')), findsNothing);
      expect(find.byKey(const Key('product_p9')), findsOneWidget);
    });

    testWidgets('sản phẩm không còn bán (404): thông báo, không có nút thêm', (tester) async {
      await open(tester, '/products/khong-co');
      expect(find.text('Sản phẩm không còn được bán hoặc không tồn tại.'), findsOneWidget);
      expect(find.byKey(const Key('add_to_cart')), findsNothing);
    });

    testWidgets('đang tải: khung xương, chưa có nút thêm; tải xong mới có', (tester) async {
      final h = AppHarness()..signIn();
      seedDetail(h);
      final gate = Completer<void>();
      h.catalog.detailGate = gate.future;
      await h.pump(tester, initial: '/products/p1');
      await tester.pump();
      expect(find.byType(ShimmerLoadingWidget), findsWidgets);
      expect(find.byKey(const Key('add_to_cart')), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('add_to_cart')), findsOneWidget);
    });
  });

  group('Giỏ hàng', () {
    testWidgets('chỉ tính sản phẩm tick và chuyển đúng lựa chọn sang xác nhận', (tester) async {
      final h = AppHarness()..signIn();
      h.cart.cart = cartOf([line('a'), line('b')]);
      await h.pump(tester, initial: '/cart');
      await tester.pumpAndSettle();
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('cart_checkout'))).onPressed, isNull);
      await tester.tap(find.byKey(const Key('cart_select_a')));
      await tester.pumpAndSettle();
      expect(find.text('Tạm tính (1 sản phẩm)'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('cart_subtotal'))).data, '780.000 đ');
      await tester.tap(find.byKey(const Key('cart_checkout')));
      await tester.pumpAndSettle();
      expect(find.text('Sản phẩm (1)'), findsOneWidget);
    });
    Finder lineTile(String id) => find.byKey(Key('cart_line_$id'));
    Finder inLine(String id, Key key) => find.descendant(of: lineTile(id), matching: find.byKey(key));

    testWidgets('hết hàng sau khi thêm: mở lại app cập nhật giỏ, giữ dòng và khoá đặt hàng', (tester) async {
      final h = await open(tester, '/cart', setup: (h) => h.cart.cart = cartOf([
        line('a', availableQuantity: 2),
      ]));
      expect(find.textContaining('Còn 2'), findsOneWidget);
      h.cart.cart = cartOf([line('a', availableQuantity: 0, stockStatus: 'OUT_OF_STOCK')]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(lineTile('a'), findsOneWidget);
      expect(find.textContaining('Hết hàng'), findsOneWidget);
      expect(tester.widget<IconButton>(inLine('a', const Key('qty_plus'))).onPressed, isNull);
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('cart_checkout'))).onPressed, isNull);
    });

    testWidgets('kiểm tra lại khi bấm đặt hàng: tồn vừa hết thì ở lại giỏ', (tester) async {
      final h = await open(tester, '/cart', setup: (h) => h.cart.cart = cartOf([
        line('a', availableQuantity: 2),
      ]));
      h.cart.cart = cartOf([line('a', availableQuantity: 0, stockStatus: 'OUT_OF_STOCK')]);
      await tester.tap(find.byKey(const Key('cart_checkout')));
      await tester.pumpAndSettle();
      expect(h.location, '/cart');
      expect(h.orders.calls, isNot(contains('checkout')));
      expect(find.textContaining('Hết hàng'), findsOneWidget);
    });

    testWidgets('mở giỏ luôn tải lại từ server (giá mới nhất)', (tester) async {
      final h = await open(tester, '/cart', setup: (h) => h.cart.cart = cartOf([line('a')]));
      expect(h.cart.calls.where((c) => c == 'get').length, greaterThanOrEqualTo(1));
      expect(lineTile('a'), findsOneWidget);
    });

    testWidgets('giỏ trống: thông báo + "Xem sản phẩm" mở danh sách', (tester) async {
      final h = await open(tester, '/cart');
      expect(find.text('Giỏ hàng của bạn đang trống.'), findsOneWidget);
      expect(find.byKey(const Key('cart_checkout')), findsNothing);
      expect(find.byKey(const Key('cart_clear')), findsNothing);

      await tester.tap(find.text('Xem sản phẩm'));
      await tester.pumpAndSettle();
      expect(h.location, '/products');
    });

    testWidgets('hiện dòng: tên, quy cách · đơn giá, thành tiền, tạm tính của server', (tester) async {
      await open(tester, '/cart', setup: (h) => h.cart.cart = cartOf([
            line('a', name: 'Lúa ST25', quantity: 2),
            line('b', name: 'Kali', packaging: 'Bao 50 kg', unitPrice: 800000, packagingId: 'k'),
          ]));

      expect(find.text('Lúa ST25'), findsOneWidget);
      expect(find.text('Bao 25 kg · 780.000 đ'), findsOneWidget);
      expect(find.text('1.560.000 đ'), findsOneWidget);
      expect(find.text('Tạm tính (2 sản phẩm)'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('cart_subtotal'))).data, '2.360.000 đ');
    });

    testWidgets('tăng/giảm số lượng gọi PUT với số mới; giảm khoá ở 1', (tester) async {
      final h = await open(tester, '/cart', setup: (h) => h.cart.cart = cartOf([line('a', quantity: 1)]));

      expect(tester.widget<IconButton>(inLine('a', const Key('qty_minus'))).onPressed, isNull);
      await tester.tap(inLine('a', const Key('qty_plus')));
      await tester.pumpAndSettle();

      expect(h.cart.calls, contains('set:a:2'));
      expect(_qty(tester, lineTile('a')), 2);
      expect(tester.widget<Text>(find.byKey(const Key('cart_subtotal'))).data, '1.560.000 đ');

      await tester.tap(inLine('a', const Key('qty_minus')));
      await tester.pumpAndSettle();
      expect(h.cart.calls, contains('set:a:1'));
    });

    testWidgets('đang cập nhật dòng: khoá nút dòng đó và nút Đặt hàng', (tester) async {
      final gate = Completer<void>();
      final h = await open(tester, '/cart', setup: (h) {
        h.cart.cart = cartOf([line('a')]);
        h.cart.gate = gate.future;
      });

      await tester.tap(inLine('a', const Key('qty_plus')));
      await tester.pump();
      await tester.tap(inLine('a', const Key('qty_plus')), warnIfMissed: false);
      await tester.pump();

      expect(h.cart.calls.where((c) => c.startsWith('set')), hasLength(1));
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('cart_checkout'))).onPressed, isNull);
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('cart_checkout'))).onPressed, isNotNull);
    });

    testWidgets('xoá một dòng', (tester) async {
      final h = await open(tester, '/cart', setup: (h) => h.cart.cart = cartOf([
            line('a'),
            line('b', packagingId: 'k'),
          ]));

      await tester.tap(find.byKey(const Key('cart_remove_a')));
      await tester.pumpAndSettle();

      expect(h.cart.calls, contains('remove:a'));
      expect(lineTile('a'), findsNothing);
      expect(lineTile('b'), findsOneWidget);
    });

    testWidgets('xoá dòng cuối: về trạng thái giỏ trống', (tester) async {
      await open(tester, '/cart', setup: (h) => h.cart.cart = cartOf([line('a')]));
      await tester.tap(find.byKey(const Key('cart_remove_a')));
      await tester.pumpAndSettle();
      expect(find.text('Giỏ hàng của bạn đang trống.'), findsOneWidget);
    });

    testWidgets('dòng không đặt được: lý do, cảnh báo, chặn Đặt hàng; xoá đi thì mở lại', (tester) async {
      await open(tester, '/cart', setup: (h) => h.cart.cart = cartOf([
            line('a'),
            line('b', packagingId: 'k', available: false, reason: 'NOT_SELLABLE'),
          ]));

      expect(find.byKey(const Key('cart_unavailable_banner')), findsOneWidget);
      expect(find.text('Sản phẩm ngừng bán'), findsOneWidget);
      expect(tester.widget<IconButton>(inLine('b', const Key('qty_plus'))).onPressed, isNull);
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('cart_checkout'))).onPressed, isNull);
      // Dòng không bán được không có giá, không tính vào tạm tính.
      expect(tester.widget<Text>(find.byKey(const Key('cart_subtotal'))).data, '780.000 đ');

      await tester.tap(find.byKey(const Key('cart_remove_b')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('cart_unavailable_banner')), findsNothing);
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('cart_checkout'))).onPressed, isNotNull);
    });

    testWidgets('dòng cửa hàng không đủ hàng: ghi chú của server, cảnh báo, chặn Đặt hàng; xoá đi thì mở lại', (tester) async {
      await open(tester, '/cart', setup: (h) => h.cart.cart = cartOf([
            line('a', stockStatus: 'ENOUGH'),
            line('b', packagingId: 'k', stockStatus: 'NOT_ENOUGH', stockNote: 'Cửa hàng chỉ còn đủ 2 Bao 25 kg.'),
          ]));

      expect(find.byKey(const Key('cart_stock_banner')), findsOneWidget);
      expect(find.byKey(const Key('cart_unavailable_banner')), findsNothing);
      expect(find.byKey(const Key('cart_stock_a')), findsNothing);
      expect(find.text('Cửa hàng chỉ còn đủ 2 Bao 25 kg.'), findsOneWidget);
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('cart_checkout'))).onPressed, isNull);

      await tester.tap(find.byKey(const Key('cart_remove_b')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('cart_stock_banner')), findsNothing);
      expect(tester.widget<ElevatedButton>(find.byKey(const Key('cart_checkout'))).onPressed, isNotNull);
    });

    testWidgets('dòng đã bị xoá ở máy khác (404): báo lỗi và đồng bộ lại', (tester) async {
      final h = await open(tester, '/cart', setup: (h) => h.cart.cart = cartOf([
            line('a'),
            line('b', packagingId: 'k'),
          ]));
      h.cart.cart = cartOf([line('a')]);

      await tester.tap(inLine('b', const Key('qty_plus')));
      await tester.pumpAndSettle();

      expect(find.textContaining('không còn trong giỏ'), findsOneWidget);
      expect(lineTile('b'), findsNothing);
    });

    testWidgets('lỗi mạng khi đổi số lượng: báo lỗi, số lượng giữ nguyên', (tester) async {
      final h = await open(tester, '/cart', setup: (h) => h.cart.cart = cartOf([line('a', quantity: 2)]));
      h.cart.writeError = _net;

      await tester.tap(inLine('a', const Key('qty_plus')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Không kết nối được máy chủ'), findsOneWidget);
      expect(_qty(tester, lineTile('a')), 2);
    });

    testWidgets('xoá tất cả: hỏi xác nhận; Huỷ thì giữ, đồng ý thì xoá', (tester) async {
      final h = await open(tester, '/cart', setup: (h) => h.cart.cart = cartOf([line('a'), line('b', packagingId: 'k')]));

      await tester.tap(find.byKey(const Key('cart_clear')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Huỷ'));
      await tester.pumpAndSettle();
      expect(h.cart.calls.contains('clear'), isFalse);
      expect(lineTile('a'), findsOneWidget);

      await tester.tap(find.byKey(const Key('cart_clear')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cart_clear_confirm')));
      await tester.pumpAndSettle();

      expect(h.cart.calls, contains('clear'));
      expect(find.text('Giỏ hàng của bạn đang trống.'), findsOneWidget);
      expect(find.text('Đã xoá toàn bộ giỏ hàng.'), findsOneWidget);
    });

    testWidgets('lỗi tải giỏ: Thử lại', (tester) async {
      final h = await open(tester, '/cart', setup: (h) => h.cart.getError = _net);
      expect(find.textContaining('Không kết nối được máy chủ'), findsOneWidget);

      h.cart.getError = null;
      h.cart.cart = cartOf([line('a')]);
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(lineTile('a'), findsOneWidget);
    });

    testWidgets('Đặt hàng mở màn xác nhận đơn', (tester) async {
      await open(tester, '/cart', setup: (h) => h.cart.cart = cartOf([line('a')]));
      await tester.tap(find.byKey(const Key('cart_checkout')));
      await tester.pumpAndSettle();
      expect(find.text('Xác nhận đặt hàng'), findsOneWidget);
    });
  });

  testWidgets('luồng đầy đủ: danh sách → chi tiết → thêm 2 lần (cộng dồn) → giỏ', (tester) async {
    final h = await open(tester, '/products', setup: (h) {
      h.catalog.all = [product('p1', name: 'Lúa giống ST25')];
      h.catalog.details['p1'] = ProductDetail.fromJson(detailJson());
    });

    await tester.tap(find.byKey(const Key('product_p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pack_bao')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('add_to_cart')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('qty_plus')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('add_to_cart')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('cart_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('cart_select_all')));
    await tester.pumpAndSettle();
    expect(h.cart.cart.lines.single.quantity, 3);
    expect(find.text('Bao 25 kg · 780.000 đ'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('cart_subtotal'))).data, '2.340.000 đ');
  });

  group('Mua ngay', () {
    void seedBuyNow(AppHarness h, {List<CartLine> cart = const []}) {
      h.catalog.details['p1'] = ProductDetail.fromJson(detailJson());
      h.catalog.all = [product('p1', categoryId: 'c1')];
      h.cart.prices['p2|chai'] = 120000;
      h.cart.cart = cartOf(cart);
      h.profile.addresses = [makeAddress('home', isDefault: true, name: 'Trần Văn Hải', line: 'Ấp 3')];
    }

    final other = line('x', productId: 'p2', packagingId: 'chai', name: 'Thuốc B', packaging: 'Chai 1 L');

    Future<void> tapBuyNow(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('pack_bao')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('qty_plus')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('buy_now')));
      await tester.pumpAndSettle();
    }

    List<String> cartKeys(AppHarness h) =>
        [for (final l in h.cart.cart.lines) '${l.storeProductId}:${l.productPackagingId}:${l.quantity}'];

    testWidgets('giỏ trống: không hỏi, mở thẳng màn xác nhận với đúng sản phẩm + số lượng', (tester) async {
      final h = await open(tester, '/products/p1', setup: seedBuyNow);
      await tapBuyNow(tester);

      expect(find.byType(AlertDialog), findsNothing);
      expect(h.cart.calls, contains('add:p1:bao:2'));
      expect(find.text('Xác nhận đặt hàng'), findsOneWidget);
      expect(find.byKey(const Key('buy_now_note')), findsOneWidget);
      expect(find.text('Bao 25 kg × 2'), findsOneWidget);

      // Quay lại mà không đặt: giỏ trở về như trước (trống).
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(h.cart.cart.isEmpty, isTrue);
    });

    testWidgets('giỏ có món khác, "Chỉ mua sản phẩm này": đơn chỉ có món này, quay lại thì giỏ cũ còn nguyên',
        (tester) async {
      final h = await open(tester, '/products/p1', setup: (h) => seedBuyNow(h, cart: [other]));
      await tapBuyNow(tester);

      expect(find.textContaining('đang có 1 sản phẩm khác'), findsOneWidget);
      await tester.tap(find.byKey(const Key('buy_now_only_this')));
      await tester.pumpAndSettle();

      expect(cartKeys(h), ['p1:bao:2']);
      expect(find.text('Thuốc B'), findsNothing);
      expect(find.byKey(const Key('buy_now_note')), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(cartKeys(h), ['p2:chai:1']);
    });

    testWidgets('"Chỉ mua sản phẩm này" rồi đặt hàng: đơn tạo từ giỏ chỉ có món này, món cũ trả lại giỏ',
        (tester) async {
      final h = await open(tester, '/products/p1', setup: (h) => seedBuyNow(h, cart: [other]));
      await tapBuyNow(tester);
      await tester.tap(find.byKey(const Key('buy_now_only_this')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('order_agree')));
      await tester.tap(find.byKey(const Key('order_agree')));
      await tester.pump();
      expect(cartKeys(h), ['p1:bao:2']);
      await tester.tap(find.byKey(const Key('checkout_submit')));
      await tester.pumpAndSettle();

      expect(h.orders.calls, contains('checkout'));
      expect(cartKeys(h), ['p2:chai:1']);
    });

    testWidgets('"Mua cùng cả giỏ": thêm vào giỏ và đặt cả giỏ', (tester) async {
      final h = await open(tester, '/products/p1', setup: (h) => seedBuyNow(h, cart: [other]));
      await tapBuyNow(tester);
      await tester.tap(find.byKey(const Key('buy_now_with_cart')));
      await tester.pumpAndSettle();

      expect(cartKeys(h), ['p2:chai:1', 'p1:bao:2']);
      expect(find.byKey(const Key('buy_now_note')), findsNothing);
      expect(find.text('Thuốc B'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(cartKeys(h), ['p2:chai:1', 'p1:bao:2']);
    });

    testWidgets('huỷ hộp thoại: không đổi giỏ, ở lại trang sản phẩm', (tester) async {
      final h = await open(tester, '/products/p1', setup: (h) => seedBuyNow(h, cart: [other]));
      await tapBuyNow(tester);
      await tester.tap(find.byKey(const Key('buy_now_cancel')));
      await tester.pumpAndSettle();

      expect(cartKeys(h), ['p2:chai:1']);
      expect(find.text('Chi tiết sản phẩm'), findsOneWidget);
    });

    testWidgets('sản phẩm bị từ chối: báo lỗi, giỏ cũ được trả lại, không mở màn xác nhận', (tester) async {
      final h = await open(tester, '/products/p1', setup: (h) {
        seedBuyNow(h, cart: [other]);
        h.cart.addErrors['bao'] = const ApiException(
            kind: ApiErrorKind.businessRule,
            statusCode: 422,
            message: 'Sản phẩm hoặc quy cách này hiện không thể đặt mua.');
      });
      await tapBuyNow(tester);
      await tester.tap(find.byKey(const Key('buy_now_only_this')));
      await tester.pumpAndSettle();

      expect(find.text('Sản phẩm hoặc quy cách này hiện không thể đặt mua.'), findsOneWidget);
      expect(cartKeys(h), ['p2:chai:1']);
      expect(find.text('Xác nhận đặt hàng'), findsNothing);
    });
  });
}
