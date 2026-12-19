import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../core/format.dart';
import '../models/categories.dart';
import '../models/entry.dart';

/// Builds an .xlsx workbook of entries: a monthly summary, every entry, and spend
/// by category per month. Pure (bytes in memory); the controller saves or shares it.
class ExcelExport {
  ExcelExport._();

  static const summarySheet = 'Summary';
  static const entriesSheet = 'Entries';
  static const categorySheet = 'Categories';

  static const kindLabels = {
    EntryKind.expense: 'Expense',
    EntryKind.income: 'Income',
    EntryKind.investment: 'Investment',
    EntryKind.lent: 'Lent (receivable)',
    EntryKind.repayment: 'Repayment received',
    EntryKind.borrowed: 'Borrowed (payable)',
    EntryKind.paidBack: 'Paid back',
  };

  static Uint8List build({
    required List<Entry> entries,
    Map<int, String> personNames = const {},
    Map<String, Need> categoryKinds = const {},
  }) {
    final xl = Excel.createExcel();
    final first = xl.getDefaultSheet() ?? 'Sheet1';
    xl.rename(first, summarySheet);
    final sorted = [...entries]..sort(byDayThenId);
    final bold = CellStyle(bold: true);

    // Summary: one row per month, oldest first.
    final months = <int, ({int income, int spent, int invested})>{};
    for (final e in sorted) {
      final k = monthKey(fromDayKey(e.day));
      final m = months[k] ?? (income: 0, spent: 0, invested: 0);
      months[k] = switch (e.kind) {
        EntryKind.income => (income: m.income + e.amountPaise, spent: m.spent, invested: m.invested),
        EntryKind.expense => (income: m.income, spent: m.spent + e.amountPaise, invested: m.invested),
        EntryKind.investment => (income: m.income, spent: m.spent, invested: m.invested + e.amountPaise),
        _ => m,
      };
    }
    final summary = xl[summarySheet];
    _header(summary, ['Month', 'Income (₹)', 'Spent (₹)', 'Invested (₹)', 'Left (₹)', 'Left % of income'], bold);
    for (final k in months.keys.toList()..sort()) {
      final m = months[k]!;
      final left = m.income - m.spent - m.invested;
      summary.appendRow([
        TextCellValue(monthTitle.format(fromMonthKey(k))),
        _rupees(m.income),
        _rupees(m.spent),
        _rupees(m.invested),
        _rupees(left),
        m.income == 0 ? null : DoubleCellValue(((left / m.income) * 1000).round() / 10),
      ]);
    }
    for (var c = 0; c < 6; c++) {
      summary.setColumnWidth(c, c == 0 ? 18 : 16);
    }

    // Entries: everything, oldest first.
    final rows = xl[entriesSheet];
    _header(rows, ['Date', 'Type', 'Category', 'Need / Want', 'Person', 'Amount (₹)', 'Note', 'Source'], bold);
    for (final e in sorted) {
      final need = e.kind == EntryKind.expense && e.category != null ? categoryKinds[e.category] : null;
      rows.appendRow([
        DateCellValue.fromDateTime(fromDayKey(e.day)),
        TextCellValue(kindLabels[e.kind]!),
        _text(e.category),
        need == null ? null : TextCellValue(need == Need.need ? 'Need' : 'Want'),
        _text(e.personId == null ? null : personNames[e.personId]),
        _rupees(e.amountPaise),
        _text(e.note),
        TextCellValue(e.pending ? 'Pending payment' : (e.isBulk ? 'Monthly split' : (e.upiRef != null ? 'UPI' : 'Manual'))),
      ]);
    }
    const widths = [12.0, 20.0, 20.0, 12.0, 18.0, 14.0, 30.0, 16.0];
    for (var c = 0; c < widths.length; c++) {
      rows.setColumnWidth(c, widths[c]);
    }

    // Categories: spend per month and category, biggest first within a month.
    final cats = xl[categorySheet];
    _header(cats, ['Month', 'Category', 'Need / Want', 'Spent (₹)', 'Share of month'], bold);
    final byMonth = <int, Map<String, int>>{};
    for (final e in sorted.where((e) => e.kind == EntryKind.expense)) {
      final m = byMonth.putIfAbsent(monthKey(fromDayKey(e.day)), () => {});
      final c = e.category ?? 'Other';
      m[c] = (m[c] ?? 0) + e.amountPaise;
    }
    for (final k in byMonth.keys.toList()..sort()) {
      final m = byMonth[k]!;
      final total = m.values.fold(0, (a, b) => a + b);
      final list = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      for (final c in list) {
        final need = categoryKinds[c.key];
        cats.appendRow([
          TextCellValue(monthTitle.format(fromMonthKey(k))),
          TextCellValue(c.key),
          need == null ? null : TextCellValue(need == Need.need ? 'Need' : 'Want'),
          _rupees(c.value),
          total == 0 ? null : TextCellValue(pct(c.value / total)),
        ]);
      }
    }
    for (var c = 0; c < 5; c++) {
      cats.setColumnWidth(c, c == 1 ? 22 : 16);
    }

    xl.setDefaultSheet(summarySheet);
    return Uint8List.fromList(xl.encode()!);
  }

  static void _header(Sheet s, List<String> titles, CellStyle style) {
    s.appendRow([for (final t in titles) TextCellValue(t)]);
    for (var c = 0; c < titles.length; c++) {
      s.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0)).cellStyle = style;
    }
  }

  /// Rupees as a number (two decimals), so Excel can sum it.
  static CellValue _rupees(int paise) => DoubleCellValue(paise / 100);

  static CellValue? _text(String? s) => s == null || s.isEmpty ? null : TextCellValue(s);
}
