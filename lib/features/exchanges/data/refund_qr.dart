import 'dart:convert';
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';

typedef RefundQr = ({String bin, String account, String? holder});

// EMVCo VietQR: verify the checksum before accepting bank/account data.
RefundQr parseRefundQr(String text) {
  Map<String, String> fields(String value) {
    final result = <String, String>{};
    var at = 0;
    while (at < value.length) {
      if (at + 4 > value.length) throw const FormatException('Invalid QR');
      final tag = value.substring(at, at + 2);
      final length = int.tryParse(value.substring(at + 2, at + 4));
      if (length == null ||
          at + 4 + length > value.length ||
          result.containsKey(tag)) {
        throw const FormatException('Invalid QR');
      }
      result[tag] = value.substring(at + 4, at + 4 + length);
      at += 4 + length;
    }
    return result;
  }

  final root = fields(text);
  var crc = 0xffff;
  if (!text.endsWith('6304${root['63']}') || root['63']?.length != 4) {
    throw const FormatException('Invalid CRC');
  }
  for (final byte in utf8.encode(text.substring(0, text.length - 4))) {
    crc ^= byte << 8;
    for (var i = 0; i < 8; i++) {
      crc = ((crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : crc << 1) & 0xffff;
    }
  }
  if (crc != int.tryParse(root['63']!, radix: 16) ||
      root['53'] != '704' ||
      root['58'] != 'VN') {
    throw const FormatException('Invalid VietQR');
  }
  final merchant = fields(root['38'] ?? '');
  if (merchant['00'] != 'A000000727' || merchant['02'] != 'QRIBFTTA') {
    throw const FormatException('Not an account VietQR');
  }
  final bank = fields(merchant['01'] ?? '');
  if (!RegExp(r'^\d{6}$').hasMatch(bank['00'] ?? '') ||
      !RegExp(r'^\d{6,30}$').hasMatch(bank['01'] ?? '')) {
    throw const FormatException('Invalid account');
  }
  return (bin: bank['00']!, account: bank['01']!, holder: root['59']);
}

RefundQr decodeRefundQr(Uint8List bytes) {
  if (bytes.length > 10 * 1024 * 1024) {
    throw const FormatException('Image too large');
  }
  var image = img.decodeImage(bytes);
  if (image == null) throw const FormatException('Invalid image');
  if (image.width > 1800 || image.height > 1800) {
    image = img.copyResize(image,
        width: image.width >= image.height ? 1800 : null,
        height: image.height > image.width ? 1800 : null);
  }
  final source = RGBLuminanceSource(
      image.width,
      image.height,
      image
          .convert(numChannels: 4)
          .getBytes(order: img.ChannelOrder.abgr)
          .buffer
          .asInt32List());
  return parseRefundQr(
      QRCodeReader().decode(BinaryBitmap(HybridBinarizer(source))).text);
}
