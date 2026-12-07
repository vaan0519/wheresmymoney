import 'dart:math';

import 'package:csv/csv.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../import/table_tools.dart';
import '../theme.dart';
import '../ui/ios.dart';

// ---------- Workers (run in a background isolate) ------------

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
    if (!isPureAmount(value)) {
      return "Amount column contains a non-numeric or mixed value: '$value'.";
    }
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

  if (table.length < 2) return "CSV must have at least one data row.";

  List<List<dynamic>> dataRows = table.sublist(1);
  int typeIndex = headers.indexOf(params['selectedType'] as String);
  int amountIndex = headers.indexOf(params['selectedAmount'] as String);
  int datetimeIndex = headers.indexOf(params['selectedDatetime'] as String);
  int merchantIndex = headers.indexOf(params['selectedMerchant'] as String);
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
    if (!isPureAmount(value)) {
      return "Amount column contains a non-numeric or mixed value: '$value'.";
    }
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
  newHeaders[merchantIndex] = "Merchant";
  table[0] = newHeaders;
  return const ListToCsvConverter().convert(table);
}

/// Worker for CSVStatementFileMapperScreen.
String? _validateAndModifyStatementCSVWorker(Map<String, dynamic> params) {
  List<String> headers = List<String>.from(params['headers'] as List<dynamic>);
  List<List<dynamic>> table = params['table'] as List<List<dynamic>>;

  if (table.length < 2) return "CSV must have at least one data row.";

  List<List<dynamic>> dataRows = table.sublist(1);
  int creditIndex = headers.indexOf(params['selectedCredit'] as String);
  int debitIndex = headers.indexOf(params['selectedDebit'] as String);
  int datetimeIndex = headers.indexOf(params['selectedDatetime'] as String);
  int merchantIndex = headers.indexOf(params['selectedMerchant'] as String);

  for (var row in dataRows) {
    if (row.length <= creditIndex) continue;
    String value = row[creditIndex].toString();
    if (!isPureAmount(value) && value != 'null') {
      return "Credit Amount column contains a non-numeric or mixed value: '$value'.";
    }
  }
  for (var row in dataRows) {
    if (row.length <= debitIndex) continue;
    String value = row[debitIndex].toString();
    if (!isPureAmount(value) && value != 'null') {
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

  int indexToKeep = creditIndex < debitIndex ? creditIndex : debitIndex;
  int indexToRemove = creditIndex < debitIndex ? debitIndex : creditIndex;

  List<dynamic> origHeader = List<dynamic>.from(table[0]);
  origHeader.removeAt(indexToRemove);
  origHeader[indexToKeep] = "type";
  origHeader.insert(indexToKeep + 1, "amount");

  int dtIndex = origHeader.indexWhere(
      (h) => h.toString().toLowerCase().contains('date') || h.toString().toLowerCase().contains('time'));
  if (dtIndex >= 0) {
    origHeader[dtIndex] = "datetime";
  }

  List<List<dynamic>> newTable = [];
  newTable.add(origHeader);

  for (var row in table.sublist(1)) {
    int maxIndex = max(creditIndex, debitIndex);
    if (row.length <= maxIndex) continue;

    String creditVal = row[creditIndex].toString();
    String debitVal = row[debitIndex].toString();

    double creditNum =
        (creditVal == 'null' || creditVal.trim() == "") ? 0 : double.tryParse(creditVal.replaceAll(',', '')) ?? 0;
    double debitNum =
        (debitVal == 'null' || debitVal.trim() == "") ? 0 : double.tryParse(debitVal.replaceAll(',', '')) ?? 0;

    bool creditNonZero = creditNum != 0;
    bool debitNonZero = debitNum != 0;

    if ((creditNonZero && debitNonZero) || (!creditNonZero && !debitNonZero)) {
      continue;
    }

    String type = creditNonZero ? "Credit" : "Debit";
    String amount = creditNonZero ? creditVal : debitVal;

    List<dynamic> newRow = List<dynamic>.from(row);
    newRow.removeAt(indexToRemove);
    newRow[indexToKeep] = type;
    newRow.insert(indexToKeep + 1, amount);

    newTable.add(newRow);
  }

  List<dynamic> newHeaders = List<dynamic>.from(newTable[0]);
  newHeaders[merchantIndex] = "Merchant";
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
  const _MapperScaffold({
    required this.title,
    required this.intro,
    required this.headers,
    required this.table,
    required this.rows,
    required this.onImport,
  });

  @override
  Widget build(BuildContext context) {
    return AdBackScope(
      child: LargeTitlePage(
        title: title,
        bottomBar: BottomActionBar(children: [
          PrimaryButton('Import', icon: CupertinoIcons.arrow_down_doc_fill, onPressed: onImport),
        ]),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(intro, style: TS.subhead.copyWith(color: T.label2, height: 1.4)),
            ),
          ),
          SliverToBoxAdapter(child: Section(header: 'Required columns', children: rows)),
          SliverToBoxAdapter(child: _Preview(headers: headers, table: table)),
        ],
      ),
    );
  }
}

void _showImportError(BuildContext context, String message) {
  showIosAlert(context, title: "Import Error", message: message);
}

// ---------- Screens ------------

/// CSVStockPriceFileMapperScreen: Maps CSV columns.
class CSVStockPriceFileMapperScreen extends StatefulWidget {
  final List<String> headers;
  final List<List<dynamic>> csvTable;
  const CSVStockPriceFileMapperScreen({super.key, required this.headers, required this.csvTable});

  @override
  State<CSVStockPriceFileMapperScreen> createState() => _CSVStockPriceFileMapperScreenState();
}

class _CSVStockPriceFileMapperScreenState extends State<CSVStockPriceFileMapperScreen> {
  String? selectedType;
  String? selectedAmount;
  String? selectedDatetime;
  late final List<String> _shownHeaders = List<String>.from(widget.headers);

  @override
  void initState() {
    super.initState();
    selectedType = widget.headers.firstWhere((h) => h.toLowerCase().contains('type'), orElse: () => widget.headers[0]);
    selectedAmount =
        widget.headers.firstWhere((h) => h.toLowerCase().contains('amount'), orElse: () => widget.headers[0]);
    selectedDatetime = widget.headers.firstWhere(
      (h) => h.toLowerCase().contains('date') || h.toLowerCase().contains('time'),
      orElse: () => widget.headers[0],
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
      intro: "Tell Where's My Money which columns hold the date and closing price. "
          "The stock code names the line in the chart.",
      headers: _shownHeaders,
      table: widget.csvTable,
      onImport: _importCSV,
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

class _CSVTransactionFileMapperScreenState extends State<CSVTransactionFileMapperScreen> {
  String? selectedType;
  String? selectedAmount;
  String? selectedDatetime;
  String? selectedMerchant;

  @override
  void initState() {
    super.initState();
    selectedType = widget.headers.firstWhere((h) => h.toLowerCase().contains('type'), orElse: () => widget.headers[0]);
    selectedAmount =
        widget.headers.firstWhere((h) => h.toLowerCase().contains('amount'), orElse: () => widget.headers[0]);
    selectedDatetime = widget.headers.firstWhere(
      (h) => h.toLowerCase().contains('date') || h.toLowerCase().contains('time'),
      orElse: () => widget.headers[0],
    );
    selectedMerchant = widget.headers.firstWhere(
      (h) => h.toLowerCase().contains('merchant'),
      orElse: () => widget.headers[0],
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
      intro: "Pick the columns for each value. A line is drawn for every different Type "
          "(e.g. Credit / Debit, or a stock name).",
      headers: widget.headers,
      table: widget.csvTable,
      onImport: _importCSV,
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
          headers: widget.headers,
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

class _CSVStatementFileMapperScreenState extends State<CSVStatementFileMapperScreen> {
  String? selectedCredit;
  String? selectedDebit;
  String? selectedDatetime;
  String? selectedMerchant;

  @override
  void initState() {
    super.initState();
    // Best guesses (the user can change them).
    final h = widget.headers;
    String guess(bool Function(String) f) => h.firstWhere((x) => f(x.toLowerCase()), orElse: () => h.first);
    selectedDatetime = guess((x) => x.contains('date') || x.contains('time'));
    selectedCredit = guess((x) => x.contains('credit') || x.contains('deposit') || x == 'cr');
    selectedDebit = guess((x) => x.contains('debit') || x.contains('withdrawal') || x == 'dr');
    selectedMerchant =
        guess((x) => x.contains('narration') || x.contains('description') || x.contains('particular') || x.contains('remark'));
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
      ],
    );
  }
}
