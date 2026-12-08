import 'dart:async';
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_storage/get_storage.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';

import '../ai/ai_service.dart';
import '../ai/ai_tools.dart';
import '../ai/rag/ledger.dart';
import '../currency_helper.dart';
import '../globals.dart';
import '../import/table_tools.dart';
import '../theme.dart';
import '../transaction_parser.dart' show TransactionParser;
import '../ui/ios.dart';
import '../widgets/time_series_chart.dart';
import 'ask_tab.dart';
import 'home_drawer.dart';
import 'mapper_screens.dart';
import 'selection_screen.dart';
import 'settings_screen.dart';
import 'currency_picker.dart';

/// The app's main screen: Overview (insights + chart), Ask AI, Charts (import,
/// create, saved charts) and Settings, with an iOS-style frosted tab bar.
/// It owns the open chart's data, as the old HomeScreen did.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // Staging data fetched from sms, saved chart etc. This is converted to chartDates/Values/Types etc used in building chart.
  String csvData = "No data imported.";

  // Used for saving/fetching saved charts.
  final storage = GetStorage();
  Map<String, String> savedCsvs = {};
  String? selectedSavedCsv;

  // State variables for the chart data.
  List<DateTime> chartDates = [];
  List<double> chartValues = [];
  List<String> chartTypes = [];
  Map<String, List<dynamic>> extraData = {};
  String selectedSummaryMode = "Transaction";

  // Used to track latest importSource ie sms/statement/spreadsheet/saved/custom.
  String importSource = "";

  // UI state
  bool _busy = false;
  String? _busyLabel;
  int _chartVersion = 0;
  Map<String, List<dynamic>>? _chartData; // the same map is handed to the chart until the data changes
  Ledger _ledger = Ledger.empty;
  bool _hasCustom = false;

  String get appBarTitle {
    if (importSource == "sms") {
      return "Your SMS Transactions";
    } else if (importSource == "statement") {
      return "Your Statement Transactions";
    } else if (importSource == "transaction") {
      return "Your Spreadsheet Data";
    } else if (importSource == "stockprice") {
      return "Your Stock Price Data";
    } else if (importSource == "saved" && selectedSavedCsv != null) {
      return selectedSavedCsv!;
    } else if (importSource == "custom") {
      return "Create New Chart";
    }
    return "Where's My Money?";
  }

  @override
  void initState() {
    super.initState();

    // The currency is set in main() from where the phone is (or the user's choice).

    Map<String, dynamic>? storedCsvs = storage.read('saved_csvs');
    if (storedCsvs != null) {
      savedCsvs = storedCsvs.map((key, value) => MapEntry(key, value.toString()));
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => _withBusy(_loadLastState, label: 'Opening…'));
  }

  // ---------------------------------------------------------------------------
  // Busy cover (replaces the old loading dialog that also closed the drawer)
  // ---------------------------------------------------------------------------

  Future<void> _withBusy(Future<void> Function() task, {String? label}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyLabel = label;
    });
    try {
      await task();
    } catch (e) {
      scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(content: Text("Something went wrong: $e")));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String msg) => scaffoldMessengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));

  // ---------------------------------------------------------------------------
  // Chart data
  // ---------------------------------------------------------------------------

  /// Call whenever the chart's inputs change: it gets fresh data and Insights/Ask AI are rebuilt.
  void _chartChanged() {
    _chartVersion++;
    _chartData = null;
    _rebuildLedger();
  }

  void _rebuildLedger() {
    _ledger = Ledger.build(
      name: appBarTitle,
      dates: chartDates,
      values: chartValues,
      types: chartTypes,
      extra: extraData,
      stockMode: selectedSummaryMode == "Stock",
    );
    _hasCustom = CustomTransactionStorage.load(appBarTitle).isNotEmpty;
    // Whatever chart is open (imported, saved, restored at start, edited): let AI
    // fill missing categories in the background when Ask AI is set up and allowed.
    if (_ledger.txns.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _aiCategorize();
      });
    }
  }

  Map<String, List<dynamic>> _dataForChart() {
    final cached = _chartData;
    if (cached != null) return cached;
    // The data is already sorted by date in _parseCsvDataForChartBuild.
    final m = <String, List<dynamic>>{
      'dates': List<DateTime>.from(chartDates),
      'values': List<double>.from(chartValues),
      'types': List<String>.from(chartTypes),
    };
    extraData.forEach((k, v) => m[k] = List<dynamic>.from(v));
    return _chartData = m;
  }

  Future<void> _loadLastState() async {
    String? method = storage.read('last_import_method');
    if (method != null) {
      if (method == "sms") {
        List<dynamic>? savedAccounts = storage.read('selected_accounts');
        List<dynamic>? savedCards = storage.read('selected_cards');
        List<Map<String, String>> transactions = await TransactionParser.fetchTransactions();
        List<Map<String, String>> filtered = _filterTransactionsOnAccountCardSelection(transactions,
            savedAccounts?.map((e) => e.toString()).toList(), savedCards?.map((e) => e.toString()).toList());
        // SMS in other currencies are shown in the app currency (last known rate, so opening stays quick).
        AiTools.applySmsReads(filtered);
        await Converter.convertRows(filtered, to: appCurrencyCode(), keepSource: true, quick: true);
        _lastSms = filtered;
        String csv = await TransactionParser.exportToCSV(filtered);
        csvData = csv;
        importSource = "sms";
        _parseCsvDataForChartBuild();
      } else if (method == "saved") {
        String? lastSaved = storage.read('selected_saved_csv');
        if (lastSaved != null && savedCsvs.containsKey(lastSaved)) {
          selectedSavedCsv = lastSaved;
          csvData = savedCsvs[lastSaved]!;
          importSource = "saved";
          _parseCsvDataForChartBuild();
        } else if (savedCsvs.isNotEmpty) {
          String firstKey = savedCsvs.keys.first;
          selectedSavedCsv = firstKey;
          csvData = savedCsvs[firstKey]!;
          importSource = "saved";
          _parseCsvDataForChartBuild();
        }
      } else if (method == "custom") {
        String? lastCsv = storage.read('last_csv_data');
        csvData = (lastCsv != null && lastCsv.isNotEmpty) ? lastCsv : "";
        importSource = "custom";
        _parseCsvDataForChartBuild();
      } else if (method == "statement" || method == "transaction" || method == "stockprice" || method == "spreadsheet") {
        if (method == "stockprice") selectedSummaryMode = "Stock";
        String? lastCsv = storage.read('last_csv_data');
        if (lastCsv != null && lastCsv.isNotEmpty) {
          csvData = lastCsv;
          importSource = method == "spreadsheet" ? "transaction" : method;
          _parseCsvDataForChartBuild(performDatetimeAscendingOrderCheck: true);
        }
      }
    }
    if (mounted) setState(_chartChanged);
    if (importSource == "sms") WidgetsBinding.instance.addPostFrameCallback((_) => _aiReadSms());
  }

  /// SMS transactions of the open chart (converted, with "_sms" bodies) for AI to re-read.
  List<Map<String, String>>? _lastSms;
  bool _readingSms = false;

  /// Lets AI read the open chart's SMS once (cached): a cleaner merchant for each,
  /// and drops OTPs/offers the rules took for payments. Then the chart and its
  /// categories are rebuilt from the new merchants.
  Future<void> _aiReadSms({bool manual = false}) async {
    final txns = _lastSms;
    if (_readingSms || txns == null || importSource != "sms") {
      if (manual && importSource != "sms") _snack('Open your Bank SMS chart first.');
      return;
    }
    await ai.load();
    if (!ai.isReady) {
      if (manual) _snack('Set up Ask AI first: Settings → Ask AI.');
      return;
    }
    if (!manual && !AiTools.assist) return;
    final sms = <String, String>{
      for (final t in txns)
        if ((t['_sms'] ?? '').isNotEmpty) AiTools.smsKey(t['datetime'] ?? '', t['_sms']!): t['_sms']!
    };
    final known = AiTools.smsReads();
    final todo = sms.keys.where((k) => !known.containsKey(k)).length;
    if (todo == 0) {
      if (manual) _snack('AI has already read these SMS.');
      return;
    }
    _readingSms = true;
    _snack('✨ AI is reading $todo SMS to find merchants…');
    try {
      final reads = await AiTools.readSms(sms);
      final changed = AiTools.applySmsReads(txns, reads);
      if (!mounted || !identical(txns, _lastSms) || importSource != "sms") return;
      if (changed > 0) {
        csvData = await TransactionParser.exportToCSV(txns);
        _parseCsvDataForChartBuild();
        setState(_chartChanged); // new merchants → categories are worked out again (AI fills the rest)
        _snack('✨ AI fixed $changed SMS transactions.');
      } else if (manual) {
        _snack('AI found nothing to fix.');
      }
    } catch (e) {
      if (manual) _snack('AI error: ${'$e'.replaceFirst('Exception: ', '')}');
    } finally {
      _readingSms = false;
    }
  }

  /// Remembers the current CSV so the chart comes back after a restart.
  void _rememberCsv() {
    if (csvData.isNotEmpty && csvData != "No data imported.") storage.write('last_csv_data', csvData);
  }

  /// While importing from SMS, filter transactions based on user selected accounts and cards in the Selection Screen.
  List<Map<String, String>> _filterTransactionsOnAccountCardSelection(
      List<Map<String, String>> transactions, List<String>? selectedAccounts, List<String>? selectedCards) {
    if ((selectedAccounts == null || selectedAccounts.isEmpty) && (selectedCards == null || selectedCards.isEmpty)) {
      return transactions;
    }
    return transactions.where((txn) {
      String type = txn["Acc Type"] ?? "";
      String number = txn["Acc No"] ?? "";
      if (type == "ACCOUNT") {
        return selectedAccounts?.contains(number) ?? false;
      } else if (type == "CARD") {
        return selectedCards?.contains(number) ?? false;
      }
      return false;
    }).toList();
  }

  bool _tryFixDatesIfNotAscending({
    required List<DateTime> dates,
    required List<List<dynamic>> rows,
    required int datetimeIndex,
    required List<dynamic> headers,
    required List<double> values,
    required Function clearChartData,
  }) {
    bool isAscending(List<DateTime> dates) {
      for (int i = 0; i < dates.length - 1; i++) {
        if (dates[i].isAfter(dates[i + 1])) {
          return false;
        }
      }
      return true;
    }

    if (!isAscending(dates)) {
      dates.clear();
      List<DateTime> reparsedDates = [];

      for (int r = 1; r < rows.length; r++) {
        List<dynamic> row = rows[r];
        if (row.length < headers.length) continue;
        String dateStr = row[datetimeIndex].toString();

        DateTime? reparsed;

        if (RegExp(r'^\d{4}-\d{2}-\d{2}T').hasMatch(dateStr)) {
          try {
            reparsed = DateFormat('yyyy-dd-MMTHH:mm:ss.SSS').parseStrict(dateStr);
          } catch (_) {}

          if (reparsed == null) {
            try {
              String yyyy = dateStr.substring(0, 4);
              String part1 = dateStr.substring(8, 10); // day
              String part2 = dateStr.substring(5, 7); // month
              String rest = dateStr.substring(10);
              String corrected = "$yyyy-$part2-$part1$rest";
              reparsed = DateFormat('yyyy-MM-ddTHH:mm:ss.SSS').parseStrict(corrected);
              row[datetimeIndex] = corrected;
            } catch (_) {}
          }
        }

        reparsed ??= parseCustomDate(dateStr);

        if (reparsed != null) {
          reparsedDates.add(reparsed);
        }
      }

      if (reparsedDates.length != values.length) {
        _snack("Error while correcting dates (count mismatch).");
        clearChartData();
        return false;
      }

      dates.addAll(reparsedDates);

      if (!isAscending(dates)) {
        _snack("Invalid date format detected (still not ascending).");
        clearChartData();
        return false;
      }
    }
    return true;
  }

  void _clearChart() {
    chartDates = [];
    chartValues = [];
    chartTypes = [];
    extraData = {};
  }

  /// IMP: Called whenever chart is updated (import, create or open saved chart), to convert csvData to
  /// chartDates/Values/Types which are used in chart UI build (for both list and line chart view).
  void _parseCsvDataForChartBuild({bool performDatetimeAscendingOrderCheck = false}) {
    try {
      List<List<dynamic>> rows = const CsvToListConverter().convert(csvData);

      if (rows.isEmpty) {
        _clearChart();
        return;
      }

      List<String> headers = rows.first.map((e) => e.toString()).toList();

      int datetimeIndex = headers.indexWhere((h) => h.toLowerCase() == 'datetime');
      int typeIndex = headers.indexWhere((h) => h.toLowerCase() == 'type');
      int amountIndex = headers.indexWhere((h) => h.toLowerCase() == 'amount');

      if (datetimeIndex == -1 || amountIndex == -1 || typeIndex == -1) {
        _snack("Missing required headers.");
        _clearChart();
        return;
      }

      List<DateTime> dates = [];
      List<double> values = [];
      List<String> types = [];
      Map<String, List<dynamic>> extra = {};
      for (int i = 0; i < headers.length; i++) {
        String key = headers[i];
        if (!(key.toLowerCase() == 'datetime' || key.toLowerCase() == 'type' || key.toLowerCase() == 'amount')) {
          extra[key] = [];
        }
      }

      for (int r = 1; r < rows.length; r++) {
        List<dynamic> row = rows[r];
        if (row.length < headers.length) continue;
        String dateStr = row[datetimeIndex].toString();
        DateTime? date = parseCustomDate(dateStr);
        if (date == null) continue;
        double? val = double.tryParse(row[amountIndex].toString().replaceAll(',', ''));
        if (val == null) continue;
        String typ = row[typeIndex].toString();
        dates.add(date);
        values.add(val);
        types.add(typ);

        extra.forEach((key, list) {
          int idx = headers.indexOf(key);
          list.add(row[idx]);
        });
      }

      // IMP: Post-processing for the xlsx corner case where 12/01/2025 is read as 1st December instead of 12th January.
      if (performDatetimeAscendingOrderCheck) {
        bool datesOk = _tryFixDatesIfNotAscending(
          dates: dates,
          rows: rows,
          datetimeIndex: datetimeIndex,
          headers: headers,
          values: values,
          clearChartData: _clearChart,
        );
        if (!datesOk) {
          return;
        }
      }

      List<int> sortedIndices = List.generate(dates.length, (i) => i)..sort((a, b) => dates[a].compareTo(dates[b]));
      chartDates = [for (var i in sortedIndices) dates[i]];
      chartValues = [for (var i in sortedIndices) values[i]];
      chartTypes = [for (var i in sortedIndices) types[i]];
      final sortedExtra = <String, List<dynamic>>{};
      extra.forEach((key, list) {
        sortedExtra[key] = [for (var i in sortedIndices) list[i]];
      });
      extraData = sortedExtra;
    } catch (e) {
      _snack("Error while parsing CSV data.");
      _clearChart();
    }
  }

  /// Applies newly parsed data and shows the Overview tab.
  void _showChart() {
    setState(() {
      _chartChanged();
    });
  }

  /// Converts amounts of an imported file from its currency (per row) to the
  /// app currency with each day's rate; the original goes to "Original Amount".
  Future<String> _toAppCurrency(String csv) async {
    final rows = const CsvToListConverter().convert(csv);
    if (rows.length < 2) return csv;
    final header = rows.first.map((e) => '$e').toList();
    final ci = header.indexOf('Currency');
    final amtI = header.indexWhere((h) => h.toLowerCase() == 'amount');
    final di = header.indexWhere((h) => h.toLowerCase() == 'datetime');
    if (ci < 0 || amtI < 0) return csv;
    final app = appCurrencyCode();
    final body = rows.skip(1).where((r) => r.length > ci && r.length > amtI).toList();
    final foreign = body.where((r) => '${r[ci]}'.trim().isNotEmpty && '${r[ci]}' != app).length;
    if (foreign == 0) return csv;
    final maps = <Map<String, String>>[
      for (final r in body)
        {
          'amount': '${r[amtI]}',
          'Currency': '${r[ci]}',
          '_iso': di < 0 ? '' : (parseCustomDate('${r[di]}')?.toIso8601String() ?? ''),
        }
    ];
    final failed = await Converter.convertRows(maps, to: app, dateKey: '_iso', keepSource: true);
    final out = <List<dynamic>>[
      [...header, 'Original Amount']
    ];
    for (var i = 0; i < body.length; i++) {
      final r = List<dynamic>.from(body[i]);
      r[amtI] = maps[i]['amount'];
      r[ci] = maps[i]['Currency'];
      r.add(maps[i]['Original Amount'] ?? '');
      out.add(r);
    }
    _snack(failed == 0
        ? 'Converted $foreign amounts to $app with each day\'s exchange rate.'
        : "Couldn't get exchange rates for $failed amounts (no internet?). They are shown in their own currency.");
    return const ListToCsvConverter().convert(out);
  }

  bool _categorizing = false;
  int _categoriesVersion = 0;

  /// Merchants AI was already asked about in this session (so a merchant it
  /// couldn't place isn't sent again on every chart change).
  final Set<String> _aiAsked = {};

  /// Lets AI pick categories for merchants nothing else knows.
  Future<void> _aiCategorize({bool manual = false}) async {
    if (_categorizing || selectedSummaryMode == "Stock") return;
    await ai.load();
    if (!ai.isReady) {
      if (manual) _snack('Set up Ask AI first: Settings → Ask AI.');
      return;
    }
    if (!manual && !AiTools.assist) return;
    final known = AiMerchantCategoryStorage.load();
    final todo = _ledger.txns
        .where((t) =>
            t.category == 'Other' &&
            t.merchant.isNotEmpty &&
            !known.containsKey(t.merchant) &&
            (manual || !_aiAsked.contains(t.merchant)))
        .map((t) => t.merchant)
        .toSet()
        .take(manual ? 400 : 200)
        .toList();
    if (todo.isEmpty) {
      if (manual) _snack('Every merchant already has a category.');
      return;
    }
    _categorizing = true;
    _aiAsked.addAll(todo);
    _snack('✨ AI is sorting ${todo.length} merchants into categories…');
    try {
      final cats = [...allCategories.where((c) => c != 'N/A'), ...CustomCategoryStorage.load()];
      final res = await AiTools.categorize(todo, categories: cats);
      if (res.isNotEmpty) {
        known.addAll(res);
        await AiMerchantCategoryStorage.save(known);
        // Refresh categories in place: the open chart keeps its period, view and selection.
        if (mounted) {
          setState(() {
            _categoriesVersion++;
            _rebuildLedger();
          });
        }
        _snack('✨ AI categorised ${res.length} merchants. Tap a category in List view to change it.');
      } else if (manual) {
        _snack("AI couldn't categorise them this time. Try again or use another model.");
      }
    } catch (e) {
      if (manual) _snack('AI error: ${'$e'.replaceFirst('Exception: ', '')}');
    } finally {
      _categorizing = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Actions (same behaviour as the old drawer)
  // ---------------------------------------------------------------------------

  Future<void> _handleSaveChart() async {
    final transactions = CustomTransactionStorage.load(appBarTitle);

    if (transactions.isEmpty && (csvData == "No data imported." || csvData.isEmpty)) {
      _snack("Nothing to save.");
      return;
    }
    String? csvName = await showIosPrompt(
      context,
      title: "Save Chart",
      message: "Saved charts keep your custom transactions too.",
      initial: selectedSavedCsv ?? "",
      placeholder: "Enter a name",
    );
    csvName = csvName?.trim();
    if (csvName == null || csvName.isEmpty || !mounted) return;
    if (savedCsvs.containsKey(csvName) && appBarTitle != csvName) {
      final replace = await showIosConfirm(context,
          title: "Replace Chart?",
          message: "A chart named \"$csvName\" already exists. Do you want to replace it?",
          confirm: "Replace",
          cancel: "No",
          destructive: true);
      if (!replace) return;
    }

    await CustomTransactionStorage.save(csvName, transactions);

    setState(() {
      savedCsvs[csvName!] = csvData;
      selectedSavedCsv = csvName;
      importSource = "saved";
      _chartChanged();
    });
    storage.write('last_import_method', 'saved');
    storage.write('selected_saved_csv', csvName);
    storage.write('saved_csvs', savedCsvs);
    HapticFeedback.mediumImpact();
    _snack('Saved "$csvName".');
  }

  /// Makes sure the app may read SMS. When Android refuses without asking (apps
  /// installed from an APK file on Android 13+ get SMS as a "restricted setting",
  /// or the user tapped "Don't allow" twice), explains how to allow it and opens
  /// the app's settings page.
  Future<bool> _ensureSmsPermission() async {
    var status = await Permission.sms.status;
    if (status.isGranted) return true;
    if (!status.isPermanentlyDenied && !status.isRestricted) {
      status = await Permission.sms.request();
      if (status.isGranted) return true;
    }
    if (!mounted) return false;
    final open = await showIosConfirm(
      context,
      title: "Allow SMS Access",
      message: "Android didn't let Where's My Money read your bank SMS.\n\n"
          "1. Tap Open Settings.\n"
          "2. If SMS shows as a restricted setting: tap ⋮ (top right) → Allow restricted settings, and confirm.\n"
          "3. Open Permissions → SMS → Allow.\n"
          "4. Come back and tap Bank SMS again.\n\n"
          "Your messages are read on this phone only.",
      confirm: "Open Settings",
      cancel: "Not Now",
    );
    if (open) await openAppSettings();
    return false;
  }

  Future<void> _handleImportFromSMS() async {
    if (!await _ensureSmsPermission()) return;
    setState(() => selectedSummaryMode = "Transaction");

    await _withBusy(() async {
      List<Map<String, String>> transactions = await TransactionParser.fetchTransactions();
      if (!mounted) return;
      final result = await Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => SelectionScreen(transactions: transactions)),
      );
      if (result != null && result is Map<String, dynamic>) {
        List<String>? selectedAccounts = (result['selectedAccounts'] as List<dynamic>?)?.map((e) => e.toString()).toList();
        List<String>? selectedCards = (result['selectedCards'] as List<dynamic>?)?.map((e) => e.toString()).toList();
        storage.write('last_import_method', 'sms');
        storage.write('selected_accounts', selectedAccounts);
        storage.write('selected_cards', selectedCards);
        List<Map<String, String>> filtered =
            _filterTransactionsOnAccountCardSelection(transactions, selectedAccounts, selectedCards);
        // Messages in other currencies (e.g. INR SMS while living in Germany) are converted
        // to the app currency with that day's rate; the original stays in "Original Amount".
        final app = appCurrencyCode();
        final foreign = filtered.where((t) => (t["Currency"] ?? app) != app).length;
        AiTools.applySmsReads(filtered);
        final failed = await Converter.convertRows(filtered, to: app, keepSource: true);
        _lastSms = filtered;
        if (foreign > 0) {
          _snack(failed == 0
              ? "Converted $foreign transactions from other currencies to $app."
              : "Couldn't get exchange rates for $failed transactions (no internet?). They are shown in their own currency.");
        }
        String csv = await TransactionParser.exportToCSV(filtered);
        csvData = csv;
        importSource = "sms";
        _parseCsvDataForChartBuild();
        _showChart();
        WidgetsBinding.instance.addPostFrameCallback((_) => _aiReadSms());
      } else {
        _snack("SMS import cancelled.");
      }
    }, label: 'Reading SMS…');
  }

  /// Reads a file, picks the header and splits off "custom" rows (exported charts). Null when cancelled.
  Future<List<List<dynamic>>?> _readTable({required int minColumns}) async {
    List<List<dynamic>>? table = await pickFileAndGetTable();
    if (table == null) return null; // picker closed
    if (table.isEmpty || table.first.isEmpty) {
      _snack("File is empty.");
      return null;
    }
    if (!mounted) return null;
    List<List<dynamic>>? processedTable = await processImportedTable(context, table);
    if (processedTable == null) {
      _snack("No valid header row found. Import cancelled.");
      return null;
    }
    if (processedTable.first.length < minColumns) {
      _snack("File must have at least $minColumns columns after preprocessing.");
      return null;
    }
    return processedTable;
  }

  /// Process "source" column if it exists (charts exported by this app).
  Future<List<List<dynamic>>> _splitCustomRows(List<List<dynamic>> processedTable) async {
    List<String> headerRow = processedTable.first.map((e) => e.toString()).toList();
    int sourceIndex = headerRow.indexWhere((h) => h.toLowerCase() == "source");
    if (sourceIndex == -1) return processedTable;
    List<List<dynamic>> newTable = [];
    List<dynamic> newHeader = List<dynamic>.from(processedTable.first);
    newHeader.removeAt(sourceIndex);
    newTable.add(newHeader);
    List<Map<String, dynamic>> customTxns = [];

    for (int r = 1; r < processedTable.length; r++) {
      List<dynamic> row = List<dynamic>.from(processedTable[r]);
      String sourceVal = row[sourceIndex].toString().toLowerCase();
      row.removeAt(sourceIndex);
      if (sourceVal == "custom") {
        Map<String, dynamic> txn = {};
        for (int c = 0; c < newHeader.length; c++) {
          String key = newHeader[c].toString();
          var value = row[c];
          if (key.toLowerCase() == "datetime" && value is String) {
            DateTime? dt = parseCustomDate(value);
            txn['rawDate'] = dt ?? value;
            if (dt != null) txn['Timestamp'] = DateFormat('d MMM yyyy, HH:mm').format(dt);
          } else if (key.toLowerCase() == "amount") {
            txn['Value'] = value;
          } else if (key.toLowerCase() == "type") {
            txn['Type'] = value;
          } else {
            txn[key] = value;
          }
        }
        customTxns.add(txn);
      } else {
        newTable.add(row);
      }
    }
    await CustomTransactionStorage.save("Spreadsheet data", customTxns);
    return newTable;
  }

  Future<void> _handleImportStatementCsvFile() async {
    setState(() => selectedSummaryMode = "Transaction");
    await _withBusy(() async {
      final processedTable = await _readTable(minColumns: 3);
      if (processedTable == null || !mounted) return;
      List<String> headers = processedTable.first.map((e) => e.toString()).toList();
      final importedCSV = await Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => CSVStatementFileMapperScreen(headers: headers, csvTable: processedTable)),
      );
      if (importedCSV != null && importedCSV is String) {
        csvData = await _toAppCurrency(importedCSV);
        importSource = "statement";
        storage.write('last_import_method', 'statement');
        _parseCsvDataForChartBuild(performDatetimeAscendingOrderCheck: true);
        _rememberCsv();
        _showChart();
      }
    }, label: 'Importing…');
  }

  Future<void> _handleImportStockPriceCsvFile() async {
    setState(() => selectedSummaryMode = "Stock");
    await _withBusy(() async {
      var processedTable = await _readTable(minColumns: 2);
      if (processedTable == null || !mounted) return;
      processedTable = await _splitCustomRows(processedTable);
      if (!mounted) return;
      List<String> headers = processedTable.first.map((e) => e.toString()).toList();
      final table = processedTable;
      final importedCSV = await Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => CSVStockPriceFileMapperScreen(headers: headers, csvTable: table)),
      );
      if (importedCSV != null && importedCSV is String) {
        csvData = importedCSV;
        importSource = "stockprice";
        storage.write('last_import_method', 'stockprice');
        _parseCsvDataForChartBuild(performDatetimeAscendingOrderCheck: false);
        _rememberCsv();
        _showChart();
      }
    }, label: 'Importing…');
  }

  Future<void> _handleImportTransactionCsvFile() async {
    setState(() => selectedSummaryMode = "Transaction");
    await _withBusy(() async {
      var processedTable = await _readTable(minColumns: 3);
      if (processedTable == null || !mounted) return;
      processedTable = await _splitCustomRows(processedTable);
      if (!mounted) return;
      List<String> headers = processedTable.first.map((e) => e.toString()).toList();
      final table = processedTable;
      final importedCSV = await Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => CSVTransactionFileMapperScreen(headers: headers, csvTable: table)),
      );
      if (importedCSV != null && importedCSV is String) {
        csvData = await _toAppCurrency(importedCSV);
        importSource = "transaction";
        storage.write('last_import_method', 'transaction');
        _parseCsvDataForChartBuild(performDatetimeAscendingOrderCheck: true);
        _rememberCsv();
        _showChart();
      }
    }, label: 'Importing…');
  }

  Future<void> _handleCreateChart() async {
    final now = DateTime.now();
    final customTxn = {
      'rawDate': now.toIso8601String(),
      'Timestamp': DateFormat('d MMM yyyy, HH:mm').format(now),
      'Value': 100.0,
      'Type': 'temp',
    };
    await CustomTransactionStorage.save("Create New Chart", [customTxn]);
    csvData = "";
    importSource = "custom";
    selectedSummaryMode = "Transaction";
    storage.write('last_import_method', 'custom');
    storage.write('last_csv_data', '');
    _parseCsvDataForChartBuild();
    _showChart();
  }

  Future<void> _handleDeleteSavedChart(String name) async {
    final confirmed = await showIosConfirm(context,
        title: "Delete Chart",
        message: "Are you sure you want to delete the saved chart '$name'?",
        confirm: "Delete",
        destructive: true);
    if (confirmed) {
      setState(() {
        savedCsvs.remove(name);
        if (selectedSavedCsv == name) {
          selectedSavedCsv = null;
        }
        _chartChanged();
      });
      storage.write('saved_csvs', savedCsvs);
    }
  }

  Future<void> _handleExportSavedChart(String name) => _exportChart(name, savedCsvs[name]!);

  /// Exports a chart (rows + its custom transactions) to Downloads as CSV,
  /// optionally converted to another currency.
  Future<void> _exportChart(String name, String csvContent) async {
    final from = appCurrencyCode();
    final to = await pickCurrency(context,
        title: 'Export in which currency?', current: from, subtitle: 'Amounts are converted with each day\'s exchange rate.');
    if (to == null || !mounted) return;
    List<List<dynamic>> originalRows = const CsvToListConverter().convert(csvContent);

    List<dynamic> origHeader = originalRows.isNotEmpty ? List<dynamic>.from(originalRows.first) : [];
    if (!origHeader.contains("source")) {
      origHeader.add("source");
    }

    List<List<dynamic>> updatedOriginalRows = [origHeader];
    for (int i = 1; i < originalRows.length; i++) {
      List<dynamic> row = List<dynamic>.from(originalRows[i]);
      while (row.length < origHeader.length) {
        row.add("");
      }
      if (row.length > origHeader.length) {
        row = row.sublist(0, origHeader.length);
      }
      int sourceIdx = origHeader.indexOf("source");
      row[sourceIdx] = "original";
      updatedOriginalRows.add(row);
    }

    List<Map<String, dynamic>> customTxns = CustomTransactionStorage.load(name);

    List<String> finalHeader = List<String>.from(origHeader.map((e) => e.toString()));
    for (var txn in customTxns) {
      Map<String, String> keyMapping = {"Value": "amount", "Type": "type", "Source": "source", "rawDate": "datetime"};
      for (String key in txn.keys) {
        String mappedKey = keyMapping.containsKey(key) ? keyMapping[key]! : key;
        if (!finalHeader.contains(mappedKey) && mappedKey != "Timestamp") {
          finalHeader.add(mappedKey);
        }
      }
    }
    if (!finalHeader.contains("source")) {
      finalHeader.add("source");
    }

    List<List<dynamic>> finalRows = [finalHeader];
    List<String> currentOrigHeader = List<String>.from(origHeader.map((e) => e.toString()));
    for (int i = 1; i < updatedOriginalRows.length; i++) {
      List<dynamic> row = updatedOriginalRows[i];
      List<dynamic> newRow = [];
      for (String col in finalHeader) {
        int idx = currentOrigHeader.indexOf(col);
        newRow.add(idx != -1 && idx < row.length ? row[idx] : "");
      }
      finalRows.add(newRow);
    }

    for (var txn in customTxns) {
      Map<String, dynamic> mappedTxn = {};
      Map<String, String> keyMapping = {"Timestamp": "datetime", "Value": "amount", "Type": "type"};
      txn.forEach((key, value) {
        String mappedKey = keyMapping.containsKey(key) ? keyMapping[key]! : key;
        mappedTxn[mappedKey] = value;
      });
      if (mappedTxn.containsKey("datetime")) {
        var dtValue = mappedTxn["datetime"];
        DateTime? dt;
        if (dtValue is DateTime) {
          dt = dtValue;
        } else if (dtValue is String) {
          dt = DateTime.tryParse(dtValue);
          if (dt == null) {
            try {
              dt = DateFormat("dd MMM yyyy, HH:mm").parse(dtValue);
            } catch (_) {}
          }
        }
        if (dt != null) {
          mappedTxn["datetime"] = DateFormat("yyyy-MM-dd HH:mm:ss.SSS").format(dt);
        }
      }
      List<dynamic> newRow = [];
      for (String col in finalHeader) {
        if (col == "source") {
          newRow.add("custom");
        } else {
          newRow.add(mappedTxn.containsKey(col) ? mappedTxn[col] : "");
        }
      }
      finalRows.add(newRow);
    }

    var fileName = name;
    if (to != from) {
      final failed = await _convertTable(finalRows, from, to);
      if (failed > 0) {
        _snack("Couldn't get exchange rates (no internet?). Export cancelled.");
        return;
      }
      fileName = '$name $to';
    }

    String finalCsvContent = const ListToCsvConverter().convert(finalRows);
    if (Platform.isAndroid) {
      final safe = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final file = File('/storage/emulated/0/Download/$safe.csv');
      try {
        await file.writeAsString(finalCsvContent);
        HapticFeedback.mediumImpact();
        _snack("Exported $safe.csv to your Downloads folder.");
      } catch (e) {
        _snack("Failed to export the file! Try deleting the existing file.");
      }
    }
  }

  /// Converts the "amount" column of an exported table from [from] (or each row's
  /// "Currency") to [to], using the rate of each row's date. Returns failed rows.
  Future<int> _convertTable(List<List<dynamic>> rows, String from, String to) async {
    if (rows.isEmpty) return 0;
    final header = rows.first.map((e) => e.toString()).toList();
    final ai = header.indexWhere((h) => h.toLowerCase() == 'amount');
    final di = header.indexWhere((h) => h.toLowerCase() == 'datetime');
    if (ai < 0) return 0;
    var ci = header.indexWhere((h) => h.toLowerCase() == 'currency');
    if (ci < 0) {
      header.add('Currency');
      rows[0] = header;
      ci = header.length - 1;
      for (var i = 1; i < rows.length; i++) {
        rows[i] = [...rows[i], ''];
      }
    }
    final maps = <Map<String, String>>[];
    for (var i = 1; i < rows.length; i++) {
      final r = rows[i];
      while (r.length < header.length) {
        r.add('');
      }
      final rowCur = '${r[ci]}'.trim();
      maps.add({
        'amount': '${r[ai]}',
        'Currency': rowCur.isEmpty ? from : rowCur,
        'datetime': di < 0 ? '' : (parseCustomDate('${r[di]}')?.toIso8601String() ?? ''),
      });
    }
    var failed = 0;
    await _withBusy(() async {
      failed = await Converter.convertRows(maps, to: to);
    }, label: 'Converting…');
    for (var i = 1; i < rows.length; i++) {
      rows[i][ai] = maps[i - 1]['amount'];
      rows[i][ci] = maps[i - 1]['Currency'];
    }
    return failed;
  }

  Future<void> _handleOpenSavedChart(String name) async {
    await _withBusy(() async {
      selectedSavedCsv = name;
      csvData = savedCsvs[name]!;
      importSource = "saved";
      selectedSummaryMode = "Transaction";
      storage.write('last_import_method', 'saved');
      storage.write('selected_saved_csv', name);
      _parseCsvDataForChartBuild();
      _showChart();
    }, label: 'Opening…');
  }

  Future<void> _handleSavedChartMenu(String name) async {
    final v = await showIosActionSheet<String>(context, title: name, actions: const [
      SheetAction('Open', 'open', icon: CupertinoIcons.chart_bar_alt_fill, isDefault: true),
      SheetAction('Export as CSV', 'export', icon: CupertinoIcons.square_arrow_up),
      SheetAction('Delete', 'delete', icon: CupertinoIcons.delete, destructive: true),
    ]);
    if (v == 'open') await _handleOpenSavedChart(name);
    if (v == 'export') await _handleExportSavedChart(name);
    if (v == 'delete') await _handleDeleteSavedChart(name);
  }

  Future<void> _overviewMenu() async {
    final v = await showIosActionSheet<String>(context, title: appBarTitle, actions: const [
      SheetAction('Save Chart', 'save', icon: CupertinoIcons.tray_arrow_down),
      SheetAction('Export as CSV', 'export', icon: CupertinoIcons.square_arrow_up),
      SheetAction('Fix Merchants & Categories with AI', 'ai_cat', icon: CupertinoIcons.sparkles),
      SheetAction('Open Another Chart', 'charts', icon: CupertinoIcons.square_stack_3d_up),
    ]);
    if (v == 'ai_cat') {
      if (importSource == "sms") await _aiReadSms(manual: true);
      await _aiCategorize(manual: true);
    }
    if (v == 'save') await _handleSaveChart();
    if (v == 'charts') _scaffoldKey.currentState?.openDrawer();
    if (v == 'export') {
      final rows = csvData == "No data imported." ? "" : csvData;
      if (rows.isEmpty && !_hasCustom) {
        _snack("Nothing to export.");
        return;
      }
      await _exportChart(appBarTitle, rows);
    }
  }

  /// After the currency changes: SMS charts are read again and converted to it.
  Future<void> _currencyChanged() async {
    if (importSource == "sms") {
      await _withBusy(_loadLastState, label: 'Converting…');
    } else {
      setState(_chartChanged);
    }
  }

  void _openAsk() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AskTab(
          ledger: _ledger,
          chartName: appBarTitle,
          onDataChanged: () {
            if (mounted) setState(_chartChanged);
          },
          onOpenCharts: () {
            Navigator.pop(context);
            _scaffoldKey.currentState?.openDrawer();
          },
        ),
      ),
    );
  }

  void _openSettings() => Navigator.push(
          context, MaterialPageRoute(builder: (_) => SettingsView(onChanged: _currencyChanged, showBack: true)))
      .then((_) {
        // AI may have just been set up or "Let AI fill gaps" turned on.
        if (mounted) _aiCategorize();
      });

  /// Closes the side menu, then runs [action] (the menu's items).
  void Function() _fromDrawer(FutureOr<void> Function() action) => () {
        Navigator.pop(context);
        action();
      };

  // ---------------------------------------------------------------------------
  // UI: the original layout (one chart screen + side menu), in the iOS style
  // ---------------------------------------------------------------------------

  final _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  Widget build(BuildContext context) {
    final empty = chartDates.isEmpty && !_hasCustom;
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: T.bg,
      appBar: CupertinoNavigationBar(
        automaticallyImplyLeading: false,
        transitionBetweenRoutes: false,
        backgroundColor: T.bar,
        border: Border(bottom: BorderSide(color: T.separator.withValues(alpha: 0.6), width: 0.5)),
        padding: const EdgeInsetsDirectional.only(start: 4, end: 8),
        leading: NavIconButton(
          icon: CupertinoIcons.line_horizontal_3,
          tooltip: 'Menu',
          onPressed: () => _scaffoldKey.currentState?.openDrawer(),
        ),
        middle: Text(appBarTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          NavIconButton(icon: CupertinoIcons.sparkles, tooltip: 'Ask AI', onPressed: _openAsk),
          NavIconButton(icon: CupertinoIcons.ellipsis_circle, tooltip: 'More', onPressed: _overviewMenu),
        ]),
      ),
      drawer: HomeDrawer(
        savedCharts: savedCsvs.keys.toList(),
        openChart: importSource == "saved" ? selectedSavedCsv : null,
        onImportSms: _fromDrawer(_handleImportFromSMS),
        onImportStatement: _fromDrawer(_handleImportStatementCsvFile),
        onImportCsv: _fromDrawer(_handleImportTransactionCsvFile),
        onImportStock: _fromDrawer(_handleImportStockPriceCsvFile),
        onCreate: _fromDrawer(_handleCreateChart),
        onOpenSaved: (name) => _fromDrawer(() => _handleOpenSavedChart(name))(),
        onSavedMenu: (name) => _fromDrawer(() => _handleSavedChartMenu(name))(),
        onAsk: _fromDrawer(_openAsk),
        onSettings: _fromDrawer(_openSettings),
      ),
      body: Stack(children: [
        if (empty)
          Center(
            child: SingleChildScrollView(
              child: EmptyState(
                icon: CupertinoIcons.chart_pie_fill,
                title: 'See where your money goes',
                message: 'Import your bank SMS or a statement file. Everything stays on your phone.',
                actions: [
                  PrimaryButton('Import From SMS', icon: CupertinoIcons.chat_bubble_text_fill, onPressed: _handleImportFromSMS),
                  PrimaryButton('Import Statement File',
                      icon: CupertinoIcons.doc_text_fill, filled: false, onPressed: _handleImportStatementCsvFile),
                  PrimaryButton('More Options',
                      icon: CupertinoIcons.line_horizontal_3, filled: false, onPressed: () => _scaffoldKey.currentState?.openDrawer()),
                ],
              ),
            ),
          )
        else
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.only(top: Gap.s),
              child: TimeSeriesChart(
                key: ValueKey('chart$_chartVersion|$appBarTitle|$selectedSummaryMode'),
                chartName: appBarTitle,
                data: _dataForChart(),
                summaryMode: selectedSummaryMode,
                categoriesVersion: _categoriesVersion,
                onChanged: () => setState(_rebuildLedger),
              ),
            ),
          ),
        if (_busy) BusyOverlay(label: _busyLabel),
      ]),
    );
  }
}
