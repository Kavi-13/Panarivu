import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';

/// A phone contact with a number: what the person field can offer.
class PhoneContact {
  final String name;
  final String phone;
  const PhoneContact(this.name, this.phone);
}

/// The phone's address book. Read only, kept in memory, never saved: only the
/// contact a user picks becomes a Person.
abstract class ContactsSource {
  /// Permission already given (never shows a prompt).
  Future<bool> granted();

  /// Asks for permission; true when given.
  Future<bool> request();

  /// Every contact with at least one number (first number only).
  Future<List<PhoneContact>> all();

  /// The app's settings page, for when the user said "don't ask again".
  Future<void> openSettings();
}

class DeviceContactsSource implements ContactsSource {
  @override
  Future<bool> granted() async {
    try {
      return await FlutterContacts.permissions.has(PermissionType.read);
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> request() async {
    try {
      final s = await FlutterContacts.permissions.request(PermissionType.read);
      return s == PermissionStatus.granted || s == PermissionStatus.limited;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> openSettings() async {
    try {
      await FlutterContacts.permissions.openSettings();
    } on PlatformException {
      // nothing to open
    } on MissingPluginException {
      // tests
    }
  }

  @override
  Future<List<PhoneContact>> all() async {
    final list = await FlutterContacts.getAll(properties: {ContactProperty.phone});
    return [
      for (final c in list)
        if ((c.displayName ?? '').trim().isNotEmpty)
          if (c.phones.map((p) => p.number.trim()).where((n) => n.isNotEmpty).firstOrNull case final phone?)
            PhoneContact(c.displayName!.trim(), phone),
    ];
  }
}

/// For tests and screenshots.
class FakeContactsSource implements ContactsSource {
  bool allowed;
  final List<PhoneContact> contacts;
  int requests = 0, loads = 0, settingsOpened = 0;
  FakeContactsSource(this.contacts, {this.allowed = true});

  @override
  Future<void> openSettings() async => settingsOpened++;

  @override
  Future<bool> granted() async => allowed;

  @override
  Future<bool> request() async {
    requests++;
    return allowed;
  }

  @override
  Future<List<PhoneContact>> all() async {
    loads++;
    return allowed ? contacts : throw StateError('no permission');
  }
}
