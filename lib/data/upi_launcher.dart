import 'package:flutter/services.dart';

/// A UPI app installed on the phone.
class UpiApp {
  final String package;
  final String name;

  /// Takes a shared QR image directly. When false, the QR goes to the gallery and the
  /// app is opened; the user scans it from there (Scan → Gallery).
  final bool takesImage;
  const UpiApp(this.package, this.name, {this.takesImage = true});

  static const paytmPackage = 'net.one97.paytm';
  bool get isPaytm => package == paytmPackage;
}

/// Why a UPI app could not be opened. [message] is shown as is.
class UpiLaunchError implements Exception {
  final String message;
  const UpiLaunchError(this.message);
  @override
  String toString() => message;
}

/// Hands a payment QR image to a UPI app.
///
/// UPI apps refuse `upi://pay` links opened by other apps ("UPI risk policy"), but
/// they read a QR image: shared to them, or picked from the gallery in their scanner.
/// Neither gives a result back, so the user always says whether the payment went through.
abstract class UpiLauncher {
  /// Every UPI app on the phone.
  Future<List<UpiApp>> apps();

  /// Shares the PNG at [path] (in `cache/upi_qr/`) to [package].
  Future<void> shareQr(String path, {required String package});

  /// Copies the PNG at [path] into Pictures/Panarivu and opens [package]; returns a
  /// handle for [deleteGalleryQr].
  Future<String> galleryQr(String path, {required String package});

  Future<void> deleteGalleryQr(String handle);

  /// Deletes gallery QRs left over (app closed mid-payment), older than 10 minutes.
  Future<void> sweepGallery();

  /// The UPI app picked last time (a package name), or null.
  Future<String?> preferred();
  Future<void> setPreferred(String package);
}

/// Android implementation (MainActivity.kt, channel `budget_tracker/upi`).
class DeviceUpiLauncher implements UpiLauncher {
  static const _ch = MethodChannel('budget_tracker/upi');

  @override
  Future<List<UpiApp>> apps() async {
    try {
      final list = await _ch.invokeListMethod<Map<Object?, Object?>>('apps') ?? const [];
      return [for (final m in list) UpiApp('${m['package']}', '${m['name']}', takesImage: m['takesImage'] != false)];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<void> shareQr(String path, {required String package}) async {
    try {
      await _ch.invokeMethod<void>('shareQr', {'path': path, 'package': package});
    } on PlatformException catch (e) {
      throw UpiLaunchError(e.code == 'no_app' ? 'That UPI app is not on this phone any more.' : (e.message ?? 'Could not open the UPI app.'));
    } on MissingPluginException {
      throw const UpiLaunchError('Payments work only on an Android phone.');
    }
  }
  @override
  Future<String> galleryQr(String path, {required String package}) async {
    try {
      final uri = await _ch.invokeMethod<String>('galleryQr', {'path': path, 'package': package});
      if (uri == null) throw const UpiLaunchError('Could not save the QR to the gallery.');
      return uri;
    } on PlatformException catch (e) {
      throw UpiLaunchError(switch (e.code) {
        'no_app' => 'That UPI app is not on this phone any more.',
        'old_android' => 'This UPI app needs Android 10 or newer here. Pick another app.',
        _ => e.message ?? 'Could not open the UPI app.',
      });
    } on MissingPluginException {
      throw const UpiLaunchError('Payments work only on an Android phone.');
    }
  }

  @override
  Future<void> deleteGalleryQr(String handle) => _quiet('deleteGallery', {'uri': handle});

  @override
  Future<void> sweepGallery() => _quiet('sweepGallery', const {});

  @override
  Future<String?> preferred() async {
    try {
      return await _ch.invokeMethod<String>('preferred');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> setPreferred(String package) => _quiet('setPreferred', {'package': package});

  /// Housekeeping calls: a failure is not worth an error on screen.
  Future<void> _quiet(String method, Map<String, Object?> args) async {
    try {
      await _ch.invokeMethod<Object?>(method, args);
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }
}

/// For tests and screenshots: records what was shared; [error] makes the share fail.
class FakeUpiLauncher implements UpiLauncher {
  String? error;
  List<UpiApp> installed;
  String? preferredPackage;
  final List<({String path, String package})> shared = [];
  final List<({String path, String package})> galleried = [];
  final Set<String> gallery = {}; // handles still in the gallery
  FakeUpiLauncher({
    this.error,
    this.preferredPackage,
    this.installed = const [UpiApp(UpiApp.paytmPackage, 'Paytm'), UpiApp('com.phonepe.app', 'PhonePe')],
  });

  @override
  Future<List<UpiApp>> apps() async => installed;

  @override
  Future<void> shareQr(String path, {required String package}) async {
    if (error != null) throw UpiLaunchError(error!);
    shared.add((path: path, package: package));
  }

  @override
  Future<String> galleryQr(String path, {required String package}) async {
    if (error != null) throw UpiLaunchError(error!);
    galleried.add((path: path, package: package));
    final h = 'content://media/external/images/media/${galleried.length}';
    gallery.add(h);
    return h;
  }

  @override
  Future<void> deleteGalleryQr(String handle) async => gallery.remove(handle);

  @override
  Future<void> sweepGallery() async => gallery.clear();

  @override
  Future<String?> preferred() async => preferredPackage;

  @override
  Future<void> setPreferred(String package) async => preferredPackage = package;
}
