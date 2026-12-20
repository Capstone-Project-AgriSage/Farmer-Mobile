// Chụp ảnh các màn đổi hàng bằng font thật (cần mạng để tải font Google).
//
//   SCREENSHOTS=1 FLUTTER_ROOT=/d/Develop/flutter flutter test --update-goldens test/visual/exchanges_screenshots_test.dart
//
// Ảnh ra ở test/visual/shots/ (xem xong thì xoá thư mục). Test cũng thất bại nếu
// có lỗi tràn layout với font thật ở cả khung 390px và 320px.
import 'dart:io';

import 'package:farmer_mobile/features/ai_doctor/data/diagnosis_repository.dart';
import 'package:farmer_mobile/features/exchanges/data/exchange_models.dart';
import 'package:farmer_mobile/features/products/data/catalog_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_harness.dart';
import '../helpers/catalog_fakes.dart';
import '../helpers/exchange_fakes.dart';
import '../helpers/order_fakes.dart';
import '../helpers/profile_fakes.dart';
import '../helpers/return_fakes.dart';
import 'auth_screenshots_test.dart' show shoot, useRealFonts;

final _on = Platform.environment['SCREENSHOTS'] == '1';

void main() {
  for (final width in [390.0, 320.0]) {
    final tag = width.toInt();

    Future<AppHarness> open(WidgetTester tester, String route,
        {void Function(AppHarness)? setup}) async {
      await useRealFonts(tester);
      final h = AppHarness()..signIn();
      h.orders.orders['o1'] = orderOf(id: 'o1', status: 'COMPLETED');
      h.exchanges.exchangeables['o1'] = returnableOf();
      h.catalog.all = [
        product('p2', name: 'Thuốc trừ nấm Anvil 5SC (chai 500 ml)', fromPrice: 450000),
        product('p3', name: 'Phân bón lá Đầu Trâu 501', fromPrice: 120000),
        product('p4', name: 'Phân NPK 20-20-15 Bình Điền', fromPrice: 780000),
      ];
      h.catalog.details['p2'] = ProductDetail.fromJson(detailJson(
        id: 'p2',
        name: 'Thuốc trừ nấm Anvil 5SC (chai 500 ml)',
        packagings: [
          {
            'id': 'chai',
            'unitName': 'Chai',
            'packagingName': 'Chai 500 ml',
            'conversionToBase': 1,
            'isBaseUnit': true,
            'price': 450000.0,
          },
          {
            'id': 'thung',
            'unitName': 'Thùng',
            'packagingName': 'Thùng 20 chai',
            'conversionToBase': 20,
            'isBaseUnit': false,
            'price': 8500000.0,
          },
        ],
      ));
      h.exchanges.list0 = [
        exchangeSummaryOf('a'),
        exchangeSummaryOf('b', status: 'READY_TO_COMPLETE', difference: 120000),
        exchangeSummaryOf('c', status: 'COMPLETED', difference: -50000, replacementAmount: 430000),
        exchangeSummaryOf('d', status: 'REJECTED'),
      ];
      h.exchanges.details['a'] = exchangeOf('a');
      final completed = exchangeJson('c',
          replacementAmount: 430000,
          status: 'COMPLETED',
          difference: -50000,
          debt: 300000,
          condition: 'RESELLABLE',
          replacementOrderId: 'o9');
      // 780,000 returned - 300,000 principal reduction - 430,000 replacement = 50,000 refund.
      final replacement = (completed['replacements'] as List).single as Map<String, dynamic>;
      replacement['unitPrice'] = 215000;
      replacement['lineTotal'] = 430000;
      h.exchanges.details['c'] = ExchangeDetail.fromJson(completed);
      final sample = File('assets/images/crops/rice.png').absolute;
      h.photos.next = PickedPhoto(path: sample.path, name: 'rice-sample.png', sizeBytes: sample.lengthSync());
      h.exchanges.details['d'] = exchangeOf('d', status: 'REJECTED');
      setup?.call(h);
      await h.pump(tester, initial: route);
      await tester.runAsync(() => precacheImage(FileImage(sample), tester.element(find.byType(MaterialApp))));
      tester.view.physicalSize = Size(width * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      await tester.pumpAndSettle();
      return h;
    }

    group('ảnh đổi hàng $tag px', skip: !_on ? 'đặt SCREENSHOTS=1' : false, () {
      testWidgets('chi tiết đơn: mục đổi hàng', (tester) async {
        await open(tester, '/orders/o1');
        await tester.scrollUntilVisible(find.byKey(const Key('order_exchange')), 300,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        await shoot(tester, '${tag}_exc_order_section');
      });

      testWidgets('tạo yêu cầu: trống → hộp chọn → đã chọn đủ', (tester) async {
        await open(tester, '/orders/o1/exchange', setup: (h) {
          h.profile.addresses = [makeAddress('home', isDefault: true, name: 'Nhà', line: 'Số 1')];
        });
        await shoot(tester, '${tag}_exc_request_empty');

        await tester.tap(find.byKey(const Key('exc_oi1_plus')));
        await tester.pump();
        await tester.scrollUntilVisible(find.byKey(const Key('exc_add_replacement')), 200,
            scrollable: find.byType(Scrollable).first);
        await tester.tap(find.byKey(const Key('exc_add_replacement')));
        await tester.pumpAndSettle();
        await shoot(tester, '${tag}_exc_picker_list');

        await tester.tap(find.byKey(const Key('exc_product_p2')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('exc_pick_plus')));
        await tester.pump();
        await shoot(tester, '${tag}_exc_picker_packaging');

        await tester.tap(find.byKey(const Key('exc_pick_add')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.byKey(const Key('exc_reason')), 200,
            scrollable: find.byType(Scrollable).first);
        final gallery = find.byKey(const Key('ret_evidence_gallery'));
        await Scrollable.ensureVisible(tester.element(gallery), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(gallery);
        await tester.pumpAndSettle();
        expect(find.text('Bỏ ảnh'), findsOneWidget);
        expect(find.textContaining('Bạn chưa có địa chỉ'), findsNothing);
        await tester.enterText(find.byKey(const Key('exc_reason')), 'Lúa bị nấm, cần đổi sang thuốc trừ nấm');
        await tester.pumpAndSettle();
        await shoot(tester, '${tag}_exc_request_filled');
      });

      testWidgets('danh sách', (tester) async {
        await open(tester, '/exchanges');
        await shoot(tester, '${tag}_exc_list');
      });

      for (final id in ['a', 'c', 'd']) {
        testWidgets('chi tiết $id', (tester) async {
          await open(tester, '/exchanges/$id');
          await shoot(tester, '${tag}_exc_detail_$id');
          await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
          await tester.pumpAndSettle();
          await shoot(tester, '${tag}_exc_detail_${id}_bottom');
        });
      }
    });
  }
}
