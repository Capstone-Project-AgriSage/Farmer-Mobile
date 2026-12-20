// Uses the product created by the Management/POS real-API test on a disposable server.
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:farmer_mobile/features/products/data/catalog_repository.dart';
import 'package:farmer_mobile/features/products/screens/product_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../visual/auth_screenshots_test.dart' show useRealFonts;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final enabled = Platform.environment['LIVE_API'] == '1';
  final base = Platform.environment['LIVE_API_URL'] ?? '';
  final productId = Platform.environment['INVENTORY_PRODUCT_ID'] ?? '';
  final productName = Platform.environment['INVENTORY_PRODUCT_NAME'] ?? '';

  testWidgets('Farmer Mobile hiển thị sản phẩm cùng API sau giao dịch kho và POS', (tester) async {
    expect(Uri.parse(base).host, '127.0.0.1');
    expect(productId, isNotEmpty);
    expect(productName, isNotEmpty);
    await useRealFonts(tester);
    final dio = Dio(BaseOptions(baseUrl: base));
    addTearDown(() => dio.close(force: true));
    await tester.pumpWidget(ProviderScope(
      overrides: [catalogRepositoryProvider.overrideWithValue(CatalogRepository(dio))],
      child: MaterialApp(home: ProductDetailScreen(productId: productId)),
    ));
    // Run network I/O in real time, but drain Riverpod and frame callbacks
    // in the widget binding's fake clock.
    for (var i = 0; i < 80 && find.text(productName).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text(productName), findsWidgets);
    expect(find.text('Chi tiết sản phẩm'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    dio.close(force: true);
    await tester.pump(const Duration(seconds: 4));
  }, skip: !enabled);
}
