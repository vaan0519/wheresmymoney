import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart'; // For TimeSeriesChart
import 'package:intl/intl.dart'; // For parsing date (DateFormat)
import 'package:get_storage/get_storage.dart'; // For saving custom transactions for a chart and other data (GetStorage)
import 'dart:convert'; // For encoding/decoding saved data to/from json (jsonDecode)

import '../interstitial_ad_manager.dart'; // For ads (InterstitialAdManager)
import 'package:google_mobile_ads/google_mobile_ads.dart'; // For ads (MobileAds)

import 'package:wheresmymoney/currency_helper.dart'; // For getPrimaryCurrencySymbol

// ---------- Helper classes start ------------

/// Helper class for picking date and time in AddCustomTransactionScreen (_handleTimestampFieldTap)
class DateTimeHelper {
  static Future<DateTime?> selectDateTime(BuildContext context) async {
    DateTime? pickedDate = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (pickedDate == null) return null;
    TimeOfDay? pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );
    if (pickedTime == null) return null;
    return DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );
  }
}

/// Helper class to store peak dot info for the chart  (_buildOverlayLabels)
class _PeakDot {
  final String series;
  final int index;
  final double value;
  final int seriesLength;
  _PeakDot({
    required this.series,
    required this.index,
    required this.value,
    required this.seriesLength,
  });
}

/// Helper class for saving and fetching transactions for a given chart name
class CustomTransactionStorage {
  static final box = GetStorage();

  static List<Map<String, dynamic>> load(String chartName) {
    final stored = box.read(chartName);
    if (stored != null) {
      if (stored is String) {
        final List<dynamic> list = jsonDecode(stored);
        return list.map((e) {
          final map = Map<String, dynamic>.from(e);
          if (map.containsKey('rawDate') && map['rawDate'] is String) {
            map['rawDate'] = DateTime.parse(map['rawDate']);
          }
          return map;
        }).toList();
      } else if (stored is List) {
        return stored.map((e) {
          final map = Map<String, dynamic>.from(e);
          if (map.containsKey('rawDate') && map['rawDate'] is String) {
            map['rawDate'] = DateTime.parse(map['rawDate']);
          }
          return map;
        }).toList();
      }
    }
    return [];
  }

  static Future<void> save(
      String chartName, List<Map<String, dynamic>> transactions) async {
    final jsonString = jsonEncode(transactions, toEncodable: (object) {
      if (object is DateTime) return object.toIso8601String();
      return object;
    });
    await box.write(chartName, jsonString);
    //print("Saving: $jsonString");
  }
}


/// Helper class for saving and fetching a Map<String, String>
class CustomMerchantCategoryStorage {
  static final box = GetStorage();

  static Map<String, String> load() {
    final stored = box.read('customMerchantCategories');
    if (stored != null) {
      if (stored is String) {
        final Map<String, dynamic> map = jsonDecode(stored);
        return map.map((key, value) => MapEntry(key, value.toString()));
      } else if (stored is Map) {
        return Map<String, String>.from(stored.map((key, value) => MapEntry(key, value.toString())));
      }
    }
    return {};
  }

  static Future<void> save(Map<String, String> data) async {
    final jsonString = jsonEncode(data);
    await box.write('customMerchantCategories', jsonString);
  }
}

/// Helper class for saving and fetching a List<String>
class CustomCategoryStorage {
  static final box = GetStorage();

  static List<String> load() {
    final stored = box.read('customCategories');
    if (stored != null) {
      if (stored is String) {
        final List<dynamic> list = jsonDecode(stored);
        return list.map((e) => e.toString()).toList();
      } else if (stored is List) {
        return List<String>.from(stored.map((e) => e.toString()));
      }
    }
    return [];
  }

  static Future<void> save(List<String> data) async {
    final jsonString = jsonEncode(data);
    await box.write('customCategories', jsonString);
  }
}


/// Helper class to encapsulate aggregation parameters for chart data (_getAggregationParams).
class AggregationParams {
  final DateTime startDate;
  final int count;
  final String type;
  final DateTime Function(DateTime) keyGenerator;
  AggregationParams({
    required this.startDate,
    required this.count,
    required this.type,
    required this.keyGenerator,
  });
}

// ---------- Helper classes end ------------


// ---------- Helper functions start ------------

/// Returns aggregation parameters based on the selected period in the chart (updateDisplayData)
AggregationParams _getAggregationParams(String period, DateTime currentDate) {
  switch (period) {
    case '1D':
      DateTime startDate =
          DateTime(currentDate.year, currentDate.month, currentDate.day);
      return AggregationParams(
        startDate: startDate,
        count: 24,
        type: 'hourly',
        keyGenerator: (date) =>
            DateTime(date.year, date.month, date.day, date.hour),
      );
    case '7D':
      int daysToMonday = currentDate.weekday - DateTime.monday;
      DateTime startDate = DateTime(
          currentDate.year, currentDate.month, currentDate.day - daysToMonday);
      return AggregationParams(
        startDate: startDate,
        count: 7,
        type: 'daily',
        keyGenerator: (date) => DateTime(date.year, date.month, date.day),
      );
    case '1M':
      DateTime startDate = DateTime(currentDate.year, currentDate.month, 1);
      int daysInMonth =
          DateTime(currentDate.year, currentDate.month + 1, 0).day;
      return AggregationParams(
        startDate: startDate,
        count: daysInMonth,
        type: 'daily',
        keyGenerator: (date) => DateTime(date.year, date.month, date.day),
      );
    case '1Y':
      DateTime startDate = DateTime(currentDate.year, 1, 1);
      return AggregationParams(
        startDate: startDate,
        count: 12,
        type: 'monthly',
        keyGenerator: (date) => DateTime(date.year, date.month, 1),
      );
    case '5Y':
      int startYear = currentDate.year - (currentDate.year % 5);
      DateTime startDate = DateTime(startYear, 1, 1);
      return AggregationParams(
        startDate: startDate,
        count: 60,
        type: 'monthly',
        keyGenerator: (date) => DateTime(date.year, date.month, 1),
      );
    default:
      DateTime startDate =
          DateTime(currentDate.year, currentDate.month, currentDate.day);
      return AggregationParams(
        startDate: startDate,
        count: 24,
        type: 'hourly',
        keyGenerator: (date) =>
            DateTime(date.year, date.month, date.day, date.hour),
      );
  }
}

/// Returns the initial target date for navigation in chart based on period (navigate)
DateTime _calculateInitialTargetDate(
    DateTime currentDate, int step, String period) {
  switch (period) {
    case '1D':
      return DateTime(currentDate.year, currentDate.month, currentDate.day)
          .add(Duration(days: step));
    case '7D':
      int daysToMonday = currentDate.weekday - DateTime.monday;
      DateTime currentWeekStart =
          currentDate.subtract(Duration(days: daysToMonday));
      return currentWeekStart.add(Duration(days: step * 7));
    case '1M':
      int newMonth = currentDate.month + step;
      int newYear = currentDate.year;
      while (newMonth > 12) {
        newYear++;
        newMonth -= 12;
      }
      while (newMonth < 1) {
        newYear--;
        newMonth += 12;
      }
      return DateTime(newYear, newMonth, 1);
    case '1Y':
      return DateTime(currentDate.year + step, 1, 1);
    case '5Y':
      return DateTime(currentDate.year + step * 5, 1, 1);
    default:
      return currentDate;
  }
}

/// Builds overlay label widgets for the top 3 peak dots in the chart.
List<Widget> _buildOverlayLabels({
  required Map<String, List<DateTime>> displayDatesByType,
  required Map<String, List<double>> displayValuesByType,
  required Set<String> selectedTypes,
  required double chartWidth,
  required double chartHeight,
  required double yAxisMaxValue,
  required String Function(double, int) formatYAxisValue,
  required Color Function(String) getColorForType,
}) {
  List<_PeakDot> peakDots = [];
  displayDatesByType.forEach((series, datesList) {
    if (selectedTypes.contains(series)) {
      List<double> values = displayValuesByType[series]!;
      int len = values.length;
      for (int i = 0; i < len; i++) {
        double v = values[i];
        if (v != 0) {
          peakDots.add(
              _PeakDot(series: series, index: i, value: v, seriesLength: len));
        }
      }
    }
  });
  peakDots.sort((a, b) => b.value.compareTo(a.value));
  List<_PeakDot> topDots = peakDots.take(3).toList();
  List<Widget> overlayLabels = [];
  for (var dot in topDots) {
    List<int> firstNonZeroList = [];
    List<int> lastNonZeroList = [];
    for (String type in selectedTypes) {
      if (!displayValuesByType.containsKey(type)) continue;
      List<double> seriesValues = displayValuesByType[type]!;
      int firstNonZero = seriesValues.indexWhere((v) => v != 0);
      int lastNonZero = seriesValues.lastIndexWhere((v) => v != 0);
      if (firstNonZero != -1) {
        int effectiveFirst = firstNonZero > 0 ? firstNonZero - 1 : firstNonZero;
        firstNonZeroList.add(effectiveFirst);
      }
      if (lastNonZero != -1) {
        int effectiveLast = lastNonZero < seriesValues.length - 1
            ? lastNonZero + 1
            : lastNonZero;
        lastNonZeroList.add(effectiveLast);
      }
    }
    int globalFirst = firstNonZeroList.isNotEmpty
        ? firstNonZeroList.reduce((a, b) => a < b ? a : b)
        : 0;
    int globalLast = lastNonZeroList.isNotEmpty
        ? lastNonZeroList.reduce((a, b) => a > b ? a : b)
        : 0;
    int globalFilteredLength = globalLast - globalFirst + 1;
    int filteredIndex = dot.index - globalFirst;
    double xPos = globalFilteredLength > 1
        ? (filteredIndex / (globalFilteredLength - 1)) * chartWidth
        : 0;
    double yPos = chartHeight * (1 - (dot.value / yAxisMaxValue));
    double labelWidth = 60;
    double labelHeight = 16;
    if (xPos + labelWidth > chartWidth) {
      xPos = chartWidth - labelWidth - 6;
    }
    if (yPos < 0) {
      yPos = 0;
    }
    if (yPos + labelHeight > chartHeight) {
      yPos = chartHeight - labelHeight;
    }
    overlayLabels.add(Positioned(
      left: xPos + 5,
      top: yPos - 50,
      child: Container(
        width: labelWidth,
        height: labelHeight,
        decoration: BoxDecoration(
          color: Colors.grey[900],
          border: Border.all(color: getColorForType(dot.series)),
          borderRadius: BorderRadius.circular(8.0),
        ),
        child: Center(
          child: Text(
            "${getPrimaryCurrencySymbol()}. ${formatYAxisValue(dot.value, 1)}",
            style: TextStyle(
              color: getColorForType(dot.series),
              fontSize: 11,
            ),
          ),
        ),
      ),
    ));
  }
  return overlayLabels;
}

// ---------- Helper functions end ------------


class TimeSeriesChart extends StatefulWidget {
  final Map<String, List<dynamic>> data;
  final String chartName;
  final String summaryMode;

  const TimeSeriesChart({super.key, required this.data, required this.chartName, required this.summaryMode});
  @override
  _TimeSeriesChartState createState() => _TimeSeriesChartState();
}

class _TimeSeriesChartState extends State<TimeSeriesChart> {

  /* IMP:
    initState (IMP Called whenever new chart is loaded for example from SMS, CSV, Bank statement, New or Saved chart.
        IMP: widget.data -> dates/values/types
        IMP: dates/values/Types -> originalDates/Values/Types/ExtraData

    _updateDisplayData: (IMP Called before chart update)
        _mergeCustomTxnRowsAndAddCategoryColToWidgetData:
            IMP: originalDates/Values/Types/ExtraData + Custom Txns -> widget.data

        IMP: widget.data -> dates/values/types

        _aggregateByType:
            IMP: dates/values/types -> displayDatesByType/Values/Extras (IMP Displayed by line chart and list view)
   */
  
  late List<DateTime> _originalDates;
  late List<double> _originalValues;
  late List<String> _originalTypes;
  final Map<String, List<dynamic>> _originalExtraData = {};

  late List<DateTime> _dates;
  late List<double> _values;
  late List<String> _types;

  final Map<String, List<DateTime>> _displayDatesByType = {};
  final Map<String, List<double>> _displayValuesByType = {};
  final Map<String, Map<String, List<dynamic>>> _displayExtrasByType = {};

  
  double? _touchX;
  bool _isLoading = false;

  int _currentIndex = 0;
  String _selectedPeriod = '1D';
  String _selectedChartView = 'Line';
  Set<String> _selectedTypes = {};

  String _selectedSummaryMode = 'Transaction';

  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();

    _selectedSummaryMode = widget.summaryMode;

    MobileAds.instance.initialize(); // Initialize adaptive banner ads
    AdManager.loadRewardedInterstitialAd(); // Initialize rewarded interstitial ads


    //print("Chart Name: ${widget.chartName}");
    _dates = widget.data['dates'] != null && widget.data['dates']!.isNotEmpty
        ? List<DateTime>.from(widget.data['dates'] as List)
        : [];
    _values = widget.data['values'] != null && widget.data['values']!.isNotEmpty
        ? List<double>.from(widget.data['values'] as List)
        : [];
    _types = widget.data['types'] != null && widget.data['types']!.isNotEmpty
        ? List<String>.from(widget.data['types'] as List)
        : [];
    _originalDates = List<DateTime>.from(_dates);
    _originalValues = List<double>.from(_values);
    _originalTypes = List<String>.from(_types);
    widget.data.forEach((key, value) {
      if (key != 'dates' && key != 'values' && key != 'types') {
        _originalExtraData[key] = List<dynamic>.from(value);
      }
    });
    List<Map<String, dynamic>> customTx =
    CustomTransactionStorage.load(widget.chartName);
    //print("Loaded custom transactions for ${widget.chart_name}: $customTx");
    if ((_dates.isEmpty || _values.isEmpty || _types.isEmpty) &&
        customTx.isEmpty) {
      //print("Error: One or more required data lists are empty. Skipping aggregation.");
      //TBDO Add snackbar?
      return;
    }
    setState(() {
      _currentIndex = _dates.length - 1;
      _updateDisplayData();
      _selectedTypes = _types.toSet();
    });
  }



  // ---------- Common build related functions start ------------

  // For line chart view (x-axis titles)
  double _getIntervalForPeriod(String period) {
    switch (period) {
      case '1D':
        return 4;
      case '7D':
        return 1;
      case '1M':
        return 5;
      case '1Y':
        return 1;
      case '5Y':
        return 12;
      default:
        return 1;
    }
  }

  // For line chart view, and common bottom section containing Types.
  Color _getColorForType(String type) {
    if (type.toLowerCase() == "debit") {
      return Colors.red.shade300;
    }
    if (type.toLowerCase() == "credit") {
      return Colors.green.shade300;
    }
    final int hash = type.hashCode;
    final int r = (hash & 0xFF0000) >> 16;
    final int g = (hash & 0x00FF00) >> 8;
    final int b = hash & 0x0000FF;
    const int minBrightness = 200;
    final int adjustedR = (r + minBrightness) % 256;
    final int adjustedG = (g + minBrightness) % 256;
    final int adjustedB = (b + minBrightness) % 256;
    return Color.fromARGB(255, adjustedR, adjustedG, adjustedB);
  }

  // For both list view and line chart view
  String _formatYAxisValue(double value, int decimalPoints) {
    //TBDO Add billion and change C to Cr etc. Will need to allot extra space to y axis titles too.
    if (value >= 1e7 || value <= -1e7) return '${(value / 1e7).toStringAsFixed(decimalPoints)}C';
    if (value >= 1e5 || value <= -1e5) return '${(value / 1e5).toStringAsFixed(decimalPoints)}L';
    if (value >= 1e3 || value <= -1e3) return '${(value / 1e3).toStringAsFixed(decimalPoints)}K';
    return value.toStringAsFixed(decimalPoints);
  }

  // For common bottom section (max, total, avg per day/month/year etc)
  Map<String, String> _getSummaryLabels() {
    if (_selectedPeriod == '1D') {
      return {
        'max': 'Max / Hour:',
        'avg': 'Avg / Hour:',
        'total': 'Total / Day:',
        'high': 'High:',
        'low': 'Low:',
        'change': 'Change:'
      };
    } else if (_selectedPeriod == '7D') {
      return {
        'max': 'Max / Day:',
        'avg': 'Avg / Day:',
        'total': 'Total / Week:',
        'high': 'High:',
        'low': 'Low:',
        'change': 'Change:'
      };
    } else if (_selectedPeriod == '1M') {
      return {
        'max': 'Max / Day:',
        'avg': 'Avg / Day:',
        'total': 'Total / Month:',
        'high': 'High:',
        'low': 'Low:',
        'change': 'Change:'
      };
    } else if (_selectedPeriod == '1Y') {
      return {
        'max': 'Max / Month:',
        'avg': 'Avg / Month:',
        'total': 'Total / Year:',
        'high': 'High:',
        'low': 'Low:',
        'change': 'Change:'
      };
    } else if (_selectedPeriod == '5Y') {
      return {
        'max': 'Max / Month:',
        'avg': 'Avg / Month:',
        'total': 'Total / 5 Years:',
        'high': 'High:',
        'low': 'Low:',
        'change': 'Change:'
      };
    } else {
      return {'max': 'Max:', 'avg': 'Avg:', 'total': 'Total:', 'high': 'High:', 'low': 'Low:', 'change': 'Change:'};
    }
  }

  // For line chart view
  String _formatTooltipTimestamp(DateTime timestamp) {
    switch (_selectedPeriod) {
      case '1D':
        return '${DateFormat('HH:00').format(timestamp)} hrs';
      case '7D':
      case '1M':
        return DateFormat('d MMM').format(timestamp);
      case '1Y':
        return DateFormat('MMM').format(timestamp);
      case '5Y':
        return DateFormat('MMM yyyy').format(timestamp);
      default:
        return DateFormat('d MMM yyyy, HH:mm').format(timestamp);
    }
  }

  // For list view (returns ordered CSV columns for the table)
  List<String> _getOrderedColumns(Map<String, dynamic> row) {
    final preferred = ["Timestamp", "Type", "Value", "Merchant", "Category", "Recurring"];
    final others = row.keys.where((key) => !preferred.contains(key)).toList();
    final orderedKeys = <String>[];
    for (final col in preferred) {
      if (row.containsKey(col)) orderedKeys.add(col);
    }
    orderedKeys.addAll(others);
    return orderedKeys;
  }

  // ---------- Common build related functions end ------------

  // ---------- _updateDisplayData start (for line chart view build) ------------

  void _mergeCustomTxnRowsAndAddCategoryColToWidgetData() {
    List<String> extraKeys = _originalExtraData.keys.toList();
    //print("extraKeys");
    //print(extraKeys);

    // For category column
    extraKeys.add('Category');
    _originalExtraData['Category'] = [];
    Map<String, String> customMerchantCategories = CustomMerchantCategoryStorage.load();


    List<Map<String, dynamic>> merged = [];
    int n = _originalDates.length;
    for (int i = 0; i < n; i++) {
      Map<String, dynamic> row = {
        'rawDate': _originalDates[i],
        'Value': _originalValues[i],
        'Type': _originalTypes[i],
      };
      for (var key in extraKeys) {
        List<dynamic> extraList = _originalExtraData[key]!;
        row[key] = (i < extraList.length ? extraList[i] : 'N/A');
      }
      // Handle category based on merchant
      row['Category'] = customMerchantCategories[row['Merchant'].toString().trim()] ?? "N/A";

      //TBDO PRINT
      /* print("row['Merchant']1 ${row['Merchant']}");
      print("customMerchantCategories[row['Merchant']] ${row['Merchant']} ${customMerchantCategories[row['Merchant']]}");
      for (var key in customMerchantCategories.keys) {
        print("customMerchantCategories[key] $key ${customMerchantCategories[key]}");
      } */

      merged.add(row);
    }
    List<Map<String, dynamic>> customTx =
        CustomTransactionStorage.load(widget.chartName);
    for (var tx in customTx) {
      for (var key in extraKeys) {
        if (!tx.containsKey(key) || tx[key] == "") {
          tx[key] = 'N/A';
        }
      }
      // Handle category based on merchant
      tx['Category'] = customMerchantCategories[tx['Merchant'].toString().trim()] ?? "N/A";
      //TBDO print("tx['Merchant']1 ${tx['Merchant']}");
      merged.add(tx);
    }
    //print("merged");
    //print(merged);
    merged.sort((a, b) =>
        (a['rawDate'] as DateTime).compareTo(b['rawDate'] as DateTime));

    //print("widget.data['dates'] 1");
    //print(widget.data['dates']);
    widget.data['dates'] = merged.map((row) => row['rawDate']).toList();
    //print("widget.data['dates'] 1");
    //print(widget.data['dates']);

    widget.data['values'] = merged.map((row) => row['Value']).toList();
    widget.data['types'] = merged.map((row) => row['Type']).toList();
    for (var key in extraKeys) {
      //print("widget.data[key] 1");
      //print(widget.data[key]);

      widget.data[key] = merged.map((row) => row[key]).toList();
      //print("widget.data[key] 2");
      //print(widget.data[key]);
    }
  }

  List<DateTime> _generateTimestamps(DateTime startDate,
      {required int interval, required int count, required String type}) {
    return List.generate(
      count,
          (i) {
        switch (type) {
          case 'hourly':
            return DateTime(
                startDate.year, startDate.month, startDate.day, i * interval);
          case 'daily':
            return startDate.add(Duration(days: i * interval));
          case 'monthly':
            int year =
                startDate.year + ((startDate.month + i * interval - 1) ~/ 12);
            int month = (startDate.month + i * interval - 1) % 12 + 1;
            return DateTime(year, month, 1);
          default:
            throw ArgumentError('Unsupported timestamp type: $type');
        }
      },
    );
  }

  void _aggregateByType(
      List<DateTime> timestamps, DateTime Function(DateTime) keyGenerator, Map<String, List<dynamic>> data) {
    _displayDatesByType.clear();
    _displayValuesByType.clear();
    _displayExtrasByType.clear();

    _types.toSet().forEach((type) {
      // Collect indices for this type.
      List<int> indices = [];
      for (int i = 0; i < _types.length; i++) {
        if (_types[i] == type) {
          indices.add(i);
        }
      }

      // Aggregate 'Value'
      Map<DateTime, double> alignedData = {for (var ts in timestamps) ts: 0.0};
      for (int idx in indices) {
        DateTime bucketKey = keyGenerator(_dates[idx]);
        if (alignedData.containsKey(bucketKey)) {
          if (_selectedSummaryMode == "Stock") { // Closing price is set as aggregated value in case of 'Stock' mode.
            alignedData[bucketKey] = _values[idx];
          } else {
            alignedData[bucketKey] = alignedData[bucketKey]! + _values[idx];
          }
        }
      }

      // Get extra column keys (all keys except 'dates', 'values', and 'types').
      List<String> extraKeys = data.keys
          .where((key) => key != 'dates' && key != 'values' && key != 'types')
          .toList();

      // Initialize a map to hold aggregated values for each extra column.
      Map<String, Map<DateTime, dynamic>> alignedExtras = {};
      for (var extraKey in extraKeys) {
        alignedExtras[extraKey] = {for (var ts in timestamps) ts: null};
      }

      // Aggregate extra columns.
      for (int idx in indices) {
        DateTime bucketKey = keyGenerator(_dates[idx]);
        for (var extraKey in extraKeys) {
          var extraValue = data[extraKey]?[idx];
          if (extraValue != null) {
            String formatted = "$extraValue\n(${getPrimaryCurrencySymbol()}. ${_values[idx]})";
            if (alignedExtras[extraKey]![bucketKey] == null) {
              alignedExtras[extraKey]![bucketKey] = [formatted];
            } else if (alignedExtras[extraKey]![bucketKey] is List) {
              alignedExtras[extraKey]![bucketKey].add(formatted);
            }
          }
        }
      }

      // Convert aggregated extra columns to lists (ordered as in timestamps).
      _displayExtrasByType[type] = {};
      for (var extraKey in extraKeys) {
        _displayExtrasByType[type]![extraKey] =
            alignedExtras[extraKey]!.values.toList();
      }

      // Save aggregated dates and values.
      _displayDatesByType[type] = alignedData.keys.toList();
      _displayValuesByType[type] = alignedData.values.toList();

      //print("displayDatesByType");
      //print(displayDatesByType);
      //print("displayValuesByType");
      //print(displayValuesByType);
      //print("displayExtrasByType");
      //print(displayExtrasByType);
    });
  }

  String _getDaySuffix(int day) {
    if (day >= 11 && day <= 13) return "th";
    switch (day % 10) {
      case 1:
        return "st";
      case 2:
        return "nd";
      case 3:
        return "rd";
      default:
        return "th";
    }
  }

  // IMP If a transactions value, type and merchant repeats then mark it as recurring transaction. A recurring transaction can be one of these based on the date: "Daily", day of the week like "Monday"/"Tuesday" etc, day of the month like "1st"/"2nd" etc, general time of month like "Month-Start" (ie within first week of month) or "Month-End" (ie within last week of month) etc.
  Map<String, List> _identifyRecurringTransactions(Map<String, List> data) {
    Map<String, List> newData = {};
    if (data.containsKey('Merchant')) {
      data.forEach((key, value) {
        newData[key] = List.from(value);
      });

      // Initialize empty Recurring column
      newData['Recurring'] = List.filled(_values.length, 'N/A');

      // Recurrence detection logic
      List<dynamic> rawMerchants = data['Merchant'] as List;
      List<String> merchants = rawMerchants.map((e) => e.toString()).toList();

      Map<String, List<int>> recurringIndices = {};

      for (int i = 0; i < _values.length; i++) {
        String key = "${_values[i]}|${_types[i]}|${merchants[i]}";
        if (_values[i] > 190000) {
          //print("salary? $key");
          //print("data['Merchant'][i] " + data['Merchant']![i].toString());
          //print("data['Merchant'][i] " + data['Merchant']![i].toString());
        }

        recurringIndices.putIfAbsent(key, () => []).add(i);
      }

      recurringIndices.forEach((key, indices) {

        if (indices.length < 3) return;
        //print("key: " + key);

        List<DateTime> recurringDates =
        indices.map((i) => _dates[i]).toList()..sort();
        recurringDates = recurringDates.reversed.toList();

        String recurrenceLabel = "Random"; // Default if no pattern

        if (recurringDates.length >= 3) {
          List<int> dayGaps = [];
          for (int j = 1; j < recurringDates.length; j++) {
            dayGaps.add(recurringDates[j-1].difference(recurringDates[j]).inDays);
          }

          double avgGap = dayGaps.reduce((a, b) => a + b) / dayGaps.length;

          if (avgGap.round() == 1) {
            recurrenceLabel = "Daily";
          } else if ([6, 7, 8].contains(avgGap.round())) {
            recurrenceLabel = "Every " + DateFormat.E().format(recurringDates[0]); // e.g., Monday
          } else if (avgGap >= 25 && avgGap <= 35) {
            int day = recurringDates[0].day;
            if (day <= 7) {
              recurrenceLabel = "Month-Start";
            } else if (day >= 25) {
              recurrenceLabel = "Month-End";
            } else {
              recurrenceLabel = "${day}${_getDaySuffix(day)} of month";
            }
          } else if (avgGap >= 320 && avgGap <= 380) {
            // Approx. 1 year recurrence
            recurrenceLabel = "Yearly " + DateFormat.MMM().format(recurringDates[0]); // "Jan", "Feb", etc.
          }
        }

        for (int i in indices) {
          newData['Recurring']?[i] = recurrenceLabel;
        }
      });
    }
    return newData;
  }

  // IMP Auto-detect categories for some merchants like zomato, swiggy etc
  Map<String, List> _identifyCategoriesOfTransactions(Map<String, List> data) {
    Map<String, List> newData = {};
    if (data.containsKey('Merchant')) {
      data.forEach((key, value) {
        newData[key] = List.from(value);
      });

      // Category detection logic
      List<String> merchants = (data['Merchant'] as List).map((e) => e.toString()).toList();
      List<String> categories = (data['Category'] as List).map((e) => e.toString()).toList();

      final Map<String, List<String>> categoryPatterns = {
        'Insurance':                ['policy'],
        'Education':                ['iikigai', 'education'],
        'Investments':              ['zerodha', 'icicidirect', 'groww'],
        'Personal Care':            ['salon', 'saloon', 'mens', 'womens', 'spa', 'hair', 'body', 'yoga', 'meditation'],
        'Medical':                  ['apollo', 'ramdev', 'medical', 'pharm', 'hospital', 'clinic', 'columbia phoen', 'care', 'dalvkot'],
        'Food & Dining':            ['adyar ananda','anand sweets','art of delight','bake','bar','beverage','bier','bistro','bundl','cafe','cake','cassoi','chaat','kapers','chaayo','chai','chocolate','chulha','coffee','cookie','coquet','corner house','corridor seven','costa','desserts','dilli','district','dining','dine','dominos','eat','empire','fast food','fastfood','feast','food','theobrama','halidrams','hard rock','hoysala village','hunger','ice cream','apsara','icecream','ideals','kaapi','katta','kfc','laddoo','liquor','mitti','momo','mooch marod','mtr','nagarjuna','naived','paper and pie','pitcher','popeyes','rameshwaram','ras kunj','restaurant','sling','smokey','smoor','sodexo','spirit','subway','sweets','swiggy','taco bell','tea','toscano','treat','truffles','udupi','wine','woodys','zomato','muffin','pastry','pizza','burger','mcdonalds','dosa'],
        'Leisure & Entertainment':  ['bigtree','bookmyshow','sonyliv','netflix','primevideo','hotstar'],
        'Shopping & Groceries':     ['basket','bazar','bazaar','designs','myntra','dream baby','enterprise','fancy','flipkart','fresh','mart','garment','geddit','grofers','hamelys','licious','life style','lifestyle','loyal world','market','nexus','pantaloons','retail','westside','zepto','zudio','aditya birla fa','blinkit','bata','amazon'],
        'Bills & Utilities':        ['act broadband','broadband','internet','fuel','urban company','urbanclap','billdesktez','bpcl','google','payu','rzpx','india clearing','indiaclearing','infibeam','amazon pay','blue dart','bluedart','razorpay'],
        'Travel':                   ['travel','airbnb','metro','bangalore inter','tours','beach','hotel','bus','magic bus','make my trip','trip','makemytrip','mmt','ola','uber','parking zoomcar','bmtc','resort','villa','hostel','stay','booking'],
      };

      for (int i = 0; i < _values.length; i++) {
        if (categories[i] == "N/A") {
          final m = merchants[i].toLowerCase();
          String bestCat = '';
          int bestLen = 0;

          // find the category whose any pattern shares the longest prefix with m
          categoryPatterns.forEach((cat, patterns) {
            for (var pat in patterns) {
              final p = pat.toLowerCase();
              var len = 0;
              while (len < m.length && len < p.length && m[len] == p[len]) {
                len++;
              }
              if (len > bestLen) {
                bestLen = len;
                bestCat = cat;
              }
            }
          });

          // only assign if we have at least 4 matching prefix chars
          if (bestLen >= 4) {
            newData['Category']![i] = bestCat;
          }
        }
      }
    }
    return newData;
  }

  // Updated value for these variables can require chart redraw: currentIndex, selectedPeriod, added/removed custom transactions etc.
  void _updateDisplayData() {
    setState(() {
      _isLoading = true;
    });
    _mergeCustomTxnRowsAndAddCategoryColToWidgetData();

    _dates = List<DateTime>.from(widget.data['dates'] as List);
    _values = List<double>.from(widget.data['values'] as List);
    _types = List<String>.from(widget.data['types'] as List);







    Map<String, List> newData = _identifyRecurringTransactions(widget.data);
    newData = _identifyCategoriesOfTransactions(newData);














    if (_currentIndex >= _dates.length || _currentIndex < 0) {
      //print("currentIndex: $currentIndex, dates.length: ${dates.length}");
      _currentIndex = _dates.length - 1;
    }
    DateTime currentDate = _dates[_currentIndex];
    AggregationParams params =
    _getAggregationParams(_selectedPeriod, currentDate);
    _aggregateByType(
      _generateTimestamps(params.startDate,
          interval: 1, count: params.count, type: params.type),
      params.keyGenerator,
      newData.isEmpty? widget.data : newData
    );
    setState(() {
      _isLoading = false;
    });
  }

  // ---------- _updateDisplayData end ------------

  // ---------- _prepareCsvData start (for list view build) ------------

  String _formatTimestamp(DateTime timestamp) {
    switch (_selectedPeriod) {
      case '1D':
        return DateFormat('HH:mm').format(timestamp);
      case '7D':
      case '1M':
        return DateFormat('dd MMM').format(timestamp);
      case '1Y':
        return DateFormat('MMM').format(timestamp);
      case '5Y':
        return DateFormat('MMM yyyy').format(timestamp);
      default:
        return DateFormat('dd MMM yyyy, HH:mm').format(timestamp);
    }
  }

  List<Map<String, dynamic>> _prepareCsvData() {
    List<Map<String, dynamic>> data = [];
    _displayDatesByType.forEach((type, filteredDates) {
      final filteredValues = _displayValuesByType[type]!;
      for (int i = 0; i < filteredDates.length; i++) {
        if (filteredValues[i] != 0) {
          Map<String, dynamic> row = {
            'Timestamp': _formatTimestamp(filteredDates[i]),
            'rawDate': filteredDates[i],
            'rawTimestamp': filteredDates[i],
            'Value': "${getPrimaryCurrencySymbol()}. ${_selectedSummaryMode != "Stock"? _formatYAxisValue(filteredValues[i], 2): filteredValues[i]}",
            'Type': type,
          };
          if (_selectedPeriod == '1D') {
            _displayExtrasByType[type]!.forEach((key, valueList) {
              //print("displayExtrasByType");
              //print(displayExtrasByType[type]![key]);

              // Capitalize first letter of key
              String capitalizedKey = key.isNotEmpty
                  ? key[0].toUpperCase() + key.substring(1)
                  : '';

              var extraData = _displayExtrasByType[type]![key]?[i];
              if (extraData != null) {
                if (extraData is List) {
                  row[capitalizedKey] = extraData.join(",\n");
                } else {
                  row[capitalizedKey] = extraData;
                }
              } else {
                row[capitalizedKey] = "NA";
              }
            });
          }
          data.add(row);
        }
      }
    });
    data.sort((a, b) => a['rawDate'].compareTo(b['rawDate']));
    for (var row in data) {
      row.remove('rawTimestamp');
    }
    return data;
  }

  // ---------- _prepareCsvData end ------------

  // ---------- _navigate start (for both line chart view and list view) ------------

  bool _isMatching(DateTime d, DateTime target, String period) {
    switch (period) {
      case '1D':
      case '7D':
        return d.year == target.year &&
            d.month == target.month &&
            d.day == target.day;
      case '1M':
        return d.year == target.year && d.month == target.month;
      case '1Y':
        return d.year == target.year;
      case '5Y':
        return d.year >= target.year && d.year < target.year + 5;
      default:
        return d.isAtSameMomentAs(target);
    }
  }

  // For left and right arrow buttons
  void _navigate(int step) {
    DateTime currentDate = _dates[_currentIndex];
    DateTime targetDate =
    _calculateInitialTargetDate(currentDate, step, _selectedPeriod);
    int targetIndex = -1;
    while (true) {
      targetIndex = _dates
          .indexWhere((date) => _isMatching(date, targetDate, _selectedPeriod));
      if (targetIndex != -1) break;
      switch (_selectedPeriod) {
        case '1D':
          targetDate = targetDate.add(Duration(days: step));
          break;
        case '7D':
          targetDate = targetDate.add(Duration(days: step * 7));
          break;
        case '1M':
          int newMonth = targetDate.month + step;
          int newYear = targetDate.year;
          while (newMonth > 12) {
            newYear++;
            newMonth -= 12;
          }
          while (newMonth < 1) {
            newYear--;
            newMonth += 12;
          }
          targetDate = DateTime(newYear, newMonth, 1);
          break;
        case '1Y':
          targetDate = DateTime(targetDate.year + step, 1, 1);
          break;
        case '5Y':
          targetDate = DateTime(targetDate.year + step * 5, 1, 1);
          break;
        default:
          break;
      }
      if (targetDate.isBefore(_dates.first) || targetDate.isAfter(_dates.last)) {
        break;
      }
    }
    if (targetIndex == -1) {
      targetIndex = step < 0 ? 0 : _dates.length - 1;
    }
    setState(() {
      _currentIndex = targetIndex;
      _updateDisplayData();
    });
  }

  // ---------- _navigate end ------------

  // ---------- UI handlers start ------------

  // Choose date to display in the chart (based on selected period)
  void _handleOpenDatePicker() async {
    DateTime? pickedDate = await showDatePicker(
      context: context,
      initialDate: _dates[_currentIndex],
      firstDate: _dates.first,
      lastDate: _dates.last,
    );
    if (pickedDate == null) return;
    DateTime targetDate;
    if (_selectedPeriod == '1D') {
      targetDate = DateTime(pickedDate.year, pickedDate.month, pickedDate.day);
    } else if (_selectedPeriod == '7D') {
      int daysToMonday = pickedDate.weekday - DateTime.monday;
      targetDate = DateTime(
          pickedDate.year, pickedDate.month, pickedDate.day - daysToMonday);
    } else if (_selectedPeriod == '1M') {
      targetDate = DateTime(pickedDate.year, pickedDate.month, 1);
    } else if (_selectedPeriod == '1Y' || _selectedPeriod == '5Y') {
      targetDate = DateTime(pickedDate.year, 1, 1);
    } else {
      targetDate = pickedDate;
    }
    int targetIndex = _dates.indexWhere((date) =>
    date.isAtSameMomentAs(targetDate) || date.isAfter(targetDate));
    if (targetIndex == -1) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("No data available for the selected date")));
    } else {
      setState(() {
        _currentIndex = targetIndex;
        _updateDisplayData();
      });
    }
  }

  void _handleCategoryTap(String merchant) async {
    List<String> merchantSplit = merchant.split('\n(');
    //TBDO print("merchant $merchant\n\n\n");
    String merchantName = merchantSplit.isNotEmpty ? merchantSplit[0].trim() : merchant;


    final updated = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SetMerchantCategoryScreen(
            merchantName: merchantName),
      ),
    );
    if (updated == true) {
      setState(() {
        _updateDisplayData();
      });
    }
  }

  void _handleTimestampTap(DateTime tappedDate) {
    if (_selectedPeriod == '7D' || _selectedPeriod == '1M') {
      setState(() {
        _selectedPeriod = '1D';
        int targetIndex = _dates.indexWhere((d) =>
            d.year == tappedDate.year &&
            d.month == tappedDate.month &&
            d.day == tappedDate.day);
        if (targetIndex != -1) {
          _currentIndex = targetIndex;
          _updateDisplayData();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text("No data available for the selected day")));
        }
      });
    } else if (_selectedPeriod == '1Y' || _selectedPeriod == '5Y') {
      setState(() {
        _selectedPeriod = '1M';
        int targetIndex = _dates.indexWhere(
            (d) => d.year == tappedDate.year && d.month == tappedDate.month);
        if (targetIndex != -1) {
          _currentIndex = targetIndex;
          _updateDisplayData();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text("No data available for the selected month")));
        }
      });
    }
  }

  // ---------- _handleEditChartMenuSelection start ------------

  List<String> _getExistingColumns() {
    List<String> cols = ["Timestamp", "Type", "Value"];
    widget.data.forEach((key, value) {
      if (key != "dates" && key != "values" && key != "types") {
        if (!cols.contains(key)) {
          cols.add(key);
        }
      }
    });
    //print("cols");
    //print(cols);
    return cols;
  }

  Future<void> _handleEditChartMenuSelection(String value) async {
    //print("Selected: $value");
    if (value == 'Add / Remove Transactions') {
      final updated = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => CustomTransactionsScreen(
              chartName: widget.chartName,
              existingColumns: _getExistingColumns()),
        ),
      );
      if (updated == true) {
        setState(() {
          _updateDisplayData();
        });
      }
    } else if (value == "Set Chart Mode : 'Transaction'") {
      //print("Selected: $value");
      setState(() {
        _selectedSummaryMode = "Transaction";
        _updateDisplayData();
      });
    } else if (value == "Set Chart Mode : 'Stock'") {
      //print("Selected: $value");
      setState(() {
        _selectedSummaryMode = "Stock";
        _updateDisplayData();
      });
    } else if (value == "See Recurring Transactions") {
      final columnMap = _identifyRecurringTransactions(widget.data);

      final seen = <String>{};
      final uniqueRecurringTxns = <Map<String, dynamic>>[];

      final int rowCount = columnMap["Recurring"]?.length ?? 0;

      for (int i = 0; i < rowCount; i++) {
        final recurringValue = columnMap["Recurring"]?[i]?.toString() ?? 'N/A';
        final txnSignature = "${columnMap["values"]?[i]}|${columnMap["types"]?[i]}|${columnMap["Merchant"]?[i]}";
        if (recurringValue != "N/A" && !seen.contains(txnSignature)) {
          seen.add(txnSignature);

          final row = {
            "Recurring": recurringValue,
            "Type": columnMap["types"]?[i]?.toString() ?? '',
            "Value": columnMap["values"]?[i],
            "Merchant": columnMap["Merchant"]?[i]?.toString() ?? '',
          };

          uniqueRecurringTxns.add(row);
        }
      }

      if (uniqueRecurringTxns.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("No recurring transactions found.")),
        );
        return;
      }

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RecurringTransactionsScreen(
            recurringTxns: uniqueRecurringTxns,
          ),
        ),
      );


    } else if (value == "Add / Remove Categories") {
      final updated = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => CustomCategoriesScreen(
              chartName: widget.chartName,
              existingColumns: _getExistingColumns()),
        ),
      );
      if (updated == true) {
        setState(() {
          _updateDisplayData();
        });
      }
    }
  }

  // ---------- _handleEditChartMenuSelection end ------------

  void _handlePeriodButtonPressed(String period) {
    setState(() {
      _selectedPeriod = period;
      _currentIndex = _dates.length - 1;
      _updateDisplayData();
    });
  }

  void _handleChartViewChange(String view) {
    setState(() {
      _selectedChartView = view;
    });
  }

  // ---------- UI handlers end ------------

  @override
  Widget build(BuildContext context) {
    PopupMenuItem<String> popupMenuItem;
    if (_selectedSummaryMode == "Transaction") {
      popupMenuItem = PopupMenuItem<String>(
        value: "Set Chart Mode : 'Stock'",
        child: Text("Set Chart Mode : 'Stock'"),
      );
    } else {
      popupMenuItem = PopupMenuItem<String>(
        value: "Set Chart Mode : 'Transaction'",
        child: Text("Set Chart Mode : 'Transaction'"),
      );
    }


    List<Map<String, dynamic>> customTransactions =
        CustomTransactionStorage.load(widget.chartName);
    if ((_dates.isEmpty || _values.isEmpty || _types.isEmpty) &&
        customTransactions.isEmpty) {
      return Center(
        child: Text(
          "Nothing to show",
          style: TextStyle(fontSize: 18, color: Colors.grey[400]),
        ),
      );
    }
    final filteredValues = _displayValuesByType.entries
        .where((entry) => _selectedTypes.contains(entry.key))
        .map((entry) => entry.value)
        .expand((values) => values)
        .toList();
    double maxY = filteredValues.isNotEmpty
        ? filteredValues.reduce((a, b) => a > b ? a : b)
        : 0.0;
    double margin = maxY * 0.5;
    double yAxisMaxValue = maxY + margin;
    String chartTitle = '';
    Map<String, DateTime?> firstVisibleDates = {};
    for (String type in _displayDatesByType.keys) {
      firstVisibleDates[type] = _displayDatesByType[type]!.isNotEmpty
          ? _displayDatesByType[type]!.first
          : null;
    }
    DateTime? firstVisibleDate = firstVisibleDates.values
        .firstWhere((date) => date != null, orElse: () => null);
    if (firstVisibleDate != null) {
      DateTime currentDate = _dates[_currentIndex];
      DateTime today = DateTime.now();
      bool includePrefix = false;
      String prefix = "";
      switch (_selectedPeriod) {
        case '1D':
          {
            DateTime periodStart =
                DateTime(currentDate.year, currentDate.month, currentDate.day);
            DateTime periodEnd = periodStart.add(Duration(days: 1));
            if (today
                    .isAfter(periodStart.subtract(Duration(microseconds: 1))) &&
                today.isBefore(periodEnd)) {
              includePrefix = true;
              prefix = "Today, ";
            }
            String baseTitle =
                DateFormat('d MMM yyyy').format(firstVisibleDate);
            chartTitle = includePrefix ? prefix + baseTitle : baseTitle;
          }
          break;
        case '7D':
          {
            int daysToMonday = currentDate.weekday - DateTime.monday;
            DateTime periodStart = DateTime(currentDate.year, currentDate.month,
                currentDate.day - daysToMonday);
            DateTime periodEnd = periodStart.add(Duration(days: 7));
            if (today
                    .isAfter(periodStart.subtract(Duration(microseconds: 1))) &&
                today.isBefore(periodEnd)) {
              includePrefix = true;
              prefix = "This Week of ";
            }
            String baseTitle =
                DateFormat('d MMM yyyy').format(firstVisibleDate);
            chartTitle =
                includePrefix ? prefix + baseTitle : "Week of $baseTitle";
          }
          break;
        case '1M':
          {
            DateTime periodStart =
                DateTime(currentDate.year, currentDate.month, 1);
            DateTime periodEnd = currentDate.month < 12
                ? DateTime(currentDate.year, currentDate.month + 1, 1)
                : DateTime(currentDate.year + 1, 1, 1);
            if (today
                    .isAfter(periodStart.subtract(Duration(microseconds: 1))) &&
                today.isBefore(periodEnd)) {
              includePrefix = true;
              prefix = "This Month of ";
            }
            String baseTitle = DateFormat('MMM yyyy').format(firstVisibleDate);
            chartTitle =
                includePrefix ? prefix + baseTitle : "Month of $baseTitle";
          }
          break;
        case '1Y':
          {
            DateTime periodStart = DateTime(currentDate.year, 1, 1);
            DateTime periodEnd = DateTime(currentDate.year + 1, 1, 1);
            if (today
                    .isAfter(periodStart.subtract(Duration(microseconds: 1))) &&
                today.isBefore(periodEnd)) {
              includePrefix = true;
              prefix = "This Year ";
            }
            String baseTitle = DateFormat('yyyy').format(firstVisibleDate);
            chartTitle =
                includePrefix ? prefix + baseTitle : "Year $baseTitle";
          }
          break;
        case '5Y':
          {
            final startYear = DateFormat('yyyy').format(firstVisibleDate);
            final endYear = DateFormat('yyyy')
                .format(firstVisibleDate.add(Duration(days: 5 * 365)));
            chartTitle = 'Years $startYear-$endYear';
          }
          break;
        default:
          break;
      }
    }

    return Stack(
      children: [
        Padding(
          padding: EdgeInsets.all(8.0),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.grey[900],
              border: Border.all(color: Colors.grey[600]!, width: 1.5),
              borderRadius: BorderRadius.circular(16.0),
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Center(
                        child: InkWell(
                          onTap: _handleOpenDatePicker,
                          child: Text(
                            chartTitle,
                            style: TextStyle(
                              fontFamily: 'sans-serif',
                              color: Colors.blue.shade400,
                              fontSize: 22,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 0,


                        child: PopupMenuButton<String>(
                          offset: Offset(0, 10), // shifts the entire menu 8px down
                          shape: RoundedRectangleBorder(
                            side: BorderSide(
                              color: Colors.grey.shade700, // border color
                              width: 1.0,                  // border width
                            ),
                            borderRadius: BorderRadius.circular(10.0),
                          ),
                          icon: Icon(
                            Icons.edit_sharp,
                            color: Colors.blue.shade200,
                            size: 28,
                          ),
                          onSelected: _handleEditChartMenuSelection,
                          itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                            PopupMenuItem<String>(
                              value: 'Add / Remove Transactions',
                              child: Text('Add / Remove Transactions'),
                            ),
                            PopupMenuItem<String>(
                              value: 'Add / Remove Categories',
                              child: Text('Add / Remove Categories'),
                            ),
                            PopupMenuItem<String>(
                              value: 'See Recurring Transactions',
                              child: Text('See Recurring Transactions'),
                            ),
                            popupMenuItem,
                          ],
                        ),




                      ),
                    ],
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: ['1D', '7D', '1M', '1Y', '5Y']
                      .map((period) => Expanded(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4.0),
                              child: TextButton(
                                style: ButtonStyle(
                                  backgroundColor: WidgetStateProperty.all(
                                    _selectedPeriod == period
                                        ? Colors.grey[800]
                                        : Colors.grey[900],
                                  ),
                                  foregroundColor: WidgetStateProperty.all(
                                    _selectedPeriod == period
                                        ? Colors.grey[300]
                                        : Colors.blue[200],
                                  ),
                                ),
                                onPressed: () =>
                                    _handlePeriodButtonPressed(period),
                                child: Text(
                                  period,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                          ))
                      .toList(),
                ),
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 1.4,
                    child: _selectedChartView == 'Line'
                        ? LayoutBuilder(
                            builder: (context, constraints) {
                              double chartWidth = constraints.maxWidth;
                              double chartHeight = constraints.maxHeight;
                              List<Widget> overlayLabels = _buildOverlayLabels(
                                displayDatesByType: _displayDatesByType,
                                displayValuesByType: _displayValuesByType,
                                selectedTypes: _selectedTypes,
                                chartWidth: chartWidth,
                                chartHeight: chartHeight,
                                yAxisMaxValue: yAxisMaxValue,
                                formatYAxisValue: _formatYAxisValue,
                                getColorForType: _getColorForType,
                              );
                              return Stack(
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: LineChart(
                                          LineChartData(
                                            extraLinesData: ExtraLinesData(
                                              verticalLines: _touchX != null
                                                  ? [
                                                      VerticalLine(
                                                        x: _touchX!,
                                                        color: Colors.blueGrey
                                                            .withValues(
                                                                alpha: 0.25),
                                                        strokeWidth: 3,
                                                      ),
                                                    ]
                                                  : [],
                                            ),
                                            gridData: FlGridData(
                                              show: true,
                                              getDrawingHorizontalLine:
                                                  (value) => FlLine(
                                                      color: Colors.grey[600]!,
                                                      strokeWidth: 0.5),
                                              drawVerticalLine: false,
                                            ),
                                            backgroundColor:
                                                const Color.fromARGB(
                                                    255, 40, 34, 34),
                                            borderData: FlBorderData(
                                              show: true,
                                              border: Border(
                                                bottom: BorderSide(
                                                    color: Colors.grey[600]!,
                                                    width: 1.0),
                                              ),
                                            ),
                                            titlesData: FlTitlesData(
                                              leftTitles: AxisTitles(
                                                sideTitles: SideTitles(
                                                  showTitles: true,
                                                  reservedSize: 44,
                                                  getTitlesWidget:
                                                      (value, meta) {
                                                    if (value ==
                                                            yAxisMaxValue ||
                                                        value == 0 ||
                                                        value == meta.min) {
                                                      return Container();
                                                    }
                                                    return Padding(
                                                      padding:
                                                          const EdgeInsets.all(
                                                              8.0),
                                                      child: Text(
                                                        _formatYAxisValue(
                                                            value, 0),
                                                        style: TextStyle(
                                                            fontSize: 12,
                                                            color: Colors
                                                                .grey[300]),
                                                      ),
                                                    );
                                                  },
                                                ),
                                              ),
                                              bottomTitles: AxisTitles(
                                                sideTitles: SideTitles(
                                                  maxIncluded:
                                                      _selectedPeriod != '5Y',
                                                  showTitles: true,
                                                  reservedSize: 20,
                                                  interval:
                                                      _getIntervalForPeriod(
                                                          _selectedPeriod),
                                                  getTitlesWidget:
                                                      (value, meta) {
                                                    final index = value.toInt();
                                                    final allDates =
                                                        _displayDatesByType
                                                            .values
                                                            .expand((dates) =>
                                                                dates)
                                                            .toList();
                                                    if (index >= 0 &&
                                                        index <
                                                            allDates.length) {
                                                      final date =
                                                          allDates[index];
                                                      switch (_selectedPeriod) {
                                                        case '1D':
                                                          return Text(
                                                            DateFormat('HH:mm')
                                                                .format(date),
                                                            style: TextStyle(
                                                                fontSize: 11,
                                                                color: Colors
                                                                    .grey[500]),
                                                          );
                                                        case '7D':
                                                          return Text(
                                                            DateFormat('EEE')
                                                                .format(date),
                                                            style: TextStyle(
                                                                fontSize: 11,
                                                                color: Colors
                                                                    .grey[500]),
                                                          );
                                                        case '1M':
                                                          return Text(
                                                            '${date.day}${(date.day % 100 >= 11 && date.day % 100 <= 13) ? 'th' : (date.day % 10 == 1 ? 'st' : date.day % 10 == 2 ? 'nd' : date.day % 10 == 3 ? 'rd' : 'th')}',
                                                            style: TextStyle(
                                                                fontSize: 11,
                                                                color: Colors
                                                                    .grey[500]),
                                                          );
                                                        case '1Y':
                                                          return Text(
                                                            DateFormat('MMM')
                                                                .format(date),
                                                            style: TextStyle(
                                                                fontSize: 11,
                                                                color: Colors
                                                                    .grey[500]),
                                                          );
                                                        case '5Y':
                                                          return Text(
                                                            DateFormat(
                                                                    'MMM yyyy')
                                                                .format(date),
                                                            style: TextStyle(
                                                                fontSize: 11,
                                                                color: Colors
                                                                    .grey[500]),
                                                          );
                                                        default:
                                                          return Container();
                                                      }
                                                    }
                                                    return Container();
                                                  },
                                                ),
                                              ),
                                              rightTitles: AxisTitles(
                                                sideTitles: SideTitles(
                                                    showTitles: false),
                                              ),
                                              topTitles: AxisTitles(
                                                sideTitles: SideTitles(
                                                    showTitles: false),
                                              ),
                                            ),
                                            clipData: FlClipData(
                                              left: false,
                                              top: true,
                                              right: true,
                                              bottom: true,
                                            ),
                                            lineBarsData: _displayDatesByType
                                                .entries
                                                .where((entry) => _selectedTypes
                                                    .contains(entry.key))
                                                .map((entry) {
                                              String type = entry.key;
                                              List<DateTime> dates =
                                                  entry.value;
                                              List<double> values =
                                                  _displayValuesByType[type]!;
                                              List<FlSpot> spots =
                                                  List.generate(
                                                dates.length,
                                                (index) => FlSpot(
                                                    index.toDouble(),
                                                    values[index]),
                                              );
                                              if (spots
                                                  .every((s) => s.y == 0)) {
                                                spots.clear();
                                              } else {
                                                while (spots.length > 1 &&
                                                    spots.first.y == 0 &&
                                                    spots[1].y == 0) {
                                                  spots.removeAt(0);
                                                }
                                                while (spots.length > 1 &&
                                                    spots.last.y == 0 &&
                                                    spots[spots.length - 2].y ==
                                                        0) {
                                                  spots.removeLast();
                                                }
                                              }
                                              return LineChartBarData(
                                                spots: spots,
                                                isCurved: true,
                                                color: _getColorForType(type),
                                                barWidth: 2,
                                                dotData: FlDotData(
                                                  show: true,
                                                  getDotPainter: (FlSpot spot,
                                                      double percent,
                                                      LineChartBarData barData,
                                                      int index) {
                                                    if (spot.y == 0) {
                                                      return FlDotCirclePainter(
                                                        radius: 0,
                                                        color:
                                                            Colors.transparent,
                                                        strokeWidth: 0,
                                                      );
                                                    }
                                                    return FlDotCirclePainter(
                                                      radius: 4,
                                                      color: _getColorForType(
                                                          type),
                                                      strokeWidth: 1,
                                                      strokeColor: Colors.grey,
                                                    );
                                                  },
                                                ),
                                                belowBarData: BarAreaData(
                                                  show: true,
                                                  gradient: LinearGradient(
                                                    colors: [
                                                      _getColorForType(type)
                                                          .withValues(alpha: 0.0),
                                                      _getColorForType(type)
                                                          .withValues(alpha: 0.5),
                                                    ],
                                                    begin:
                                                        Alignment.bottomCenter,
                                                    end: Alignment.topCenter,
                                                  ),
                                                ),
                                              );
                                            }).toList(),
                                            maxY: yAxisMaxValue,
                                            lineTouchData: LineTouchData(
                                              touchCallback: (FlTouchEvent
                                                      event,
                                                  LineTouchResponse? response) {
                                                if (!event
                                                        .isInterestedForInteractions ||
                                                    response == null ||
                                                    response.lineBarSpots ==
                                                        null ||
                                                    response.lineBarSpots!
                                                        .isEmpty) {
                                                  setState(() {
                                                    _touchX = null;
                                                  });
                                                  return;
                                                }
                                                setState(() {
                                                  _touchX = response
                                                      .lineBarSpots![0].x;
                                                });
                                              },
                                              getTouchedSpotIndicator:
                                                  (LineChartBarData barData,
                                                      List<int> spotIndexes) {
                                                return spotIndexes
                                                    .map((int index) {
                                                  return TouchedSpotIndicatorData(
                                                    FlLine(
                                                      color: Colors.transparent,
                                                      strokeWidth: 2,
                                                    ),
                                                    FlDotData(
                                                      show: true,
                                                      getDotPainter:
                                                          (FlSpot spot,
                                                              double percent,
                                                              LineChartBarData
                                                                  barData,
                                                              int index) {
                                                        return FlDotCirclePainter(
                                                          radius: 6,
                                                          color: Colors.white,
                                                          strokeWidth: 0,
                                                        );
                                                      },
                                                    ),
                                                  );
                                                }).toList();
                                              },
                                              touchTooltipData:
                                                  LineTouchTooltipData(
                                                tooltipRoundedRadius: 8.0,
                                                showOnTopOfTheChartBoxArea:
                                                    true,
                                                fitInsideHorizontally: true,
                                                fitInsideVertically: true,
                                                tooltipPadding:
                                                    const EdgeInsets.all(8),
                                                getTooltipColor:
                                                    (touchedSpot) => Colors
                                                        .blueGrey
                                                        .withValues(
                                                            alpha: 0.40),
                                                tooltipBorder: BorderSide(
                                                  color: Colors.grey[600]!,
                                                  width: 1.5,
                                                ),
                                                getTooltipItems:
                                                    (List<LineBarSpot>
                                                        touchedSpots) {
                                                  if (touchedSpots.isEmpty) {
                                                    return [];
                                                  }
                                                  final filteredTypes =
                                                      _displayDatesByType.entries
                                                          .where((entry) =>
                                                              _selectedTypes
                                                                  .contains(
                                                                      entry
                                                                          .key))
                                                          .map((entry) =>
                                                              entry.key)
                                                          .toList();
                                                  return touchedSpots
                                                      .map((barSpot) {
                                                        final int barIndex =
                                                            barSpot.barIndex;
                                                        if (barIndex < 0 ||
                                                            barIndex >=
                                                                filteredTypes
                                                                    .length) {
                                                          return null;
                                                        }
                                                        final String type =
                                                            filteredTypes[
                                                                barIndex];
                                                        final int dataIndex =
                                                            barSpot.x.toInt();
                                                        if (dataIndex < 0 ||
                                                            dataIndex >=
                                                                _displayDatesByType[
                                                                        type]!
                                                                    .length) {
                                                          return null;
                                                        }
                                                        final DateTime
                                                            timestamp =
                                                            _displayDatesByType[
                                                                    type]![
                                                                dataIndex];
                                                        final double value =
                                                            _displayValuesByType[
                                                                    type]![
                                                                dataIndex];
                                                        return LineTooltipItem(
                                                          '${_formatTooltipTimestamp(timestamp)}: ${_selectedSummaryMode != "Stock"?_formatYAxisValue(value, 1) : value}',
                                                          TextStyle(
                                                            color:
                                                                _getColorForType(
                                                                    type),
                                                            fontSize: 15,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                          ),
                                                        );
                                                      })
                                                      .whereType<
                                                          LineTooltipItem>()
                                                      .toList();
                                                },
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      SizedBox(width: 15),
                                    ],
                                  ),
                                  ...overlayLabels,
                                ],
                              );
                            },
                          )
                        : _selectedChartView == 'List'
                            ? Center(
                                child: ListView(
                                  scrollDirection: Axis.horizontal,
                                  children: [
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.only(
                                              top: 28.0, left: 8.0, right: 8.0),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 12.0,
                                                horizontal: 8.0),
                                            decoration: BoxDecoration(
                                              border: Border(
                                                bottom: BorderSide(
                                                    color: Colors.grey[300]!,
                                                    width: 1.0),
                                                top: BorderSide(
                                                    color: Colors.grey[300]!,
                                                    width: 1.0),
                                              ),
                                            ),
                                            child: Row(
                                              children: _prepareCsvData()
                                                      .isNotEmpty
                                                  ? _getOrderedColumns(
                                                          _prepareCsvData()
                                                              .first)
                                                      .where((header) =>
                                                          header != 'rawDate')
                                                      .map((header) {
                                                      return Container(
                                                        width: [
                                                          'timestamp',
                                                          'type',
                                                          'value'
                                                        ].contains(header
                                                                .toString()
                                                                .toLowerCase())
                                                            ? 120
                                                            : 170,
                                                        padding: EdgeInsets
                                                            .symmetric(
                                                                horizontal:
                                                                    8.0),
                                                        child: Text(
                                                          header,
                                                          style: TextStyle(
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            color: Colors
                                                                .grey[300],
                                                            fontSize: 16,
                                                          ),
                                                          textAlign:
                                                              TextAlign.center,
                                                        ),
                                                      );
                                                    }).toList()
                                                  : [],
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          child: SingleChildScrollView(
                                            scrollDirection: Axis.vertical,
                                            child: Column(
                                              children: _prepareCsvData()
                                                  .where((row) => _selectedTypes
                                                      .contains(row['Type']))
                                                  .map((row) {
                                                final orderedKeys =
                                                    _getOrderedColumns(row)
                                                        .where((header) =>
                                                            header != 'rawDate')
                                                        .toList();
                                                return Padding(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      vertical: 10.0,
                                                      horizontal: 8.0),
                                                  child: Row(
                                                    children: orderedKeys
                                                        .map((header) {
                                                      if (header ==
                                                          "Timestamp") {
                                                        return InkWell(
                                                          onTap: () {
                                                            _handleTimestampTap(
                                                                row['rawDate']);
                                                          },
                                                          child: Container(
                                                            width: [
                                                              'timestamp',
                                                              'type',
                                                              'value'
                                                            ].contains(header
                                                                    .toString()
                                                                    .toLowerCase())
                                                                ? 120
                                                                : 170,
                                                            padding: EdgeInsets
                                                                .symmetric(
                                                                    horizontal:
                                                                        8.0),
                                                            child: Text(
                                                              row[header]
                                                                  .toString(),
                                                              style: TextStyle(
                                                                decoration: _selectedPeriod ==
                                                                        '1D'
                                                                    ? null
                                                                    : TextDecoration
                                                                        .underline,
                                                                decorationColor:
                                                                    Colors.blue
                                                                        .shade400,
                                                                decorationThickness:
                                                                    2.0,

                                                                color: _selectedPeriod ==
                                                                        '1D'
                                                                    ? Colors.grey[
                                                                        400]
                                                                    : Colors
                                                                        .blue
                                                                        .shade400,
                                                                fontSize: 16,
                                                              ),
                                                              textAlign:
                                                                  TextAlign
                                                                      .center,
                                                            ),
                                                          ),
                                                        );
                                                      }
                                                      else if (header ==
                                                          "Category") {

                                                        final rawText = row[header].toString();
                                                        final parts = rawText.split(',\n');

                                                        //TBDO PRINT
                                                        /*print("parts");
                                                        for (var part in parts) {
                                                          print("part ${part}");
                                                        }*/


                                                        final rawMerchant = row['Merchant'].toString();
                                                        final merchantParts = rawMerchant.split(',\n');

                                                        return Column(
                                                          crossAxisAlignment: CrossAxisAlignment.start,
                                                          children: [
                                                            for (int i = 0; i < parts.length; i++) ...[
                                                              InkWell(
                                                                onTap: () {
                                                                  _handleCategoryTap(merchantParts[i].trim());
                                                                },
                                                                child: Container(
                                                                  width: ['timestamp', 'type', 'value']
                                                                      .contains(header.toString().toLowerCase())
                                                                      ? 120
                                                                      : 170,
                                                                  padding: EdgeInsets.symmetric(horizontal: 8.0),
                                                                  child: Text(
                                                                    parts[i].trim() + (i != parts.length - 1?',':''),
                                                                    style: TextStyle(
                                                                      decoration: _selectedPeriod != '1D'
                                                                          ? null
                                                                          : TextDecoration.underline,
                                                                      decorationColor: Colors.blue.shade400,
                                                                      decorationThickness: 2.0,
                                                                      color: _selectedPeriod != '1D'
                                                                          ? Colors.grey[400]
                                                                          : Colors.blue.shade400,
                                                                      fontSize: 16,
                                                                    ),
                                                                    textAlign: TextAlign.center,
                                                                  ),
                                                                ),
                                                              ),
                                                            ],
                                                          ],
                                                        );



                                                      }
                                                      else {
                                                        return Container(
                                                          width: [
                                                            'timestamp',
                                                            'type',
                                                            'value'
                                                          ].contains(header
                                                                  .toString()
                                                                  .toLowerCase())
                                                              ? 120
                                                              : 170,
                                                          padding: EdgeInsets
                                                              .symmetric(
                                                                  horizontal:
                                                                      8.0),
                                                          child: Text(
                                                            row[header]
                                                                .toString(),
                                                            style: TextStyle(
                                                              color: Colors
                                                                  .grey[400],
                                                              fontSize: 16,
                                                            ),
                                                            textAlign: TextAlign
                                                                .center,
                                                          ),
                                                        );
                                                      }
                                                    }).toList(),
                                                  ),
                                                );
                                              }).toList(),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              )
                            : Center(
                                child: Text(
                                  'Pi Chart View (Coming Soon)',
                                  style: TextStyle(color: Colors.grey[400]),
                                ),
                              ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      iconSize: 45,
                      icon: Icon(
                        Icons.chevron_left,
                        color: _currentIndex > 0
                            ? Colors.blue.shade200
                            : Colors.grey[600],
                      ),
                      onPressed: _currentIndex > 0
                          ? () {
                              _navigate(-1);
                            }
                          : null,
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 1.0),
                      decoration: BoxDecoration(
                        color: Colors.grey[900],
                        border:
                            Border.all(color: Colors.grey[600]!, width: 1.2),
                        borderRadius: BorderRadius.circular(20.0),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          {'view': 'List', 'icon': Icons.list},
                          {'view': 'Line', 'icon': Icons.show_chart},
                        ].map((tab) {
                          return Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 1.0),
                            child: SizedBox(
                              width: 36,
                              height: 30,
                              child: TextButton(
                                style: ButtonStyle(
                                  padding:
                                      WidgetStateProperty.all(EdgeInsets.zero),
                                  backgroundColor: WidgetStateProperty.all(
                                    _selectedChartView == tab['view']
                                        ? Colors.grey[800]
                                        : Colors.grey[900],
                                  ),
                                  foregroundColor: WidgetStateProperty.all(
                                    _selectedChartView == tab['view']
                                        ? Colors.blue
                                        : Colors.grey[300],
                                  ),
                                  shape: WidgetStateProperty.all(
                                    RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(20.0),
                                    ),
                                  ),
                                ),
                                onPressed: () => _handleChartViewChange(
                                    tab['view'] as String),
                                child: Icon(
                                  tab['icon'] as IconData,
                                  size: 16,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    IconButton(
                      iconSize: 45,
                      icon: Icon(
                        Icons.chevron_right,
                        color: _currentIndex < _dates.length - 1
                            ? Colors.blue.shade200
                            : Colors.grey[600],
                      ),
                      onPressed: _currentIndex < _dates.length - 1
                          ? () {
                              _navigate(1);
                            }
                          : null,
                    ),
                  ],
                ),
                Container(
                  width: MediaQuery.of(context).size.width * 0.90,
                  alignment: Alignment.center,
                  child: Divider(
                    color: Colors.grey[800],
                    thickness: 1.0,
                    height: 0.0,
                  ),
                ),
                SizedBox(
                  height: MediaQuery.of(context).size.height * 0.15,
                  child: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: ClipRect(
                      child: Scrollbar(
                        trackVisibility: true,
                        interactive: true,
                        thumbVisibility: true,
                        thickness: 2.0,
                        radius: Radius.circular(8.0),
                        controller: _scrollController,
                        child: SingleChildScrollView(
                          controller: _scrollController,
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: () {
                              final typeEntries =
                                  _displayValuesByType.entries.toList();
                              List<Widget> widgets = [];
                              for (int colIndex = 0;
                                  colIndex < typeEntries.length;
                                  colIndex++) {
                                final entry = typeEntries[colIndex];
                                String type = entry.key;
                                List<double> values = entry.value;

                                // Calculate summary values
                                double sum = values.fold(
                                    0.0, (total, value) => total + value);
                                double max =
                                    values.reduce((a, b) => a > b ? a : b);
                                double avg = values.isNotEmpty
                                    ? sum / values.length
                                    : 0.0;


                                double opening = 0;
                                double closing = 0;
                                // Find first non-zero value
                                for (var v in values) {
                                  if (v != 0) {
                                    opening = v;
                                    break;
                                  }
                                }
                                // Find last non-zero value
                                for (var i = values.length - 1; i >= 0; i--) {
                                  if (values[i] != 0) {
                                    closing = values[i];
                                    break;
                                  }
                                }
                                double change = closing - opening;
                                double percentChange = opening != 0
                                    ? double.parse(((change / opening) * 100).toStringAsFixed(1))
                                    : 100;

                                // Low
                                List<double> nonZeroValues = values.where((v) => v != 0).toList();
                                double low = nonZeroValues.isNotEmpty
                                    ? nonZeroValues.reduce((a, b) => a < b ? a : b)
                                    : 0;

                                widgets.add(
                                  GestureDetector(
                                    onTap: () {
                                      setState(() {
                                        if (_selectedTypes.contains(type)) {
                                          _selectedTypes.remove(type);
                                        } else {
                                          _selectedTypes.add(type);
                                        }
                                      });
                                    },
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Container(
                                        padding: EdgeInsets.symmetric(
                                            horizontal: 5.0),
                                        decoration: BoxDecoration(
                                          border: Border.all(
                                            color: _selectedTypes.contains(type)
                                                ? Colors.blue.shade300
                                                : Colors.transparent,
                                            width: 1.5,
                                          ),
                                          color: _selectedTypes.contains(type)
                                              ? const Color.fromARGB(
                                                  255, 50, 50, 50)
                                              : Colors.transparent,
                                          borderRadius:
                                              BorderRadius.circular(8.0),
                                        ),
                                        width: 150,
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.center,
                                          children: [
                                            Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      vertical: 5.0),
                                              child: Text(
                                                type.toLowerCase() == "debit"
                                                    ? "Outflow"
                                                    : (type.toLowerCase() ==
                                                            "credit"
                                                        ? "Income"
                                                        : type),
                                                style: TextStyle(
                                                  fontSize: 20,
                                                  fontWeight: FontWeight.bold,
                                                  color: _getColorForType(type),
                                                ),
                                                textAlign: TextAlign.center,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            SizedBox(height: 8.0),
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.spaceEvenly,
                                              children: [
                                                Text(
                                                  _getSummaryLabels()[_selectedSummaryMode == "Stock"? 'change' : 'total']!,
                                                  style: TextStyle(
                                                      fontSize: 12,
                                                      color: Colors.grey[150],
                                                      fontWeight:
                                                          FontWeight.w900),
                                                ),
                                                Text(
                                                  _formatYAxisValue(_selectedSummaryMode == "Stock"? change: sum, 1) + (_selectedSummaryMode == "Stock"? " (${_formatYAxisValue(percentChange, 1)}%)" : ""),
                                                  style: TextStyle(
                                                      fontSize: _selectedSummaryMode == "Stock"? 12: 15,
                                                      color: Colors.grey[400],
                                                      fontWeight:
                                                          FontWeight.w500),
                                                ),
                                              ],
                                            ),
                                            SizedBox(height: 4.0),
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.spaceEvenly,
                                              children: [
                                                Text(
                                                  _getSummaryLabels()[_selectedSummaryMode == "Stock"? 'high' : 'max']!,
                                                  style: TextStyle(
                                                      fontSize: 11,
                                                      color: Colors.grey[150],
                                                      fontWeight:
                                                          FontWeight.w500),
                                                ),
                                                Text(
                                                  _selectedSummaryMode == "Stock"? max.toString() : _formatYAxisValue(max, 1),
                                                  style: TextStyle(
                                                      fontSize: _selectedSummaryMode == "Stock"? 12: 13,
                                                      color: Colors.grey[400],
                                                      fontWeight:
                                                          FontWeight.w500),
                                                ),
                                              ],
                                            ),
                                            SizedBox(height: 4.0),
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.spaceEvenly,
                                              children: [
                                                Text(
                                                  _getSummaryLabels()[_selectedSummaryMode == "Stock"? 'low' : 'avg']!,
                                                  style: TextStyle(
                                                      fontSize: 11,
                                                      color: Colors.grey[150],
                                                      fontWeight:
                                                          FontWeight.w500),
                                                ),
                                                Text(
                                                  _selectedSummaryMode == "Stock"? low.toString() : _formatYAxisValue(avg, 1),
                                                  style: TextStyle(
                                                      fontSize: _selectedSummaryMode == "Stock"? 12: 13,
                                                      color: Colors.grey[400],
                                                      fontWeight:
                                                          FontWeight.w500),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                                if (colIndex < typeEntries.length - 1) {
                                  widgets.add(
                                    Container(
                                      alignment: Alignment.center,
                                      height:
                                          MediaQuery.of(context).size.height *
                                              0.15 *
                                              0.7,
                                      child: VerticalDivider(
                                        color: Colors.grey[800],
                                        thickness: 1.0,
                                        width: 30.0,
                                      ),
                                    ),
                                  );
                                }
                              }
                              return widgets;
                            }(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_isLoading)
          Container(
            color: Colors.black54,
            child: Center(
              child: CircularProgressIndicator(
                color: Colors.blueAccent,
              ),
            ),
          ),
      ],
    );
  }
}


/// GUI helpers for CustomTransactionsScreen and RecurringTransactionsScreen:

/// For displaying the added custom transactions
Widget buildTransactionHeader(List<String> columns, bool largeWidth) {
  return Padding(
    padding: const EdgeInsets.only(top: 20.0),
    child: Row(
      children: columns.map((col) {
        return Container(
          decoration: BoxDecoration(
            color: Colors.black,
            border: Border(
              bottom: BorderSide(color: Colors.grey.shade300),
              top: BorderSide(color: Colors.grey.shade300),
            ),
          ),
          width: largeWidth? 120.0 : 100.0,
          height: 50.0,
          alignment: Alignment.centerRight,
          padding:
          EdgeInsets.only(left: 8.0, right: 10.0, bottom: 8.0, top: 8.0),
          child: Text(
            col,
            style: TextStyle(
                fontWeight: FontWeight.bold, color: Colors.grey.shade300),
            textAlign: TextAlign.center,
          ),
        );
      }).toList(),
    ),
  );
}

/// For displaying the added custom transactions
Widget buildTransactionRows(List<String> columns, List<Map<String, dynamic>> transactions, bool largeWidth) {
  return Column(
    children: transactions.map((transaction) {
      return Row(
        children: columns.map((col) {
          //print("col" + col.toString());
          var label = transaction[col]?.toString();
          if (col == "Value") {
            label = "${getPrimaryCurrencySymbol()}. ${label!}";
          } else if (col == "Timestamp") {
            label = label!.replaceAll(",", "");
          }
          return Container(
            width: largeWidth? 120.0 : 100.0,
            height: 80.0,
            alignment: largeWidth? Alignment.center : Alignment.centerRight,
            padding: EdgeInsets.all(8.0),
            child: Text(
              label ?? '',
              style: TextStyle(fontSize: 16, color: Colors.grey.shade300),
              textAlign: TextAlign.center,
            ),
          );
        }).toList(),
      );
    }).toList(),
  );
}



class CustomTransactionsScreen extends StatefulWidget {
  final String chartName;
  final List<String> existingColumns;
  const CustomTransactionsScreen({
    super.key,
    required this.chartName,
    required this.existingColumns,
  });

  @override
  _CustomTransactionsScreenState createState() =>
      _CustomTransactionsScreenState();
}

class _CustomTransactionsScreenState extends State<CustomTransactionsScreen> {
  List<Map<String, dynamic>> customTransactions = [];

  @override
  void initState() {
    super.initState();
    customTransactions = CustomTransactionStorage.load(widget.chartName);
  }

  void _handleDeleteTransaction(int index) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text("Confirm Delete"),
          content: Text("Are you sure you want to delete this transaction?"),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
              },
              child: Text("Cancel"),
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(context);
                setState(() {
                  customTransactions.removeAt(index);
                });
                await CustomTransactionStorage.save(
                    widget.chartName, customTransactions);
                //print("Saved1: ${CustomTransactionStorage.load(widget.chartName)}");
              },
              child: Text("Delete"),
            ),
          ],
        );
      },
    );
  }

  Future<void> _handleDeleteAllTransactions() async {
    bool confirm = await showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text("Confirm Delete All"),
          content:
              Text("Are you sure you want to delete all custom transactions?"),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text("Cancel"),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text("Delete All"),
            ),
          ],
        );
      },
    );
    if (confirm == true) {
      setState(() {
        customTransactions.clear();
      });
      await CustomTransactionStorage.save(widget.chartName, customTransactions);
    }
  }

  void _handleAddTransaction() async {
    final newTransaction = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => AddCustomTransactionScreen(
          existingColumns: widget.existingColumns,
        ),
      ),
    );
    if (newTransaction != null) {
      setState(() {
        customTransactions.add(newTransaction);
      });
      await CustomTransactionStorage.save(
          widget.chartName, customTransactions);
    }
  }

  @override
  Widget build(BuildContext context) {
    final double fixedColumnHeight = 80.0;
    final double fixedHeaderHeight = 50.0;
    final double deleteColumnWidth = 50.0;

    List<Map<String, dynamic>> customTransactions = CustomTransactionStorage.load(widget.chartName);
    List<Map<String, dynamic>> sortedByTimestampCustomTxns = List.from(customTransactions)
      ..sort((a, b) {
        final aTime = a['rawDate'] is DateTime ? a['rawDate'] : DateTime.fromMillisecondsSinceEpoch(0);
        final bTime = b['rawDate'] is DateTime ? b['rawDate'] : DateTime.fromMillisecondsSinceEpoch(0);
        return bTime.compareTo(aTime); // Descending
      });

    return WillPopScope(
      onWillPop: () async {
        await CustomTransactionStorage.save(
            widget.chartName, customTransactions);
        Navigator.pop(context, true);
        return true;
      },
      child: Scaffold(
        appBar: AppBar(
            title: Text(
          "Custom Transactions",
          style: TextStyle(fontWeight: FontWeight.w200, fontSize: 22),
        )),
        body: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Stack(
                  children: [
                    Scrollbar(
                      thickness: 1,

                      thumbVisibility:
                          true,
                      trackVisibility:
                          true,

                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Padding(
                          padding: EdgeInsets.only(right: deleteColumnWidth),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              buildTransactionHeader(widget.existingColumns, true),
                              buildTransactionRows(widget.existingColumns, sortedByTimestampCustomTxns, true),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 0,
                      bottom: 0,
                      right: 0,
                      width: deleteColumnWidth,
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 20.0),
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.black,
                                border: Border(
                                  bottom:
                                      BorderSide(color: Colors.grey.shade300),
                                  top: BorderSide(color: Colors.grey.shade300),
                                ),
                              ),
                              width: deleteColumnWidth,
                              height: fixedHeaderHeight,
                              alignment: Alignment.center,
                              padding: EdgeInsets.all(8.0),
                            ),
                          ),
                          Expanded(
                            child: ListView.builder(
                              itemCount: customTransactions.length,
                              itemBuilder: (context, index) {
                                return Container(
                                  width: deleteColumnWidth,
                                  height: fixedColumnHeight,
                                  alignment: Alignment.center,
                                  padding: EdgeInsets.all(8.0),
                                  decoration: BoxDecoration(
                                    color: Colors.black,
                                  ),
                                  child: IconButton(
                                    icon: Icon(Icons.delete),
                                    onPressed: () => _handleDeleteTransaction(index),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        bottomNavigationBar: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _handleDeleteAllTransactions,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.blue,
                      backgroundColor: Colors.transparent,
                    ),
                    child: Text("Delete All"),
                  ),
                ],
              ),
              SizedBox(height: 8),
              ElevatedButton(
                onPressed: _handleAddTransaction,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.grey[400],
                  foregroundColor: Colors.grey[800],
                  padding: EdgeInsets.symmetric(vertical: 16),
                  textStyle: TextStyle(fontSize: 20),
                  minimumSize: Size(double.infinity, 50),
                ),
                child: Text("Add"),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AddCustomTransactionScreen extends StatefulWidget {
  final List<String> existingColumns;
  const AddCustomTransactionScreen({super.key, required this.existingColumns});
  @override
  _AddCustomTransactionScreenState createState() =>
      _AddCustomTransactionScreenState();
}

class _AddCustomTransactionScreenState
    extends State<AddCustomTransactionScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _timestampController = TextEditingController();
  final TextEditingController _typeController = TextEditingController();
  final TextEditingController _valueController = TextEditingController();
  late Map<String, TextEditingController> controllers;
  final Map<String, FocusNode> focusNodes = {};

  @override
  void initState() {
    super.initState();
    controllers = {};
    for (var col in widget.existingColumns) {
      controllers[col] = TextEditingController();
      focusNodes[col] = FocusNode();
    }
  }

  @override
  void dispose() {
    _timestampController.dispose();
    _typeController.dispose();
    _valueController.dispose();
    focusNodes.forEach((key, node) => node.dispose());
    controllers.forEach((key, controller) => controller.dispose());
    super.dispose();
  }

  Future<void> _handleTimestampFieldTap(String col) async {
    DateTime? selected = await DateTimeHelper.selectDateTime(context);
    if (selected != null) {
      controllers[col]!.text = selected.toIso8601String();

      // Move focus to the next field
      final index = widget.existingColumns.indexOf(col);
      if (index < widget.existingColumns.length - 1) {
        final nextCol = widget.existingColumns[index + 1];
        focusNodes[nextCol]?.requestFocus();
      } else {
        FocusScope.of(context).unfocus();
      }
    }
  }

  void _handleSubmit() {
    if (_formKey.currentState!.validate()) {
      Map<String, dynamic> newTransaction = {};
      for (var col in widget.existingColumns) {
        if (col == "Timestamp") {
          DateTime parsedTimestamp = DateTime.parse(controllers[col]!.text);
          newTransaction[col] =
              DateFormat('d MMM yyyy, HH:mm').format(parsedTimestamp);
          newTransaction['rawDate'] = parsedTimestamp;
        } else if (col == "Value") {
          newTransaction[col] = double.parse(controllers[col]!.text);
        } else {
          newTransaction[col] = controllers[col]!.text;
        }
      }
      newTransaction['Source'] = 'custom';
      Navigator.pop(context, newTransaction);
    }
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
        "Add Custom Transaction",
        style: TextStyle(fontWeight: FontWeight.w200, fontSize: 22),
      )),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ...widget.existingColumns.map((col) {
                          if (col == "Timestamp") {
                            return Padding(
                              padding:
                                  const EdgeInsets.symmetric(vertical: 8.0),
                              child: TextFormField(
                                controller: controllers[col],
                                readOnly: true,
                                decoration: InputDecoration(
                                  labelText: "$col*",
                                  suffixIcon: Icon(Icons.calendar_today),
                                ),
                                onTap: () => _handleTimestampFieldTap(col),
                                validator: (value) {
                                  if (value == null || value.isEmpty) {
                                    return "Select a timestamp";
                                  }
                                  try {
                                    DateTime.parse(value);
                                  } catch (e) {
                                    return "Invalid datetime format";
                                  }
                                  return null;
                                },
                              ),
                            );
                          } else {
                            String labelText = col, hintText = col;
                            if (col == "Type" || col == "Value") {
                              labelText += "*";
                              if (col == "Type") {
                                hintText =
                                    "Credit / Debit (or enter custom type)";
                              }
                            } else if (col == "Acc Type") {
                              hintText = "ACCOUNT / CARD";
                            }
                            return Padding(
                              padding:
                                  const EdgeInsets.symmetric(vertical: 8.0),
                              child: TextFormField(
                                controller: controllers[col],
                                focusNode: focusNodes[col],
                                textInputAction: TextInputAction.next,
                                onFieldSubmitted: (_) {
                                  final index =
                                      widget.existingColumns.indexOf(col);
                                  if (index <
                                      widget.existingColumns.length - 1) {
                                    final nextCol =
                                        widget.existingColumns[index + 1];
                                    focusNodes[nextCol]
                                        ?.requestFocus();
                                  } else {
                                    FocusScope.of(context).unfocus();
                                  }
                                },
                                decoration: InputDecoration(
                                    labelText: labelText, hintText: hintText),
                              ),
                            );
                          }
                        }),
                        SizedBox(height: 80),
                      ],
                    ),
                  ),
                ),
              ),

            );
          },
        ),
      ),
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.all(8.0),
        child: ElevatedButton(
          onPressed: _handleSubmit,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.grey[400],
            foregroundColor: Colors.grey[800],
            padding: EdgeInsets.symmetric(vertical: 16),
            textStyle: TextStyle(fontSize: 20),
            minimumSize: Size(double.infinity, 50),
          ),
          child: Text("Submit"),
        ),
      ),
    ),
    );
  }
}

class RecurringTransactionsScreen extends StatelessWidget {
  final List<Map<String, dynamic>> recurringTxns;

  const RecurringTransactionsScreen({super.key, required this.recurringTxns});

  @override
  Widget build(BuildContext context) {

    List<Map<String, dynamic>> sortedByValueRecurringTxns = List.from(recurringTxns)
      ..sort((a, b) {
        final aValue = a['Value'] ?? 0;
        final bValue = b['Value'] ?? 0;
        return (bValue as num).compareTo(aValue as num); // descending
      });

    List<String> columns = ["Recurring", "Type", "Value", "Merchant"];
    return Scaffold(
      appBar: AppBar(title: const Text("Recurring Transactions", style: TextStyle(fontWeight: FontWeight.w200, fontSize: 22),)),






      body: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Stack(
                children: [
                  Scrollbar(
                    thickness: 1,

                    thumbVisibility:
                        true,
                    trackVisibility:
                        true,


      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(
          children: [
          buildTransactionHeader(columns, false),
          buildTransactionRows(columns, sortedByValueRecurringTxns, false)
          ],
        ),
      ),

    ),],),),);})




    );
  }
}


class SetMerchantCategoryScreen extends StatefulWidget {

  final String merchantName;
  const SetMerchantCategoryScreen({
    super.key,
    required this.merchantName,
  });

  @override
  _SetMerchantCategoryScreenState createState() => _SetMerchantCategoryScreenState();
}


class _SetMerchantCategoryScreenState extends State<SetMerchantCategoryScreen> {
  final box = GetStorage();
  Map<String, String> customMerchantCategories = {};
  String selectedMerchantCategory = "";

  List<String> categories = allCategories + CustomCategoryStorage.load();

  @override
  void initState() {
    super.initState();

    // Get currency from storage or default to system locale
    customMerchantCategories = CustomMerchantCategoryStorage.load();
    if (!customMerchantCategories.containsKey(widget.merchantName.trim())) {
      selectedMerchantCategory = "N/A";
    } else {
      selectedMerchantCategory = customMerchantCategories[widget.merchantName.trim()]!;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          "Category for ${widget.merchantName}",
          style: TextStyle(
            fontWeight: FontWeight.w200,
            fontSize: 22,
          ),
        ),
      ),
      body: ListView.builder(
        itemCount: categories.length,
        itemBuilder: (context, index) {
          final category = categories[index];
          final isSelected = category == selectedMerchantCategory;

          return ListTile(
            title: category != "N/A"? Text("$category") : Text("$category (or Auto-Detected)"),
            trailing: isSelected ? Icon(Icons.check, color: Colors.green) : null,
            onTap: () {
              setState(() {
                selectedMerchantCategory = category;
              });
              customMerchantCategories[widget.merchantName.trim()] = selectedMerchantCategory;
              CustomMerchantCategoryStorage.save(customMerchantCategories);
              Navigator.pop(context, true); // Return after selection
            },
          );
        },
      ),
    );
  }
}




/// GUI helpers for CustomCategoriesScreen:

final List<String> allCategories = [
  "N/A",
  "Miscellaneous",
  "Food & Dining",
  "Travel",
  "Bills & Utilities",
  "Shopping & Groceries",
  "Leisure & Entertainment",
  "Medical",
  "Personal Care",
  "Investments",
  "Insurance",
  "Education",
  "Rent",
  "Taxes",
  "Salary",
  "Sales",
  "Coupons",
  "Donations"
];

/// For displaying the added custom categories
Widget buildCategoryRows(List<String> columns, List<String> categories) {
  return Column(
    children: categories.map((category) {
      var label = category?.toString();
      return Row(
        children: [
          Container(
            width: 350.0,
            height: 80.0,
            alignment: Alignment.centerLeft,
            padding: EdgeInsets.all(24.0),
            child: Text(
              label ?? '',
              style: TextStyle(fontSize: 16, color: Colors.grey.shade300),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      );
    }).toList(),
  );
}


class CustomCategoriesScreen extends StatefulWidget {
  final String chartName;
  final List<String> existingColumns;
  const CustomCategoriesScreen({
    super.key,
    required this.chartName,
    required this.existingColumns,
  });

  @override
  _CustomCategoriesScreenState createState() =>
      _CustomCategoriesScreenState();
}

class _CustomCategoriesScreenState extends State<CustomCategoriesScreen> {
  List<String> customCategories = [];

  @override
  void initState() {
    super.initState();
    customCategories = CustomCategoryStorage.load();
  }

  void _handleDeleteCategory(int index) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text("Confirm Delete"),
          content: Text("Are you sure you want to delete this category?"),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
              },
              child: Text("Cancel"),
            ),
            TextButton(
              onPressed: () async {
                Navigator.pop(context);
                setState(() {
                  customCategories.removeAt(index);
                });
                await CustomCategoryStorage.save(customCategories);
                //print("Saved1: ${CustomTransactionStorage.load(widget.chartName)}");
              },
              child: Text("Delete"),
            ),
          ],
        );
      },
    );
  }

  Future<void> _handleDeleteAllCategories() async {
    bool confirm = await showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text("Confirm Delete All"),
          content:
          Text("Are you sure you want to delete all custom categories?"),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text("Cancel"),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text("Delete All"),
            ),
          ],
        );
      },
    );
    if (confirm == true) {
      setState(() {
        customCategories.clear();
      });
      await CustomCategoryStorage.save(customCategories);
    }
  }

  void _handleAddCategory() async {
    TextEditingController nameController = TextEditingController(text: "");
    String? categoryName = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text("Add Category"),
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
              child: Text("Add"),
            ),
          ],
        );
      },
    );
    if (categoryName != null && categoryName.isNotEmpty) {
      // Make sure categoryName doesnt already exist
      if (allCategories.contains(categoryName) || customCategories.contains(categoryName)) {
        return;
      }
      setState(() {
        customCategories.add(categoryName);
      });
      await CustomCategoryStorage.save(customCategories);
    }
  }

  @override
  Widget build(BuildContext context) {
    final double fixedColumnHeight = 80.0;
    final double deleteColumnWidth = 50.0;

    List<String> customCategories = CustomCategoryStorage.load();

    return WillPopScope(
      onWillPop: () async {
        await CustomCategoryStorage.save(customCategories);
        Navigator.pop(context, true);
        return true;
      },
      child: Scaffold(
        appBar: AppBar(
            title: Text(
              "Custom Categories",
              style: TextStyle(fontWeight: FontWeight.w200, fontSize: 22),
            )),
        body: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Stack(
                  children: [
                    Scrollbar(
                      thickness: 1,

                      thumbVisibility:
                      true,
                      trackVisibility:
                      true,

                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Padding(
                          padding: EdgeInsets.only(right: deleteColumnWidth),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              buildCategoryRows(widget.existingColumns, customCategories),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 0,
                      bottom: 0,
                      right: 0,
                      width: deleteColumnWidth,
                      child: Column(
                        children: [
                          Expanded(
                            child: ListView.builder(
                              itemCount: customCategories.length,
                              itemBuilder: (context, index) {
                                return Container(
                                  width: deleteColumnWidth,
                                  height: fixedColumnHeight,
                                  alignment: Alignment.center,
                                  padding: EdgeInsets.all(8.0),
                                  decoration: BoxDecoration(
                                    color: Colors.black,
                                  ),
                                  child: IconButton(
                                    icon: Icon(Icons.delete),
                                    onPressed: () => _handleDeleteCategory(index),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        bottomNavigationBar: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _handleDeleteAllCategories,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.blue,
                      backgroundColor: Colors.transparent,
                    ),
                    child: Text("Delete All"),
                  ),
                ],
              ),
              SizedBox(height: 8),
              ElevatedButton(
                onPressed: _handleAddCategory,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.grey[400],
                  foregroundColor: Colors.grey[800],
                  padding: EdgeInsets.symmetric(vertical: 16),
                  textStyle: TextStyle(fontSize: 20),
                  minimumSize: Size(double.infinity, 50),
                ),
                child: Text("Add"),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
