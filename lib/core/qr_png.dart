import 'dart:io' show ZLibCodec;
import 'dart:typed_data';

import 'package:qr/qr.dart';

/// [text] as a black-on-white QR code PNG (8-bit greyscale).
///
/// [module] pixels per QR module and a [quiet] zone of 4 modules (the minimum the
/// standard asks for), so UPI apps read it from a gallery image without trouble.
/// Error correction M: the image is never printed or damaged, so more is only bigger.
Uint8List qrPng(String text, {int module = 12, int quiet = 4}) {
  final qr = QrImage(QrCode.fromData(data: text, errorCorrectLevel: QrErrorCorrectLevel.M));
  final n = qr.moduleCount, size = (n + 2 * quiet) * module;
  // Each row: filter byte 0, then one byte per pixel (0 = black, 255 = white).
  final raw = Uint8List((size + 1) * size);
  for (var y = 0; y < size; y++) {
    final row = y * (size + 1);
    final my = y ~/ module - quiet;
    for (var x = 0; x < size; x++) {
      final mx = x ~/ module - quiet;
      final dark = my >= 0 && my < n && mx >= 0 && mx < n && qr.isDark(my, mx);
      raw[row + 1 + x] = dark ? 0 : 255;
    }
  }
  final ihdr = ByteData(13)
    ..setUint32(0, size)
    ..setUint32(4, size)
    ..setUint8(8, 8) // bit depth
    ..setUint8(9, 0); // greyscale; compression, filter, interlace = 0
  final out = BytesBuilder(copy: false)
    ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    ..add(_chunk('IHDR', ihdr.buffer.asUint8List()))
    ..add(_chunk('IDAT', ZLibCodec(level: 9).encode(raw)))
    ..add(_chunk('IEND', const []));
  return out.toBytes();
}

List<int> _chunk(String type, List<int> data) {
  final body = [...type.codeUnits, ...data];
  final b = ByteData(8 + data.length + 4);
  b.setUint32(0, data.length);
  for (var i = 0; i < body.length; i++) {
    b.setUint8(4 + i, body[i]);
  }
  b.setUint32(4 + body.length, _crc32(body));
  return b.buffer.asUint8List();
}

final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc32(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}
