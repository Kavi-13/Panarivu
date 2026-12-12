import 'package:flutter/services.dart';

/// Opens a WhatsApp chat with the message typed in. The user taps send in WhatsApp:
/// a personal app cannot send WhatsApp messages by itself (that needs the paid
/// WhatsApp Business API and a server).
abstract class WhatsAppLauncher {
  /// [number] is digits with country code (see `whatsappNumber`). False when neither
  /// WhatsApp nor WhatsApp Business is installed.
  Future<bool> open(String number, String text);
}

/// Android implementation (MainActivity.kt, channel `budget_tracker/whatsapp`).
class DeviceWhatsAppLauncher implements WhatsAppLauncher {
  static const _ch = MethodChannel('budget_tracker/whatsapp');

  @override
  Future<bool> open(String number, String text) async {
    try {
      return await _ch.invokeMethod<bool>('open', {'phone': number, 'text': text}) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

/// Test double: records what would have been opened.
class FakeWhatsAppLauncher implements WhatsAppLauncher {
  bool installed;
  final opened = <(String, String)>[];
  FakeWhatsAppLauncher({this.installed = true});

  @override
  Future<bool> open(String number, String text) async {
    if (!installed) return false;
    opened.add((number, text));
    return true;
  }
}
