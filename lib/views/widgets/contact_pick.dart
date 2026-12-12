import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// Opens the phone's contact picker: the contact's name and first phone number.
/// Null when cancelled or contacts permission is denied.
Future<({String name, String? phone})?> pickContact(BuildContext context) async {
  void denied() {
    if (context.mounted) toast(context, 'Contacts permission denied — type the name instead');
  }

  try {
    final status = await FlutterContacts.permissions.request(PermissionType.read);
    if (status != PermissionStatus.granted && status != PermissionStatus.limited) {
      denied();
      return null;
    }
    final contact = await FlutterContacts.native.showPicker(properties: {ContactProperty.phone});
    final name = contact?.displayName?.trim() ?? '';
    if (contact == null || name.isEmpty) return null;
    final phone = contact.phones.map((p) => p.number.trim()).where((n) => n.isNotEmpty).firstOrNull;
    return (name: name, phone: phone);
  } on PlatformException {
    denied();
    return null;
  }
}
