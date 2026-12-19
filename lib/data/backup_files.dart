import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import 'qr_images.dart' show CacheDirs;

/// Moves backup files in and out of the phone. Controllers use this interface;
/// [DeviceBackupFiles] is the real one, [FakeBackupFiles] is for tests.
abstract class BackupFiles {
  /// Opens Android's "Save to" dialog (Downloads, Drive, …). False if the user cancelled.
  Future<bool> save(String fileName, String json);

  /// Opens the share sheet (Drive, WhatsApp to yourself, email…). False if dismissed.
  Future<bool> share(String fileName, String json);

  /// Lets the user pick a file; returns its text, or null if cancelled.
  Future<String?> pick();

  /// "Save to" dialog for any file (the Excel export). False if cancelled.
  Future<bool> saveBytes(String fileName, Uint8List bytes, String mimeType);

  /// Share sheet for any file. False if dismissed.
  Future<bool> shareBytes(String fileName, Uint8List bytes, String mimeType);
}

class DeviceBackupFiles implements BackupFiles {
  @override
  Future<bool> save(String fileName, String json) async {
    final uri = await FilePicker.saveFile(
      fileName: fileName,
      bytes: Uint8List.fromList(utf8.encode(json)),
      mimeType: 'application/json',
      dialogTitle: 'Save backup',
    );
    return uri != null;
  }

  @override
  Future<bool> share(String fileName, String json) async {
    // Its own cache folder (never next to the data); emptied again at app start.
    final dir = await CacheDirs.of(CacheDirs.backupShare);
    await dir.create(recursive: true);
    final file = File(p.join(dir.path, fileName));
    await file.writeAsString(json, flush: true);
    try {
      final r = await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: 'application/json')],
        subject: 'Panarivu backup',
      ));
      return r.status != ShareResultStatus.dismissed;
    } finally {
      // share_plus copied it before the sheet opened, and the receiving app has its own
      // copy by now: don't leave the data in cache (share_plus's copy is swept at start).
      await file.delete().catchError((_) => file);
      CacheDirs.sweep(names: const [CacheDirs.sharePlus], olderThan: const Duration(minutes: 5));
    }
  }

  @override
  Future<bool> saveBytes(String fileName, Uint8List bytes, String mimeType) async {
    final uri = await FilePicker.saveFile(fileName: fileName, bytes: bytes, mimeType: mimeType, dialogTitle: 'Save file');
    return uri != null;
  }

  @override
  Future<bool> shareBytes(String fileName, Uint8List bytes, String mimeType) async {
    final dir = await CacheDirs.of(CacheDirs.backupShare);
    await dir.create(recursive: true);
    final file = File(p.join(dir.path, fileName));
    await file.writeAsBytes(bytes, flush: true);
    try {
      final r = await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: mimeType)], subject: fileName));
      return r.status != ShareResultStatus.dismissed;
    } finally {
      await file.delete().catchError((_) => file);
      CacheDirs.sweep(names: const [CacheDirs.sharePlus], olderThan: const Duration(minutes: 5));
    }
  }

  @override
  Future<String?> pick() async {
    final f = await FilePicker.pickFile(dialogTitle: 'Choose a backup file');
    if (f == null) return null;
    final bytes = await f.readAsBytes();
    return utf8.decode(bytes, allowMalformed: true);
  }
}

/// In-memory files for tests: records what was saved/shared, returns [picked].
class FakeBackupFiles implements BackupFiles {
  final saved = <String, String>{};
  final shared = <String, String>{};
  String? picked;
  bool cancel = false;

  FakeBackupFiles({this.picked});

  @override
  Future<bool> save(String fileName, String json) async {
    if (cancel) return false;
    saved[fileName] = json;
    return true;
  }

  @override
  Future<bool> share(String fileName, String json) async {
    if (cancel) return false;
    shared[fileName] = json;
    return true;
  }

  @override
  Future<String?> pick() async => cancel ? null : picked;

  final savedBytes = <String, Uint8List>{};
  final sharedBytes = <String, Uint8List>{};

  @override
  Future<bool> saveBytes(String fileName, Uint8List bytes, String mimeType) async {
    if (cancel) return false;
    savedBytes[fileName] = bytes;
    return true;
  }

  @override
  Future<bool> shareBytes(String fileName, Uint8List bytes, String mimeType) async {
    if (cancel) return false;
    sharedBytes[fileName] = bytes;
    return true;
  }
}
