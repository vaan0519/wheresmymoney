import 'dart:io';

import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:spreadsheet_decoder/spreadsheet_decoder.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

/// A file the user picked to import or to show the AI: its tables (CSV, or each
/// Excel sheet) or its text (PDF statements, plain text, JSON).
class ImportedFile {
  final String name;
  final String ext;
  final Map<String, List<List<dynamic>>> tables;
  final String? text;
  const ImportedFile({required this.name, required this.ext, this.tables = const {}, this.text});

  bool get isTable => tables.isNotEmpty;

  /// The biggest table (most rows), e.g. the main sheet of a workbook.
  MapEntry<String, List<List<dynamic>>>? get mainTable {
    if (tables.isEmpty) return null;
    return tables.entries.reduce((a, b) => b.value.length > a.value.length ? b : a);
  }

  /// The file as text for an AI prompt, cut to [maxChars].
  String asText({int maxChars = 20000}) {
    final b = StringBuffer();
    if (text != null) {
      b.write(text);
    } else {
      for (final e in tables.entries) {
        if (tables.length > 1) b.writeln('--- Sheet "${e.key}" (${e.value.length} rows) ---');
        for (final r in e.value) {
          b.writeln(r.map((c) => '${c ?? ''}'.replaceAll('\n', ' ').trim()).join(' | '));
          if (b.length > maxChars) break;
        }
        if (b.length > maxChars) break;
      }
    }
    final s = b.toString();
    return s.length > maxChars ? '${s.substring(0, maxChars)}\n…(cut, ${s.length - maxChars} more characters)' : s;
  }
}

const importExtensions = ['csv', 'tsv', 'xls', 'xlsx', 'pdf', 'txt', 'json'];

/// Lets the user pick a file and reads it. Null when the picker is closed.
Future<ImportedFile?> pickImportFile() async {
  final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: importExtensions);
  final picked = files.firstOrNull;
  final path = picked?.path;
  if (picked == null || path == null) return null;
  return readImportFile(path, picked.name);
}

/// Reads a CSV/TSV, Excel (every sheet), PDF (text, page by page) or text file.
Future<ImportedFile> readImportFile(String path, String name) async {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  final file = File(path);
  switch (ext) {
    case 'csv':
      return ImportedFile(name: name, ext: ext, tables: {name: const CsvToListConverter().convert(await file.readAsString())});
    case 'tsv':
      return ImportedFile(
          name: name, ext: ext, tables: {name: const CsvToListConverter(fieldDelimiter: '\t').convert(await file.readAsString())});
    case 'xls':
    case 'xlsx':
      final d = SpreadsheetDecoder.decodeBytes(await file.readAsBytes(), update: false);
      return ImportedFile(name: name, ext: ext, tables: {
        for (final e in d.tables.entries)
          if (e.value.rows.isNotEmpty) e.key: e.value.rows,
      });
    case 'pdf':
      final doc = PdfDocument(inputBytes: await file.readAsBytes());
      try {
        final ex = PdfTextExtractor(doc);
        final b = StringBuffer();
        for (var p = 0; p < doc.pages.count; p++) {
          b.writeln('--- Page ${p + 1} ---');
          b.writeln(ex.extractText(startPageIndex: p, endPageIndex: p, layoutText: true));
        }
        return ImportedFile(name: name, ext: ext, text: b.toString());
      } finally {
        doc.dispose();
      }
    default:
      return ImportedFile(name: name, ext: ext, text: await file.readAsString());
  }
}
