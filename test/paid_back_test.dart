// Paid you back: a money-in bank mail from someone who owes you becomes a one-tap
// repayment suggestion (docs/design/reconcile-notes.md, "Paid you back").
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/ledger.dart';
import 'package:budget_tracker/models/reconcile/payment_email.dart';
import 'package:flutter_test/flutter_test.dart';

PersonBalance owes(int id, String name, int rupees) => PersonBalance(Person(id: id, name: name), rupees * 100, 0, 20000);

void main() {
  final ravi = owes(1, 'Ravi Kumar', 1500);
  final suresh = owes(2, 'Suresh M', 800);

  test('the bank-written name matches whole words, any order and case', () {
    expect(MailSync.paidBackBy('RAVI KUMAR', 50000, [ravi, suresh])?.person.id, 1);
    expect(MailSync.paidBackBy('KUMAR RAVI', 50000, [ravi])?.person.id, 1);
    expect(MailSync.paidBackBy('Mr RAVI KUMAR S', 50000, [ravi])?.person.id, 1, reason: 'extra words on the bank side are fine');
  });

  test('a saved initial matches a written-out word', () {
    expect(MailSync.paidBackBy('SURESH MANI', 80000, [ravi, suresh])?.person.id, 2);
  });

  test('part of a word is not a match', () {
    expect(MailSync.paidBackBy('RAVINDRAN KUMARESAN', 50000, [ravi]), isNull);
  });

  test('more than they owe is not a repayment suggestion', () {
    expect(MailSync.paidBackBy('RAVI KUMAR', 150001, [ravi]), isNull);
    expect(MailSync.paidBackBy('RAVI KUMAR', 150000, [ravi])?.person.id, 1, reason: 'the full amount is fine');
  });

  test('initials alone are not enough: one whole word must match', () {
    expect(MailSync.paidBackBy('ARUN BALA CHANDRAN', 50000, [owes(4, 'A B C', 900)]), isNull);
  });

  test('a shop or company name is never a person paying back', () {
    expect(MailSync.paidBackBy('RAVI TRADERS', 50000, [owes(1, 'Ravi', 900)]), isNull);
    expect(MailSync.paidBackBy('RAVI KUMAR ENTERPRISES', 50000, [owes(1, 'Ravi Kumar', 900)]), isNull);
    expect(MailSync.paidBackBy('SRI RAVI STORES PVT LTD', 50000, [owes(1, 'Ravi', 900)]), isNull);
  });

  test('a one-word saved name needs a short personal bank name', () {
    expect(MailSync.paidBackBy('RAVI KUMAR', 50000, [owes(1, 'Ravi', 900)])?.person.id, 1);
    expect(MailSync.paidBackBy('RAVI', 50000, [owes(1, 'Ravi', 900)])?.person.id, 1);
    expect(MailSync.paidBackBy('RAVI KUMAR SUNDARAM', 50000, [owes(1, 'Ravi', 900)]), isNull);
  });

  test('two people fit: no guess', () {
    expect(MailSync.paidBackBy('RAVI KUMAR', 50000, [ravi, owes(3, 'Ravi', 900)]), isNull);
  });

  test('no name on the mail, or nobody owes you: nothing', () {
    expect(MailSync.paidBackBy(null, 50000, [ravi]), isNull);
    expect(MailSync.paidBackBy('RAVI KUMAR', 50000, const []), isNull);
  });
}
