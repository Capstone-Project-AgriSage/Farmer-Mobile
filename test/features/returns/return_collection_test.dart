import 'package:farmer_mobile/core/network/dio_client.dart';
import 'package:farmer_mobile/features/returns/data/return_models.dart';
import 'package:farmer_mobile/features/returns/data/return_repository.dart';
import 'package:farmer_mobile/features/returns/screens/return_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_harness.dart';
import '../../helpers/auth_fakes.dart';
import '../../helpers/order_fakes.dart';
import '../../helpers/profile_fakes.dart';
import '../../helpers/return_fakes.dart';

// FLOW_4 §6: the Farmer chooses how the goods reach the store (the store collects them at one of the Farmer's
// addresses, or the Farmer brings them) and follows each attempt to collect them.
Future<AppHarness> open(WidgetTester tester, String route,
    {void Function(AppHarness)? setup}) async {
  final h = AppHarness()..signIn();
  h.orders.orders['o1'] = orderOf(id: 'o1', status: 'COMPLETED');
  h.returns.returnables['o1'] = returnableOf();
  h.profile.addresses = [
    makeAddress('home', isDefault: true, name: 'Nhà', line: 'Số 1'),
    makeAddress('farm', name: 'Rẫy', line: 'Ấp 7'),
  ];
  setup?.call(h);
  await h.pump(tester, initial: route);
  await tester.pumpAndSettle();
  return h;
}

Future<void> pickOne(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('ret_plus_oi1')));
  await tester.pump();
  await tester.ensureVisible(find.byKey(const Key('ret_reason_oi1')));
  await tester.tap(find.byKey(const Key('ret_reason_oi1')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Sản phẩm bị hư hỏng').last);
  await tester.pumpAndSettle();
}

Future<void> submit(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('ret_evidence_gallery')));
  await tester.tap(find.byKey(const Key('ret_evidence_gallery')));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const Key('ret_submit')));
  await tester.tap(find.byKey(const Key('ret_submit')));
  await tester.pumpAndSettle();
}

String textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

ReturnDetail withCollection(String status, Map<String, dynamic> collection) =>
    ReturnDetail.fromJson(
        returnJson('r1', status: status, collection: collection));

void main() {
  group('Chọn cách trả hàng khi gửi yêu cầu', () {
    testWidgets('mặc định nhờ cửa hàng đến lấy tại địa chỉ mặc định',
        (tester) async {
      final h = await open(tester, '/orders/o1/return');
      await pickOne(tester);
      await tester.ensureVisible(find.byKey(const Key('ret_pickup_address')));
      expect(find.textContaining('Nhà · Số 1'), findsOneWidget);
      await submit(tester);

      final c = h.returns.lastCreate!;
      expect(c.collectionMethod, 'STAFF_PICKUP');
      expect(c.pickupAddressId, 'home');
    });

    testWidgets('chọn địa chỉ khác thì gửi địa chỉ đó', (tester) async {
      final h = await open(tester, '/orders/o1/return');
      await pickOne(tester);
      await tester.ensureVisible(find.byKey(const Key('ret_pickup_address')));
      await tester.tap(find.byKey(const Key('ret_pickup_address')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Rẫy · Ấp 7').last);
      await tester.pumpAndSettle();
      await submit(tester);
      expect(h.returns.lastCreate!.pickupAddressId, 'farm');
    });

    testWidgets('khách chỉ được yêu cầu nhân viên đến lấy', (tester) async {
      final h = await open(tester, '/orders/o1/return');
      await pickOne(tester);
      expect(find.byKey(const Key('ret_method_drop_off')), findsNothing);
      await submit(tester);

      final c = h.returns.lastCreate!;
      expect(c.collectionMethod, 'STAFF_PICKUP');
      expect(c.pickupAddressId, isNotNull);
    });

    testWidgets(
        'chưa có địa chỉ: nhắc thêm địa chỉ, không có đường bỏ qua bằng tự mang đến',
        (tester) async {
      final h = await open(tester, '/orders/o1/return',
          setup: (h) => h.profile.addresses = []);
      await pickOne(tester);
      await tester.ensureVisible(find.byKey(const Key('ret_no_address')));
      expect(find.byKey(const Key('ret_add_address')), findsOneWidget);
      await submit(tester);
      expect(h.returns.lastCreate, isNull);
      expect(find.textContaining('thêm địa chỉ để cửa hàng đến lấy hàng'),
          findsWidgets);

      expect(find.byKey(const Key('ret_method_drop_off')), findsNothing);
      expect(h.returns.lastCreate, isNull);
    });
  });

  group('Mục lấy hàng trong chi tiết', () {
    testWidgets(
        'đã phân công: ai đến, giờ hẹn, số điện thoại, nơi lấy; gợi ý không bảo mang hàng đến',
        (tester) async {
      await open(tester, '/returns/r1', setup: (h) {
        h.returns.details['r1'] = withCollection(
            'APPROVED',
            pickupCollectionJson(pickups: [
              pickupAttemptJson('ASSIGNED',
                  scheduledAt: '2026-10-13T02:00:00Z'),
            ]));
      });
      expect(find.byType(ReturnPickupView), findsOneWidget);
      expect(textOf(tester, 'return_pickup_text'),
          startsWith('Nhân viên Tài xế A sẽ đến lấy hàng lúc'));
      expect(textOf(tester, 'return_pickup_phone'),
          'Số điện thoại nhân viên: 0909000111');
      expect(textOf(tester, 'return_pickup_address'),
          'Nguyễn Văn Hùng · 0918234567\nẤp 1, Cần Thơ');
      expect(
          find.textContaining(
              'Nhân viên cửa hàng sẽ đến lấy hàng tại địa chỉ bạn chọn'),
          findsOneWidget);
      expect(find.textContaining('mang hàng trả về cửa hàng'), findsNothing);
    });

    testWidgets(
        'lần trước không lấy được: hiện lý do, cửa hàng hẹn lại; lượt cũ nằm trong "Các lần trước"',
        (tester) async {
      await open(tester, '/returns/r1', setup: (h) {
        h.returns.details['r1'] = withCollection(
            'APPROVED',
            pickupCollectionJson(pickups: [
              pickupAttemptJson('FAILED',
                  id: 'p2', name: 'Tài xế B', failureReason: 'Khách vắng nhà'),
              pickupAttemptJson('CANCELLED',
                  id: 'p1', cancelReason: 'Đổi nhân viên đi lấy hàng.'),
            ]));
      });
      expect(textOf(tester, 'return_pickup_text'),
          'Lần lấy hàng chưa thành công: Khách vắng nhà. Cửa hàng sẽ hẹn lại với bạn.');
      expect(find.text('Các lần trước'), findsOneWidget);
      expect(find.text('• Tài xế A: đã huỷ (Đổi nhân viên đi lấy hàng.)'),
          findsOneWidget);
      expect(find.byKey(const Key('return_pickup_phone')), findsNothing);
    });

    testWidgets('đã lấy hàng: báo đang mang về cửa hàng', (tester) async {
      await open(tester, '/returns/r1', setup: (h) {
        h.returns.details['r1'] = withCollection('APPROVED',
            pickupCollectionJson(pickups: [pickupAttemptJson('PICKED_UP')]));
      });
      expect(textOf(tester, 'return_pickup_text'), contains('đã lấy hàng'));
      expect(textOf(tester, 'return_pickup_text'),
          endsWith('và đang mang về cửa hàng.'));
    });

    testWidgets('chờ duyệt, chưa có lượt nào: cửa hàng sẽ đến sau khi đồng ý',
        (tester) async {
      await open(tester, '/returns/r1', setup: (h) {
        h.returns.details['r1'] =
            withCollection('REQUESTED', pickupCollectionJson());
      });
      expect(textOf(tester, 'return_pickup_text'),
          'Sau khi cửa hàng đồng ý, nhân viên cửa hàng sẽ đến lấy hàng tại địa chỉ này.');
    });

    testWidgets(
        'tự mang đến (hoặc bản API cũ không có collection): không có mục lấy hàng',
        (tester) async {
      await open(tester, '/returns/r1', setup: (h) {
        h.returns.details['r1'] = withCollection(
            'APPROVED', pickupCollectionJson(staffPickup: false));
      });
      expect(find.byType(ReturnPickupView), findsNothing);
      expect(find.textContaining('mang hàng trả về cửa hàng'), findsOneWidget);
    });
  });

  group('Repository', () {
    late FakeAdapter adapter;
    late ReturnRepository repo;

    void use(FakeHandler h) {
      adapter = FakeAdapter(h);
      repo = ReturnRepository(createApiDio(
        baseUrl: 'http://test',
        storage: MemoryTokenStorage(),
        onSessionExpired: () async {},
        adapter: adapter,
      ));
    }

    const line = ReturnLineRequest(
        orderItemId: 'oi1',
        baseQuantity: 25,
        reasonCode: 'OTHER',
        deliveryItemLotAllocationId: 'al0');

    test('cửa hàng đến lấy: gửi collectionMethod và pickupAddressId', () async {
      use((o) => jsonBody(201, returnJson('r1')));
      await repo.create(
          orderId: 'o1',
          lines: const [line],
          collectionMethod: 'STAFF_PICKUP',
          pickupAddressId: 'home');
      final body = adapter.requests.single.data as Map;
      expect(body['collectionMethod'], 'STAFF_PICKUP');
      expect(body['pickupAddressId'], 'home');
    });

    test('mặc định yêu cầu cửa hàng đến lấy và gửi địa chỉ', () async {
      use((o) => jsonBody(201, returnJson('r1')));
      await repo.create(
          orderId: 'o1', lines: const [line], pickupAddressId: 'home');
      final body = adapter.requests.single.data as Map;
      expect(body['collectionMethod'], 'STAFF_PICKUP');
      expect(body['pickupAddressId'], 'home');
    });

    test('địa chỉ không còn trong sổ (422) → nhắc chọn lại', () async {
      use((o) => jsonBody(422, {
            'status': 422,
            'detail': "addressId must be one of the customer's saved addresses."
          }));
      expect(
        repo.create(
            orderId: 'o1',
            lines: const [line],
            collectionMethod: 'STAFF_PICKUP',
            pickupAddressId: 'x'),
        throwsA(predicate((e) => e
            .toString()
            .contains('Địa chỉ lấy hàng không còn trong sổ địa chỉ'))),
      );
    });

    test(
        'đọc collection: cách nhận, địa chỉ, người đang được giao, các lượt mới nhất trước',
        () {
      final d = withCollection(
          'APPROVED',
          pickupCollectionJson(pickups: [
            pickupAttemptJson('ASSIGNED', id: 'p2', name: 'Tài xế B'),
            pickupAttemptJson('FAILED', id: 'p1', failureReason: 'Vắng nhà'),
          ]));
      expect(d.collection.isStaffPickup, isTrue);
      expect(d.collection.staffName, 'Tài xế B');
      expect(d.collection.latest!.id, 'p2');
      expect(d.collection.pickups.last.failureReason, 'Vắng nhà');
      expect(ReturnDetail.fromJson(returnJson('r2')).collection.isStaffPickup,
          isFalse);
    });
  });
}
