import 'dart:math';

import 'package:farmer_mobile/core/network/api_exception.dart';
import 'package:farmer_mobile/core/network/dio_client.dart';
import 'package:farmer_mobile/features/exchanges/data/exchange_models.dart';
import 'package:farmer_mobile/features/exchanges/data/exchange_repository.dart';
import 'package:farmer_mobile/features/products/data/catalog_models.dart';
import 'package:farmer_mobile/features/returns/data/return_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/auth_fakes.dart';
import '../../helpers/exchange_fakes.dart';
import '../../helpers/return_fakes.dart';

const _bottle = Packaging(
  id: 'chai',
  unitName: 'Chai',
  packagingName: 'Chai 500 ml',
  conversionToBase: 1,
  isBaseUnit: true,
  price: 450000,
);

void main() {
  late FakeAdapter adapter;
  late ExchangeRepository repo;

  void use(FakeHandler h) {
    adapter = FakeAdapter(h);
    repo = ExchangeRepository(createApiDio(
      baseUrl: 'http://test',
      storage: MemoryTokenStorage(),
      onSessionExpired: () async {},
      adapter: adapter,
    ));
  }

  Matcher failsWith(String part) => throwsA(
      isA<ApiException>().having((e) => e.message, 'message', contains(part)));

  Future<ExchangeDetail> create() => repo.create(
        orderId: 'o1',
        requestKey: 'k1',
        reason: '  Cần thuốc trị nấm ',
        lines: const [
          ReturnLineRequest(
              orderItemId: 'oi1',
              baseQuantity: 25,
              reasonCode: 'OTHER',
              deliveryItemLotAllocationId: 'al0'),
        ],
        replacements: const [
          ReplacementChoice(
              storeProductId: 'p2', productName: 'Thuốc trừ nấm', packaging: _bottle, quantity: 2),
        ],
      );

  group('hàng có thể đổi', () {
    test('đọc từ /exchangeable, cùng dạng với hàng có thể trả', () async {
      use((o) => jsonBody(200, returnableJson()));
      final r = await repo.exchangeable('o1');
      expect(adapter.requests.single.path, '/api/me/orders/o1/exchangeable');
      expect(r.returnable.available.single.maxUnits, 2);
      expect(r.blockedReason, isNull);
    });

    test('đơn đã đổi thành công: đọc lý do chặn của backend', () async {
      use((o) => jsonBody(200, {
            ...returnableJson(),
            'exchangeBlockedReason':
                'Đơn hàng này đã đổi hàng thành công. Không thể tiếp tục đổi từ đơn gốc.',
          }));
      final r = await repo.exchangeable('o1');
      expect(r.blockedReason, contains('đã đổi hàng thành công'));
    });

    test('lý do chặn rỗng coi như không chặn', () async {
      use((o) => jsonBody(200, {...returnableJson(), 'exchangeBlockedReason': '  '}));
      expect((await repo.exchangeable('o1')).blockedReason, isNull);
    });

    test('tạo bị chặn: hiện nguyên câu tiếng Việt của backend', () async {
      use((o) => jsonBody(422, {
            'status': 422,
            'detail': 'Đơn hàng này đã đổi hàng thành công. Không thể tiếp tục đổi từ đơn gốc.'
          }));
      expect(create(), failsWith('đã đổi hàng thành công'));
    });

    test('đơn chưa hoàn tất (422) → nói rõ chỉ đổi đơn đã hoàn tất', () async {
      use((o) => jsonBody(
          422, {'status': 422, 'detail': 'Only a completed order is eligible for exchange.'}));
      expect(repo.exchangeable('o1'), failsWith('đơn đã hoàn tất'));
    });

    test('404 → không tìm thấy đơn', () async {
      use((o) => jsonBody(404, {'status': 404}));
      expect(repo.exchangeable('x'), failsWith('Không tìm thấy đơn hàng'));
    });
  });

  group('gửi yêu cầu', () {
    test('body: khoá, lý do đã trim, dòng hàng đổi theo lô, hàng nhận theo quy cách', () async {
      use((o) => jsonBody(201, exchangeJson('e1')));
      final d = await create();
      final req = adapter.requests.single;
      expect(req.method, 'POST');
      expect(req.path, '/api/me/exchanges');
      expect(req.data, {
        'orderId': 'o1',
        'requestKey': 'k1',
        'reason': 'Cần thuốc trị nấm',
        'items': [
          {
            'orderItemId': 'oi1',
            'returnedBaseQuantity': 25,
            'reasonCode': 'OTHER',
            'deliveryItemLotAllocationId': 'al0',
          }
        ],
        'replacements': [
          {'storeProductId': 'p2', 'productPackagingId': 'chai', 'quantity': 2}
        ],
      });
      expect(d.id, 'e1');
    });

    final cases = <String, (int, String, String)>{
      'vượt số lượng': (422, 'Returned quantity exceeds the returnable quantity.', 'vượt quá'),
      'không đủ hàng thay thế': (422, 'Not enough sellable replacement stock.', 'không còn đủ hàng thay thế'),
      'sản phẩm không bán': (422, '1 line(s) cannot be ordered; nothing was saved.', 'hiện không bán'),
      'đơn chưa hoàn tất': (422, 'Only a completed order is eligible for exchange.', 'đơn đã hoàn tất'),
      'khoá đã dùng cho nội dung khác': (409, 'This request key has already been used for a different exchange.', 'nội dung khác'),
      'dữ liệu sai': (400, 'One or more validation errors occurred.', 'chưa hợp lệ'),
    };
    cases.forEach((name, c) {
      test('lỗi $name → thông báo tiếng Việt', () async {
        use((o) => jsonBody(c.$1, {'status': c.$1, 'detail': c.$2}));
        expect(create(), failsWith(c.$3));
      });
    });
  });

  group('danh sách, chi tiết, huỷ', () {
    test('danh sách có phân trang', () async {
      use((o) => jsonBody(200, {
            'items': [
              {
                'id': 'e1',
                'orderId': 'o1',
                'orderNumber': 'DH-1',
                'returnNumber': 'TH-1',
                'customerName': 'Nông dân',
                'status': 'READY_TO_COMPLETE',
                'replacementAmount': 900000,
                'difference': 120000,
                'createdAt': '2026-12-01T02:00:00Z',
              }
            ],
            'page': 1,
            'pageSize': 20,
            'totalCount': 45,
            'totalPages': 3,
            'summary': {'receivedAmount': 0, 'refundedAmount': 0, 'netReceivedAmount': 0},
          }));
      final r = await repo.list();
      expect(adapter.requests.single.path, '/api/me/exchanges');
      expect(adapter.requests.single.queryParameters, {'page': 1, 'pageSize': 20});
      expect(r.items.single.difference, 120000);
      expect(r.items.single.returnNumber, 'TH-1');
      expect(r.hasMore, isTrue);
    });

    test('chi tiết: hàng đổi lại, hàng nhận, tên theo đơn gốc, nhật ký', () async {
      use((o) => jsonBody(
          200,
          exchangeJson('e1',
              status: 'COMPLETED', difference: -50000, condition: 'RESELLABLE', replacementOrderId: 'o9')));
      final d = await repo.get('e1');
      expect(adapter.requests.single.path, '/api/me/exchanges/e1');
      expect(d.status, 'COMPLETED');
      expect(d.difference, -50000);
      expect(d.replacementOrderNumber, 'DH-o9');
      expect(d.returnDetail.returnNumber, 'TH-e1');
      expect(d.returnDetail.items.single.inspected, isTrue);
      expect(d.originalItems['oi1']?.packagingName, 'Bao 25 kg');
      expect(d.replacements.single.lineTotal, 900000);
      expect(d.last('EXCHANGE_APPROVE')!.occurredAt.isAtSameMomentAs(DateTime.utc(2026, 12, 1, 3)),
          isTrue);
      expect(d.canCancel, isFalse);
    });

    test('chi tiết chưa kiểm tra: chênh lệch null', () async {
      use((o) => jsonBody(200, exchangeJson('e1')));
      final d = await repo.get('e1');
      expect(d.difference, isNull);
      expect(d.canCancel, isTrue);
    });

    test('chi tiết 404', () async {
      use((o) => jsonBody(404, {'status': 404}));
      expect(repo.get('x'), failsWith('Không tìm thấy yêu cầu đổi hàng'));
    });

    test('huỷ: gửi lý do đã trim', () async {
      use((o) => jsonBody(200, exchangeJson('e1', status: 'CANCELLED')));
      final d = await repo.cancel('e1', '  Đổi ý ');
      expect(adapter.requests.single.path, '/api/me/exchanges/e1/cancel');
      expect(adapter.requests.single.data, {'reason': 'Đổi ý'});
      expect(d.status, 'CANCELLED');
    });

    test('huỷ khi cửa hàng đã duyệt (422) → thông báo', () async {
      use((o) => jsonBody(422, {
            'status': 422,
            'detail': 'Only a requested exchange may be cancelled by its customer.'
          }));
      expect(repo.cancel('e1', 'x'), failsWith('đã xử lý yêu cầu'));
    });
  });

  group('nhãn và tiện ích', () {
    test('mọi trạng thái và hành động nhật ký đều có nhãn tiếng Việt', () {
      for (final s in [
        'REQUESTED', 'APPROVED', 'RECEIVED', 'READY_TO_COMPLETE', 'COMPLETED', 'REJECTED', 'CANCELLED'
      ]) {
        expect(ExchangeStatus.label(s), isNot(s), reason: s);
        expect(ExchangeStatus.hint(s), isNotEmpty, reason: s);
      }
      for (final a in [
        'EXCHANGE_REQUESTED', 'EXCHANGE_APPROVE', 'EXCHANGE_REJECT', 'EXCHANGE_CANCEL',
        'EXCHANGE_RECEIVE', 'EXCHANGE_INSPECT', 'EXCHANGE_COMPLETE_INSPECTION', 'EXCHANGE_COMPLETE'
      ]) {
        expect(exchangeHistoryLabel(a), isNot('Cập nhật yêu cầu'), reason: a);
      }
    });

    test('chỉ huỷ được khi REQUESTED', () {
      expect(ExchangeStatus.canCancel('REQUESTED'), isTrue);
      for (final s in ['APPROVED', 'RECEIVED', 'READY_TO_COMPLETE', 'COMPLETED', 'REJECTED', 'CANCELLED']) {
        expect(ExchangeStatus.canCancel(s), isFalse, reason: s);
      }
    });

    test('chênh lệch: dương trả thêm, âm được hoàn, 0 ngang giá', () {
      expect(differenceText(10), 'Bạn trả thêm');
      expect(differenceText(-10), 'Cửa hàng hoàn lại cho bạn');
      expect(differenceText(0), 'Đổi ngang giá');
      expect(differenceText(40000, onCredit: true), 'Hàng mới đắt hơn');
      expect(differenceText(-60000, onCredit: true), 'Hàng mới rẻ hơn');
      expect(differenceText(0, onCredit: true), 'Đổi ngang giá');
    });

    test('requestKey là UUID v4 và mỗi lần một khác', () {
      final uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
      final keys = {for (var i = 0; i < 50; i++) newRequestKey()};
      expect(keys.length, 50);
      for (final k in keys) {
        expect(uuid.hasMatch(k), isTrue, reason: k);
      }
      expect(newRequestKey(Random(1)), newRequestKey(Random(1)));
    });
  });
}
