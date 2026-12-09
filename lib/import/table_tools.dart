import 'dart:io';

import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:spreadsheet_decoder/spreadsheet_decoder.dart';

import '../theme.dart';
import '../ui/ios.dart';

// ---------- Common helper functions ------------

/// Reads a money amount written any common way: "1,234.56", "1.234,56", "12,50",
/// "€ 12.50", "-1,200 INR", "(45.00)". Returns the number as a plain string
/// ("1234.56", "-12.5"), or null when the text isn't an amount.
String? normalizeAmount(String input) {
  var s = input.trim();
  if (s.isEmpty || s.toLowerCase() == 'null') return null;
  var negative = false;
  if (RegExp(r'^\(.*\)$').hasMatch(s)) {
    negative = true;
    s = s.substring(1, s.length - 1);
  }
  // Drop currency symbols/codes and spaces, keep digits, separators and sign.
  s = s.replaceAll(RegExp(r"[^0-9.,\-+]"), '');
  if (s.startsWith('-')) {
    negative = true;
    s = s.substring(1);
  } else if (s.startsWith('+')) {
    s = s.substring(1);
  }
  if (s.endsWith('-')) {
    negative = true;
    s = s.substring(0, s.length - 1);
  }
  if (!RegExp(r'^\d[\d.,]*$').hasMatch(s)) return null;
  if (RegExp(r'^\d{1,3}(\.\d{3})+,\d{1,2}$').hasMatch(s) || RegExp(r'^\d+,\d{1,2}$').hasMatch(s)) {
    s = s.replaceAll('.', '').replaceAll(',', '.'); // 1.234,56 / 12,50
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(s)) {
    s = s.replaceAll('.', ''); // 1.234
  } else if (RegExp(r'^\d{1,3}((,\d{2,3})+)?(\.\d+)?$').hasMatch(s) || RegExp(r'^\d+(\.\d+)?$').hasMatch(s)) {
    s = s.replaceAll(',', ''); // 1,234.56 / 1,23,456.78
  } else {
    return null;
  }
  final v = double.tryParse(s);
  if (v == null) return null;
  final r = negative ? -v : v;
  return r == r.roundToDouble() ? r.toStringAsFixed(0) : r.toString();
}

/// Returns true if the input contains only a valid numeric value.
bool isPureAmount(String input) {
  String trimmed = input.trim();
  RegExp amountRegex = RegExp(r'^\d+(?:,\d+)*(?:\.\d+)?$');
  return amountRegex.hasMatch(trimmed);
}

bool isNumeric(String str) {
  return RegExp(r'^\d+$').hasMatch(str);
}

/// Returns true if the input contains only a valid date value.
bool isPureDate(String input) {
  String trimmed = input.trim();
  if (trimmed == "-" || trimmed == "–" || isNumeric(input)) return false;

  List<RegExp> dateRegexes = [
    RegExp(r'^\d{1,2}[/.-]\d{1,2}[/.-]\d{2,4}$'), // also 31.12.2024 (German banks)
    RegExp(r'^\d{4}-\d{2}-\d{2}[ T]\d{1,2}:\d{2}'),
    RegExp(r'^\d{4}-\d{2}-\d{2}$'),
    // BSE India CSV format date
    RegExp(r'^\d{1,2}-[A-Z][a-z]{2}-\d{2}$'), // For "3-Jan-25"
    RegExp(r'^\d{1,2}-[A-Z][a-z]+-\d{4}$'), // For "30-April-2025"
  ];

  for (var regex in dateRegexes) {
    if (regex.hasMatch(trimmed)) return true;
  }

  return DateTime.tryParse(trimmed) != null;
}

/// Wraps an async task with a modal loading indicator.
Future<R> runWithLoading<R>(BuildContext context, Future<R> Function() task) async {
  showDialog(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black26,
    builder: (_) => Center(
      child: Glass(
        radius: BorderRadius.circular(18),
        child: const SizedBox(width: 96, height: 96, child: Center(child: CupertinoActivityIndicator(radius: 14))),
      ),
    ),
  );
  try {
    R result = await task();
    if (context.mounted) Navigator.of(context).pop(); // Dismiss loading dialog.
    return result;
  } catch (e) {
    if (context.mounted) Navigator.of(context).pop();
    rethrow;
  }
}

/// Parses a date string using the formats the app has always accepted.
DateTime? parseCustomDate(String dateString) {
  List<String> formats = [
    'yyyy-MM-ddTHH:mm:ss.SSS',
    'yyyy-MM-dd HH:mm:ss.SSS',
    'yyyy-MM-dd HH:mm:ss',
    'dd/MM/yy',
    'MM/dd/yy',
    'dd/MM/yyyy',
    'MM/dd/yyyy',
    'dd-MM-yy',
    'dd-MM-yyyy',
    'yyyy-MM-dd',
    'd-MMM-yy',
    'd-m-yyyy',
    'd/m/yyyy',
    // BSE India CSV format
    'd-MMM-yy',
    'd-MMMM-yyyy',
  ];
  final s = dateString.trim();
  // ISO-like ("2024-01-02", "2024-01-02 13:05", "2024-01-02T13:05:00Z"): what AI and
  // this app write. Without this, "yyyy-MM-dd HH:mm" rows were all dropped (empty chart).
  if (RegExp(r'^\d{4}-\d{2}-\d{2}([ T]\d{1,2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:?\d{2})?)?$').hasMatch(s)) {
    final d = DateTime.tryParse(s);
    if (d != null) return d.isUtc ? d.toLocal() : d;
  }
  for (String fmt in formats) {
    try {
      return DateFormat(fmt).parseStrict(s);
    } catch (_) {}
  }
  for (final fmt in const ['yyyy-MM-dd HH:mm', 'dd/MM/yyyy HH:mm', 'dd.MM.yyyy', 'dd.MM.yy', 'dd.MM.yyyy HH:mm', 'd MMM yyyy', 'd MMM yyyy, HH:mm', 'MMM d, yyyy']) {
    try {
      return DateFormat(fmt).parseStrict(s);
    } catch (_) {}
  }
  try {
    return DateTime.parse(s.replaceAll('-', '/'));
  } catch (_) {}
  return null;
}

// ---------- Helpers for importing files ------------

/// Try parsing a date using several common formats.
bool tryParseCustomDate(String input) {
  List<String> dateFormats = [
    'yyyy-MM-dd HH:mm:ss.SSS',
    'yyyy-MM-dd, HH:mm',
    'dd/MM/yy',
    'MM/dd/yy',
    'dd/MM/yyyy',
    'MM/dd/yyyy',
    'dd-MM-yy',
    'dd-MM-yyyy',
    'yyyy-MM-dd',
    // BSE India CSV format
    'd-MMM-yy',
    'd-MMMM-yyyy',
  ];
  for (String format in dateFormats) {
    try {
      DateFormat(format).parseStrict(input);
      return true;
    } catch (_) {}
  }
  return false;
}

/// Opens a file picker and returns the file content as a table (for importing bank statement or any file).
Future<List<List<dynamic>>?> pickFileAndGetTable() async {
  final files = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['csv', 'tsv', 'xls', 'xlsx'],
  );
  final picked = files.firstOrNull;
  if (picked == null) return null;
  String? filePath = picked.path;
  String? ext = picked.extension?.toLowerCase();
  if (filePath == null || ext == null) return null;
  List<List<dynamic>> table = [];
  if (ext == 'csv' || ext == 'tsv') {
    String contents = await File(filePath).readAsString();
    table = const CsvToListConverter().convert(contents);
  } else if (ext == 'xls' || ext == 'xlsx') {
    var bytes = await File(filePath).readAsBytes();
    SpreadsheetDecoder decoder = SpreadsheetDecoder.decodeBytes(bytes, update: false);
    String sheetName = decoder.tables.keys.first;
    var sheet = decoder.tables[sheetName];
    if (sheet != null) {
      table = sheet.rows;
    }
  }
  return table;
}

/// Returns true if the row qualifies as a header candidate.
bool qualifiesAsHeader(List<dynamic> row) {
  int maxConsecutive = 0;
  int currentConsecutive = 0;
  bool containsDateTime = false;
  for (var cell in row) {
    String cellStr = cell.toString().trim();
    if (cellStr.isNotEmpty && cellStr.toLowerCase() != 'null') {
      currentConsecutive++;
      if (cellStr.toLowerCase().contains('date') || cellStr.toLowerCase().contains('time')) {
        containsDateTime = true;
      }
    } else {
      if (currentConsecutive > maxConsecutive) {
        maxConsecutive = currentConsecutive;
      }
      currentConsecutive = 0;
    }
  }
  if (currentConsecutive > maxConsecutive) {
    maxConsecutive = currentConsecutive;
  }
  return (maxConsecutive >= 3 && containsDateTime);
}

/// Iterates over the table to choose a valid header candidate.
Future<List<List<dynamic>>?> chooseHeaderCandidate(BuildContext context, List<List<dynamic>> originalTable) async {
  int candidateIndex = 0;
  int index = 0;
  while (candidateIndex < originalTable.length) {
    if (qualifiesAsHeader(originalTable[candidateIndex])) {
      final cells = originalTable[candidateIndex]
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty && e.toLowerCase() != 'null')
          .toList();
      final n = ++index;
      bool? confirm = await showCupertinoDialog<bool>(
        context: context,
        builder: (c) => CupertinoTheme(
          data: CupertinoThemeData(brightness: T.dark ? Brightness.dark : Brightness.light, primaryColor: T.tint),
          child: CupertinoAlertDialog(
            title: Text("Is this the header row? ($n)"),
            content: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final cell in cells)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: T.fill, borderRadius: BorderRadius.circular(8)),
                      child: Text(cell, style: TS.caption.copyWith(color: T.label)),
                    ),
                ],
              ),
            ),
            actions: [
              CupertinoDialogAction(onPressed: () => Navigator.pop(c, null), child: const Text("Cancel")),
              CupertinoDialogAction(onPressed: () => Navigator.pop(c, false), child: const Text("Next")),
              CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(c, true), child: const Text("Yes")),
            ],
          ),
        ),
      );
      if (confirm == true) {
        return originalTable.sublist(candidateIndex);
      } else if (confirm == null) {
        return null;
      }
    }
    candidateIndex++;
  }
  return null;
}

/// Picks the header row, cleans the table and keeps only rows with a valid date.
Future<List<List<dynamic>>?> processImportedTable(BuildContext context, List<List<dynamic>> originalTable) async {
  List<List<dynamic>>? candidateTable = await chooseHeaderCandidate(context, originalTable);
  if (candidateTable == null) {
    return null;
  }
  List<List<dynamic>> processedTable = await compute(preprocessTableIsolate, candidateTable);

  int dateColIndex = -1;
  Map<int, int> dateCount = {};
  for (int i = 0; i < processedTable.first.length; i++) {
    dateCount[i] = 0;
  }
  for (int r = 1; r < processedTable.length; r++) {
    for (int c = 0; c < processedTable[r].length; c++) {
      String cell = processedTable[r][c].toString().trim();
      if (isPureDate(cell)) {
        dateCount[c] = (dateCount[c] ?? 0) + 1;
      }
    }
  }
  int maxCount = -1;
  for (int i = 0; i < processedTable.first.length; i++) {
    if (dateCount[i]! > maxCount) {
      maxCount = dateCount[i]!;
      dateColIndex = i;
    }
  }
  List<List<dynamic>> filteredData = [];
  filteredData.add(processedTable.first);
  for (int r = 1; r < processedTable.length; r++) {
    String cell = processedTable[r][dateColIndex].toString().trim();
    if (isPureDate(cell)) {
      filteredData.add(processedTable[r]);
    }
  }
  return filteredData;
}

/// Top-level function to offload heavy CSV preprocessing work.
List<List<dynamic>> preprocessTableIsolate(List<List<dynamic>> originalTable) {
  List<List<dynamic>> filteredRows = [];
  filteredRows.add(originalTable.first);
  for (var row in originalTable.skip(1)) {
    if (row.every((cell) => cell.toString().trim().isEmpty)) continue;

    bool hasNumeric = false;
    bool hasDate = false;
    for (var cell in row) {
      String cellStr = cell.toString().trim();
      if (!hasNumeric && normalizeAmount(cellStr) != null && !isPureDate(cellStr)) {
        hasNumeric = true;
      }
      if (!hasDate && (DateTime.tryParse(cellStr) != null || tryParseCustomDate(cellStr)) && isPureDate(cellStr)) {
        hasDate = true;
      }
    }
    if (hasNumeric && hasDate) {
      filteredRows.add(row);
    }
  }

  int colCount = filteredRows.map((row) => row.length).fold(0, (prev, len) => len > prev ? len : prev);
  List<int> keepColumns = [];
  for (int col = 0; col < colCount; col++) {
    bool isEmpty = true;
    for (var row in filteredRows) {
      if (col < row.length && row[col].toString().trim().isNotEmpty) {
        isEmpty = false;
        break;
      }
    }
    if (!isEmpty) {
      keepColumns.add(col);
    }
  }
  List<List<dynamic>> processedTable = [];
  for (var row in filteredRows) {
    List<dynamic> newRow = [];
    for (var col in keepColumns) {
      newRow.add(col < row.length ? row[col] : "");
    }
    processedTable.add(newRow);
  }
  return processedTable;
}

/// Returns the header index by matching a predicate. Returns [defaultIndex] if none found.
int getHeaderIndex(List<String> headers, bool Function(String) predicate, {int defaultIndex = 0}) {
  int index = headers.indexWhere(predicate);
  return index < 0 ? defaultIndex : index;
}
