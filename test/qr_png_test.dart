import 'dart:io';

import 'package:budget_tracker/core/qr_png.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('qrPng writes a valid square greyscale PNG with a white quiet zone', () {
    final png = qrPng('upi://pay?pa=ram@okaxis&pn=Ram&am=10.00&cu=INR', module: 4);
    expect(png.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    final w = (png[16] << 24) | (png[17] << 16) | (png[18] << 8) | png[19];
    final h = (png[20] << 24) | (png[21] << 16) | (png[22] << 8) | png[23];
    expect(w, h);
    expect(w % 4, 0);
    // IDAT holds rows of [filter, pixels…]; first 16 rows (4 modules × 4 px) are all white.
    final idatAt = String.fromCharCodes(png).indexOf('IDAT');
    final len = (png[idatAt - 4] << 24) | (png[idatAt - 3] << 16) | (png[idatAt - 2] << 8) | png[idatAt - 1];
    final raw = zlib.decode(png.sublist(idatAt + 4, idatAt + 4 + len));
    expect(raw.length, (w + 1) * h);
    for (var y = 0; y < 16; y++) {
      expect(raw[y * (w + 1)], 0, reason: 'filter byte');
      expect(raw.sublist(y * (w + 1) + 1, (y + 1) * (w + 1)).toSet(), {255}, reason: 'quiet zone row $y');
    }
    // the finder pattern's top-left corner (module 4,4) is black
    expect(raw[16 * (w + 1) + 1 + 16], 0);
  });
}
