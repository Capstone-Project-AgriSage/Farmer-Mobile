import 'dart:convert';
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:farmer_mobile/features/exchanges/data/refund_qr.dart';

String field(String id, String value) =>
    '$id${value.length.toString().padLeft(2, '0')}$value';
String payload({bool name = true}) {
  final bank = field('00', '970436') + field('01', '0123456789');
  var raw = '${field('00', '01')}${field(
          '38',
          field('00', 'A000000727') +
              field('01', bank) +
              field('02', 'QRIBFTTA'))}${field('53', '704')}${field('58', 'VN')}${name ? field('59', 'NGUYEN VAN A') : ''}6304';
  var crc = 0xffff;
  for (final b in utf8.encode(raw)) {
    crc ^= b << 8;
    for (var i = 0; i < 8; i++) {
      crc = ((crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : crc << 1) & 0xffff;
    }
  }
  return raw + crc.toRadixString(16).padLeft(4, '0').toUpperCase();
}

void main() {
  test('decodes a QR image entirely on device', () {
    final matrix = Encoder.encode(payload(), ErrorCorrectionLevel.m).matrix!;
    final image = img.Image(
        width: (matrix.width + 8) * 6, height: (matrix.height + 8) * 6);
    img.fill(image, color: img.ColorRgb8(255, 255, 255));
    for (var y = 0; y < matrix.height; y++) {
      for (var x = 0; x < matrix.width; x++) {
        if (matrix.get(x, y) == 1) {
          img.fillRect(image,
              x1: (x + 4) * 6,
              y1: (y + 4) * 6,
              x2: (x + 4) * 6 + 5,
              y2: (y + 4) * 6 + 5,
              color: img.ColorRgb8(0, 0, 0));
        }
      }
    }
    expect(decodeRefundQr(Uint8List.fromList(img.encodePng(image))).account,
        '0123456789');
  });
  test('reads bank/account/name and preserves leading zeros', () {
    expect(parseRefundQr(payload()),
        (bin: '970436', account: '0123456789', holder: 'NGUYEN VAN A'));
  });
  test('name may be absent and must be supplied by customer', () {
    expect(parseRefundQr(payload(name: false)).holder, isNull);
  });
  test('rejects altered checksum, truncated TLV and non-bank QR', () {
    expect(
        () => parseRefundQr(payload().replaceFirst('0123456789', '1123456789')),
        throwsFormatException);
    expect(() => parseRefundQr('00099x'), throwsFormatException);
    expect(() => parseRefundQr('https://example.com'), throwsFormatException);
  });
}
