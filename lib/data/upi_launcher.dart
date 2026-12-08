import 'package:flutter/services.dart';

/// A UPI app installed on the phone.
class UpiApp {
  final String package;
  final String name;
  const UpiApp(this.package, this.name);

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
/// they read a QR image shared to them, as from the gallery. A share gives no result
/// back, so the user always says whether the payment went through.
abstract class UpiLauncher {
  /// UPI apps that can take a shared QR image.
  Future<List<UpiApp>> apps();

  /// Shares the PNG at [path] (in `cache/upi_qr/`) to [package].
  Future<void> shareQr(String path, {required String package});
}

/// Android implementation (MainActivity.kt, channel `budget_tracker/upi`).
class DeviceUpiLauncher implements UpiLauncher {
  static const _ch = MethodChannel('budget_tracker/upi');

  @override
  Future<List<UpiApp>> apps() async {
    try {
      final list = await _ch.invokeListMethod<Map<Object?, Object?>>('apps') ?? const [];
      return [for (final m in list) UpiApp('${m['package']}', '${m['name']}')];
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
}

/// For tests and screenshots: records what was shared; [error] makes the share fail.
class FakeUpiLauncher implements UpiLauncher {
  String? error;
  List<UpiApp> installed;
  final List<({String path, String package})> shared = [];
  FakeUpiLauncher({this.error, this.installed = const [UpiApp(UpiApp.paytmPackage, 'Paytm'), UpiApp('com.phonepe.app', 'PhonePe')]});

  @override
  Future<List<UpiApp>> apps() async => installed;

  @override
  Future<void> shareQr(String path, {required String package}) async {
    if (error != null) throw UpiLaunchError(error!);
    shared.add((path: path, package: package));
  }
}
