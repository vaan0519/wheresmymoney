//TBDs

import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart'; // For permission handling (Permission)
import 'package:get_storage/get_storage.dart'; // For persisting/fetching CSV's and other data (GetStorage)
import 'package:file_picker/file_picker.dart'; // For file explorer functionality (FilePicker.platform.pickFiles)
import 'package:csv/csv.dart'; // For CSV handling (ListToCsvConverter)
import 'package:spreadsheet_decoder/spreadsheet_decoder.dart'; // For XLS/XLSX handling (SpreadsheetDecoder)
import 'package:intl/intl.dart'; // For custom date parsing (DateFormat)

import 'package:wheresmymoney/notifications_service.dart'; // For displaying notification (initializeNotifications)
import 'package:wheresmymoney/widgets/time_series_chart.dart'; // For chart widget (TimeSeriesChart)
import 'transaction_parser.dart'; // For SMS parsing
import 'background_service.dart'; // For background service onStart

import 'adaptive_banner_ad.dart'; // For ads (AdaptiveBannerAdWidget)
import 'interstitial_ad_manager.dart'; // For ads (InterstitialAdManager)
import 'package:google_mobile_ads/google_mobile_ads.dart'; // For ads (MobileAds)

import 'package:flutter/services.dart'; // For disabling auto-rotate
import 'currency_helper.dart'; // For selectedCurrency


import 'package:flutter/gestures.dart'; // For url launcher
import 'package:url_launcher/url_launcher.dart'; // For url launcher

import 'package:local_auth/local_auth.dart'; // For app lock

final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

late final String drawerImage;
late final bool isIndia;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await GetStorage.init();


  //print("Initializing notifications.");
  await initializeNotifications();
  //print("Scheduling daily notifications in background service.");
  await initializeBackgroundService();
  //print("Initializing ads.");
  MobileAds.instance.initialize(); // Initialize adaptive banner ads
  AdManager.loadRewardedInterstitialAd(); // Initialize rewarded interstitial ads


  // Identify locale
  isIndia = await isUserInIndia();
  //print("isIndia " + isIndia.toString());


  // Get app restart count for asking permissions (upto 3 times)
  int? restartCount =  GetStorage().read('restartCount');
  if (restartCount == null) {
    restartCount = 1;
    GetStorage().write('restartCount', restartCount);
  } else {
    restartCount++;
    if (restartCount > 2) {
      restartCount = 0;
    }
    GetStorage().write('restartCount', restartCount);
  }


  // Get sms, notification and storage permission. Request notification every 3rd time app is restarted.

  // 1. SMS permission (if in India)
  final smsPermissionStatus =  await Permission.sms.status;
  //print("smsPermissionStatus " + smsPermissionStatus.toString());
  if (isIndia && !smsPermissionStatus.isGranted && (!smsPermissionStatus.isDenied || restartCount == 1)) {
    var smsPermission = await Permission.sms.request();
    if (!smsPermission.isGranted) {
      //  print("SMS permission denied.");
    }
    //print("SMS permission granted.");
  }

  // 2. Notification permission
  final notificationPermissionStatus =  await Permission.notification.status;
  //print("notificationPermissionStatus " + notificationPermissionStatus.toString());
  if (!notificationPermissionStatus.isGranted && (!notificationPermissionStatus.isDenied || restartCount == 1)) {
    var notificationPermission = await Permission.notification.request();
    if (!notificationPermission.isGranted) {
      //  print("Notification permission denied.");
    }
    //print("Notification permission granted.");
  }

  //3. Storage permission
  final storagePermissionStatus =  await Permission.storage.status;
  //print("storagePermissionStatus " + storagePermissionStatus.toString());
  if (!storagePermissionStatus.isGranted && !storagePermissionStatus.isDenied) {
    var storagePermission = await Permission.storage.request();
    if (!storagePermission.isGranted) {
      //  print("Storage permission denied.");
    }
    //print("Storage permission granted.");
  }





  // Lock orientation to portrait only
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  runApp(MyApp());
}

// ---------- Common helper functions start ------------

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
    RegExp(r'^\d{1,2}[/-]\d{1,2}[/-]\d{2,4}$'),
    RegExp(r'^\d{4}-\d{2}-\d{2}$'),

    // BSE India CSV format date
    RegExp(r'^\d{1,2}-[A-Z][a-z]{2}-\d{2}$'),  // For "3-Jan-25"
    RegExp(r'^\d{1,2}-[A-Z][a-z]+-\d{4}$'),    // For "30-April-2025"

  ];

  for (var regex in dateRegexes) {
    if (regex.hasMatch(trimmed)) return true;
  }

  return DateTime.tryParse(trimmed) != null;
}


/// Wraps an async task with a modal loading indicator.
Future<T> runWithLoading<T>(
    BuildContext context, Future<T> Function() task) async {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => Center(child: CircularProgressIndicator()),
  );
  try {
    T result = await task();
    Navigator.of(context).pop(); // Dismiss loading dialog.
    return result;
  } catch (e) {
    Navigator.of(context).pop();
    rethrow;
  }
}
// ---------- Common helper functions end ------------


// ---------- Helper functions for left slider start ------------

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
      DateFormat dateFormat = DateFormat(format);
      dateFormat.parseStrict(input);
      return true;
    } catch (_) {}
  }
  return false;
}

/// Opens a file picker and returns the file content as a table (for importing bank statement or any file)
Future<List<List<dynamic>>?> pickFileAndGetTable() async {
  FilePickerResult? result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['csv', 'tsv', 'xls', 'xlsx'],
  );
  if (result == null) return null;
  String? filePath = result.files.single.path;
  String? ext = result.files.single.extension?.toLowerCase();
  if (filePath == null || ext == null) return null;
  List<List<dynamic>> table = [];
  if (ext == 'csv' || ext == 'tsv') {
    File file = File(filePath);
    String contents = await file.readAsString();
    table = const CsvToListConverter().convert(contents);
  } else if (ext == 'xls' || ext == 'xlsx') {
    var bytes = File(filePath).readAsBytesSync();
    SpreadsheetDecoder decoder =
        SpreadsheetDecoder.decodeBytes(bytes, update: false);

    String sheetName = decoder.tables.keys.first;
    var sheet = decoder.tables[sheetName];
    if (sheet != null) {
      table = sheet.rows;
    }
  }

//TBDO PRINT: print("table");
//  for (var row in table) {
//    print(row);
//  }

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
      if (cellStr.toLowerCase().contains('date') ||
          cellStr.toLowerCase().contains('time')) {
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
Future<List<List<dynamic>>?> chooseHeaderCandidate(
    BuildContext context, List<List<dynamic>> originalTable) async {
  int candidateIndex = 0;
  int index = 0;
  while (candidateIndex < originalTable.length) {
    if (qualifiesAsHeader(originalTable[candidateIndex])) {
      bool? confirm = await showDialog<bool>(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: Text("Confirm Header Row", textAlign: TextAlign.center),
            content: Text(
              "\n${++index}.   Is this the correct header row?\n\n\n${originalTable[candidateIndex]
                      .map((e) => e.toString())
                      .join("  |  ")}",
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text("Next"),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, null),
                child: Text("Cancel"),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text("Yes"),
              ),
            ],
          );
        },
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

/// Processes the imported table by choosing a header candidate, preprocessing, and filtering based on date (for importing bank statement or any file)
Future<List<List<dynamic>>?> processImportedTable(
    BuildContext context, List<List<dynamic>> originalTable) async {
  List<List<dynamic>>? candidateTable =
      await chooseHeaderCandidate(context, originalTable);
  if (candidateTable == null) {
    return null;
  }
  List<List<dynamic>> processedTable =
      await compute(preprocessTableIsolate, candidateTable);

  //print("processedTable length: " + processedTable!.length.toString());

  int dateColIndex = -1;
  Map<int, int> dateCount = {};
  for (int i = 0; i < processedTable.first.length; i++) {
    dateCount[i] = 0;
  }
  for (int r = 1; r < processedTable.length; r++) {
    for (int c = 0; c < processedTable[r].length; c++) {
      String cell = processedTable[r][c].toString().trim();
      if (isPureDate(cell)) {
        dateCount[c] = dateCount[c]! + 1;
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
  processedTable = filteredData;
  return processedTable;
}

/// Top-level function to offload heavy CSV preprocessing work.
List<List<dynamic>> preprocessTableIsolate(List<List<dynamic>> originalTable) {
  //print("originalTable length: " + originalTable!.length.toString());
  //print("originalTable[1]: " + originalTable[1].toString());

  List<List<dynamic>> filteredRows = [];
  filteredRows.add(originalTable.first);
  for (var row in originalTable.skip(1)) {
    if (row.every((cell) => cell.toString().trim().isEmpty)) continue;

    bool hasNumeric = false;
    bool hasDate = false;
    for (var cell in row) {
      String cellStr = cell.toString().trim();
      if (!hasNumeric &&
          RegExp(r'^\d+(?:,\d+)*(?:\.\d+)?$').hasMatch(cellStr)) {
        hasNumeric = true;
      }
      if (!hasDate &&
          (DateTime.tryParse(cellStr) != null || tryParseCustomDate(cellStr)) &&
          isPureDate(cellStr)) {
        hasDate = true;
      }
    }
    if (hasNumeric && hasDate) {
      filteredRows.add(row);
    }
  }

  //print("filteredRows: " + filteredRows!.length.toString());

  int colCount = filteredRows
      .map((row) => row.length)
      .fold(0, (prev, len) => len > prev ? len : prev);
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
  //print("processed table");
  //print(processedTable);
  return processedTable;
}
// ---------- Helper functions for left slider end ------------


// ---------- Helper functions for mapper screens start ------------

/// Returns the header index by matching a predicate. Returns [defaultIndex] if none found.
int getHeaderIndex(List<String> headers, bool Function(String) predicate,
    {int defaultIndex = 0}) {
  int index = headers.indexWhere(predicate);
  return index < 0 ? defaultIndex : index;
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

  //print("typeIndex amountIndex datetimeIndex: $typeIndex $amountIndex $datetimeIndex ");
  //print("params['selectedType'] params['selectedAmount'] params['selectedDatetime']: " + params['selectedType'].toString() + " " +  params['selectedAmount'].toString() + " " + params['selectedDatetime'].toString());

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
    //print("row[amountIndex].toString()");
    //print(row[amountIndex].toString());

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
  // Modify header row.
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

  //print("typeIndex amountIndex datetimeIndex: $typeIndex $amountIndex $datetimeIndex ");
  //print("params['selectedType'] params['selectedAmount'] params['selectedDatetime']: " + params['selectedType'].toString() + " " +  params['selectedAmount'].toString() + " " + params['selectedDatetime'].toString());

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
    //print("row[amountIndex].toString()");
    //print(row[amountIndex].toString());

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
  // Modify header row.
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

  // Validate numeric columns.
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

  // Determine which column to keep and which to remove.
  int indexToKeep = creditIndex < debitIndex ? creditIndex : debitIndex;
  int indexToRemove = creditIndex < debitIndex ? debitIndex : creditIndex;

  // Process the header row.
  List<dynamic> origHeader = List<dynamic>.from(table[0]);
  origHeader.removeAt(indexToRemove); // Remove the extra column.
  origHeader[indexToKeep] = "type"; // Update kept column.
  origHeader.insert(indexToKeep + 1, "amount"); // Insert new "amount" column.

  // Update date header.
  int dtIndex = origHeader.indexWhere((h) =>
      h.toString().toLowerCase().contains('date') ||
      h.toString().toLowerCase().contains('time'));
  if (dtIndex >= 0) {
    origHeader[dtIndex] = "datetime";
  }

  // Build new table.
  List<List<dynamic>> newTable = [];
  newTable.add(origHeader);

  for (var row in table.sublist(1)) {
    int maxIndex = max(creditIndex, debitIndex);
    if (row.length <= maxIndex) continue;

    String creditVal = row[creditIndex].toString();
    String debitVal = row[debitIndex].toString();

    double creditNum = (creditVal == 'null' || creditVal.trim() == "")
        ? 0
        : double.tryParse(creditVal.replaceAll(',', '')) ?? 0;
    double debitNum = (debitVal == 'null' || debitVal.trim() == "")
        ? 0
        : double.tryParse(debitVal.replaceAll(',', '')) ?? 0;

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

  // Modify header row.
  List<dynamic> newHeaders = List<dynamic>.from(newTable[0]);
  newHeaders[merchantIndex] = "Merchant";
  newTable[0] = newHeaders;
  return const ListToCsvConverter().convert(newTable);
}

// ---------- Helper functions for mapper screens end ------------


/// Reusable widget for mapping a CSV column in CSVMapper and CSVAccountCardMapper screens.
class MappingRow extends StatelessWidget {
  final String label;
  final String? selectedValue;
  final List<String> headers;
  final ValueChanged<String?> onChanged;

  const MappingRow({super.key,
    required this.label,
    required this.selectedValue,
    required this.headers,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Center(child: Text("$label:"))),
        DropdownButton<String>(
          alignment: Alignment.center,
          padding: EdgeInsets.symmetric(horizontal: 10),
          value: selectedValue,
          items: headers
              .map((h) => DropdownMenuItem<String>(
                    value: h,
                    child: Text(h),
                  ))
              .toList(),
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class TextFieldRow extends StatelessWidget {
  final String label;
  final String value;
  final ValueChanged<String> onChanged;

  const TextFieldRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Center(child: Text("$label:"))),
        SizedBox(
          width: 220, // Set your desired width
          child: TextFormField(
            textAlign: TextAlign.center,
            initialValue: value,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}



/// CSVStockPriceFileMapperScreen: Maps CSV columns.
class CSVStockPriceFileMapperScreen extends StatefulWidget {
  final List<String> headers;
  final List<List<dynamic>> csvTable;
  const CSVStockPriceFileMapperScreen({super.key, required this.headers, required this.csvTable});

  @override
  _CSVStockPriceFileMapperScreenState createState() => _CSVStockPriceFileMapperScreenState();
}

class _CSVStockPriceFileMapperScreenState extends State<CSVStockPriceFileMapperScreen> {
  String? selectedType;
  String? selectedAmount;
  String? selectedDatetime;

  @override
  void initState() {
    super.initState();
    selectedType = widget.headers.firstWhere(
          (h) => h.toLowerCase().contains('type'),
      orElse: () => widget.headers[0],
    );
    selectedAmount = widget.headers.firstWhere(
          (h) => h.toLowerCase().contains('amount'),
      orElse: () => widget.headers[0],
    );
    selectedDatetime = widget.headers.firstWhere(
          (h) =>
      h.toLowerCase().contains('date') || h.toLowerCase().contains('time'),
      orElse: () => widget.headers[0],
    );
  }

  Future<void> _importCSV() async {

    // Add "Type" column (ie stock name) with selectedType value entered by user
    List<List<dynamic>> newTable = widget.csvTable;
    for (int i = 0; i < widget.csvTable.length; i++) {
      if (i == 0) {
        newTable[i].add("type"); // Header
      } else {
        newTable[i].add(selectedType); // Row values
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
    if (result == null ||
        result.startsWith("The number") ||
        result.startsWith("Amount") ||
        result.startsWith("Datetime") ||
        result.contains("invalid")) {
      _showErrorDialog(result ?? "Unknown error.");
    } else {
      Navigator.pop(context, result);
    }
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text("Import Error"),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text("OK"),
          ),
        ],
      ),
    );
  }

  void _onDatetimeChanged(String? value) {
    setState(() {
      selectedDatetime = value;
    });
  }

  void _onTypeChanged(String? value) {
    setState(() {
      selectedType = value;
    });

  }

  void _onAmountChanged(String? value) {
    setState(() {
      selectedAmount = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        // Show the ad before exiting
        await AdManager.showExitAdIfNeeded(context);
        return true;
      },
      child:




      Scaffold(
        appBar: AppBar(
          title: Text(
            "Map Spreadsheet Columns",
            style: TextStyle(fontWeight: FontWeight.w200, fontSize: 22),
          ),
        ),
        body: Padding(
          padding: EdgeInsets.all(16),
          child: Column(
            children: [
              SizedBox(height: 20),
              Center(
                child: Text(
                  "Required Columns",
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              SizedBox(height: 40),
              TextFieldRow(
                label: "Stock Code",
                value: "",
                onChanged: _onTypeChanged,
              ),
              SizedBox(height: 16),
              MappingRow(
                label: "Datetime",
                selectedValue: selectedDatetime,
                headers: widget.headers,
                onChanged: _onDatetimeChanged,
              ),
              SizedBox(height: 16),
              MappingRow(
                label: "Amount",
                selectedValue: selectedAmount,
                headers: widget.headers,
                onChanged: _onAmountChanged,
              ),
              Spacer(),
              ElevatedButton(
                onPressed: _importCSV,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.grey[400],
                  foregroundColor: Colors.grey[800],
                  padding: EdgeInsets.symmetric(vertical: 16),
                  textStyle: TextStyle(fontSize: 20),
                  minimumSize: Size(double.infinity, 50),
                ),
                child: Text("Import"),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// CSVTransactionFileMapperScreen: Maps CSV columns.
class CSVTransactionFileMapperScreen extends StatefulWidget {
  final List<String> headers;
  final List<List<dynamic>> csvTable;
  const CSVTransactionFileMapperScreen({super.key, required this.headers, required this.csvTable});

  @override
  _CSVTransactionFileMapperScreenState createState() => _CSVTransactionFileMapperScreenState();
}

class _CSVTransactionFileMapperScreenState extends State<CSVTransactionFileMapperScreen> {
  String? selectedType;
  String? selectedAmount;
  String? selectedDatetime;
  String? selectedMerchant;


  @override
  void initState() {
    super.initState();
    selectedType = widget.headers.firstWhere(
      (h) => h.toLowerCase().contains('type'),
      orElse: () => widget.headers[0],
    );
    selectedAmount = widget.headers.firstWhere(
      (h) => h.toLowerCase().contains('amount'),
      orElse: () => widget.headers[0],
    );
    selectedDatetime = widget.headers.firstWhere(
      (h) =>
          h.toLowerCase().contains('date') || h.toLowerCase().contains('time'),
      orElse: () => widget.headers[0],
    );
    selectedMerchant = widget.headers.firstWhere(
          (h) =>
          h.toLowerCase().contains('Merchant'),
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
    if (result == null ||
        result.startsWith("The number") ||
        result.startsWith("Amount") ||
        result.startsWith("Datetime") ||
        result.contains("invalid")) {
      _showErrorDialog(result ?? "Unknown error.");
    } else {
      Navigator.pop(context, result);
    }
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text("Import Error"),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text("OK"),
          ),
        ],
      ),
    );
  }

  void _onDatetimeChanged(String? value) {
    setState(() {
      selectedDatetime = value;
    });
  }

  void _onTypeChanged(String? value) {
    setState(() {
      selectedType = value;
    });
  }

  void _onAmountChanged(String? value) {
    setState(() {
      selectedAmount = value;
    });
  }

  void _onMerchantChanged(String? value) {
    setState(() {
      selectedMerchant = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
        onWillPop: () async {
      // Show the ad before exiting
      await AdManager.showExitAdIfNeeded(context);
      return true;
    },
    child:




    Scaffold(
      appBar: AppBar(
        title: Text(
          "Map Spreadsheet Columns",
          style: TextStyle(fontWeight: FontWeight.w200, fontSize: 22),
        ),
      ),
      body: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          children: [
            SizedBox(height: 20),
            Center(
              child: Text(
                "Required Columns",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            SizedBox(height: 40),
            MappingRow(
              label: "Datetime*",
              selectedValue: selectedDatetime,
              headers: widget.headers,
              onChanged: _onDatetimeChanged,
            ),
            SizedBox(height: 16),
            MappingRow(
              label: "Type*",
              selectedValue: selectedType,
              headers: widget.headers,
              onChanged: _onTypeChanged,
            ),
            SizedBox(height: 16),
            MappingRow(
              label: "Amount*",
              selectedValue: selectedAmount,
              headers: widget.headers,
              onChanged: _onAmountChanged,
            ),
            SizedBox(height: 16),
            MappingRow(
              label: "Merchant / 2nd Party\n(reqd for Categories)",
              selectedValue: selectedMerchant,
              headers: widget.headers,
              onChanged: _onMerchantChanged,
            ),
            Spacer(),
            ElevatedButton(
              onPressed: _importCSV,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.grey[400],
                foregroundColor: Colors.grey[800],
                padding: EdgeInsets.symmetric(vertical: 16),
                textStyle: TextStyle(fontSize: 20),
                minimumSize: Size(double.infinity, 50),
              ),
              child: Text("Import"),
            ),
          ],
        ),
      ),
    ),
    );
  }
}

/// CSVStatementFileMapperScreen: Maps columns for Account/Card Transactions.
class CSVStatementFileMapperScreen extends StatefulWidget {
  final List<String> headers;
  final List<List<dynamic>> csvTable;
  const CSVStatementFileMapperScreen({super.key, required this.headers, required this.csvTable});

  @override
  _CSVStatementFileMapperScreenState createState() =>
      _CSVStatementFileMapperScreenState();
}

class _CSVStatementFileMapperScreenState
    extends State<CSVStatementFileMapperScreen> {
  String? selectedCredit;
  String? selectedDebit;
  String? selectedDatetime;
  String? selectedMerchant;

  @override
  void initState() {
    super.initState();
    selectedCredit = widget.headers.first;
    selectedDebit = widget.headers.first;
    selectedDatetime = widget.headers.first;
    selectedMerchant = widget.headers.first;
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
    if (result == null ||
        result.startsWith("Credit") ||
        result.startsWith("Debit") ||
        result.startsWith("Datetime") ||
        result.contains("invalid")) {
      _showErrorDialog(result ?? "Unknown error.");
    } else {
      Navigator.pop(context, result);
    }
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text("Import Error"),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text("OK"),
          ),
        ],
      ),
    );
  }

  void _onDatetimeChanged(String? value) {
    setState(() {
      selectedDatetime = value;
    });
  }

  void _onCreditChanged(String? value) {
    setState(() {
      selectedCredit = value;
    });
  }

  void _onDebitChanged(String? value) {
    setState(() {
      selectedDebit = value;
    });
  }

  void _onMerchantChanged(String? value) {
    setState(() {
      selectedMerchant = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
        onWillPop: () async {
      // Show the ad before exiting
      await AdManager.showExitAdIfNeeded(context);
      return true;
    },
    child:



    Scaffold(
      appBar: AppBar(
        title: Text(
          "Map Transaction Columns",
          style: TextStyle(fontWeight: FontWeight.w200, fontSize: 22),
        ),
      ),
      body: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          children: [
            SizedBox(height: 20),
            Center(
              child: Text(
                "Required Columns",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            SizedBox(height: 40),
            MappingRow(
              label: "Datetime*",
              selectedValue: selectedDatetime,
              headers: widget.headers,
              onChanged: _onDatetimeChanged,
            ),
            SizedBox(height: 16),
            MappingRow(
              label: "Credit Amount*",
              selectedValue: selectedCredit,
              headers: widget.headers,
              onChanged: _onCreditChanged,
            ),
            SizedBox(height: 16),
            MappingRow(
              label: "Debit Amount*",
              selectedValue: selectedDebit,
              headers: widget.headers,
              onChanged: _onDebitChanged,
            ),
            SizedBox(height: 16),
            MappingRow(
              label: "Merchant / 2nd Party\n(reqd for Categories)",
              selectedValue: selectedMerchant,
              headers: widget.headers,
              onChanged: _onMerchantChanged,
            ),
            Spacer(),
            ElevatedButton(
              onPressed: _importCSV,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.grey[400],
                foregroundColor: Colors.grey[800],
                padding: EdgeInsets.symmetric(vertical: 16),
                textStyle: TextStyle(fontSize: 20),
                minimumSize: Size(double.infinity, 50),
              ),
              child: Text("Import"),
            ),
          ],
        ),
      ),
    ),
    );
  }
}

/// SelectionScreen: Displays a checkbox menu for choosing your account and cards.
class SelectionScreen extends StatefulWidget {
  final List<Map<String, String>> transactions;
  const SelectionScreen({super.key, required this.transactions});

  @override
  _SelectionScreenState createState() => _SelectionScreenState();
}

class _SelectionScreenState extends State<SelectionScreen> {
  List<String> accounts = [];
  List<String> cards = [];
  Set<String> selectedAccounts = {};
  Set<String> selectedCards = {};
  bool combinedAccounts = false;
  bool combinedCards = false;
  bool combinedAll = false;

  @override
  void initState() {
    super.initState();
    _initializeSelections();
  }

  void _initializeSelections() {
    accounts = widget.transactions
        .where((txn) => txn["Acc Type"] == "ACCOUNT")
        .map((txn) => txn["Acc No"] ?? "N/A")
        .toSet()
        .toList();
    accounts.sort();
    cards = widget.transactions
        .where((txn) => txn["Acc Type"] == "CARD")
        .map((txn) => txn["Acc No"] ?? "N/A")
        .toSet()
        .toList();
    cards.sort();
  }

  void _toggleCombinedAccounts(bool? value) {
    setState(() {
      combinedAccounts = value ?? false;
      if (combinedAccounts) {
        selectedAccounts = accounts.toSet();
      } else {
        selectedAccounts.clear();
      }
    });
  }

  void _toggleCombinedCards(bool? value) {
    setState(() {
      combinedCards = value ?? false;
      if (combinedCards) {
        selectedCards = cards.toSet();
      } else {
        selectedCards.clear();
      }
    });
  }

  void _toggleAccountSelection(String account, bool? value) {
    setState(() {
      if (value == true) {
        selectedAccounts.add(account);
        if (selectedAccounts.length == accounts.length) {
          combinedAccounts = true;
        }
      } else {
        selectedAccounts.remove(account);
        combinedAccounts = false;
      }
    });
  }

  void _toggleCardSelection(String card, bool? value) {
    setState(() {
      if (value == true) {
        selectedCards.add(card);
        if (selectedCards.length == cards.length) {
          combinedCards = true;
        }
      } else {
        selectedCards.remove(card);
        combinedCards = false;
      }
    });
  }

  Future<void> _handleCombinedAccountsToggle(bool? val) async {
    await runWithLoading(context, () async {
      _toggleCombinedAccounts(val);
    });
  }

  Future<void> _handleCombinedCardsToggle(bool? val) async {
    await runWithLoading(context, () async {
      _toggleCombinedCards(val);
    });
  }

  void _handleImportSelection() {
    if (selectedAccounts.isEmpty && selectedCards.isEmpty) return;
    Navigator.pop(context, {
      'selectedAccounts': selectedAccounts.toList(),
      'selectedCards': selectedCards.toList(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        // Show the ad before exiting
        await AdManager.showExitAdIfNeeded(context);
        return true;
      },
      child:



      Scaffold(
      appBar: AppBar(
        title: Text(
          "Choose Accounts & Cards",
          style: TextStyle(
            fontWeight: FontWeight.w200,
            fontSize: 22,
          ),
        ),
      ),
      body: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Center(
                      child: Text(
                        "Identified Bank Accounts",
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    SizedBox(height: 20),
                    ...accounts.map((acc) => CheckboxListTile(
                          title: Text(acc),
                          value: selectedAccounts.contains(acc),
                          onChanged: (val) => _toggleAccountSelection(acc, val),
                        )),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () =>
                            _handleCombinedAccountsToggle(!combinedAccounts),
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.blue,
                        ),
                        child: Text(combinedAccounts
                            ? "Deselect All Accounts"
                            : "Select All Accounts"),
                      ),
                    ),
                    SizedBox(height: 30),
                    Divider(
                      color: Colors.grey[800],
                      thickness: 1.0,
                      height: 0.0,
                    ),
                    SizedBox(height: 30),
                    Center(
                      child: Text(
                        "Identified Credit & Debit Cards",
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    SizedBox(height: 20),
                    ...cards.map((card) => CheckboxListTile(
                          title: Text(card),
                          value: selectedCards.contains(card),
                          onChanged: (val) => _toggleCardSelection(card, val),
                        )),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () =>
                            _handleCombinedCardsToggle(!combinedCards),
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.blue,
                        ),
                        child: Text(combinedCards
                            ? "Deselect All Cards"
                            : "Select All Cards"),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  onPressed: () {
                    setState(() {
                      if (combinedAll) {
                        selectedAccounts.clear();
                        selectedCards.clear();
                        combinedAccounts = false;
                        combinedCards = false;
                        combinedAll = false;
                      } else {
                        selectedAccounts = accounts.toSet();
                        selectedCards = cards.toSet();
                        combinedAccounts = true;
                        combinedCards = true;
                        combinedAll = true;
                      }
                    });
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.blue,
                  ),
                  child: Text(combinedAll ? "Deselect All" : "Select All"),
                ),
              ],
            ),
            SizedBox(height: 6),
            ElevatedButton(
              onPressed: (selectedAccounts.isEmpty && selectedCards.isEmpty)
                  ? null
                  : _handleImportSelection,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.grey[400],
                foregroundColor: Colors.grey[800],
                padding: EdgeInsets.symmetric(vertical: 16),
                textStyle: TextStyle(fontSize: 20),
                minimumSize: Size(double.infinity, 50),
              ),
              child: Text("Import"),
            ),
          ],
        ),
      ),
    ),
    );
  }
}

/// HomeScreen: Displays Chart and a left drawer with various import options.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  _HomeScreenState createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {

  // Staging data fetched from sms, saved chart etc. This is converted to chartDates/Values/Types etc used in building chart.
  String csvData = "No data imported.";

  // Used for saving/fetching saved chart's (and custom transactions for charts where needed in this file. Otherwise this is handled in time_series_chart.dart).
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

  void checkAndRequireUnlock(BuildContext context) async {
    final box = GetStorage();
    bool appLockEnabled = box.read('enableAppLock') ?? false;
    if (appLockEnabled) {
      bool unlocked = await LocalAuthentication().authenticate(
        localizedReason: 'Unlock to access the app',
        options: AuthenticationOptions(biometricOnly: false),
      );
      if (!unlocked) {
        // Exit app or stay on locked screen
      }
    }
  }

  @override
  void initState() {
    super.initState();

    // Check for app lock
    checkAndRequireUnlock(context);

    // Schedule _loadLastState to be called after the first frame so that context is valid.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      runWithLoading(context, _loadLastState);
    });




    // Select a currency based on user locale if not selected already by user.
    String localeCurrencyCode;
      localeCurrencyCode = isIndia ? 'INR': 'USD';
    //print("localeCurrencyCode " + localeCurrencyCode);

    String? savedCurrency = storage.read('selectedCurrency');
    String selectedCurrencyCode = savedCurrency == null ? localeCurrencyCode : savedCurrency;
    storage.write('selectedCurrency', selectedCurrencyCode);

  }

  Future<void> _loadLastState() async {
    String? method = storage.read('last_import_method');
    if (method != null) {
      if (method == "sms") {
        // SMS: re-fetch SMS transactions using stored account/card selections. //TBDO Not working?
        List<dynamic>? savedAccounts = storage.read('selected_accounts');
        List<dynamic>? savedCards = storage.read('selected_cards');
        List<Map<String, String>> transactions =
            await TransactionParser.fetchTransactions();
        List<Map<String, String>> filtered = _filterTransactionsOnAccountCardSelection(
            transactions,
            savedAccounts?.map((e) => e.toString()).toList(),
            savedCards?.map((e) => e.toString()).toList());
        String csv = await TransactionParser.exportToCSV(filtered);
        setState(() {
          csvData = csv;
          importSource = "sms";
        });
        _parseCsvDataForChartBuild();
      } else if (method == "saved") {
        // Load saved charts from storage first.
        Map<String, dynamic>? storedCsvs = storage.read('saved_csvs');
        if (storedCsvs != null) {
          savedCsvs =
              storedCsvs.map((key, value) => MapEntry(key, value.toString()));
        }
        // Now try to load the last selected saved chart.
        String? lastSaved = storage.read('selected_saved_csv');
        if (lastSaved != null && savedCsvs.containsKey(lastSaved)) {
          setState(() {
            selectedSavedCsv = lastSaved;
            csvData = savedCsvs[lastSaved]!;
            importSource = "saved";
          });
          _parseCsvDataForChartBuild();
        } else if (savedCsvs.isNotEmpty) {
          // Fallback: load the first saved chart.
          String firstKey = savedCsvs.keys.first;
          setState(() {
            selectedSavedCsv = firstKey;
            csvData = savedCsvs[firstKey]!;
            importSource = "saved";
          });
          _parseCsvDataForChartBuild();
        }
      } else if (method == "custom") {
        // For a custom chart, assume you saved the last CSV data under "last_csv_data".
        String? lastCsv = storage.read('last_csv_data');
        if (lastCsv != null && lastCsv.isNotEmpty) {
          setState(() {
            csvData = lastCsv;
            importSource = "custom";
          });
          _parseCsvDataForChartBuild();
        }
      } else if (method == "statement" || method == "transaction" || method == "stockprice") {

        if (method == "stockprice") {
          setState(() {
            selectedSummaryMode = "Stock";
          });
        }

        // For these imports, also load the last CSV data from storage.
        String? lastCsv = storage.read('last_csv_data');
        if (lastCsv != null && lastCsv.isNotEmpty) {
          setState(() {
            csvData = lastCsv;
            importSource = method;
          });
          _parseCsvDataForChartBuild(performDatetimeAscendingOrderCheck: true);
        }
      }
    }
    // Also update saved charts map.
    Map<String, dynamic>? storedCsvs = storage.read('saved_csvs');
    if (storedCsvs != null) {
      savedCsvs =
          storedCsvs.map((key, value) => MapEntry(key, value.toString()));
    }
    setState(() {});
  }

  /// While importing from SMS, filter transactions based on user selected accounts and cards in the Selection Screen.
  List<Map<String, String>> _filterTransactionsOnAccountCardSelection(
      List<Map<String, String>> transactions,
      List<String>? selectedAccounts,
      List<String>? selectedCards) {
    if ((selectedAccounts == null || selectedAccounts.isEmpty) &&
        (selectedCards == null || selectedCards.isEmpty)) {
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

  // Helper function to parse a date string using multiple formats.
  DateTime? _parseCustomDate(String dateString) {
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
    for (String fmt in formats) {
      try {
        return DateFormat(fmt).parseStrict(dateString);
      } catch (_) {}
    }
    try {
      return DateTime.parse(dateString.replaceAll('-', '/'));
    } catch (_) {}
    return null;
  }

  bool _tryFixDatesIfNotAscending({
    required List<DateTime> dates,
    required List<List<dynamic>> rows,
    required int datetimeIndex,
    required List<dynamic> headers,
    required List<double> values,
    required GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey,
    required Function clearChartData,
  }) {
    bool isAscending(List<DateTime> dates) {
      for (int i = 0; i < dates.length - 1; i++) {
        //print("Date: " + dates[i].toString());
        if (dates[i].isAfter(dates[i + 1])) {
          return false;
        }
      }
      return true;
    }

    if (!isAscending(dates)) {
      //print('Dates not in ascending order. Attempting to fix yyyy-dd-MM formatted dates.');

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

          //print("reparsed1: " + reparsed.toString());

          if (reparsed == null) {
            try {
              String yyyy = dateStr.substring(0, 4);
              String part1 = dateStr.substring(8, 10); // day
              String part2 = dateStr.substring(5, 7); // month
              String rest = dateStr.substring(10);

              String corrected = "$yyyy-$part2-$part1$rest";

              reparsed = DateFormat('yyyy-MM-ddTHH:mm:ss.SSS').parseStrict(corrected);

              row[datetimeIndex] = corrected;

              //print('Corrected date: $dateStr -> $corrected');
            } catch (e) {
              //print('Failed to correct date: $dateStr. Error: $e');
            }
          }

          //print("reparsed2: " + reparsed.toString());
        }

        reparsed ??= _parseCustomDate(dateStr);

        //print("reparsed4: " + reparsed.toString());

        if (reparsed != null) {
          reparsedDates.add(reparsed);
        } else {
          //print('Failed to parse date after fix: $dateStr');
        }
      }

      //print('Reparsed dates count: ${reparsedDates.length}, Values count: ${values.length}');

      if (reparsedDates.length != values.length) {
        scaffoldMessengerKey.currentState?.showSnackBar(
          SnackBar(content: Text("Error while correcting dates (count mismatch).")),
        );
        clearChartData();
        return false;
      }

      dates.addAll(reparsedDates);

      if (!isAscending(dates)) {
        scaffoldMessengerKey.currentState?.showSnackBar(
          SnackBar(content: Text("Invalid date format detected (still not ascending).")),
        );
        clearChartData();
        //print('Dates fixing failed!');
        return false;
      } else {
        //print('Dates fixed successfully and are ascending.');
      }
    }
    return true;
  }

  /// IMP: Called whenever chart is updated (import, create or open saved chart), to convert csvData to chartDates/Values/Types which are used in chart UI build (for both list and line chart view).
  void _parseCsvDataForChartBuild({bool performDatetimeAscendingOrderCheck = false}) {
    try {
      List<List<dynamic>> rows = const CsvToListConverter().convert(csvData);

      //TBDO PRINT: print("Raw CSV rows:");
      //for (var row in rows) {
      //  print(row);
      //}

      if (rows.isEmpty) {
        setState(() {
          chartDates = [];
          chartValues = [];
          chartTypes = [];
          extraData = {};
        });
        return;
      }

      List<String> headers = rows.first.map((e) => e.toString()).toList();
      //print("Parsed headers: $headers");

      int datetimeIndex =
          headers.indexWhere((h) => h.toLowerCase() == 'datetime');
      int typeIndex = headers.indexWhere((h) => h.toLowerCase() == 'type');
      int amountIndex = headers.indexWhere((h) => h.toLowerCase() == 'amount');

      //TBDO PRINT
      /* print("datetimeIndex " + datetimeIndex.toString());
      print("amountIndex " + amountIndex.toString());
      print("typeIndex " + typeIndex.toString());
      */


      if (datetimeIndex == -1 || amountIndex == -1 || typeIndex == -1) {
        //print("Missing required headers.");
        scaffoldMessengerKey.currentState?.showSnackBar(
            SnackBar(content: Text("Missing required headers.")));
        setState(() {
          chartDates = [];
          chartValues = [];
          chartTypes = [];
          extraData = {};
        });
        return;
      }

      List<DateTime> dates = [];
      List<double> values = [];
      List<String> types = [];
      Map<String, List<dynamic>> extra = {};
      for (int i = 0; i < headers.length; i++) {
        String key = headers[i];
        if (!(key.toLowerCase() == 'datetime' ||
            key.toLowerCase() == 'type' ||
            key.toLowerCase() == 'amount')) {
          extra[key] = [];
        }
      }

      for (int r = 1; r < rows.length; r++) {
        List<dynamic> row = rows[r];
        if (row.length < headers.length) continue;
        String dateStr = row[datetimeIndex].toString();
        DateTime? date = _parseCustomDate(dateStr);

        //print("dateStr date: " + dateStr + " " + date.toString());

        if (date == null) continue;
        double? val =
            double.tryParse(row[amountIndex].toString().replaceAll(',', ''));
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

      //IMP: Post-processing for handling corner case in xlsx import of bank statement where xlsx interprets 12/01/2025 as 1st December instead of 12th January.
      if (performDatetimeAscendingOrderCheck) {
        bool datesOk = _tryFixDatesIfNotAscending(
          dates: dates,
          rows: rows,
          datetimeIndex: datetimeIndex,
          headers: headers,
          values: values,
          scaffoldMessengerKey: scaffoldMessengerKey,
          clearChartData: () {
            setState(() {
              chartDates = [];
              chartValues = [];
              chartTypes = [];
              extraData = {};
            });
          },
        );
        if (!datesOk) {
          return; // stop further processing
        }
      }

      List<int> sortedIndices = List.generate(dates.length, (i) => i)
        ..sort((a, b) => dates[a].compareTo(dates[b]));
      List<DateTime> sortedDates = [for (var i in sortedIndices) dates[i]];
      List<double> sortedValues = [for (var i in sortedIndices) values[i]];
      List<String> sortedTypes = [for (var i in sortedIndices) types[i]];

      Map<String, List<dynamic>> sortedExtra = {};
      extra.forEach((key, list) {
        sortedExtra[key] = [for (var i in sortedIndices) list[i]];
      });

      setState(() {
        chartDates = sortedDates;
        chartValues = sortedValues;
        chartTypes = sortedTypes;
        extraData = sortedExtra;
      });
    } catch (e) {
      //print("Error in _parseCsvData(): $e");
      scaffoldMessengerKey.currentState?.showSnackBar(
          SnackBar(content: Text("Error while parsing CSV data.")));
      setState(() {
        chartDates = [];
        chartValues = [];
        chartTypes = [];
        extraData = {};
      });
    }
  }

  Future<void> _handleSaveChart() async {
    final transactions = CustomTransactionStorage.load(appBarTitle);

    if (transactions.isEmpty &&
        (csvData == "No data imported." || csvData.isEmpty)) {
      scaffoldMessengerKey.currentState
          ?.showSnackBar(SnackBar(content: Text("Nothing to save.")));
      return;
    }
    TextEditingController nameController =
        TextEditingController(text: selectedSavedCsv ?? "");
    String? csvName = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text("Save Chart"),
          content: TextField(
            controller: nameController,
            decoration: InputDecoration(labelText: "Enter a name"),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(null),
              child: Text("Cancel"),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop(nameController.text);
              },
              child: Text("Save"),
            ),
          ],
        );
      },
    );
    if (csvName != null && csvName.isNotEmpty) {
      // Check if a chart with the same name already exists.
      if (savedCsvs.containsKey(csvName) && appBarTitle != csvName) {
        bool? shouldReplace = await showDialog<bool>(
          context: context,
          builder: (context) {
            return AlertDialog(
              title: Text("Replace Chart?"),
              content: Text(
                  "A chart named \"$csvName\" already exists. Do you want to replace it?"),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text("No"),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text("Yes"),
                ),
              ],
            );
          },
        );
        if (shouldReplace != true) {
          return; // Abort saving if user chooses not to replace.
        }
      }

      await CustomTransactionStorage.save(csvName, transactions);

      setState(() {
        savedCsvs[csvName] = csvData;
        selectedSavedCsv = csvName;
        importSource = "saved";
        storage.write('last_import_method', 'saved');
      });
      storage.write('saved_csvs', savedCsvs);
    }
  }

  Future<void> _handleImportFromSMS() async {

    setState(() {
      selectedSummaryMode = "Transaction";
    });

    await runWithLoading(context, () async {

      if (!isIndia) {
        scaffoldMessengerKey.currentState?.showSnackBar(
            SnackBar(content: Text("Note: This feature is designed for Asian users and doesn't work well in your region.")));
      }

      var smsPermissionGranted = await Permission.sms.isGranted;
      if (!smsPermissionGranted) {
        Navigator.pop(context);
        scaffoldMessengerKey.currentState?.showSnackBar(
            SnackBar(content: Text("Please provide SMS permission for this feature to work.")));
        await Permission.sms.request();
      }


      List<Map<String, String>> transactions =
          await TransactionParser.fetchTransactions();
      final result = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => SelectionScreen(transactions: transactions),
        ),
      );
      if (result != null && result is Map<String, dynamic>) {
        List<String>? selectedAccounts =
            (result['selectedAccounts'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList();
        List<String>? selectedCards =
            (result['selectedCards'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList();
        storage.write('last_import_method', 'sms');
        storage.write('selected_accounts', selectedAccounts);
        storage.write('selected_cards', selectedCards);
        List<Map<String, String>> filtered =
            _filterTransactionsOnAccountCardSelection(transactions, selectedAccounts, selectedCards);
        String csv = await TransactionParser.exportToCSV(filtered);
        setState(() {
          csvData = csv;
          importSource = "sms";
          storage.write('last_import_method', 'sms');
        });
        _parseCsvDataForChartBuild();
        Navigator.pop(context);
      } else {
        Navigator.pop(context);
        scaffoldMessengerKey.currentState?.showSnackBar(
            SnackBar(content: Text("SMS Import error: Unknown error.")));
      }
    });
  }

  Future<void> _handleImportStatementCsvFile() async {

    setState(() {
      selectedSummaryMode = "Transaction";
    });

    await runWithLoading(context, () async {
      List<List<dynamic>>? table = await pickFileAndGetTable();
      if (table == null || table.isEmpty || table.first.isEmpty) {
        Navigator.pop(context);
        scaffoldMessengerKey.currentState
            ?.showSnackBar(SnackBar(content: Text("File is empty.")));
        return;
      }
      List<List<dynamic>>? processedTable =
          await processImportedTable(context, table);
      if (processedTable == null) {
        Navigator.pop(context);
        scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(
            content: Text("No valid header row found. Import cancelled.")));
        return;
      }
      if (processedTable.first.length < 3) {
        Navigator.pop(context);
        scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(
            content: Text(
                "File must have at least 3 columns after preprocessing.")));
        return;
      }
      List<String> headers =
          processedTable.first.map((e) => e.toString()).toList();
      final importedCSV = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => CSVStatementFileMapperScreen(
              headers: headers, csvTable: processedTable),
        ),
      );
      if (importedCSV != null && importedCSV is String) {
        setState(() {
          csvData = importedCSV;
          importSource = "statement";
          storage.write('last_import_method', 'statement');
        });
        _parseCsvDataForChartBuild(performDatetimeAscendingOrderCheck: true);
        Navigator.pop(context);
      }
    });
  }

  Future<void> _handleImportStockPriceCsvFile() async {
    setState(() {
      selectedSummaryMode = "Stock";
    });

    await runWithLoading(context, () async {
      List<List<dynamic>>? table = await pickFileAndGetTable();
      if (table == null || table.isEmpty || table.first.isEmpty) {
        Navigator.pop(context);
        scaffoldMessengerKey.currentState
            ?.showSnackBar(SnackBar(content: Text("File is empty.")));
        return;
      }
      List<List<dynamic>>? processedTable =
          await processImportedTable(context, table);

      //print("processedTable length: " + processedTable!.length.toString());

      if (processedTable == null) {
        Navigator.pop(context);
        scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(
            content: Text("No valid header row found. Import cancelled.")));
        return;
      }

      if (processedTable.first.length < 2) {
        Navigator.pop(context);
        scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(
            content: Text(
                "File must have at least 2 columns after preprocessing.")));
        return;
      }
      // Process "source" column if it exists.
      List<String> headerRow =
          processedTable.first.map((e) => e.toString()).toList();
      int sourceIndex =
          headerRow.indexWhere((h) => h.toLowerCase() == "source");
      if (sourceIndex != -1) {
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
                DateTime? dt = _parseCustomDate(value);
                txn['rawDate'] = dt ?? value;
                txn['Timestamp'] =
                    DateFormat('d MMM yyyy, HH:mm').format(txn['rawDate']);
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
        processedTable = newTable;
        await CustomTransactionStorage.save("Spreadsheet data", customTxns);
      }

      List<String> headers =
          processedTable.first.map((e) => e.toString()).toList();

      //print("headers: " + headers.toString());
      //print("processedTable: " + processedTable[1].toString());

      final importedCSV = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) =>
              CSVStockPriceFileMapperScreen(headers: headers, csvTable: processedTable!),
        ),
      );

      if (importedCSV != null && importedCSV is String) {
        //print("importedCSV");
        //print(importedCSV);

        setState(() {
          csvData = importedCSV;
          importSource = "stockprice";
          storage.write('last_import_method', 'spreadsheet');
        });
        _parseCsvDataForChartBuild(performDatetimeAscendingOrderCheck: false);
        Navigator.pop(context);
      }
    });
  }

  Future<void> _handleImportTransactionCsvFile() async {

    setState(() {
      selectedSummaryMode = "Transaction";
    });


    await runWithLoading(context, () async {
      List<List<dynamic>>? table = await pickFileAndGetTable();
      if (table == null || table.isEmpty || table.first.isEmpty) {
        Navigator.pop(context);
        scaffoldMessengerKey.currentState
            ?.showSnackBar(SnackBar(content: Text("File is empty.")));
        return;
      }
      List<List<dynamic>>? processedTable =
      await processImportedTable(context, table);
      if (processedTable == null) {
        Navigator.pop(context);
        scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(
            content: Text("No valid header row found. Import cancelled.")));
        return;
      }
      if (processedTable.first.length < 3) {
        Navigator.pop(context);
        scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(
            content: Text(
                "File must have at least 3 columns after preprocessing.")));
        return;
      }
      // Process "source" column if it exists.
      List<String> headerRow =
      processedTable.first.map((e) => e.toString()).toList();
      int sourceIndex =
      headerRow.indexWhere((h) => h.toLowerCase() == "source");
      if (sourceIndex != -1) {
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
                DateTime? dt = _parseCustomDate(value);
                txn['rawDate'] = dt ?? value;
                txn['Timestamp'] =
                    DateFormat('d MMM yyyy, HH:mm').format(txn['rawDate']);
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
        processedTable = newTable;
        await CustomTransactionStorage.save("Spreadsheet data", customTxns);
      }
      List<String> headers =
      processedTable.first.map((e) => e.toString()).toList();
      final importedCSV = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) =>
              CSVTransactionFileMapperScreen(headers: headers, csvTable: processedTable!),
        ),
      );

      if (importedCSV != null && importedCSV is String) {
        //print("importedCSV");
        //print(importedCSV);

        setState(() {
          csvData = importedCSV;
          importSource = "transaction";
          storage.write('last_import_method', 'spreadsheet');
        });
        _parseCsvDataForChartBuild(performDatetimeAscendingOrderCheck: true);
        Navigator.pop(context);
      }
    });
  }

  Future<void> _handleCreateChart() async {
    final now = DateTime.now();
    final customTxn = {
      'rawDate': now.toIso8601String(),
      'Timestamp': DateFormat('d MMM yyyy, HH:mm').format(now),
      'Value': 100.0,
      'Type': 'temp',
    };

    List<Map<String, dynamic>> customTxns = [];
    customTxns.add(customTxn);
    await CustomTransactionStorage.save("Create New Chart", customTxns);

    setState(() {
      csvData = "";
      importSource = "custom";
      storage.write('last_import_method', 'custom');
    });
    _parseCsvDataForChartBuild();
    Navigator.pop(context);
  }

  Future<void> _handleSavedChartLongPress(
      String name, LongPressStartDetails details) async {
    final RenderBox overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(
          details.globalPosition.dx,
          details.globalPosition.dy,
          40,
          40,
        ),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'delete',
          child: Text('Delete'),
        ),
        PopupMenuItem<String>(
          value: 'export',
          child: Text('Export as CSV'),
        ),
      ],
    );
    if (selected == 'delete') {
      _handleDeleteSavedChart(name);
    } else if (selected == 'export') {
      _handleExportSavedChart(name);
      Navigator.pop(context);
    }
  }

  Future<void> _handleDeleteSavedChart(String name) async {
    bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text("Delete Chart"),
        content:
        Text("Are you sure you want to delete the saved chart '$name'?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text("Cancel"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text("Delete"),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      setState(() {
        savedCsvs.remove(name);
        if (selectedSavedCsv == name) {
          selectedSavedCsv = null;
        }
        storage.write('saved_csvs', savedCsvs);
      });
    }
  }

  Future<void> _handleExportSavedChart(String name) async {
    String csvContent = savedCsvs[name]!;
    List<List<dynamic>> originalRows =
        const CsvToListConverter().convert(csvContent);

    List<dynamic> origHeader;
    if (originalRows.isNotEmpty) {
      origHeader = List<dynamic>.from(originalRows.first);
    } else {
      origHeader = [];
    }
    if (!origHeader.contains("source")) {
      origHeader.add("source");
    }

    List<List<dynamic>> updatedOriginalRows = [];
    updatedOriginalRows.add(origHeader);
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

    List<String> finalHeader =
        List<String>.from(origHeader.map((e) => e.toString()));
    for (var txn in customTxns) {
      Map<String, String> keyMapping = {
        "Value": "amount",
        "Type": "type",
        "Source": "source",
        "rawDate": "datetime",
      };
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

    List<List<dynamic>> finalRows = [];
    finalRows.add(finalHeader);
    List<String> currentOrigHeader =
        List<String>.from(origHeader.map((e) => e.toString()));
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
      Map<String, String> keyMapping = {
        "Timestamp": "datetime",
        "Value": "amount",
        "Type": "type",
      };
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
          mappedTxn["datetime"] =
              DateFormat("yyyy-MM-dd HH:mm:ss.SSS").format(dt);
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

    String finalCsvContent = const ListToCsvConverter().convert(finalRows);
    String filePath = "";
    Directory? downloadDir;
    if (Platform.isAndroid) {
      downloadDir = Directory('/storage/emulated/0/Download');
    }
    if (downloadDir != null) {
      filePath = '${downloadDir.path}/$name.csv';
      File file = File(filePath);
      try {
        await file.writeAsString(finalCsvContent);
        scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(
            content: Text(
                "Exported $name.csv to your Downloads folder.\n Do check your 'Internal Storage/Download' folder!")));
      } catch (e) {
        scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(
            content:
                Text("Failed to exported file! Try deleting existing file.")));
      }
    }
  }

  Future<void> _handleOpenSavedChart(String name) async {
    await runWithLoading(context, () async {
      await Future.delayed(Duration(milliseconds: 500)); // Simulate delay
      setState(() {
        selectedSavedCsv = name;
        csvData = savedCsvs[name]!;
        importSource = "saved";
        storage.write('last_import_method', 'saved');
      });
      _parseCsvDataForChartBuild();
    });
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {

    // Set tile order based on locale, as SMS functionality works in India only. So keeping it last for other regions.
    final importSmsTile = ListTile(
      leading: Icon(Icons.sms_sharp),
      title: Text(
        "Import Bank Data From SMS",
        style: TextStyle(fontSize: 16),
        textAlign: TextAlign.start,
      ),
      onTap: _handleImportFromSMS,
    );

    final importStatementFileTile = ListTile(
      leading: Icon(Icons.account_balance_sharp),
      title: Text("Import Bank Statement File", style: TextStyle(fontSize: 16)),
      onTap: _handleImportStatementCsvFile,
    );

    final importTransactionCsvFileTile = ListTile(
      leading: Icon(Icons.list_alt_sharp),
      title:
      Text("Import Any CSV File", style: TextStyle(fontSize: 16)),
      onTap: _handleImportTransactionCsvFile,
    );

    final importStockPriceCsvFileTile = ListTile(
      leading: Icon(Icons.list_alt_sharp),
      title:
      Text("Import Stock Price CSV File", style: TextStyle(fontSize: 16)),
      onTap: _handleImportStockPriceCsvFile,
    );

    final tileDivider = Divider(
      color: Colors.grey[800],
      thickness: 1.0,
      height: 0.0,
    );

    final tileSizedBox = SizedBox(height: 15);


    // Arrange based on locale
    final importTiles = isIndia
        ? [importSmsTile, importStatementFileTile, tileSizedBox, tileDivider, tileSizedBox, importTransactionCsvFileTile, importStockPriceCsvFileTile]             // India: SMS first
        : [importStatementFileTile, importTransactionCsvFileTile, importStockPriceCsvFileTile, tileSizedBox, tileDivider, tileSizedBox, importSmsTile];            // Others: SMS last




    Map<String, dynamic> chartData = {
      'dates': chartDates,
      'values': chartValues,
      'types': chartTypes,
    };
    chartData.addAll(extraData);

    return WillPopScope(
        onWillPop: () async {
      // Show the ad before exiting
      await AdManager.showExitAdIfNeeded(context);
      return true;
    },
    child:
    Scaffold(
      appBar: AppBar(
        title: Center(
            child: Text(
          appBarTitle,
          style: TextStyle(fontWeight: FontWeight.w300, fontSize: 22),
        )),
        actions: [
          IconButton(
            icon: Icon(Icons.save),
            onPressed: _handleSaveChart,
          ),
        ],
      ),
      drawer: Drawer(
        width: 300,
        backgroundColor: Colors.blueGrey.shade900,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            DrawerHeader(
              decoration: BoxDecoration(
                color: const Color.fromARGB(255, 186, 183, 176),
                image: DecorationImage(
                  image: AssetImage(drawerImage),
                  fit: BoxFit.fitHeight,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [],
              ),
            ),
            SizedBox(height: 15),

            ...importTiles,

            SizedBox(height: 15),
            Divider(
              color: Colors.grey[800],
              thickness: 1.0,
              height: 0.0,
            ),
            SizedBox(height: 15),

            // Option 4: Create New Chart
            ListTile(
              leading: Icon(Icons.create_sharp),
              title: Text("Create New Chart", style: TextStyle(fontSize: 16)),
              onTap: _handleCreateChart,
            ),
            // Option 5: Saved Charts
            ExpansionTile(
              leading: Icon(Icons.star_sharp),
              title: Text("View Saved Charts", style: TextStyle(fontSize: 16)),
              children: savedCsvs.keys.map((name) {
                return GestureDetector(
                  onLongPressStart: (details) =>
                      _handleSavedChartLongPress(name, details),
                  child: ListTile(
                    title: Text(name,
                        style: TextStyle(
                            fontSize: 16,
                            color: const Color.fromARGB(255, 180, 180, 180))),
                    onTap: () => _handleOpenSavedChart(name),
                  ),
                );
              }).toList(),
            ),

            SizedBox(height: 15),
            Divider(
              color: Colors.grey[800],
              thickness: 1.0,
              height: 0.0,
            ),
            SizedBox(height: 15),

            ListTile(
              leading: Icon(Icons.settings_sharp),
              title: Text("Settings", style: TextStyle(fontSize: 16)),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => SettingsScreen()),
                );
              },
            ),

            ListTile(
              leading: Icon(Icons.question_mark_sharp),
              title: Text("How To", style: TextStyle(fontSize: 16)),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => HowToScreen()),
                );
              },
            ),

          ],
        ),
      ),
      body: Center(
        key: UniqueKey(),
        child: () {
          List<int> sortedIndices = List.generate(chartDates.length, (i) => i)
            ..sort((a, b) => chartDates[a].compareTo(chartDates[b]));
          List<DateTime> sortedDates = [
            for (var i in sortedIndices) chartDates[i]
          ];
          List<double> sortedValues = [
            for (var i in sortedIndices) chartValues[i]
          ];
          List<String> sortedTypes = [
            for (var i in sortedIndices) chartTypes[i]
          ];
          Map<String, List<dynamic>> sortedExtra = {};
          extraData.forEach((key, list) {
            sortedExtra[key] = [for (var i in sortedIndices) list[i]];
          });
          Map<String, dynamic> sortedChartData = {
            'dates': sortedDates,
            'values': sortedValues,
            'types': sortedTypes,
          };
          sortedChartData.addAll(sortedExtra);

          //print("sortedDates");
          //print(sortedDates);

          return TimeSeriesChart(
              chartName: appBarTitle, data: {...sortedChartData}, summaryMode: selectedSummaryMode);
        }(),
      ),
    ),
    );
  }
}

/// MyApp: The root widget.
class MyApp extends StatefulWidget {
  const MyApp({super.key});
  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  double _adBannerHeight = 60;

  @override
  void initState() {
    super.initState();

    // Randomize the slider image once at full app start.
    final random = Random();
    int index = random.nextInt(3) + 1;
    drawerImage = "assets/wheres_my_money_image$index.png";

  }

  @override
  Widget build(BuildContext context) {

    return MaterialApp(
      supportedLocales: [
        Locale('en', 'US'),
        Locale('en', 'IN'),
        Locale('hi', 'IN'),
      ],
      title: 'WheresMyMoney',
      scaffoldMessengerKey: scaffoldMessengerKey,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        appBarTheme: AppBarTheme(
          color: Colors.black,
          titleTextStyle: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
          iconTheme: IconThemeData(color: Colors.white),
        ),
        primarySwatch: Colors.blue,
      ),
      home: WillPopScope(
        onWillPop: () async {
          await AdManager.showExitAdIfNeeded(context);
          return true;
        },
        child: HomeScreen(),
      ),
      builder: (context, child) {
        return Stack(
          children: [
            Padding(
              padding: EdgeInsets.only(bottom: _adBannerHeight),
              child: child!,
            ),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: AdaptiveBannerAdWidget(
                onAdHeightChanged: (height) {
                  if (height != _adBannerHeight) {
                    setState(() {
                      _adBannerHeight = height;
                    });
                  }
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class HowToScreen extends StatelessWidget {
  const HowToScreen({super.key});

  // For table of contents
  void scrollTo(GlobalKey key) {
    final ctx = key.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx,
          duration: Duration(milliseconds: 400), alignment: 0.1);
    }
  }

  void _launchURL(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else {
      throw 'Could not launch $url';
    }
  }

  @override
  Widget build(BuildContext context) {

    // For table of contents
    final controller = ScrollController();
    final keys = List.generate(7, (_) => GlobalKey());

    return
      WillPopScope(
        onWillPop: () async {
      // Show the ad before exiting
      await AdManager.showExitAdIfNeeded(context);
      return true;
    },
    child:


    Scaffold(
      appBar: AppBar(
        title: Text(
          "How To",
          style: TextStyle(
            fontWeight: FontWeight.w200,
            fontSize: 22,
          ),
        ),
      ),
      body: SingleChildScrollView(
        controller: controller,
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: 12),
            Text(" Table of Contents\n",
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
            ...List.generate(7, (i) {
              final titles = [
                "1. Introduction",
                "2. Import Bank Data from SMS",
                "3. Import Bank Statement File",
                "4. Import Any CSV File",
                "5. Import Stock Price CSV File",
                "6. Create New Chart",
                "7. View Saved Charts",
              ];
              return InkWell(
                onTap: () => scrollTo(keys[i]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6.0),
                  child: Text(titles[i],
                      style: TextStyle(
                          color: Colors.blue, fontSize: 15)),
                ),
              );
            }),
            SizedBox(height: 24),
            Container(key: keys[0]),
            Text("\n Introduction",
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
            SizedBox(height: 8),
            Text(
                "\nBegin by selecting your preferred currency under 'Settings' if it's not set automatically.\n\nFeatures:\n\na. Import transactions from SMS or Bank Statement.\n\nb. Import transactions or stock price from any CSV file.\n\nc. Create a new transaction or stock price chart.\n\n\nYou can create custom transactions inside these charts and analyze them in Chart or List view.\n\nMoreover you can save charts, export to CSV and even import charts shared by your friends!",
                style: TextStyle(fontSize: 15)),
            SizedBox(height: 30),
            Container(key: keys[1]),
            Text("\n Import Bank Data from SMS",
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
            SizedBox(height: 8),
            Text(
                "\nReads transactions from SMS and identifies the user's Credit-Cards and Bank-Accounts.\n\nYou can select and view the transactions for some or all of them:",
                style: TextStyle(fontSize: 15)),
            SizedBox(height: 30),
            Center(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade800),
                ),
                child: Image.asset('assets/howto1.png',
                    height: 500, fit: BoxFit.cover),
              ),
            ),
            SizedBox(height: 8),
            Text(
                "\nYou can add / remove custom transactions to the chart by clicking here:",
                style: TextStyle(fontSize: 15)),
            SizedBox(height: 30),
            Center(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade800),
                ),
                child: Image.asset('assets/howto2.png',
                    height: 500, fit: BoxFit.cover),
              ),
            ),
            SizedBox(height: 8),
            Text(
                "\nFor SMS transactions, values for Account Type can be either 'ACCOUNT' or 'CARD'.",
                style: TextStyle(fontSize: 15)),
            SizedBox(height: 8),
            Container(key: keys[2]),
            Text("\n\n Import Bank Statement File",
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
            SizedBox(height: 8),
            Text(
                "\nImport Bank-Account or Credit-Card Statement file in CSV/XLXS format.\n\nIf there are multiple tables in the spreadsheet, you will be prompted to select a specific table or hit Next until found:",
                style: TextStyle(fontSize: 15)),
            SizedBox(height: 30),
            Center(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade800),
                ),
                child: Image.asset('assets/howto3.png',
                    height: 500, fit: BoxFit.cover),
              ),
            ),
            SizedBox(height: 8),
            Text(
                "\nThe spreadsheet *must* contain below mandatory columns and their values should be in acceptable ISO format:",
                style: TextStyle(fontSize: 15)),
            SizedBox(height: 30),
            Center(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade800),
                ),
                child: Image.asset('assets/howto4.png',
                    height: 500, fit: BoxFit.cover),
              ),
            ),
            SizedBox(height: 30),
            Container(key: keys[3]),
            Text("\n\n Import Any CSV File",
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
            SizedBox(height: 8),
            Text(
                "\nImport any spreadsheet file in CSV/XLXS format.\n\nThe spreadsheet *must* contain below mandatory columns and values should be in acceptable ISO format:",
                style: TextStyle(fontSize: 15)),
            SizedBox(height: 30),
            Center(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade800),
                ),
                child: Image.asset('assets/howto5.png',
                    height: 500, fit: BoxFit.cover),
              ),
            ),
            Text(
                "\nNote: A new line will be plotted in the chart for each unique 'Type'. 'Type' is not limited to Credit/Debit for transactions, and can be used creatively.\n\nFor example: 'Type' can be mapped to 'Stock Name' column in a CSV to visualize multiple stock price movement as below:",
                style: TextStyle(fontSize: 15)),
            SizedBox(height: 30),
            Center(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade800),
                ),
                child: Image.asset('assets/howto6.png',
                    height: 500, fit: BoxFit.cover),
              ),
            ),
            SizedBox(height: 30),
            Container(key: keys[4]),
            Text("\n\n Import Stock Price CSV File",
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
            SizedBox(height: 8),
            RichText(
              text: TextSpan(
                style: const TextStyle(color: Colors.white, fontSize: 15),
                children: [
                  const TextSpan(
                      text:
                      '\nImport any spreadsheet file in CSV/XLXS format containing stock price data.\n\nYou can view and download historical stock prices from public sources, for example:\n\n'),
                  TextSpan(
                    text: 'https://www.bseindia.com/corporates/List_Scrips.html\n\n',
                    style: const TextStyle(
                      color: Colors.blue,
                      decoration: TextDecoration.underline,
                    ),
                    recognizer: TapGestureRecognizer()
                      ..onTap = () {
                        _launchURL(
                            'https://www.bseindia.com/corporates/List_Scrips.html');
                      },
                  ),
                  TextSpan(
                    text:
                    'https://www.bseindia.com/stock-share-price/infosys-ltd/INFY/500209/.\n\n',
                    style: const TextStyle(
                      color: Colors.blue,
                      decoration: TextDecoration.underline,
                    ),
                    recognizer: TapGestureRecognizer()
                      ..onTap = () {
                        _launchURL(
                            'https://www.bseindia.com/stock-share-price/infosys-ltd/INFY/500209/');
                      },
                  ),
                  const TextSpan(
                      text:
                      'The spreadsheet *must* contain below mandatory columns and values should be in acceptable ISO format:'),
                ],
              ),
            ),
            SizedBox(height: 30),
            Center(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade800),
                ),
                child: Image.asset('assets/howto7.png',
                    height: 500, fit: BoxFit.cover),
              ),
            ),
            SizedBox(height: 30),
            Container(key: keys[5]),
            Text("\n\n Create New Chart",
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
            SizedBox(height: 8),
            Text(
                "\nCreate a new chart containing a dummy custom transaction with temporary entries for 'Datetime', 'Type' and 'Value'. You can add more Types and custom transactions to it.\n\nEach Type will have a separate chart. Type could be Credit / Debit / Stock Name etc depending on your usecase:",
                style: TextStyle(fontSize: 15)),
            SizedBox(height: 30),
            Center(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade800),
                ),
                child: Image.asset('assets/howto8.png',
                    height: 500, fit: BoxFit.cover),
              ),
            ),
            SizedBox(height: 30),
            Container(key: keys[6]),
            Text("\n\n View Saved Charts",
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
            SizedBox(height: 8),
            Text(
                "\nView any chart saved on your device. Long-press a saved chart to delete or export it. \n\nNote: Saved charts can be exported to a file for easy sharing. A shared file can then be imported again easily using the 'Import any CSV File' feature:",
                style: TextStyle(fontSize: 15)),
            SizedBox(height: 30),
            Center(
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade800),
                ),
                child: Image.asset('assets/howto9.png',
                    height: 500, fit: BoxFit.cover),
              ),
            ),
            SizedBox(height: 30),
          ],
        ),
      ),
    ),
      );
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  _SettingsScreenState createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final box = GetStorage();
  bool isAppLockEnabled = false;
  String? selectedCurrencyCode;

  // For App lock
  final LocalAuthentication auth = LocalAuthentication();
  Future<bool> _authenticateWithBiometrics() async {
    try {
      bool canCheckBiometrics = await auth.canCheckBiometrics;
      bool isDeviceSupported = await auth.isDeviceSupported();
      if (!canCheckBiometrics || !isDeviceSupported) return false;

      bool didAuthenticate = await auth.authenticate(
        localizedReason: 'Please authenticate to enable App Lock',
        options: const AuthenticationOptions(
          biometricOnly: false, // Allows PIN/Pattern too
          stickyAuth: true,
        ),
      );
      return didAuthenticate;
    } catch (e) {
      scaffoldMessengerKey.currentState?.showSnackBar(
        SnackBar(content: Text("Biometric auth error: ${e.toString()}")),
      );
      return false;
    }
  }

  @override
  void initState() {
    super.initState();

    isAppLockEnabled = box.read('enableAppLock') ?? false;
    selectedCurrencyCode = box.read('selectedCurrency') ?? '';
  }



  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        await AdManager.showExitAdIfNeeded(context);
        return true;
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            "Settings",
            style: TextStyle(
              fontWeight: FontWeight.w200,
              fontSize: 22,
            ),
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Currency setting
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text("Set Currency", style: TextStyle(fontSize: 18)),
                trailing: Text(
                  selectedCurrencyCode ?? '',
                  style: TextStyle(fontSize: 16, color: Colors.white),
                ),
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => SetCurrencyScreen()),
                  );

                  // Refresh the selected currency after returning
                  setState(() {
                    selectedCurrencyCode = box.read('selectedCurrency') ??
                        NumberFormat.simpleCurrency().currencyName;
                  });

                },
              ),
              Divider(color: Colors.grey.shade600),
              // App Lock setting
              CheckboxListTile(
                title: Text("Enable App Lock", style: TextStyle(fontSize: 18)),
                value: isAppLockEnabled,
                onChanged: (value) async {
                  if (value == true) {
                    bool didAuthenticate = await _authenticateWithBiometrics();
                    if (didAuthenticate) {
                      setState(() {
                        isAppLockEnabled = true;
                        box.write('enableAppLock', true);
                      });
                    }
                  } else {
                    setState(() {
                      isAppLockEnabled = false;
                      box.write('enableAppLock', false);
                    });
                  }
                },
                controlAffinity: ListTileControlAffinity.trailing,
                contentPadding: EdgeInsets.zero,
              ),

              Divider(color: Colors.grey.shade600),
            ],
          ),
        ),
      ),
    );
  }
}

class SetCurrencyScreen extends StatefulWidget {
  @override
  _SetCurrencyScreenState createState() => _SetCurrencyScreenState();
}

class _SetCurrencyScreenState extends State<SetCurrencyScreen> {
  final box = GetStorage();
  String? selectedCurrencyCode;

  final List<Currency> currencies = allCurrencies;

  @override
  void initState() {
    super.initState();

    // Get currency from storage or default to system locale
    selectedCurrencyCode = box.read('selectedCurrency') ??
        NumberFormat.simpleCurrency().currencyName;
  }

  @override
  Widget build(BuildContext context) {
    currencies.sort((a, b) => a.code.compareTo(b.code));

    return Scaffold(
      appBar: AppBar(
        title: Text(
          "Select Currency",
          style: TextStyle(
            fontWeight: FontWeight.w200,
            fontSize: 22,
          ),
        ),
      ),
      body: ListView.builder(
        itemCount: currencies.length,
        itemBuilder: (context, index) {
          final currency = currencies[index];
          final isSelected = currency.code == selectedCurrencyCode;

          return ListTile(
            title: Text("${currency.code} (${currency.symbols})"),
            trailing: isSelected ? Icon(Icons.check, color: Colors.green) : null,
            onTap: () {
              setState(() {
                selectedCurrencyCode = currency.code;
              });
              box.write('selectedCurrency', currency.code);
              Navigator.pop(context); // Return after selection
            },
          );
        },
      ),
    );
  }
}