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
import '../ai/app_control.dart';
import '../error_reporter.dart';
import '../ui/tour.dart';
import '../data/stores.dart';
import '../import/file_reader.dart';
import '../import/prices.dart';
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

class _HomeScreenState extends State<HomeScreen> implements AppControl {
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

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _withBusy(_loadLastState, label: 'Opening…');
      _maybeStartTour();
    });
  }

  /// The first-run tour of the start screen (Settings → Show App Tour shows it again).
  /// A chart's own controls get their tour from the chart the first time one opens.
  Future<void> _maybeStartTour({bool force = false}) async {
    if (!force && OnboardingWalkthrough.hasCompleted('start')) return;
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted || OnboardingWalkthrough.isShowing || ModalRoute.of(context)?.isCurrent != true) return;
    await OnboardingWalkthrough.show(context, tour: 'start', accent: T.tint, steps: [
      WalkthroughStep(
        icon: CupertinoIcons.money_dollar_circle_fill,
        title: "Welcome to Where's My Money 👋",
        body: 'See where every euro, rupee or dollar goes: charts of your spending, sorted into categories, '
            'with AI that does the boring parts. A quick tour?',
      ),
      WalkthroughStep(
        targetKey: TourKeys.tellAi,
        icon: CupertinoIcons.wand_stars,
        title: 'Just tell AI',
        body: 'Type what you want: "import my bank SMS", "add 12.50 lunch at Rewe", or attach a PDF statement '
            'or a link. AI builds or changes the chart; you confirm every change.',
      ),
      WalkthroughStep(
        targetKey: TourKeys.importFile,
        icon: CupertinoIcons.doc_text_fill,
        title: 'Import any statement',
        body: 'PDF, CSV or Excel from your bank, card or broker. AI finds the transactions and the columns for you.',
      ),
      WalkthroughStep(
        targetKey: TourKeys.importSms,
        icon: CupertinoIcons.chat_bubble_text_fill,
        title: 'Or read your bank SMS',
        body: 'Pick your accounts and cards; every payment becomes a transaction, in any currency. New SMS keep it up to date.',
      ),
      WalkthroughStep(
        targetKey: TourKeys.askAi,
        icon: CupertinoIcons.sparkles,
        circular: true,
        title: 'Ask AI anything',
        body: '"How much did I spend on food this month?" Totals are worked out exactly from your transactions. '
            'On-device AI keeps everything on your phone.',
      ),
      WalkthroughStep(
        targetKey: TourKeys.menu,
        icon: CupertinoIcons.line_horizontal_3,
        circular: true,
        title: 'Everything else is here',
        body: 'Imports, your saved charts and Settings (currency, app lock, AI keys or on-device models).',
      ),
    ]);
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
    } catch (e, st) {
      ErrorReporter.report(e, st, label?.replaceAll('…', '') ?? 'Something went wrong');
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
          selectedSummaryMode = _modeFor(lastSaved, csvData);
          _parseCsvDataForChartBuild();
        } else if (savedCsvs.isNotEmpty) {
          String firstKey = savedCsvs.keys.first;
          selectedSavedCsv = firstKey;
          csvData = savedCsvs[firstKey]!;
          importSource = "saved";
          selectedSummaryMode = _modeFor(selectedSavedCsv!, csvData);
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
    bool quiet = false,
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
        if (!quiet) _snack("Error while correcting dates (count mismatch).");
        clearChartData();
        return false;
      }

      dates.addAll(reparsedDates);

      if (!isAscending(dates)) {
        if (!quiet) _snack("Invalid date format detected (still not ascending).");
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
      // Only for files in date order (oldest first) whose day and month were read the wrong
      // way round. Statements listed newest first, or in any order, are simply sorted below
      // (this check used to reject them, so no chart appeared).
      if (performDatetimeAscendingOrderCheck && dates.length > 2) {
        bool descending = true;
        for (int i = 0; i < dates.length - 1; i++) {
          if (dates[i].isBefore(dates[i + 1])) {
            descending = false;
            break;
          }
        }
        if (!descending) {
          final original = List<DateTime>.from(dates);
          final rowsCopy = [for (final r in rows) List<dynamic>.from(r)];
          final fixed = _tryFixDatesIfNotAscending(
            dates: dates,
            rows: rowsCopy,
            datetimeIndex: datetimeIndex,
            headers: headers,
            values: values,
            clearChartData: () {},
            quiet: true,
          );
          if (!fixed) dates
            ..clear()
            ..addAll(original);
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
      _rememberMode(csvName!, selectedSummaryMode);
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
      await _importStatementTable(processedTable);
    }, label: 'Importing…');
  }

  /// Statement table → mapper (AI fills in the columns) → chart. True when imported.
  Future<bool> _importStatementTable(List<List<dynamic>> processedTable) async {
    {
      List<String> headers = processedTable.first.map((e) => e.toString()).toList();
      final importedCSV = await Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => CSVStatementFileMapperScreen(headers: headers, csvTable: processedTable)),
      );
      if (importedCSV != null && importedCSV is String) {
        setState(() => selectedSummaryMode = "Transaction");
        csvData = await _toAppCurrency(importedCSV);
        importSource = "statement";
        storage.write('last_import_method', 'statement');
        _parseCsvDataForChartBuild(performDatetimeAscendingOrderCheck: true);
        _rememberCsv();
        _showChart();
        return true;
      }
      return false;
    }
  }

  Future<void> _handleImportStockPriceCsvFile() async {
    setState(() => selectedSummaryMode = "Stock");
    await _withBusy(() async {
      final t = await _readTable(minColumns: 2);
      if (t == null || !mounted) return;
      await _importStockTable(t);
    }, label: 'Importing…');
  }

  Future<bool> _importStockTable(List<List<dynamic>> table0) async {
    {
      var processedTable = await _splitCustomRows(table0);
      if (!mounted) return false;
      List<String> headers = processedTable.first.map((e) => e.toString()).toList();
      final table = processedTable;
      final importedCSV = await Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => CSVStockPriceFileMapperScreen(headers: headers, csvTable: table)),
      );
      if (importedCSV != null && importedCSV is String) {
        setState(() => selectedSummaryMode = "Stock");
        csvData = importedCSV;
        importSource = "stockprice";
        storage.write('last_import_method', 'stockprice');
        _parseCsvDataForChartBuild(performDatetimeAscendingOrderCheck: false);
        _rememberCsv();
        _showChart();
        return true;
      }
      return false;
    }
  }

  Future<void> _handleImportTransactionCsvFile() async {
    setState(() => selectedSummaryMode = "Transaction");
    await _withBusy(() async {
      final t = await _readTable(minColumns: 3);
      if (t == null || !mounted) return;
      await _importTransactionTable(t);
    }, label: 'Importing…');
  }

  Future<bool> _importTransactionTable(List<List<dynamic>> table0) async {
    {
      var processedTable = await _splitCustomRows(table0);
      if (!mounted) return false;
      List<String> headers = processedTable.first.map((e) => e.toString()).toList();
      final table = processedTable;
      final importedCSV = await Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => CSVTransactionFileMapperScreen(headers: headers, csvTable: table)),
      );
      if (importedCSV != null && importedCSV is String) {
        setState(() => selectedSummaryMode = "Transaction");
        csvData = await _toAppCurrency(importedCSV);
        importSource = "transaction";
        storage.write('last_import_method', 'transaction');
        _parseCsvDataForChartBuild(performDatetimeAscendingOrderCheck: true);
        _rememberCsv();
        _showChart();
        return true;
      }
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Import from File: any CSV/Excel/PDF; AI picks the table, its kind and columns
  // ---------------------------------------------------------------------------

  static String _guessKind(List<String> headers) {
    final h = headers.map((e) => e.toLowerCase()).toList();
    bool has(List<String> words) => h.any((c) => words.any(c.contains));
    if (has(['close', 'open', 'high', 'low', 'nav', 'price'])) return 'stock';
    if (h.contains('type') || has(['transaction type', 'cr/dr', 'dr/cr'])) return 'transactions';
    return 'statement';
  }

  /// Picks (or takes) a file, finds its transactions with AI when set up (which
  /// sheet, which header, statement/transactions/stock, PDF text → table) and
  /// opens the matching import screen with the columns filled in.
  /// Returns a line for the chat.
  Future<String> _handleImportFile({ImportedFile? file}) async {
    var result = '';
    await _withBusy(() async {
      ImportedFile? f;
      try {
        f = file ?? await pickImportFile();
      } catch (e) {
        result = "Couldn't read that file: $e";
        _snack(result);
        return;
      }
      if (f == null || !mounted) return;
      await ai.load();
      final useAi = AiTools.available;
      List<List<dynamic>>? table;
      String? kind;

      Future<bool> fromText(String text) async {
        if (!useAi) {
          result = 'Reading ${f!.ext.toUpperCase()} files needs Ask AI. Set it up in Settings → Ask AI, or import a CSV/Excel export.';
          return false;
        }
        setState(() => _busyLabel = '✨ AI is reading ${f!.name}…');
        final t = await AiTools.tableFromText(text, onProgress: (d, n) {
          if (mounted && n > 1) setState(() => _busyLabel = '✨ AI is reading ${f!.name}… $d/$n');
        });
        if (t == null) {
          result = 'AI found no transactions in ${f!.name}.';
          return false;
        }
        kind = t.kind == 'stock' ? 'stock' : 'statement';
        table = kind == 'stock' ? t.table : await processImportedTable(context, t.table);
        return table != null;
      }

      if (!f.isTable) {
        final text = f.text ?? '';
        if (text.trim().length < 20) {
          result = "${f.name} has no text to read (a scanned PDF?). Try your bank's CSV or Excel export.";
        } else {
          await fromText(text);
        }
      } else {
        var sheet = f.mainTable!.key;
        if (f.tables.length > 1 && useAi) {
          setState(() => _busyLabel = '✨ AI is finding the right sheet…');
          try {
            sheet = await AiTools.pickSheet(f.tables) ?? sheet;
          } catch (_) {}
        }
        final raw = f.tables[sheet]!;
        if (raw.isEmpty || raw.first.isEmpty) {
          result = '${f.name} is empty.';
        } else {
          if (!mounted) return;
          table = await processImportedTable(context, raw);
          if (table == null || table!.first.length < 2) {
            // No header the rules recognise: let AI read the rows as text instead.
            table = null;
            await fromText(f.asText(maxChars: 400000));
          } else {
            final headers = table!.first.map((e) => '$e').toList();
            final lower = headers.map((e) => e.toLowerCase()).toList();
            if (lower.contains('datetime') && lower.contains('type') && lower.contains('amount')) {
              kind = 'transactions'; // a chart exported by this app
            } else {
              if (useAi) {
                setState(() => _busyLabel = '✨ AI is looking at the columns…');
                try {
                  kind = await AiTools.classifyTable(headers, table!);
                } catch (_) {}
              }
              kind ??= _guessKind(headers);
            }
          }
        }
      }
      if (table == null || kind == null || !mounted) {
        if (result.isNotEmpty) _snack(result);
        return;
      }
      setState(() => _busyLabel = 'Importing…');
      final done = switch (kind) {
        'stock' => await _importStockTable(table!),
        'transactions' => await _importTransactionTable(table!),
        _ => await _importStatementTable(table!),
      };
      result = done ? 'Imported ${f.name} into "$appBarTitle".' : 'Import of ${f.name} was cancelled.';
    }, label: 'Reading file…');
    return result;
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

  /// Each saved chart keeps its mode (a price chart opened as Transaction showed bars
  /// and "Top day" tiles instead of a line with % change).
  String _modeFor(String name, String csv) {
    final m = storage.read('chart_modes');
    if (m is Map && m[name] is String) return m[name] as String;
    // Not recorded (older charts): prices if every series looks like a ticker and none is Debit/Credit.
    try {
      final rows = const CsvToListConverter().convert(csv);
      if (rows.length > 1) {
        final ti = rows.first.map((e) => '$e'.toLowerCase()).toList().indexOf('type');
        if (ti >= 0) {
          final types = rows.skip(1).map((r) => ti < r.length ? '${r[ti]}'.trim() : '').where((t) => t.isNotEmpty).toSet();
          final ticker = RegExp(r'^[A-Z0-9^][A-Z0-9.\-=^]{0,11}$');
          if (types.isNotEmpty && types.every((t) => ticker.hasMatch(t) && !['DEBIT', 'CREDIT'].contains(t))) return "Stock";
        }
      }
    } catch (_) {}
    return "Transaction";
  }

  void _rememberMode(String name, String mode) {
    final m = Map<String, dynamic>.from((storage.read('chart_modes') as Map?) ?? {});
    m[name] = mode;
    storage.write('chart_modes', m);
  }

  Future<void> _handleOpenSavedChart(String name) async {
    await _withBusy(() async {
      selectedSavedCsv = name;
      csvData = savedCsvs[name]!;
      importSource = "saved";
      selectedSummaryMode = _modeFor(name, csvData);
      storage.write('last_import_method', 'saved');
      storage.write('selected_saved_csv', name);
      _parseCsvDataForChartBuild();
      _showChart();
    }, label: 'Opening…');
  }

  Future<void> _handleSavedChartMenu(String name) async {
    final v = await showIosActionSheet<String>(context, title: name, actions: const [
      SheetAction('Open', 'open', icon: CupertinoIcons.chart_bar_alt_fill, isDefault: true),
      SheetAction('Export', 'export', icon: CupertinoIcons.square_arrow_up),
      SheetAction('Delete', 'delete', icon: CupertinoIcons.delete, destructive: true),
    ]);
    if (v == 'open') await _handleOpenSavedChart(name);
    if (v == 'export') await _handleExportSavedChart(name);
    if (v == 'delete') await _handleDeleteSavedChart(name);
  }

  /// Chart actions that live in the chart's ⋯ menu (next to Add / Remove Transactions).
  static const _chartActions = [
    SheetAction('Save', 'save', icon: CupertinoIcons.tray_arrow_down),
    SheetAction('Export', 'export', icon: CupertinoIcons.square_arrow_up),
    SheetAction('Auto Categorize', 'ai_cat', icon: CupertinoIcons.sparkles),
  ];

  Future<void> _chartAction(String v) async {
    if (v == 'ai_cat') {
      if (importSource == "sms") await _aiReadSms(manual: true);
      await _aiCategorize(manual: true);
    }
    if (v == 'save') await _handleSaveChart();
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

  // ---------------------------------------------------------------------------
  // AppControl: what the Ask AI chat sees and does
  // ---------------------------------------------------------------------------

  @override
  Ledger get ledger => _ledger;

  List<String> get _categories => [...allCategories.where((c) => c != 'N/A'), ...CustomCategoryStorage.load()];

  @override
  String stateText({bool compact = false}) {
    final b = StringBuffer();
    final hasData = csvData.isNotEmpty && csvData != "No data imported.";
    b.writeln('Open chart: "$appBarTitle" (source: ${importSource.isEmpty ? 'none' : importSource}, mode: $selectedSummaryMode)');
    b.writeln('App currency: ${appCurrencyCode()}');
    final t = _ledger.txns;
    if (t.isNotEmpty) {
      final df = DateFormat('yyyy-MM-dd HH:mm');
      final types = <String, int>{};
      for (final x in t) {
        types[x.type] = (types[x.type] ?? 0) + 1;
      }
      b.writeln('${t.length} transactions from ${df.format(t.first.date)} to ${df.format(t.last.date)}; types: '
          '${types.entries.map((e) => '${e.key} (${e.value})').join(', ')}');
      final counts = <String, int>{};
      for (final x in t) {
        if (x.merchant.isNotEmpty) counts[x.merchant] = (counts[x.merchant] ?? 0) + 1;
      }
      final top = counts.keys.toList()..sort((a, c) => counts[c]!.compareTo(counts[a]!));
      final nRows = compact ? 8 : 40;
      b.writeln('Merchants (most used first): ${top.take(compact ? 20 : 80).join(' | ')}');
      b.writeln('Latest transactions (date | type | amount | merchant | category):');
      for (final x in t.skip(t.length > nRows ? t.length - nRows : 0)) {
        b.writeln('${df.format(x.date)} | ${x.type} | ${x.amount.toStringAsFixed(2)} | ${x.merchant} | ${x.category}${x.custom ? ' | added' : ''}');
      }
    } else {
      b.writeln(hasData ? 'The chart has data but no transactions in it yet.' : 'No chart is open (nothing imported).');
    }
    b.writeln('Saved charts: ${savedCsvs.isEmpty ? 'none' : savedCsvs.keys.join(' | ')}');
    final custom = CustomCategoryStorage.load();
    b.writeln('Custom categories: ${custom.isEmpty ? 'none' : custom.join(' | ')}');
    return b.toString();
  }

  static double? _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v'.replaceAll(',', ''));

  static DateTime? _date(Object? v) {
    final s = '${v ?? ''}'.trim();
    if (s.isEmpty) return null;
    return DateTime.tryParse(s.replaceFirst(' ', 'T')) ?? parseCustomDate(s);
  }

  /// Rows from the AI → maps ready for the chart (amounts in the app currency).
  Future<List<Map<String, String>>> _rowsFrom(Object? rows, {bool convert = true}) async {
    final app = appCurrencyCode();
    final out = <Map<String, String>>[];
    for (final r in (rows is List ? rows : const [])) {
      if (r is! Map) continue;
      final amount = _num(r['amount']);
      final d = _date(r['date']);
      if (amount == null || d == null) continue;
      var type = '${r['type'] ?? 'Debit'}'.trim();
      if (type.toLowerCase().startsWith('debit') || type.toLowerCase() == 'out') type = 'Debit';
      if (type.toLowerCase().startsWith('credit') || type.toLowerCase() == 'in') type = 'Credit';
      final cur = '${r['currency'] ?? ''}'.trim().toUpperCase();
      out.add({
        'datetime': d.toString(),
        'type': type.isEmpty ? 'Debit' : type,
        'amount': amount.abs().toStringAsFixed(2),
        'Merchant': '${r['merchant'] ?? ''}'.trim(),
        'Currency': currencyByCode(cur) != null ? cur : app,
        '_category': '${r['category'] ?? ''}'.trim(),
      });
    }
    if (convert && out.any((m) => m['Currency'] != app)) {
      await Converter.convertRows(out, to: app, keepSource: true);
    }
    return out;
  }

  /// Merchants with a category the AI gave (kept unless the user set one already).
  Future<void> _rememberCategories(List<Map<String, String>> rows) async {
    final cats = {for (final c in _categories) c.toLowerCase(): c};
    final o = CustomMerchantCategoryStorage.load();
    var changed = false;
    for (final r in rows) {
      final m = r['Merchant'] ?? '';
      final c = cats[(r['_category'] ?? '').toLowerCase()];
      if (m.isNotEmpty && c != null && !o.containsKey(m)) {
        o[m] = c;
        changed = true;
      }
    }
    if (changed) await CustomMerchantCategoryStorage.save(o);
  }

  /// The open chart's file as a header + rows (to edit), or null when there is none.
  List<List<dynamic>>? _table() {
    if (csvData.isEmpty || csvData == "No data imported.") return null;
    final rows = const CsvToListConverter().convert(csvData);
    return rows.isEmpty ? null : rows;
  }

  /// Writes the edited rows back (sorted by date) and keeps them for this source.
  Future<void> _commitTable(List<List<dynamic>> rows) async {
    final header = rows.first.map((e) => '$e').toList();
    final di = header.indexWhere((h) => h.toLowerCase() == 'datetime');
    final body = rows.skip(1).toList();
    if (di >= 0) {
      body.sort((a, c) {
        final x = parseCustomDate('${a[di]}'), y = parseCustomDate('${c[di]}');
        if (x == null || y == null) return 0;
        return x.compareTo(y);
      });
    }
    csvData = const ListToCsvConverter().convert([rows.first, ...body]);
    if (importSource == "saved" && selectedSavedCsv != null) {
      savedCsvs[selectedSavedCsv!] = csvData;
      await storage.write('saved_csvs', savedCsvs);
    } else if (importSource != "sms") {
      _rememberCsv();
    }
    _lastSms = null; // edited by hand: don't let the SMS re-read replace it
    _parseCsvDataForChartBuild();
    if (mounted) setState(_chartChanged);
  }

  /// Does a row (file columns or a custom transaction) match what the user named?
  bool _matches(Map<String, dynamic> m, {DateTime? date, String? type, double? amount, String? merchant}) {
    final want = m;
    if (want['date'] != null && '${want['date']}'.isNotEmpty) {
      if (date == null || !DateFormat('yyyy-MM-dd HH:mm').format(date).startsWith('${want['date']}'.trim())) return false;
    }
    if (want['type'] != null && '${want['type']}'.isNotEmpty && '${want['type']}'.toLowerCase() != (type ?? '').toLowerCase()) {
      return false;
    }
    final a = _num(want['amount']);
    if (want['amount'] != null && a != null && (amount == null || (amount.abs() - a.abs()).abs() > 0.01)) return false;
    final mt = '${want['merchant'] ?? ''}'.trim().toLowerCase();
    if (mt.isNotEmpty && !(merchant ?? '').toLowerCase().contains(mt)) return false;
    return true;
  }

  /// Removes or edits the open chart's transactions that match [match]. Returns how many.
  Future<int> _changeRows(Map<String, dynamic> match, {Map<String, dynamic>? set}) async {
    var n = 0;
    final table = _table();
    if (table != null && table.length > 1) {
      final h = table.first.map((e) => '$e'.toLowerCase()).toList();
      final di = h.indexOf('datetime'), ti = h.indexOf('type'), ai0 = h.indexOf('amount');
      var mi = h.indexOf('merchant');
      if (mi < 0) mi = h.indexWhere((c) => ['description', 'narration', 'details', 'payee', 'name'].any(c.contains));
      final keep = <List<dynamic>>[table.first];
      for (final r in table.skip(1)) {
        String cell(int i) => i >= 0 && i < r.length ? '${r[i]}' : '';
        final hit = _matches(match,
            date: parseCustomDate(cell(di)), type: cell(ti), amount: _num(cell(ai0)), merchant: cell(mi));
        if (!hit) {
          keep.add(r);
          continue;
        }
        n++;
        if (set == null) continue; // removed
        final row = List<dynamic>.from(r);
        final d = _date(set['date']);
        if (d != null && di >= 0) row[di] = d.toString();
        if (set['type'] != null && ti >= 0) row[ti] = '${set['type']}';
        final a = _num(set['amount']);
        if (a != null && ai0 >= 0) row[ai0] = a.abs().toStringAsFixed(2);
        if (set['merchant'] != null && mi >= 0) row[mi] = '${set['merchant']}';
        keep.add(row);
      }
      if (n > 0) await _commitTable(keep);
    }
    // Transactions added in the app.
    final custom = CustomTransactionStorage.load(appBarTitle);
    final kept = <Map<String, dynamic>>[];
    var c = 0;
    for (final t in custom) {
      final raw = t['rawDate'];
      final d = raw is DateTime ? raw : _date(raw);
      final hit = _matches(match, date: d, type: '${t['Type']}', amount: _num(t['Value']), merchant: '${t['Merchant'] ?? ''}');
      if (!hit) {
        kept.add(t);
        continue;
      }
      c++;
      if (set == null) continue;
      final nd = _date(set['date']);
      if (nd != null) {
        t['rawDate'] = nd;
        t['Timestamp'] = DateFormat('d MMM yyyy, HH:mm').format(nd);
      }
      if (set['type'] != null) t['Type'] = '${set['type']}';
      final a = _num(set['amount']);
      if (a != null) t['Value'] = a.abs();
      if (set['merchant'] != null) t['Merchant'] = '${set['merchant']}';
      kept.add(t);
    }
    if (c > 0) {
      await CustomTransactionStorage.save(appBarTitle, kept);
      if (mounted) setState(_chartChanged);
    }
    return n + c;
  }

  String? _savedName(Object? name) {
    final n = '${name ?? ''}'.trim().toLowerCase();
    if (n.isEmpty) return null;
    for (final k in savedCsvs.keys) {
      if (k.toLowerCase() == n) return k;
    }
    for (final k in savedCsvs.keys) {
      if (k.toLowerCase().contains(n)) return k;
    }
    return null;
  }

  @override
  Future<String> perform(Map<String, dynamic> step, {Object? attachment}) async {
    final sms = importSource == "sms";
    const smsNote = ' (SMS charts are read again from your messages: save the chart to keep this)';
    switch (step['do']) {
      case 'create_chart':
        final name = '${step['name'] ?? ''}'.trim().isEmpty ? 'New Chart' : '${step['name']}'.trim();
        final stockMode = '${step['mode']}'.toLowerCase() == 'stock';
        // Prices stay in their own currency (a share price converted daily would mislead).
        final rows = await _rowsFrom(step['rows'], convert: !stockMode);
        if (rows.isEmpty) return 'No transactions to put in "$name".';
        rows.sort((a, c) => a['datetime']!.compareTo(c['datetime']!));
        final withOrig = rows.any((r) => (r['Original Amount'] ?? '').isNotEmpty);
        final csv = const ListToCsvConverter().convert([
          ['datetime', 'type', 'amount', 'Merchant', 'Currency', if (withOrig) 'Original Amount'],
          for (final r in rows)
            [r['datetime'], r['type'], r['amount'], r['Merchant'], r['Currency'], if (withOrig) r['Original Amount'] ?? ''],
        ]);
        await _rememberCategories(rows);
        await CustomTransactionStorage.save(name, []);
        setState(() {
          savedCsvs[name] = csv;
          selectedSavedCsv = name;
          importSource = "saved";
          csvData = csv;
          selectedSummaryMode = '${step['mode']}'.toLowerCase() == 'stock' ? "Stock" : "Transaction";
          _rememberMode(name, selectedSummaryMode);
        });
        storage.write('saved_csvs', savedCsvs);
        storage.write('last_import_method', 'saved');
        storage.write('selected_saved_csv', name);
        _parseCsvDataForChartBuild();
        _showChart();
        return 'Created and opened "$name" with ${rows.length} ${stockMode ? 'prices' : 'transactions'}.';

      case 'add_transactions':
        final rows = await _rowsFrom(step['rows']);
        if (rows.isEmpty) return 'Nothing to add.';
        final list = CustomTransactionStorage.load(appBarTitle);
        for (final r in rows) {
          final d = DateTime.parse(r['datetime']!.replaceFirst(' ', 'T'));
          list.add({
            'Timestamp': DateFormat('d MMM yyyy, HH:mm').format(d),
            'rawDate': d,
            'Value': double.parse(r['amount']!),
            'Type': r['type'],
            if ((r['Merchant'] ?? '').isNotEmpty) 'Merchant': r['Merchant'],
            'Source': 'custom',
          });
        }
        await CustomTransactionStorage.save(appBarTitle, list);
        await _rememberCategories(rows);
        if (mounted) setState(_chartChanged);
        return 'Added ${rows.length} transaction${rows.length == 1 ? '' : 's'} to "$appBarTitle".';

      case 'remove_transactions':
      case 'edit_transactions':
        final match = step['match'] is Map ? Map<String, dynamic>.from(step['match'] as Map) : <String, dynamic>{};
        if (match.values.every((v) => '${v ?? ''}'.trim().isEmpty)) return 'Tell me which transactions (merchant, date or amount).';
        final edit = step['do'] == 'edit_transactions';
        final set = step['set'] is Map ? Map<String, dynamic>.from(step['set'] as Map) : null;
        if (edit && (set == null || set.isEmpty)) return 'Tell me what to change.';
        final n = await _changeRows(match, set: edit ? set : null);
        if (n == 0) return 'No transactions matched.';
        return '${edit ? 'Changed' : 'Removed'} $n transaction${n == 1 ? '' : 's'}.${sms ? smsNote : ''}';

      case 'set_category':
        final want = '${step['merchant'] ?? ''}'.trim();
        final cat = {for (final c in _categories) c.toLowerCase(): c}['${step['category'] ?? ''}'.trim().toLowerCase()];
        if (want.isEmpty || cat == null) return 'I need a merchant and one of your categories.';
        final names = _ledger.txns.map((t) => t.merchant).toSet();
        final hits = names.contains(want)
            ? [want]
            : names.where((m) => m.toLowerCase().contains(want.toLowerCase())).toList();
        final o = CustomMerchantCategoryStorage.load();
        for (final m in (hits.isEmpty ? [want] : hits)) {
          o[m] = cat;
        }
        await CustomMerchantCategoryStorage.save(o);
        if (mounted) setState(_chartChanged);
        return 'Put ${hits.length > 1 ? '${hits.length} merchants matching "$want"' : '"${hits.isEmpty ? want : hits.first}"'} under $cat.';

      case 'add_category':
        final name = '${step['name'] ?? ''}'.trim();
        if (name.isEmpty) return 'Which name?';
        final list = CustomCategoryStorage.load();
        if (_categories.any((c) => c.toLowerCase() == name.toLowerCase())) return '"$name" already exists.';
        await CustomCategoryStorage.save([...list, name]);
        return 'Added the category "$name".';

      case 'remove_category':
        final name = '${step['name'] ?? ''}'.trim().toLowerCase();
        final list = CustomCategoryStorage.load();
        final left = list.where((c) => c.toLowerCase() != name).toList();
        if (left.length == list.length) return 'Only your own categories can be removed.';
        await CustomCategoryStorage.save(left);
        if (mounted) setState(_chartChanged);
        return 'Removed the category "${step['name']}".';

      case 'auto_categorize':
        if (sms) await _aiReadSms(manual: true);
        await _aiCategorize(manual: true);
        return 'Auto-categorised the merchants AI could place.';

      case 'import_file':
        final r = await _handleImportFile();
        return r.isEmpty ? 'Opened the file import.' : r;

      case 'import_attachment':
        if (attachment is! ImportedFile) return 'Attach the file again with + and send it.';
        final r = await _handleImportFile(file: attachment);
        return r.isEmpty ? 'Opened the import of ${attachment.name}.' : r;

      case 'import_sms':
        await _handleImportFromSMS();
        return importSource == "sms" ? 'Imported your bank SMS.' : 'SMS import was not finished.';

      case 'open_chart':
        final name = _savedName(step['name']);
        if (name == null) return 'There is no saved chart called "${step['name']}".';
        await _handleOpenSavedChart(name);
        return 'Opened "$name".';

      case 'delete_chart':
        final name = _savedName(step['name']);
        if (name == null) return 'There is no saved chart called "${step['name']}".';
        await _handleDeleteSavedChart(name);
        return savedCsvs.containsKey(name) ? 'Kept "$name".' : 'Deleted "$name".';

      case 'save_chart':
        final name = '${step['name'] ?? ''}'.trim();
        if (name.isEmpty) return 'Which name?';
        if (_table() == null && CustomTransactionStorage.load(appBarTitle).isEmpty) return 'Nothing to save yet.';
        await CustomTransactionStorage.save(name, CustomTransactionStorage.load(appBarTitle));
        setState(() {
          savedCsvs[name] = csvData;
          selectedSavedCsv = name;
          importSource = "saved";
          _rememberMode(name, selectedSummaryMode);
          _chartChanged();
        });
        storage.write('last_import_method', 'saved');
        storage.write('selected_saved_csv', name);
        storage.write('saved_csvs', savedCsvs);
        return 'Saved the chart as "$name".';

      case 'export':
        final rows = csvData == "No data imported." ? "" : csvData;
        if (rows.isEmpty && !_hasCustom) return 'Nothing to export.';
        await _exportChart(appBarTitle, rows);
        return 'Opened export for "$appBarTitle".';

      case 'get_prices':
        final syms = <String>[
          if (step['symbols'] is List) ...(step['symbols'] as List).map((e) => '$e'.trim()).where((e) => e.isNotEmpty),
          if (step['symbol'] != null) '${step['symbol']}'.trim(),
        ].toSet().take(5).toList();
        if (syms.isEmpty) return 'Which stock or coin?';
        final now = DateTime.now();
        final to = _date(step['to']) ?? now;
        final from = _date(step['from']) ?? DateTime(to.year, to.month - 1, to.day);
        final rows = <Map<String, dynamic>>[];
        final got = <String>[];
        final failed = <String>[];
        for (final sym in syms) {
          try {
            final ps = await fetchDailyPrices(sym, from, to);
            got.add('${ps.symbol} (${ps.points.length} days${ps.currency.isEmpty ? '' : ', ${ps.currency}'})');
            for (final (d, v) in ps.points) {
              rows.add({'date': d.toString(), 'type': ps.symbol, 'amount': v, 'merchant': '', 'currency': ps.currency});
            }
          } catch (e) {
            failed.add('$sym: ${'$e'.replaceFirst('Exception: ', '')}');
          }
        }
        if (rows.isEmpty) return "Couldn't download prices. ${failed.join('; ')}";
        final name = '${step['name'] ?? ''}'.trim().isEmpty
            ? '${syms.join(' vs ')} ${DateFormat('d MMM').format(from)}–${DateFormat('d MMM yyyy').format(to)}'
            : '${step['name']}'.trim();
        final made = await perform({'do': 'create_chart', 'name': name, 'mode': 'Stock', 'rows': rows});
        return '$made Prices: ${got.join(', ')}.${failed.isEmpty ? '' : " Couldn't get: ${failed.join('; ')}."}';

      case 'read_web':
        return ''; // read while planning

      case 'set_chart_mode':
        final stock = '${step['mode']}'.toLowerCase() == 'stock';
        setState(() {
          selectedSummaryMode = stock ? "Stock" : "Transaction";
          _chartChanged();
        });
        return 'The chart is in ${stock ? 'Stock' : 'Transaction'} mode.';

      case 'set_currency':
        final code = '${step['code'] ?? ''}'.trim().toUpperCase();
        if (currencyByCode(code) == null) return '"$code" isn\'t a currency I know.';
        await AppCurrency.setManual(code);
        await _currencyChanged();
        return 'The app currency is now $code.';
    }
    return "I can't do \"${step['do']}\" yet.";
  }

  void _openAsk({bool focus = false}) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AskTab(
          ledger: _ledger,
          control: this,
          focusInput: focus,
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
        // "Show App Tour" in Settings: show the tours again here.
        if (mounted && !OnboardingWalkthrough.hasCompleted('start')) {
          _maybeStartTour().then((_) {
            if (mounted) setState(_chartChanged); // a fresh chart runs its own tour again
          });
        }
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
        leading: tourTarget(
          TourKeys.menu,
          NavIconButton(
            icon: CupertinoIcons.line_horizontal_3,
            tooltip: 'Menu',
            onPressed: () => _scaffoldKey.currentState?.openDrawer(),
          ),
        ),
        middle: Text(appBarTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          tourTarget(TourKeys.askAi, NavIconButton(icon: CupertinoIcons.sparkles, tooltip: 'Ask AI', onPressed: _openAsk)),
        ]),
      ),
      drawer: HomeDrawer(
        savedCharts: savedCsvs.keys.toList(),
        openChart: importSource == "saved" ? selectedSavedCsv : null,
        onImportSms: _fromDrawer(_handleImportFromSMS),
        onImportFile: _fromDrawer(() => _handleImportFile()),
        onTellAi: _fromDrawer(() => _openAsk(focus: true)),
        onCreate: _fromDrawer(_handleCreateChart),
        onOpenSaved: (name) => _fromDrawer(() => _handleOpenSavedChart(name))(),
        onSavedMenu: (name) => _fromDrawer(() => _handleSavedChartMenu(name))(),
        onSettings: _fromDrawer(_openSettings),
      ),
      body: Stack(children: [
        if (empty)
          Center(
            child: SingleChildScrollView(
              child: EmptyState(
                icon: CupertinoIcons.chart_pie_fill,
                title: 'See where your money goes',
                message: 'Tell AI what to do, or import a statement file or your bank SMS.',
                actions: [
                  tourTarget(TourKeys.tellAi,
                      PrimaryButton('Tell AI What to Do', icon: CupertinoIcons.wand_stars, onPressed: () => _openAsk(focus: true))),
                  tourTarget(
                      TourKeys.importFile,
                      PrimaryButton('Import from File',
                          icon: CupertinoIcons.doc_text_fill, filled: false, onPressed: () => _handleImportFile())),
                  tourTarget(
                      TourKeys.importSms,
                      PrimaryButton('Import from SMS',
                          icon: CupertinoIcons.chat_bubble_text_fill, filled: false, onPressed: _handleImportFromSMS)),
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
                menuActions: _chartActions,
                onModeChanged: (mode) {
                  selectedSummaryMode = mode; // no rebuild: the chart already switched
                  if (importSource == "saved" && selectedSavedCsv != null) _rememberMode(selectedSavedCsv!, mode);
                },
                onMenuAction: _chartAction,
                onChanged: () => setState(_rebuildLedger),
              ),
            ),
          ),
        if (_busy) BusyOverlay(label: _busyLabel),
      ]),
    );
  }
}
