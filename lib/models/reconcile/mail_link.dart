/// What happened to one payment mail. Once a mail has a link it is never used
/// again, so one bank alert can confirm at most one payment, across every scan.
enum MailAction {
  matched, // confirmed a pending payment
  created, // the user tagged it and a new entry was saved from it
  ignored, // the user said "not a payment to track" (self transfer, duplicate…)
}

class MailLink {
  final String messageId;
  final int? entryId;
  final MailAction action;
  final DateTime at;
  const MailLink({required this.messageId, required this.action, required this.at, this.entryId});

  Map<String, Object?> toMap() =>
      {'message_id': messageId, 'entry_id': entryId, 'action': action.name, 'at': at.millisecondsSinceEpoch};

  factory MailLink.fromMap(Map<String, Object?> m) => MailLink(
        messageId: m['message_id'] as String,
        entryId: m['entry_id'] as int?,
        action: MailAction.values.byName(m['action'] as String),
        at: DateTime.fromMillisecondsSinceEpoch(m['at'] as int),
      );
}
