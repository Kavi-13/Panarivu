import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/qr_png.dart';

/// QR images shared to a UPI app (Pay & log).
///
/// They live only in the app's *cache* (`cache/upi_qr/`), never next to the data
/// (`databases/`). That folder is the only one other apps can be given a file from
/// (FileProvider, see `res/xml/qr_paths.xml`). An image is deleted once the payment
/// is answered; anything left behind (app killed mid-payment) is swept at start.
abstract class QrImages {
  /// Writes a QR image of [text]; returns its file path.
  Future<String> create(String text);

  Future<void> delete(String path);

  /// Deletes every QR image left over.
  Future<void> sweep();
}

/// Cache sub-folders this app writes. Both hold only short-lived copies.
class CacheDirs {
  static const upiQr = 'upi_qr';
  static const backupShare = 'backup_share';

  static Future<Directory> of(String name) async => Directory(p.join((await getTemporaryDirectory()).path, name));

  /// Empties [names] (left over when the app was closed mid-share). Never throws.
  static Future<void> sweep([List<String> names = const [upiQr, backupShare]]) async {
    for (final n in names) {
      try {
        final d = await of(n);
        if (await d.exists()) await d.delete(recursive: true);
      } catch (_) {
        // cache cleanup is best effort; Android also clears cache when storage is low
      }
    }
  }
}

class CacheQrImages implements QrImages {
  @override
  Future<String> create(String text) async {
    final dir = await CacheDirs.of(CacheDirs.upiQr);
    await dir.create(recursive: true);
    final file = File(p.join(dir.path, 'pay_${DateTime.now().microsecondsSinceEpoch}.png'));
    await file.writeAsBytes(qrPng(text), flush: true);
    return file.path;
  }

  @override
  Future<void> delete(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // already gone
    }
  }

  @override
  Future<void> sweep() => CacheDirs.sweep(const [CacheDirs.upiQr]);
}

/// For tests: keeps the texts in memory.
class FakeQrImages implements QrImages {
  final files = <String, String>{}; // path → text
  var _n = 0;

  @override
  Future<String> create(String text) async {
    final path = 'upi_qr/pay_${_n++}.png';
    files[path] = text;
    return path;
  }

  @override
  Future<void> delete(String path) async => files.remove(path);

  @override
  Future<void> sweep() async => files.clear();
}
