import 'dart:math';

import 'package:csv/csv.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../ai/ai_tools.dart';
import '../currency_helper.dart';
import '../import/table_tools.dart';
import '../theme.dart';
import '../ui/ios.dart';
import 'currency_picker.dart';

// ---------- Workers (run in a background isolate) ------------

/// Shown as a choice for the Type column: the amount's sign decides (− money out, + money in).
const String kTypeFromSign = '± from amount sign';

/// Shared by the workers: the currency of a row (its own column, else the file's).
String _rowCurrency(List<dynamic> row, int currencyIndex, String fileCurrency) {
  if (currencyIndex >= 0 && currencyIndex < row.length) {
    final c = row[currencyIndex].toString().trim().toUpperCase();
    if (RegExp(r'^[A-Z]{3}$').hasMatch(c)) return c;
  }
  return fileCurrency;
}

/// Worker for CSVStockPriceFileMapperScreen.
String? _validateAndModifyStockPriceCSVWorker(Map<String, dynamic> params) {
  List<String> headers = List<String>.from(params['headers'] as List<dynamic>);
  List<List<dynamic>> table = params['table'] as List<List<dynamic>>;

  if (table.length < 2) return "CSV must have at least one data row.";

  List<List<dynamic>> dataRows = table.sublist(1);
  int typeIndex = headers.indexOf(params['selectedType'] as String);
  int amountIndex = headers.indexOf(params['selectedAmount'] as String);
  int datetimeIndex = headers.indexOf(params['selectedDatetime'] as String);
  if (datetimeIndex < 0) datetimeIndex = 0;

  Set<String> uniqueTypes = {};
  for (var row in dataRows) {
    if (row.length <= typeIndex) continue;
    uniqueTypes.add(row[typeIndex].toString());
  }
  if (uniqueTypes.length >= 5) {
    return "The number of unique types (${uniqueTypes.length}) is 5 or more.";
  }

  for (var row in dataRows) {
    if (row.length <= amountIndex) continue;
    String value = row[amountIndex].toString();
    final n = normalizeAmount(value);
    if (n == null) {
      return "Amount column contains a non-numeric or mixed value: '$value'.";
    }
    row[amountIndex] = n;
  }
  for (var row in dataRows) {
    if (row.length <= datetimeIndex) continue;
    String value = row[datetimeIndex].toString();
    if (!isPureDate(value)) {
      return "Datetime column contains an invalid or mixed date: '$value'.";
    }
  }
  List<dynamic> newHeaders = List<dynamic>.from(table[0]);
  newHeaders[typeIndex] = "type";
  newHeaders[amountIndex] = "amount";
  newHeaders[datetimeIndex] = "datetime";
  table[0] = newHeaders;
  return const ListToCsvConverter().convert(table);
}

/// Worker for CSVTransactionFileMapperScreen.
String? _validateAndModifyTransactionCSVWorker(Map<String, dynamic> params) {
  List<String> headers = List<String>.from(params['headers'] as List<dynamic>);
  List<List<dynamic>> table = params['table'] as List<List<dynamic>>;
  final fileCurrency = params['currency'] as String;
  final currencyIndex = headers.indexOf((params['selectedCurrency'] as String?) ?? '');

  if (table.length < 2) return "CSV must have at least one data row.";

  List<List<dynamic>> dataRows = table.sublist(1);
  final fromSign = params['selectedType'] == kTypeFromSign;
  int typeIndex = fromSign ? -1 : headers.indexOf(params['selectedType'] as String);
  int amountIndex = headers.indexOf(params['selectedAmount'] as String);
  int datetimeIndex = headers.indexOf(params['selectedDatetime'] as String);
  int merchantIndex = headers.indexOf(params['selectedMerchant'] as String);
  if (datetimeIndex < 0) datetimeIndex = 0;

  if (!fromSign) {
    Set<String> uniqueTypes = {};
    for (var row in dataRows) {
      if (row.length <= typeIndex) continue;
      uniqueTypes.add(row[typeIndex].toString());
    }
    if (uniqueTypes.length >= 5) {
      return "The number of unique types (${uniqueTypes.length}) is 5 or more.";
    }
  }

  final signs = <bool>[]; // true = money out
  for (var row in dataRows) {
    if (row.length <= amountIndex) {
      signs.add(true);
      continue;
    }
    String value = row[amountIndex].toString();
    final n = normalizeAmount(value);
    if (n == null) {
      return "Amount column contains a non-numeric or mixed value: '$value'.";
    }
    final v = double.parse(n);
    signs.add(v < 0);
    row[amountIndex] = n.startsWith('-') ? n.substring(1) : n;
  }
  for (var row in dataRows) {
    if (row.length <= datetimeIndex) continue;
    String value = row[datetimeIndex].toString();
    if (!isPureDate(value)) {
      return "Datetime column contains an invalid or mixed date: '$value'.";
    }
  }
  List<dynamic> newHeaders = List<dynamic>.from(table[0]);
  if (!fromSign) newHeaders[typeIndex] = "type";
  newHeaders[amountIndex] = "amount";
  newHeaders[datetimeIndex] = "datetime";
  newHeaders[merchantIndex] = "Merchant";
  if (currencyIndex >= 0) newHeaders[currencyIndex] = "Source Currency";
  if (fromSign) newHeaders.add("type");
  // A currency column from the file keeps its cells under another name; "Currency" is the
  // checked ISO code added here (two "Currency" columns broke the chart).
  for (var h = 0; h < newHeaders.length; h++) {
    if (newHeaders[h].toString().trim().toLowerCase() == 'currency') newHeaders[h] = 'Currency (file)';
  }
  newHeaders.add("Currency");
  final out = <List<dynamic>>[newHeaders];
  for (var i = 0; i < dataRows.length; i++) {
    final row = List<dynamic>.from(dataRows[i]);
    while (row.length < table[0].length) {
      row.add('');
    }
    final cur = _rowCurrency(row, currencyIndex, fileCurrency);
    if (fromSign) row.add(signs[i] ? 'Debit' : 'Credit');
    row.add(cur);
    out.add(row);
  }
  return const ListToCsvConverter().convert(out);
}

/// Worker for CSVStatementFileMapperScreen.
String? _validateAndModifyStatementCSVWorker(Map<String, dynamic> params) {
  List<String> headers = List<String>.from(params['headers'] as List<dynamic>);
  List<List<dynamic>> table = params['table'] as List<List<dynamic>>;
  final fileCurrency = params['currency'] as String;
  final currencyIndex = headers.indexOf((params['selectedCurrency'] as String?) ?? '');

  if (table.length < 2) return "CSV must have at least one data row.";

  List<List<dynamic>> dataRows = table.sublist(1);
  int creditIndex = headers.indexOf(params['selectedCredit'] as String);
  int debitIndex = headers.indexOf(params['selectedDebit'] as String);
  int datetimeIndex = headers.indexOf(params['selectedDatetime'] as String);
  int merchantIndex = headers.indexOf(params['selectedMerchant'] as String);

  bool emptyCell(String v) => v.trim().isEmpty || v == 'null' || v.trim() == '-';

  for (var row in dataRows) {
    if (row.length <= creditIndex) continue;
    String value = row[creditIndex].toString();
    if (!emptyCell(value) && normalizeAmount(value) == null) {
      return "Credit Amount column contains a non-numeric or mixed value: '$value'.";
    }
  }
  for (var row in dataRows) {
    if (row.length <= debitIndex) continue;
    String value = row[debitIndex].toString();
    if (!emptyCell(value) && normalizeAmount(value) == null) {
      return "Debit Amount column contains a non-numeric or mixed value: '$value'.";
    }
  }
  for (var row in dataRows) {
    if (row.length <= datetimeIndex) continue;
    String value = row[datetimeIndex].toString();
    if (!isPureDate(value)) {
      return "Datetime column contains an invalid or mixed date: '$value'.";
    }
  }

  // One amount column for money in and out (signed), e.g. many European banks.
  final sameColumn = creditIndex == debitIndex;
  int indexToKeep = creditIndex < debitIndex ? creditIndex : debitIndex;
  int indexToRemove = creditIndex < debitIndex ? debitIndex : creditIndex;

  List<dynamic> origHeader = List<dynamic>.from(table[0]);
  if (!sameColumn) origHeader.removeAt(indexToRemove);
  origHeader[indexToKeep] = "type";
  origHeader.insert(indexToKeep + 1, "amount");

  int dtIndex = origHeader.indexWhere(
      (h) => h.toString().toLowerCase().contains('date') || h.toString().toLowerCase().contains('time'));
  if (dtIndex >= 0) {
    origHeader[dtIndex] = "datetime";
  }
  // A currency column from the file keeps its cells under another name; "Currency" is the
  // checked ISO code added here (two "Currency" columns broke the chart).
  for (var h = 0; h < origHeader.length; h++) {
    if (origHeader[h].toString().trim().toLowerCase() == 'currency') origHeader[h] = 'Currency (file)';
  }
  origHeader.add("Currency");

  List<List<dynamic>> newTable = [];
  newTable.add(origHeader);

  for (var row in table.sublist(1)) {
    int maxIndex = max(creditIndex, debitIndex);
    if (row.length <= maxIndex) continue;

    final cur = _rowCurrency(row, currencyIndex, fileCurrency);
    String type;
    String amount;
    if (sameColumn) {
      final n = normalizeAmount(row[creditIndex].toString());
      final v = n == null ? 0.0 : double.parse(n);
      if (v == 0) continue;
      type = v > 0 ? "Credit" : "Debit";
      amount = n!.startsWith('-') ? n.substring(1) : n;
    } else {
      String creditVal = row[creditIndex].toString();
      String debitVal = row[debitIndex].toString();
      double creditNum = emptyCell(creditVal) ? 0 : double.parse(normalizeAmount(creditVal) ?? '0').abs();
      double debitNum = emptyCell(debitVal) ? 0 : double.parse(normalizeAmount(debitVal) ?? '0').abs();

      bool creditNonZero = creditNum != 0;
      bool debitNonZero = debitNum != 0;

      if ((creditNonZero && debitNonZero) || (!creditNonZero && !debitNonZero)) {
        continue;
      }
      type = creditNonZero ? "Credit" : "Debit";
      final v = creditNonZero ? creditNum : debitNum;
      amount = v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
    }

    List<dynamic> newRow = List<dynamic>.from(row);
    if (!sameColumn) newRow.removeAt(indexToRemove);
    newRow[indexToKeep] = type;
    newRow.insert(indexToKeep + 1, amount);
    while (newRow.length < origHeader.length - 1) {
      newRow.add('');
    }
    newRow.add(cur);

    newTable.add(newRow);
  }

  // Where the merchant column ended up after removing/inserting columns.
  var mIndex = merchantIndex;
  if (!sameColumn && mIndex > indexToRemove) mIndex--;
  if (mIndex > indexToKeep) mIndex++;
  List<dynamic> newHeaders = List<dynamic>.from(newTable[0]);
  if (mIndex >= 0 && mIndex < newHeaders.length && mIndex != indexToKeep && mIndex != indexToKeep + 1) {
    newHeaders[mIndex] = "Merchant";
  }
  newTable[0] = newHeaders;
  return const ListToCsvConverter().convert(newTable);
}

// ---------- Shared UI ------------

/// Lets the user pick which column of the file holds a value.
class MappingRow extends StatelessWidget {
  final String label;
  final String? selectedValue;
  final List<String> headers;
  final ValueChanged<String?> onChanged;
  final IconData icon;
  final Color? color;

  const MappingRow({
    super.key,
    required this.label,
    required this.selectedValue,
    required this.headers,
    required this.onChanged,
    this.icon = CupertinoIcons.table,
    this.color,
  });

  Future<void> _pick(BuildContext context) async {
    final chosen = await showIosSheet<String>(
      context,
      builder: (c) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.7),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(label.replaceAll('\n', ' '), style: TS.headline, textAlign: TextAlign.center),
          ),
          Flexible(
            child: SingleChildScrollView(
              child: Section(
                children: [
                  for (final h in headers)
                    CheckTile(title: h, checked: h == selectedValue, onTap: () => Navigator.pop(c, h)),
                ],
              ),
            ),
          ),
        ]),
      ),
    );
    if (chosen != null) onChanged(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final parts = label.split('\n');
    return Tile(
      icon: icon,
      iconColor: color ?? T.tint,
      title: parts.first,
      subtitle: parts.length > 1 ? parts.sublist(1).join(' ') : null,
      value: selectedValue ?? 'Choose',
      chevron: true,
      onTap: () => _pick(context),
    );
  }
}

/// A row with a text field (e.g. the stock code).
class TextFieldRow extends StatefulWidget {
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final String? placeholder;

  const TextFieldRow({super.key, required this.label, required this.value, required this.onChanged, this.placeholder});

  @override
  State<TextFieldRow> createState() => _TextFieldRowState();
}

class _TextFieldRowState extends State<TextFieldRow> {
  late final TextEditingController _ctl = TextEditingController(text: widget.value);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(children: [
        IconBadge(CupertinoIcons.textformat, T.indigo),
        const SizedBox(width: 14),
        Text(widget.label, style: TS.body),
        const SizedBox(width: 12),
        Expanded(
          child: CupertinoTextField(
            controller: _ctl,
            placeholder: widget.placeholder ?? widget.label,
            textAlign: TextAlign.end,
            textCapitalization: TextCapitalization.characters,
            style: TS.body,
            placeholderStyle: TS.body.copyWith(color: T.label3),
            decoration: const BoxDecoration(),
            onChanged: widget.onChanged,
          ),
        ),
      ]),
    );
  }
}

/// The first rows of the file, so the user can see which column is which.
class _Preview extends StatelessWidget {
  final List<String> headers;
  final List<List<dynamic>> table;
  const _Preview({required this.headers, required this.table});

  @override
  Widget build(BuildContext context) {
    final rows = table.skip(1).take(3).toList();
    TextStyle cell(bool head) => TextStyle(
        fontSize: 12, fontWeight: head ? FontWeight.w600 : FontWeight.w400, color: head ? T.label : T.label2);
    return Section(
      header: 'Preview',
      footer: '${max(0, table.length - 1)} rows found in the file.',
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(12),
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            children: [
              TableRow(children: [
                for (final h in headers)
                  Padding(padding: const EdgeInsets.fromLTRB(4, 2, 16, 8), child: Text(h, style: cell(true))),
              ]),
              for (final r in rows)
                TableRow(children: [
                  for (var i = 0; i < headers.length; i++)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
                      child: Text(i < r.length ? '${r[i]}' : '',
                          style: cell(false), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                ]),
            ],
          ),
        ),
      ],
    );
  }
}

class _MapperScaffold extends StatelessWidget {
  final String title;
  final String intro;
  final List<String> headers;
  final List<List<dynamic>> table;
  final List<Widget> rows;
  final VoidCallback onImport;
  final bool aiBusy;
  final bool aiFilled;
  final String? footer;
  const _MapperScaffold({
    required this.title,
    required this.intro,
    required this.headers,
    required this.table,
    required this.rows,
    required this.onImport,
    this.aiBusy = false,
    this.aiFilled = false,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    return LargeTitlePage(
      title: title,
      bottomBar: BottomActionBar(children: [
        PrimaryButton('Import', icon: CupertinoIcons.arrow_down_doc_fill, onPressed: aiBusy ? null : onImport),
      ]),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gap.page + 4, 0, Gap.page + 4, Gap.s),
            child: Text(intro, style: TS.subhead.copyWith(color: T.label2)),
          ),
        ),
        SliverToBoxAdapter(
          child: Section(
            header: 'Columns',
            dividerIndent: 60,
            footer: footer,
            headerTrailing: aiBusy
                ? Row(mainAxisSize: MainAxisSize.min, children: [
                    const CupertinoActivityIndicator(radius: 7),
                    const SizedBox(width: 6),
                    Text('AI is reading the file…', style: TS.footnote),
                  ])
                : aiFilled
                    ? Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(CupertinoIcons.sparkles, size: 13, color: T.purple),
                        const SizedBox(width: 4),
                        Text('Filled in by AI · check them', style: TS.footnote.copyWith(color: T.purple)),
                      ])
                    : null,
            children: rows,
          ),
        ),
        SliverToBoxAdapter(child: _Preview(headers: headers, table: table)),
      ],
    );
  }
}

void _showImportError(BuildContext context, String message) {
  showIosAlert(context, title: "Import Error", message: message);
}

/// The "Currency" row of an import: found in the file (or the app currency), changeable.
class _CurrencyRow extends StatelessWidget {
  final String code;
  final String? column;
  final bool detected;
  final ValueChanged<String> onChanged;
  const _CurrencyRow({required this.code, required this.column, required this.detected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Tile(
      icon: CupertinoIcons.money_euro_circle_fill,
      iconColor: T.teal,
      title: 'Currency',
      subtitle: column != null
          ? 'From the "$column" column'
          : detected
              ? 'Found in the file'
              : 'Not in the file: your currency',
      value: code,
      chevron: true,
      onTap: () async {
        final c = await pickCurrency(context, title: 'Currency of this file', current: code,
            subtitle: 'Amounts in another currency than yours (${appCurrencyCode()}) are converted with each day\'s rate.');
        if (c != null) onChanged(c);
      },
    );
  }
}

/// Shared state for the import screens: file currency and AI suggestions.
mixin _ImportAssist<W extends StatefulWidget> on State<W> {
  late String fileCurrency;
  String? currencyColumn;
  bool currencyDetected = false;
  bool aiBusy = false;
  bool aiFilled = false;

  void detectCurrency(List<String> headers, List<List<dynamic>> table) {
    final d = detectFileCurrency(headers, table, appCurrencyCode());
    fileCurrency = d.code ?? appCurrencyCode();
    currencyColumn = d.column;
    currencyDetected = d.code != null;
  }

  /// Asks AI which column is which, then [apply] sets the choices.
  Future<void> aiMap({
    required List<String> headers,
    required List<List<dynamic>> table,
    required Map<String, String> fields,
    Map<String, List<String>> extraChoices = const {},
    required void Function(Map<String, String> m) apply,
  }) async {
    await Future<void>.delayed(Duration.zero); // after the first frame (setState isn't allowed in initState)
    if (!mounted || !AiTools.available) return;
    setState(() => aiBusy = true);
    try {
      final ask = {
        ...fields,
        if (currencyColumn == null)
          '_currency': 'column holding the currency code or symbol of each row (EUR, INR, \$…), only if the file has one',
      };
      final m = await AiTools.mapColumns(headers: headers, table: table, fields: ask, extraChoices: extraChoices);
      if (mounted && m.isNotEmpty) {
        setState(() {
          final cc = m.remove('_currency');
          if (cc != null && currencyColumn == null) {
            // Use it only if its cells really name currencies.
            final i = headers.indexOf(cc);
            final codes = <String>{
              for (final r in table.skip(1).take(50))
                if (i >= 0 && i < r.length)
                  if (currencyInText('${r[i]}', appCurrencyCode()) case final c?) c,
            };
            if (codes.isNotEmpty) {
              currencyColumn = cc;
              currencyDetected = true;
              if (codes.length == 1) fileCurrency = codes.first;
            }
          }
          apply(m);
          aiFilled = true;
        });
      }
    } catch (_) {
      // keep the guesses made without AI
    } finally {
      if (mounted) setState(() => aiBusy = false);
    }
  }
}

/// CSVStockPriceFileMapperScreen: Maps CSV columns.
class CSVStockPriceFileMapperScreen extends StatefulWidget {
  final List<String> headers;
  final List<List<dynamic>> csvTable;
  const CSVStockPriceFileMapperScreen({super.key, required this.headers, required this.csvTable});

  @override
  State<CSVStockPriceFileMapperScreen> createState() => _CSVStockPriceFileMapperScreenState();
}

class _CSVStockPriceFileMapperScreenState extends State<CSVStockPriceFileMapperScreen>
    with _ImportAssist<CSVStockPriceFileMapperScreen> {
  String? selectedType;
  String? selectedAmount;
  String? selectedDatetime;
  late final List<String> _shownHeaders = List<String>.from(widget.headers);

  @override
  void initState() {
    super.initState();
    detectCurrency(widget.headers, widget.csvTable);
    selectedType = widget.headers.firstWhere((h) => h.toLowerCase().contains('type'), orElse: () => widget.headers[0]);
    selectedAmount = widget.headers.firstWhere(
        (h) => h.toLowerCase().contains('close') || h.toLowerCase().contains('amount') || h.toLowerCase().contains('price'),
        orElse: () => widget.headers[0]);
    selectedDatetime = widget.headers.firstWhere(
      (h) => h.toLowerCase().contains('date') || h.toLowerCase().contains('time'),
      orElse: () => widget.headers[0],
    );
    aiMap(
      headers: widget.headers,
      table: widget.csvTable,
      fields: const {'date': 'date of the price', 'price': 'closing price of the stock'},
      apply: (m) {
        selectedDatetime = m['date'] ?? selectedDatetime;
        selectedAmount = m['price'] ?? selectedAmount;
      },
    );
  }

  Future<void> _importCSV() async {
    // Add "Type" column (ie stock name) with selectedType value entered by user
    List<List<dynamic>> newTable = widget.csvTable;
    for (int i = 0; i < widget.csvTable.length; i++) {
      if (i == 0) {
        newTable[i].add("type");
      } else {
        newTable[i].add(selectedType);
      }
    }
    List<String> newHeaders = widget.headers;
    newHeaders.add("type");

    String? result = await runWithLoading(context, () async {
      return await compute(_validateAndModifyStockPriceCSVWorker, {
        'headers': newHeaders,
        'table': newTable,
        'selectedAmount': selectedAmount,
        'selectedDatetime': selectedDatetime,
        'selectedType': "type",
      });
    });
    if (!mounted) return;
    if (result == null ||
        result.startsWith("The number") ||
        result.startsWith("Amount") ||
        result.startsWith("Datetime") ||
        result.contains("invalid")) {
      _showImportError(context, result ?? "Unknown error.");
    } else {
      Navigator.pop(context, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _MapperScaffold(
      title: "Map Columns",
      intro: "Which columns hold the date and closing price? The stock code names the line in the chart.",
      headers: _shownHeaders,
      table: widget.csvTable,
      onImport: _importCSV,
      aiBusy: aiBusy,
      aiFilled: aiFilled,
      rows: [
        TextFieldRow(label: "Stock Code", value: "", placeholder: "e.g. INFY", onChanged: (v) => selectedType = v),
        MappingRow(
          label: "Datetime",
          icon: CupertinoIcons.calendar,
          color: T.red,
          selectedValue: selectedDatetime,
          headers: _shownHeaders,
          onChanged: (v) => setState(() => selectedDatetime = v),
        ),
        MappingRow(
          label: "Amount",
          icon: CupertinoIcons.money_dollar,
          color: T.green,
          selectedValue: selectedAmount,
          headers: _shownHeaders,
          onChanged: (v) => setState(() => selectedAmount = v),
        ),
      ],
    );
  }
}

/// CSVTransactionFileMapperScreen: Maps CSV columns.
class CSVTransactionFileMapperScreen extends StatefulWidget {
  final List<String> headers;
  final List<List<dynamic>> csvTable;
  const CSVTransactionFileMapperScreen({super.key, required this.headers, required this.csvTable});

  @override
  State<CSVTransactionFileMapperScreen> createState() => _CSVTransactionFileMapperScreenState();
}

class _CSVTransactionFileMapperScreenState extends State<CSVTransactionFileMapperScreen>
    with _ImportAssist<CSVTransactionFileMapperScreen> {
  String? selectedType;
  String? selectedAmount;
  String? selectedDatetime;
  String? selectedMerchant;

  List<String> get _typeChoices => [kTypeFromSign, ...widget.headers];

  @override
  void initState() {
    super.initState();
    detectCurrency(widget.headers, widget.csvTable);
    final h = widget.headers;
    String? find(bool Function(String) f) {
      for (final x in h) {
        if (f(x.toLowerCase())) return x;
      }
      return null;
    }

    selectedAmount = find((x) => x.contains('amount') || x.contains('betrag') || x.contains('value')) ?? h[0];
    selectedType = find((x) => x.contains('type')) ?? kTypeFromSign;
    selectedDatetime = find((x) => x.contains('date') || x.contains('time') || x.contains('datum')) ?? h[0];
    selectedMerchant = find((x) =>
            x.contains('merchant') || x.contains('payee') || x.contains('description') || x.contains('narration') ||
            x.contains('name') || x.contains('empfänger') || x.contains('verwendungszweck')) ??
        h[0];
    aiMap(
      headers: h,
      table: widget.csvTable,
      fields: const {
        'date': 'date (and time) of the transaction',
        'type': 'column saying money in/out (e.g. Credit/Debit), or a name for each line (e.g. stock name)',
        'amount': 'the amount',
        'merchant': 'who was paid or who paid (merchant, payee, description)',
      },
      extraChoices: const {
        'type': [kTypeFromSign],
      },
      apply: (m) {
        selectedDatetime = m['date'] ?? selectedDatetime;
        selectedType = m['type'] ?? selectedType;
        selectedAmount = m['amount'] ?? selectedAmount;
        selectedMerchant = m['merchant'] ?? selectedMerchant;
      },
    );
  }

  Future<void> _importCSV() async {
    String? result = await runWithLoading(context, () async {
      return await compute(_validateAndModifyTransactionCSVWorker, {
        'headers': widget.headers,
        'table': widget.csvTable,
        'selectedAmount': selectedAmount,
        'selectedDatetime': selectedDatetime,
        'selectedType': selectedType,
        'selectedMerchant': selectedMerchant,
        'currency': fileCurrency,
        'selectedCurrency': currencyColumn,
      });
    });
    if (!mounted) return;
    if (result == null ||
        result.startsWith("The number") ||
        result.startsWith("Amount") ||
        result.startsWith("Datetime") ||
        result.contains("invalid")) {
      _showImportError(context, result ?? "Unknown error.");
    } else {
      Navigator.pop(context, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _MapperScaffold(
      title: "Map Columns",
      intro: "Pick the column for each value. A line is drawn for every different Type "
          "(e.g. Credit / Debit, or a stock name).",
      headers: widget.headers,
      table: widget.csvTable,
      onImport: _importCSV,
      aiBusy: aiBusy,
      aiFilled: aiFilled,
      footer: 'No Type column? Choose "$kTypeFromSign": negative amounts become money out, positive money in.',
      rows: [
        MappingRow(
          label: "Datetime*",
          icon: CupertinoIcons.calendar,
          color: T.red,
          selectedValue: selectedDatetime,
          headers: widget.headers,
          onChanged: (v) => setState(() => selectedDatetime = v),
        ),
        MappingRow(
          label: "Type*",
          icon: CupertinoIcons.arrow_up_arrow_down,
          color: T.orange,
          selectedValue: selectedType,
          headers: _typeChoices,
          onChanged: (v) => setState(() => selectedType = v),
        ),
        MappingRow(
          label: "Amount*",
          icon: CupertinoIcons.money_dollar,
          color: T.green,
          selectedValue: selectedAmount,
          headers: widget.headers,
          onChanged: (v) => setState(() => selectedAmount = v),
        ),
        MappingRow(
          label: "Merchant / 2nd Party\nNeeded for categories and Ask AI",
          icon: CupertinoIcons.building_2_fill,
          color: T.purple,
          selectedValue: selectedMerchant,
          headers: widget.headers,
          onChanged: (v) => setState(() => selectedMerchant = v),
        ),
        _CurrencyRow(
          code: fileCurrency,
          column: currencyColumn,
          detected: currencyDetected,
          onChanged: (c) => setState(() {
            fileCurrency = c;
            currencyColumn = null;
          }),
        ),
      ],
    );
  }
}

/// CSVStatementFileMapperScreen: Maps columns for Account/Card Transactions.
class CSVStatementFileMapperScreen extends StatefulWidget {
  final List<String> headers;
  final List<List<dynamic>> csvTable;
  const CSVStatementFileMapperScreen({super.key, required this.headers, required this.csvTable});

  @override
  State<CSVStatementFileMapperScreen> createState() => _CSVStatementFileMapperScreenState();
}

class _CSVStatementFileMapperScreenState extends State<CSVStatementFileMapperScreen>
    with _ImportAssist<CSVStatementFileMapperScreen> {
  String? selectedCredit;
  String? selectedDebit;
  String? selectedDatetime;
  String? selectedMerchant;

  @override
  void initState() {
    super.initState();
    detectCurrency(widget.headers, widget.csvTable);
    // Best guesses (the user can change them).
    final h = widget.headers;
    String guess(bool Function(String) f) => h.firstWhere((x) => f(x.toLowerCase()), orElse: () => h.first);
    selectedDatetime = guess((x) => x.contains('date') || x.contains('time') || x.contains('datum'));
    final amount = guess((x) => x.contains('amount') || x.contains('betrag'));
    selectedCredit = guess((x) => x.contains('credit') || x.contains('deposit') || x == 'cr' || x.contains('haben') || x == amount.toLowerCase());
    selectedDebit = guess((x) => x.contains('debit') || x.contains('withdrawal') || x == 'dr' || x.contains('soll') || x == amount.toLowerCase());
    selectedMerchant = guess((x) =>
        x.contains('narration') || x.contains('description') || x.contains('particular') || x.contains('remark') ||
        x.contains('payee') || x.contains('empfänger') || x.contains('verwendungszweck'));
    aiMap(
      headers: h,
      table: widget.csvTable,
      fields: const {
        'date': 'transaction date',
        'credit': 'money in (deposits). If one signed amount column holds both, give that column',
        'debit': 'money out (withdrawals). If one signed amount column holds both, give that same column',
        'merchant': 'description / narration / payee',
      },
      apply: (m) {
        selectedDatetime = m['date'] ?? selectedDatetime;
        selectedCredit = m['credit'] ?? selectedCredit;
        selectedDebit = m['debit'] ?? selectedDebit;
        selectedMerchant = m['merchant'] ?? selectedMerchant;
      },
    );
  }

  Future<void> _importCSV() async {
    String? result = await runWithLoading(context, () async {
      return await compute(_validateAndModifyStatementCSVWorker, {
        'headers': widget.headers,
        'table': widget.csvTable,
        'selectedCredit': selectedCredit,
        'selectedDebit': selectedDebit,
        'selectedDatetime': selectedDatetime,
        'selectedMerchant': selectedMerchant,
        'currency': fileCurrency,
        'selectedCurrency': currencyColumn,
      });
    });
    if (!mounted) return;
    if (result == null ||
        result.startsWith("Credit") ||
        result.startsWith("Debit") ||
        result.startsWith("Datetime") ||
        result.contains("invalid")) {
      _showImportError(context, result ?? "Unknown error.");
    } else {
      Navigator.pop(context, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _MapperScaffold(
      title: "Map Statement",
      intro: "Pick the date, money in, money out and description columns of your bank or card statement.",
      headers: widget.headers,
      table: widget.csvTable,
      onImport: _importCSV,
      aiBusy: aiBusy,
      aiFilled: aiFilled,
      footer: 'One amount column with + and −? Pick it for both Credit and Debit.',
      rows: [
        MappingRow(
          label: "Datetime*",
          icon: CupertinoIcons.calendar,
          color: T.red,
          selectedValue: selectedDatetime,
          headers: widget.headers,
          onChanged: (v) => setState(() => selectedDatetime = v),
        ),
        MappingRow(
          label: "Credit Amount*",
          icon: CupertinoIcons.arrow_down_circle_fill,
          color: T.green,
          selectedValue: selectedCredit,
          headers: widget.headers,
          onChanged: (v) => setState(() => selectedCredit = v),
        ),
        MappingRow(
          label: "Debit Amount*",
          icon: CupertinoIcons.arrow_up_circle_fill,
          color: T.orange,
          selectedValue: selectedDebit,
          headers: widget.headers,
          onChanged: (v) => setState(() => selectedDebit = v),
        ),
        MappingRow(
          label: "Merchant / 2nd Party\nNeeded for categories and Ask AI",
          icon: CupertinoIcons.building_2_fill,
          color: T.purple,
          selectedValue: selectedMerchant,
          headers: widget.headers,
          onChanged: (v) => setState(() => selectedMerchant = v),
        ),
        _CurrencyRow(
          code: fileCurrency,
          column: currencyColumn,
          detected: currencyDetected,
          onChanged: (c) => setState(() {
            fileCurrency = c;
            currencyColumn = null;
          }),
        ),
      ],
    );
  }
}
