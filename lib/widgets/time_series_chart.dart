import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:intl/intl.dart';

import '../currency_helper.dart';
import '../data/categories.dart';
import '../ai/rag/ledger.dart';
import '../data/stores.dart';
import '../theme.dart';
import '../ui/tour.dart';
import '../ui/ios.dart';

// Storage helpers used to live in this file; other files still import them from here.
export '../data/stores.dart';
export '../data/categories.dart' show allCategories;

// ---------- Helper classes start ------------

/// Helper class for picking date and time in AddCustomTransactionScreen (_handleTimestampFieldTap)
class DateTimeHelper {
  static Future<DateTime?> selectDateTime(BuildContext context, {DateTime? initial}) =>
      showIosDatePicker(context, initial: initial, withTime: true, title: 'Date & Time',
          min: DateTime(2000), max: DateTime(2100));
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

/// Symbol of the currency the open chart shows (one currency picked, or the app's).
String _chartSymbol = '';
String _chartSym() => _chartSymbol.isNotEmpty ? _chartSymbol : getPrimaryCurrencySymbol();

/// "INR 500.00" → (INR, 500.0); a plain number → (null, value).
(String?, double?) _splitOriginal(String text) {
  final t = text.trim();
  final m = RegExp(r'^([A-Z]{3})\s+(-?[\d.,]+)$').firstMatch(t);
  if (m != null) return (m.group(1), double.tryParse(m.group(2)!.replaceAll(',', '')));
  return (null, double.tryParse(t.replaceAll(',', '')));
}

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
          color: T.card,
          border: Border.all(color: getColorForType(dot.series)),
          borderRadius: BorderRadius.circular(8.0),
        ),
        child: Center(
          child: Text(
            "${_chartSym()}${formatYAxisValue(dot.value, 1)}",
            style: TextStyle(
              color: getColorForType(dot.series),
              fontSize: 11,
              fontWeight: FontWeight.w600,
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

  /// Called after the user changes custom transactions or categories in the chart.
  final VoidCallback? onChanged;

  /// Bumped when categories change outside the chart (e.g. AI filled them in):
  /// the chart re-reads them without losing its period, view or selection.
  final int categoriesVersion;

  /// More actions for the chart's ⋯ menu (save, export…), handled by [onMenuAction].
  final List<SheetAction<String>> menuActions;
  final Future<void> Function(String action)? onMenuAction;

  /// Called when the user switches Transaction/Stock mode (the app remembers it per chart).
  final void Function(String mode)? onModeChanged;

  const TimeSeriesChart({
    super.key,
    required this.data,
    required this.chartName,
    required this.summaryMode,
    this.onChanged,
    this.categoriesVersion = 0,
    this.menuActions = const [],
    this.onMenuAction,
    this.onModeChanged,
  });
  @override
  State<TimeSeriesChart> createState() => _TimeSeriesChartState();
}

class _TimeSeriesChartState extends State<TimeSeriesChart> {
  @override
  void didUpdateWidget(covariant TimeSeriesChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.categoriesVersion != widget.categoriesVersion && _dates.isNotEmpty) {
      _updateDisplayData();
    }
  }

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
  Map<String, List> _lastData = {}; // the data with Category/Recurring, for the pie
  int _pieTouched = -1;
  DateTime? _periodStart;
  // The shown period's buckets, so the pie counts exactly what the tiles and line count.
  Set<DateTime> _pieBuckets = {};

  // Filters (not in Stock mode): one source currency (null = all, converted to the
  // app currency) and one category (null = all). Rows hidden by them aren't counted anywhere.
  String? _currencyFilter;
  String? _categoryFilter;
  List<String> _currencies = []; // currencies read from the source (SMS/CSV), app currency first
  List<bool> _inCurrency = []; // row passes the currency filter
  List<bool> _visible = []; // row passes both filters
  List<String> _rowCategory = [];
  bool _show(int i) => i >= _visible.length || _visible[i];
  DateTime Function(DateTime)? _pieKey;
  Set<String> _selectedTypes = {};

  String _selectedSummaryMode = 'Transaction';

  final ScrollController _scrollController = ScrollController();

  // Number of custom transactions (cached: reading storage on every frame was slow).
  int _customCount = 0;

  @override
  void dispose() {
    _chartSymbol = '';
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();

    _selectedSummaryMode = widget.summaryMode;
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeStartChartTour());
    Future<void>.delayed(const Duration(milliseconds: 700), () => _animate = true);

    // Ads are initialised once in main() (not on every chart load).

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
    _customCount = customTx.length;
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
  Color _getColorForType(String type) => T.forType(type);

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

  String _maxStamp(DateTime d) => switch (_maxType) {
        'hourly' => DateFormat('d MMM, HH:00').format(d),
        'daily' => DateFormat('d MMM yyyy').format(d),
        'monthly' => DateFormat('MMM yyyy').format(d),
        _ => DateFormat('yyyy').format(d),
      };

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
      case 'MAX':
        return _maxStamp(timestamp);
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
    _customCount = customTx.length;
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
            // By calendar day, not 24-hour steps: across a summer-time change those
            // landed at 23:00/01:00 and that day's transactions had no bar.
            return DateTime(startDate.year, startDate.month, startDate.day + i * interval);
          case 'monthly':
            int year =
                startDate.year + ((startDate.month + i * interval - 1) ~/ 12);
            int month = (startDate.month + i * interval - 1) % 12 + 1;
            return DateTime(year, month, 1);
          case 'yearly':
            return DateTime(startDate.year + i * interval, 1, 1);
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
    _pieBuckets = timestamps.toSet();
    _pieKey = keyGenerator;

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
        if (!_show(idx)) continue;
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
        if (!_show(idx)) continue;
        DateTime bucketKey = keyGenerator(_dates[idx]);
        for (var extraKey in extraKeys) {
          var extraValue = data[extraKey]?[idx];
          if (extraValue != null) {
            String formatted = "$extraValue\n(${_chartSym()}${_values[idx]})";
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
            recurrenceLabel = "Every ${DateFormat.E().format(recurringDates[0])}"; // e.g., Monday
          } else if (avgGap >= 25 && avgGap <= 35) {
            int day = recurringDates[0].day;
            if (day <= 7) {
              recurrenceLabel = "Month-Start";
            } else if (day >= 25) {
              recurrenceLabel = "Month-End";
            } else {
              recurrenceLabel = "$day${_getDaySuffix(day)} of month";
            }
          } else if (avgGap >= 320 && avgGap <= 380) {
            // Approx. 1 year recurrence
            recurrenceLabel = "Yearly ${DateFormat.MMM().format(recurringDates[0])}"; // "Jan", "Feb", etc.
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

      // Same rules as Ask AI: knowledge base (Zomato → Food…), pattern rules, then AI's choices.
      final aiChoices = AiMerchantCategoryStorage.load();
      for (int i = 0; i < _values.length && i < categories.length; i++) {
        if (categories[i] == "N/A") {
          final cat = Ledger.resolve(merchants[i], const {}, aiChoices);
          if (cat != null) {
            newData['Category']![i] = cat;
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
    _paramsFor(currentDate);
    _lastData = newData.isEmpty ? widget.data : newData;
    _applyFilters();
    _periodStart = params.startDate;
    _pieTouched = -1;
    _touchedBar = -1;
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
      case 'MAX':
        return _maxStamp(timestamp);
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
            'Value': "${_chartSym()}${_selectedSummaryMode != "Stock"? _formatYAxisValue(filteredValues[i], 2): filteredValues[i]}",
            'Type': type,
          };
          if (_selectedPeriod == '1D' && _selectedSummaryMode != "Stock") {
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
  /// The period before/after the shown one ([step] -1/+1) that has transactions, by
  /// whole periods (a week is Monday–Sunday, like the chart). It used to jump to the same
  /// weekday a week away and skip weeks with no transaction on that exact day, so bars
  /// seen in 1M went missing in 7D/1D.
  /// The first time a chart opens: a short tour of its controls.
  Future<void> _maybeStartChartTour() async {
    if (OnboardingWalkthrough.hasCompleted('chart') || _dates.isEmpty) return;
    // After the start-screen tour (if it's showing) and once the chart is drawn.
    for (var i = 0; i < 40 && (OnboardingWalkthrough.isShowing || !OnboardingWalkthrough.hasCompleted('start')); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted || OnboardingWalkthrough.isShowing || ModalRoute.of(context)?.isCurrent != true) return;
    await OnboardingWalkthrough.show(context, tour: 'chart', accent: T.tint, steps: [
      WalkthroughStep(
        targetKey: TourKeys.chart,
        icon: CupertinoIcons.chart_bar_fill,
        title: 'Your money, as a chart',
        body: 'Each bar is an hour, day or month. Tap or drag across it to see every transaction with its time.',
      ),
      WalkthroughStep(
        targetKey: TourKeys.periods,
        icon: CupertinoIcons.calendar,
        title: 'Zoom in or out',
        body: 'A day, a week, a month, a year or five. The ‹ › arrows below move to the previous or next one.',
      ),
      WalkthroughStep(
        targetKey: TourKeys.chartTitle,
        icon: CupertinoIcons.calendar_today,
        title: 'Jump to any date',
        body: 'Tap the date to pick a day straight away.',
      ),
      WalkthroughStep(
        targetKey: TourKeys.views,
        icon: CupertinoIcons.chart_pie_fill,
        title: 'Bars, pie or list',
        body: 'The pie shows where the money went by category; the list shows every transaction.',
      ),
      WalkthroughStep(
        targetKey: TourKeys.categories,
        icon: CupertinoIcons.tag_fill,
        title: 'Filter by category',
        body: 'Tap Food, Shopping… to see only that, in every view. AI sorts new merchants for you.',
      ),
      WalkthroughStep(
        targetKey: TourKeys.tiles,
        icon: CupertinoIcons.arrow_up_arrow_down_circle_fill,
        title: 'Money out and money in',
        body: 'Totals and averages for the period. Tap a tile to show or hide it in the chart.',
      ),
      WalkthroughStep(
        targetKey: TourKeys.currency,
        icon: CupertinoIcons.globe,
        circular: true,
        title: 'Several currencies?',
        body: 'Everything is converted to your currency. Tap here to see just one currency\'s transactions.',
      ),
      WalkthroughStep(
        targetKey: TourKeys.chartMenu,
        icon: CupertinoIcons.ellipsis_circle,
        circular: true,
        title: 'Change anything',
        body: 'Add a transaction or category, auto-categorise with AI, see recurring payments, save or export.',
      ),
      WalkthroughStep(
        targetKey: TourKeys.askAi,
        icon: CupertinoIcons.sparkles,
        circular: true,
        title: 'Or just ask',
        body: '"Where can I save money?" or "Put Netflix under Leisure". AI answers from your data and makes changes you approve.',
      ),
    ]);
  }

  /// Bucket size of the Max view ('hourly', 'daily', 'monthly' or 'yearly'), picked
  /// from how long the data runs so the whole history fits as ~a few dozen bars.
  String _maxType = 'monthly';

  AggregationParams _paramsFor(DateTime currentDate) {
    if (_selectedPeriod != 'MAX' || _dates.isEmpty) return _getAggregationParams(_selectedPeriod, currentDate);
    final first = _dates.first, last = _dates.last;
    final days = DateTime(last.year, last.month, last.day).difference(DateTime(first.year, first.month, first.day)).inDays;
    final months = (last.year - first.year) * 12 + last.month - first.month;
    if (days < 2) {
      _maxType = 'hourly';
      return AggregationParams(
        startDate: DateTime(first.year, first.month, first.day),
        count: (days + 1) * 24,
        type: 'hourly',
        keyGenerator: (d) => DateTime(d.year, d.month, d.day, d.hour),
      );
    }
    if (days <= 92) {
      _maxType = 'daily';
      return AggregationParams(
        startDate: DateTime(first.year, first.month, first.day),
        count: days + 1,
        type: 'daily',
        keyGenerator: (d) => DateTime(d.year, d.month, d.day),
      );
    }
    if (months <= 60) {
      _maxType = 'monthly';
      return AggregationParams(
        startDate: DateTime(first.year, first.month, 1),
        count: months + 1,
        type: 'monthly',
        keyGenerator: (d) => DateTime(d.year, d.month, 1),
      );
    }
    _maxType = 'yearly';
    return AggregationParams(
      startDate: DateTime(first.year, 1, 1),
      count: last.year - first.year + 1,
      type: 'yearly',
      keyGenerator: (d) => DateTime(d.year, 1, 1),
    );
  }

  /// End (exclusive) of the period that starts at [start].
  DateTime _periodEnd(DateTime start) => switch (_selectedPeriod) {
        'MAX' => DateTime(9999),
        '1D' => DateTime(start.year, start.month, start.day + 1),
        '7D' => DateTime(start.year, start.month, start.day + 7),
        '1M' => DateTime(start.year, start.month + 1, 1),
        '1Y' => DateTime(start.year + 1, 1, 1),
        _ => DateTime(start.year + 5, 1, 1),
      };

  void _navigate(int step) {
    if (_dates.isEmpty) return;
    if (_selectedPeriod == 'MAX') return; // everything is already shown
    var start = _paramsFor(_dates[_currentIndex]).startDate;
    DateTime move(DateTime d) => switch (_selectedPeriod) {
          '1D' => DateTime(d.year, d.month, d.day + step),
          '7D' => DateTime(d.year, d.month, d.day + 7 * step),
          '1M' => DateTime(d.year, d.month + step, 1),
          '1Y' => DateTime(d.year + step, 1, 1),
          _ => DateTime(d.year + 5 * step, 1, 1),
        };
    var targetIndex = -1;
    for (var guard = 0; guard < 5000; guard++) {
      start = move(start);
      final end = _periodEnd(start);
      if (step < 0 && end.isBefore(_dates.first) || step > 0 && start.isAfter(_dates.last)) break;
      targetIndex = _dates.indexWhere((d) => !d.isBefore(start) && d.isBefore(end));
      if (targetIndex != -1) break;
    }
    if (targetIndex == -1) return; // nothing further that way
    haptic();
    _remember();
    setState(() {
      _currentIndex = targetIndex;
      _updateDisplayData();
    });
  }

  // ---------- _navigate end ------------

  // ---------- UI handlers start ------------

  // Choose date to display in the chart (based on selected period)
  void _handleOpenDatePicker() async {
    DateTime? pickedDate = await showIosDatePicker(
      context,
      initial: _dates[_currentIndex],
      min: _dates.first,
      max: _dates.last,
      title: 'Go to Date',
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
      _remember();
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
      widget.onChanged?.call();
    }
  }

  void _handleTimestampTap(DateTime tappedDate) {
    if (_selectedPeriod != '1D') _remember();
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
    } else if (_selectedPeriod == '1Y' || _selectedPeriod == '5Y' || _selectedPeriod == 'MAX') {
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
        widget.onChanged?.call();
      }
    } else if (value == "Set Chart Mode : 'Transaction'") {
      //print("Selected: $value");
      setState(() {
        _selectedSummaryMode = "Transaction";
        _updateDisplayData();
      });
      widget.onModeChanged?.call("Transaction");
    } else if (value == "Set Chart Mode : 'Stock'") {
      //print("Selected: $value");
      setState(() {
        _selectedSummaryMode = "Stock";
        _updateDisplayData();
      });
      widget.onModeChanged?.call("Stock");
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
        widget.onChanged?.call();
      }
    }
  }

  // ---------- _handleEditChartMenuSelection end ------------

  void _handlePeriodButtonPressed(String period) {
    _remember();
    setState(() {
      _touchedBar = -1;
      _selectedPeriod = period;
      _currentIndex = _dates.length - 1;
      _updateDisplayData();
    });
  }

  /// Tile selection kept while the pie (single tile) is shown, restored after.
  Set<String>? _selectionBeforePie;

  bool get _pieShown => _selectedChartView == 'Pie' && _selectedSummaryMode != "Stock";

  // Back button: where the user was before (period, place, view, category).
  final List<({String period, int index, String view, String? cat})> _history = [];

  void _remember() {
    final now = (period: _selectedPeriod, index: _currentIndex, view: _selectedChartView, cat: _categoryFilter);
    if (_history.isNotEmpty && _history.last == now) return;
    _history.add(now);
    if (_history.length > 40) _history.removeAt(0);
  }

  void _goBack() {
    if (_history.isEmpty) return;
    haptic();
    final h = _history.removeLast();
    setState(() {
      _selectedPeriod = h.period;
      _currentIndex = _dates.isEmpty ? 0 : h.index.clamp(0, _dates.length - 1);
      _categoryFilter = h.cat;
      _applyView(h.view);
      _touchedBar = -1;
      _pieTouched = -1;
      _updateDisplayData();
    });
  }

  /// From the tapped bar's card: the list of that day (or month, or year).
  void _openListFor(DateTime bucket) {
    final keyOf = _pieKey;
    if (keyOf == null) return;
    final idx = _dates.indexWhere((d) => keyOf(d) == bucket);
    if (idx < 0) return;
    final unit = _selectedPeriod == 'MAX'
        ? _maxType
        : switch (_selectedPeriod) { '1D' => 'hourly', '7D' || '1M' => 'daily', _ => 'monthly' };
    _remember();
    haptic();
    setState(() {
      _selectedPeriod = switch (unit) { 'hourly' || 'daily' => '1D', 'monthly' => '1M', _ => '1Y' };
      _currentIndex = idx;
      _touchedBar = -1;
      _applyView('List');
      _updateDisplayData();
    });
  }

  void _handleChartViewChange(String view) {
    _remember();
    setState(() => _applyView(view));
  }

  void _applyView(String view) {
    {
      final wasPie = _pieShown;
      _selectedChartView = view;
      if (_pieShown && !wasPie) {
        // The pie shows one tile at a time: keep Outflow if it's selected, else the first one.
        _selectionBeforePie = Set.of(_selectedTypes);
        final all = _types.toSet();
        final pick = _selectedTypes.firstWhere((t) => t.toLowerCase() == 'debit',
            orElse: () => _selectedTypes.isNotEmpty
                ? _selectedTypes.first
                : all.firstWhere((t) => t.toLowerCase() == 'debit', orElse: () => all.isEmpty ? '' : all.first));
        _selectedTypes = pick.isEmpty ? {} : {pick};
        _pieTouched = -1;
      } else if (!_pieShown && wasPie && _selectionBeforePie != null) {
        // Back to Line/List: bring back the tiles that were selected before, plus the pie's one.
        _selectedTypes = {..._selectionBeforePie!, ..._selectedTypes};
        _selectionBeforePie = null;
      }
    }
  }

  // ---------- UI handlers end ------------

  // ---------- build ------------

  String _chartTitle() {
    String chartTitle = '';
    Map<String, DateTime?> firstVisibleDates = {};
    for (String type in _displayDatesByType.keys) {
      firstVisibleDates[type] = _displayDatesByType[type]!.isNotEmpty ? _displayDatesByType[type]!.first : null;
    }
    DateTime? firstVisibleDate = firstVisibleDates.values.firstWhere((date) => date != null, orElse: () => null);
    if (firstVisibleDate == null) return chartTitle;
    DateTime currentDate = _dates[_currentIndex];
    DateTime today = DateTime.now();
    bool includePrefix = false;
    String prefix = "";
    switch (_selectedPeriod) {
      case '1D':
        {
          DateTime periodStart = DateTime(currentDate.year, currentDate.month, currentDate.day);
          DateTime periodEnd = periodStart.add(Duration(days: 1));
          if (today.isAfter(periodStart.subtract(Duration(microseconds: 1))) && today.isBefore(periodEnd)) {
            includePrefix = true;
            prefix = "Today, ";
          }
          String baseTitle = DateFormat('d MMM yyyy').format(firstVisibleDate);
          chartTitle = includePrefix ? prefix + baseTitle : baseTitle;
        }
        break;
      case '7D':
        {
          int daysToMonday = currentDate.weekday - DateTime.monday;
          DateTime periodStart = DateTime(currentDate.year, currentDate.month, currentDate.day - daysToMonday);
          DateTime periodEnd = periodStart.add(Duration(days: 7));
          if (today.isAfter(periodStart.subtract(Duration(microseconds: 1))) && today.isBefore(periodEnd)) {
            includePrefix = true;
            prefix = "This Week of ";
          }
          String baseTitle = DateFormat('d MMM yyyy').format(firstVisibleDate);
          chartTitle = includePrefix ? prefix + baseTitle : "Week of $baseTitle";
        }
        break;
      case '1M':
        {
          DateTime periodStart = DateTime(currentDate.year, currentDate.month, 1);
          DateTime periodEnd = currentDate.month < 12
              ? DateTime(currentDate.year, currentDate.month + 1, 1)
              : DateTime(currentDate.year + 1, 1, 1);
          if (today.isAfter(periodStart.subtract(Duration(microseconds: 1))) && today.isBefore(periodEnd)) {
            includePrefix = true;
            prefix = "This Month of ";
          }
          String baseTitle = DateFormat('MMM yyyy').format(firstVisibleDate);
          chartTitle = includePrefix ? prefix + baseTitle : "Month of $baseTitle";
        }
        break;
      case '1Y':
        {
          DateTime periodStart = DateTime(currentDate.year, 1, 1);
          DateTime periodEnd = DateTime(currentDate.year + 1, 1, 1);
          if (today.isAfter(periodStart.subtract(Duration(microseconds: 1))) && today.isBefore(periodEnd)) {
            includePrefix = true;
            prefix = "This Year ";
          }
          String baseTitle = DateFormat('yyyy').format(firstVisibleDate);
          chartTitle = includePrefix ? prefix + baseTitle : "Year $baseTitle";
        }
        break;
      case 'MAX':
        {
          if (_dates.isNotEmpty) {
            final f = DateFormat(_dates.first.year == _dates.last.year ? 'd MMM' : 'MMM yyyy');
            chartTitle = 'All · ${f.format(_dates.first)} – ${DateFormat('d MMM yyyy').format(_dates.last)}';
          } else {
            chartTitle = 'All';
          }
        }
        break;
      case '5Y':
        {
          final startYear = DateFormat('yyyy').format(firstVisibleDate);
          final endYear = DateFormat('yyyy').format(firstVisibleDate.add(Duration(days: 5 * 365)));
          chartTitle = 'Years $startYear-$endYear';
        }
        break;
      default:
        break;
    }
    return chartTitle;
  }

  Future<void> _openEditMenu() async {
    final modeValue = _selectedSummaryMode == "Transaction" ? "Set Chart Mode : 'Stock'" : "Set Chart Mode : 'Transaction'";
    SheetAction<String>? extra(String v) => widget.menuActions.where((a) => a.value == v).firstOrNull;
    final ai = extra('ai_cat'), save = extra('save'), export = extra('export');
    final v = await showIosActionSheet<String>(
      context,
      title: widget.chartName,
      message: _selectedSummaryMode == "Stock"
          ? 'Now: Stock mode (line chart of prices, % change).'
          : 'Now: Transaction mode (bar chart of money out and in).',
      actions: [
        const SheetAction('Add Transaction', 'Add / Remove Transactions', icon: CupertinoIcons.plus_circle),
        const SheetAction('Add Category', 'Add / Remove Categories', icon: CupertinoIcons.tag),
        if (ai != null) SheetAction('Auto Categorize', ai.value, icon: CupertinoIcons.sparkles),
        const SheetAction('Recurring', 'See Recurring Transactions', icon: CupertinoIcons.repeat),
        SheetAction(_selectedSummaryMode == "Stock" ? 'Switch to Transaction Mode' : 'Switch to Stock Mode', modeValue,
            icon: _selectedSummaryMode == "Stock" ? CupertinoIcons.chart_bar : CupertinoIcons.graph_square),
        if (save != null) SheetAction('Save', save.value, icon: CupertinoIcons.tray_arrow_down),
        if (export != null) SheetAction('Export', export.value, icon: CupertinoIcons.square_arrow_up),
      ],
    );
    if (v == null) return;
    if (widget.menuActions.any((a) => a.value == v)) {
      await widget.onMenuAction?.call(v);
      return;
    }
    await _handleEditChartMenuSelection(v);
  }

  /// Short x-axis label for a bucket of the shown period.
  String _axisLabel(DateTime d) => switch (_selectedPeriod) {
        'MAX' => switch (_maxType) {
            'hourly' => DateFormat('HH:mm').format(d),
            'daily' => DateFormat('d MMM').format(d),
            'monthly' => DateFormat("MMM ''yy").format(d),
            _ => DateFormat('yyyy').format(d),
          },
        '1D' => DateFormat('HH:mm').format(d),
        '7D' => DateFormat('EEE').format(d),
        '1M' => '${d.day}',
        '1Y' => DateFormat('MMM').format(d),
        _ => DateFormat("MMM ''yy").format(d),
      };

  /// Every how many buckets an x label fits without touching its neighbours.
  int _labelStep(int count, double width) {
    if (count <= 0 || width <= 0) return 1;
    final labelW = switch (_selectedPeriod) {
      '1D' => 40.0,
      '5Y' => 52.0,
      '1M' => 24.0,
      'MAX' => _maxType == 'yearly' ? 36.0 : 52.0,
      _ => 32.0,
    };
    final perBar = width / count;
    var step = (labelW / perBar).ceil().clamp(1, count);
    // Round to steps people read easily.
    for (final nice in switch (_selectedPeriod) {
      '1D' => const [1, 2, 3, 4, 6, 12],
      '1M' => const [1, 2, 5, 7, 10, 15],
      '5Y' => const [1, 2, 3, 6, 12, 24],
      _ => const [1, 2, 3, 4, 6],
    }) {
      if (nice >= step) return nice;
    }
    return step;
  }

  int _touchedBar = -1;

  /// Height kept free above the bar/line plot for the tapped bar's card.
  static const double _cardStrip = 58;
  final GlobalKey _barAreaKey = GlobalKey();

  /// A touch outside the chart closes the tapped bar's card.
  void _closeCardIfOutside(PointerDownEvent e) {
    if (_touchedBar < 0) return;
    final box = _barAreaKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      final local = box.globalToLocal(e.position);
      if (box.size.contains(local)) return;
    }
    setState(() => _touchedBar = -1);
  }

  /// Charts don't animate while the screen first appears (bars growing from 0 on every
  /// app start looked like a glitch); after that, changes animate.
  bool _animate = false;

  /// Amounts per period bucket as rounded bars, one per selected tile (Outflow, Income…).
  Widget _barChart() {
    final types = _displayDatesByType.keys.where(_selectedTypes.contains).toList();
    if (types.isEmpty) {
      return Center(child: Text('Select a tile below to see it', style: TS.subhead.copyWith(color: T.label2)));
    }
    final dates = _displayDatesByType[types.first]!;
    var count = dates.length;
    if (_selectedSummaryMode == "Stock") {
      // Prices: no empty stretch after the last price (e.g. the rest of today or this month);
      // an empty stretch before the first price stays, so it's clear where the data starts.
      var last = -1;
      for (final t in types) {
        final v = _displayValuesByType[t]!;
        for (var i = v.length - 1; i > last; i--) {
          if (v[i] != 0) {
            last = i;
            break;
          }
        }
      }
      if (last >= 0) count = last + 1;
    }
    var maxV = 0.0;
    for (final t in types) {
      for (final v in _displayValuesByType[t]!) {
        if (v.abs() > maxV) maxV = v.abs();
      }
    }
    final maxY = maxV <= 0 ? 1.0 : maxV * 1.18;
    final axisStyle = TS.money(TS.caption2).copyWith(fontWeight: FontWeight.w400);
    const leftW = 40.0;
    // Stock mode: the same chart (axes, labels, tap/drag card) with a line of prices.
    final stock = _selectedSummaryMode == "Stock";

    return LayoutBuilder(builder: (context, box) {
      final plotW = box.maxWidth - leftW - 12; // (the card strip is above, not beside)
      final slot = plotW / (count == 0 ? 1 : count);
      final rodW = ((slot * (count <= 12 ? 0.62 : 0.72)) / types.length - (types.length > 1 ? 1.5 : 0)).clamp(2.0, 22.0);
      final step = _labelStep(count, plotW);

      final chart = Padding(
        padding: const EdgeInsets.only(right: 12),
        child: stock
            ? _stockPlot(dates: dates, types: types, count: count, step: step, axisStyle: axisStyle, leftW: leftW)
            : BarChart(
          BarChartData(
            maxY: maxY,
            minY: 0,
            alignment: BarChartAlignment.spaceAround,
            groupsSpace: 0,
            borderData: FlBorderData(show: true, border: Border(bottom: BorderSide(color: T.separator, width: 1))),
            gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              horizontalInterval: maxY / 4,
              getDrawingHorizontalLine: (v) => FlLine(color: T.separator.withValues(alpha: 0.6), strokeWidth: 0.5, dashArray: [4, 4]),
            ),
            titlesData: FlTitlesData(
              topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: leftW,
                  interval: maxY / 4,
                  getTitlesWidget: (v, meta) {
                    if (v <= 0 || v >= maxY * 0.999) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Text(_formatYAxisValue(v, 0), style: axisStyle, textAlign: TextAlign.right),
                    );
                  },
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 24,
                  getTitlesWidget: (v, meta) {
                    final i = v.toInt();
                    if (i < 0 || i >= count || i % step != 0) return const SizedBox.shrink();
                    return SideTitleWidget(
                      meta: meta,
                      space: 6,
                      child: Text(_axisLabel(dates[i]),
                          style: axisStyle.copyWith(
                              color: i == _touchedBar ? T.label : null, fontWeight: i == _touchedBar ? FontWeight.w600 : null)),
                    );
                  },
                ),
              ),
            ),
            barTouchData: BarTouchData(
              enabled: false, // touches are read by the layer around the chart (any height counts)
              handleBuiltInTouches: false,
              touchCallback: (event, resp) {
                final hit = resp?.spot?.touchedBarGroupIndex;
                int next = _touchedBar;
                if (event is FlTapUpEvent) {
                  next = hit == null || hit == _touchedBar ? -1 : hit;
                } else if ((event is FlPanUpdateEvent || event is FlLongPressMoveUpdate || event is FlLongPressStart) &&
                    hit != null) {
                  next = hit;
                }
                if (next != _touchedBar) {
                  if (next >= 0) haptic();
                  setState(() => _touchedBar = next);
                }
              },
            ),
            barGroups: [
              for (var i = 0; i < count; i++)
                BarChartGroupData(
                  x: i,
                  barsSpace: 3,
                  barRods: [
                    for (final t in types)
                      () {
                        final c = _getColorForType(t);
                        final dim = _touchedBar >= 0 && _touchedBar != i;
                        final v = _displayValuesByType[t]![i].abs();
                        return BarChartRodData(
                          toY: v,
                          width: rodW,
                          borderRadius: BorderRadius.vertical(top: Radius.circular(rodW < 6 ? rodW / 2 : 6)),
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [c.withValues(alpha: dim ? 0.18 : 0.55), c.withValues(alpha: dim ? 0.35 : 1)],
                          ),
                        );
                      }(),
                  ],
                ),
            ],
          ),
          duration: _animate ? const Duration(milliseconds: 250) : Duration.zero,
          curve: Curves.easeOutCubic,
        ),
      );
      // Touch anywhere on a bar's vertical strip (above it too) picks that hour/day/month.
      int indexAt(double dx) => ((dx - leftW) / slot).floor().clamp(0, count - 1);
      void pick(int i) {
        if (i != _touchedBar) {
          haptic();
          setState(() => _touchedBar = i);
        }
      }

      final touchable = GestureDetector(
        key: const ValueKey('bar-touch'),
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onTapUp: (d) {
          if (d.localPosition.dx < leftW) return;
          final i = indexAt(d.localPosition.dx);
          haptic();
          setState(() => _touchedBar = i == _touchedBar ? -1 : i);
        },
        onHorizontalDragStart: (d) => pick(indexAt(d.localPosition.dx)),
        onHorizontalDragUpdate: (d) => pick(indexAt(d.localPosition.dx)),
        onLongPressStart: (d) => pick(indexAt(d.localPosition.dx)),
        onLongPressMoveUpdate: (d) => pick(indexAt(d.localPosition.dx)),
        child: chart,
      );
      // Same tree with or without the card: rebuilding the gesture layer in another place
      // mid-drag cancelled the first drag (it only worked on the second touch).
      // The card sits in a strip kept free above the plot, so it never covers the chart.
      final shown = _touchedBar >= 0 && _touchedBar < count;
      const cardW = 230.0;
      final barX = leftW + ((shown ? _touchedBar : 0) + 0.5) * slot;
      final left = (barX - cardW / 2).clamp(0.0, (box.maxWidth - cardW).clamp(0.0, double.infinity));
      return Stack(key: _barAreaKey, clipBehavior: Clip.none, children: [
        Padding(padding: const EdgeInsets.only(top: _cardStrip), child: touchable),
        if (shown)
          Positioned(
            left: left,
            top: 0,
            width: cardW,
            child: _barDetails(dates[_touchedBar], types),
          ),
      ]);
    });
  }

  /// Prices as lines on the bar chart's frame: same axes, labels and spacing (x = bar
  /// centre), gaps where there's no price, a soft fill below and a marker on the tapped point.
  Widget _stockPlot({
    required List<DateTime> dates,
    required List<String> types,
    required int count,
    required int step,
    required TextStyle axisStyle,
    required double leftW,
  }) {
    var lo = double.infinity, hi = 0.0;
    for (final t in types) {
      for (final v in _displayValuesByType[t]!) {
        if (v == 0) continue;
        if (v < lo) lo = v;
        if (v > hi) hi = v;
      }
    }
    if (hi == 0) {
      lo = 0;
      hi = 1;
    }
    final pad = (hi - lo).abs() < 1e-9 ? (hi.abs() * 0.05 + 1) : (hi - lo) * 0.15;
    final minY = (lo - pad).clamp(0.0, double.infinity);
    final maxY = hi + pad;
    final grid = (maxY - minY) / 4;
    return LineChart(
      LineChartData(
        minX: -0.5,
        maxX: count - 0.5,
        minY: minY,
        maxY: maxY,
        clipData: const FlClipData.all(),
        borderData: FlBorderData(show: true, border: Border(bottom: BorderSide(color: T.separator, width: 1))),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: grid <= 0 ? 1 : grid,
          getDrawingHorizontalLine: (v) => FlLine(color: T.separator.withValues(alpha: 0.6), strokeWidth: 0.5, dashArray: [4, 4]),
        ),
        extraLinesData: ExtraLinesData(verticalLines: [
          if (_touchedBar >= 0 && _touchedBar < count)
            VerticalLine(x: _touchedBar.toDouble(), color: T.label3, strokeWidth: 1, dashArray: [3, 3]),
        ]),
        titlesData: FlTitlesData(
          topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: leftW,
              interval: grid <= 0 ? 1 : grid,
              getTitlesWidget: (v, meta) {
                if (v <= minY + grid * 0.01 || v >= maxY - grid * 0.01) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(_formatYAxisValue(v, 1), style: axisStyle, textAlign: TextAlign.right),
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              interval: 1,
              getTitlesWidget: (v, meta) {
                final i = v.round();
                if ((v - i).abs() > 0.01 || i < 0 || i >= count || i % step != 0) return const SizedBox.shrink();
                return SideTitleWidget(
                  meta: meta,
                  space: 6,
                  child: Text(_axisLabel(dates[i]),
                      style: axisStyle.copyWith(
                          color: i == _touchedBar ? T.label : null, fontWeight: i == _touchedBar ? FontWeight.w600 : null)),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(enabled: false), // the layer around the chart handles touches
        lineBarsData: [
          for (final t in types.where((t) => _displayValuesByType[t]!.take(count).any((v) => v != 0)))
            () {
              final c = _getColorForType(t);
              final vals = _displayValuesByType[t]!;
              return LineChartBarData(
                // Days without a price (weekends, holidays) are skipped, so the line runs on.
                spots: [for (var i = 0; i < count; i++) if (vals[i] != 0) FlSpot(i.toDouble(), vals[i])],
                isCurved: true,
                preventCurveOverShooting: true,
                curveSmoothness: 0.25,
                color: c,
                barWidth: 2.4,
                isStrokeCapRound: true,
                dotData: FlDotData(
                  show: true,
                  // A dot per point (each month in 5Y…), smaller when there are many.
                  checkToShowDot: (spot, bar) => spot.x.round() == _touchedBar || count <= 120,
                  getDotPainter: (spot, p, bar, i) => FlDotCirclePainter(
                    radius: spot.x.round() == _touchedBar ? 5 : (count > 40 ? 1.6 : 2.5),
                    color: spot.x.round() == _touchedBar ? c : T.card,
                    strokeWidth: 2,
                    strokeColor: c,
                  ),
                ),
                belowBarData: BarAreaData(
                  show: true,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [c.withValues(alpha: 0.28), c.withValues(alpha: 0.0)],
                  ),
                ),
              );
            }(),
        ],
      ),
      duration: _animate ? const Duration(milliseconds: 250) : Duration.zero,
    );
  }

  /// The card for a tapped bar: the period's totals and each transaction with its time.
  Widget _barDetails(DateTime bucket, List<String> types) {
    final keyOf = _pieKey;
    final merchants = (_lastData['Merchant'] ?? const []).map((m) => '${m ?? ''}'.trim()).toList();
    final rows = <int>[];
    if (keyOf != null) {
      for (var i = 0; i < _dates.length && i < _types.length; i++) {
        if (!_show(i) || !types.contains(_types[i])) continue;
        if (keyOf(_dates[i]) == bucket) rows.add(i);
      }
    }
    rows.sort((a, b) => _dates[a].compareTo(_dates[b]));
    final sameDay = _selectedPeriod == '1D' || _selectedPeriod == '7D' || _selectedPeriod == '1M';
    String timeOf(DateTime d) =>
        sameDay ? DateFormat('HH:mm').format(d) : DateFormat('d MMM, HH:mm').format(d);
    const maxRows = 2;
    final i0 = _touchedBar;
    String who(int i) =>
        i < merchants.length && merchants[i].isNotEmpty && merchants[i] != 'N/A' && merchants[i] != 'NA' ? merchants[i] : _typeName(_types[i]);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
      decoration: BoxDecoration(
        color: T.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: T.separator, width: 0.6),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: T.dark ? 0.35 : 0.08), blurRadius: 10, offset: const Offset(0, 3))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Text(_formatTooltipTimestamp(bucket), style: TS.caption.copyWith(fontWeight: FontWeight.w700, color: T.label)),
          const SizedBox(width: 6),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(children: [
                for (final t in types) ...[
                  Text('${_chartSym()}${_formatYAxisValue(_displayValuesByType[t]![i0].abs(), _selectedSummaryMode == "Stock" ? 2 : 1)}',
                      style: TS.money(TS.caption).copyWith(color: _getColorForType(t), fontWeight: FontWeight.w700)),
                  const SizedBox(width: 6),
                ],
              ]),
            ),
          ),
          if (rows.isNotEmpty)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _openListFor(bucket),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Text(rows.length > maxRows ? 'All ${rows.length} ›' : 'List ›',
                    style: TS.caption.copyWith(color: T.tint, fontWeight: FontWeight.w600)),
              ),
            ),
        ]),
        for (final i in rows.take(maxRows))
          Padding(
            padding: const EdgeInsets.only(top: 2, right: 4),
            child: Row(children: [
              Text(timeOf(_dates[i]), style: TS.money(TS.caption2).copyWith(color: T.label2)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(who(i), maxLines: 1, overflow: TextOverflow.ellipsis, style: TS.caption2.copyWith(color: T.label)),
              ),
              const SizedBox(width: 4),
              Text('${_chartSym()}${_formatYAxisValue(_values[i].abs(), 2)}',
                  style: TS.money(TS.caption2).copyWith(color: _getColorForType(_types[i]), fontWeight: FontWeight.w600)),
            ]),
          ),
      ]),
    );
  }

  Widget _lineChart(double yAxisMaxValue) {
    final allDates = _displayDatesByType.values.expand((dates) => dates).toList();
    final axisStyle = TS.money(TS.caption2).copyWith(fontWeight: FontWeight.w400);
    return LayoutBuilder(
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
                            ? [VerticalLine(x: _touchX!, color: T.label3.withValues(alpha: 0.5), strokeWidth: 1.5)]
                            : [],
                      ),
                      gridData: FlGridData(
                        show: true,
                        getDrawingHorizontalLine: (value) =>
                            FlLine(color: T.separator.withValues(alpha: 0.7), strokeWidth: 0.5, dashArray: [4, 4]),
                        drawVerticalLine: false,
                      ),
                      backgroundColor: Colors.transparent,
                      borderData: FlBorderData(
                        show: true,
                        border: Border(bottom: BorderSide(color: T.separator, width: 1.0)),
                      ),
                      titlesData: FlTitlesData(
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 44,
                            getTitlesWidget: (value, meta) {
                              if (value == yAxisMaxValue || value == 0 || value == meta.min) {
                                return Container();
                              }
                              return Padding(
                                padding: const EdgeInsets.all(8.0),
                                child: Text(_formatYAxisValue(value, 0), style: axisStyle),
                              );
                            },
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            maxIncluded: _selectedPeriod != '5Y',
                            showTitles: true,
                            reservedSize: 22,
                            interval: _labelStep(allDates.isEmpty ? 1 : _displayDatesByType.values.first.length, chartWidth - 59)
                                .toDouble(),
                            getTitlesWidget: (value, meta) {
                              final index = value.toInt();
                              if (index >= 0 && index < allDates.length) {
                                final date = allDates[index];
                                final String label;
                                switch (_selectedPeriod) {
                                  case '1D':
                                    label = DateFormat('HH:mm').format(date);
                                  case '7D':
                                    label = DateFormat('EEE').format(date);
                                  case '1M':
                                    label =
                                        '${date.day}${(date.day % 100 >= 11 && date.day % 100 <= 13) ? 'th' : (date.day % 10 == 1 ? 'st' : date.day % 10 == 2 ? 'nd' : date.day % 10 == 3 ? 'rd' : 'th')}';
                                  case '1Y':
                                    label = DateFormat('MMM').format(date);
                                  case '5Y':
                                    label = DateFormat('MMM yyyy').format(date);
                                  default:
                                    return Container();
                                }
                                return Padding(padding: const EdgeInsets.only(top: 4), child: Text(label, style: axisStyle));
                              }
                              return Container();
                            },
                          ),
                        ),
                        rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      ),
                      clipData: FlClipData(left: false, top: true, right: true, bottom: true),
                      lineBarsData: _displayDatesByType.entries.where((entry) => _selectedTypes.contains(entry.key)).map((entry) {
                        String type = entry.key;
                        List<DateTime> dates = entry.value;
                        List<double> values = _displayValuesByType[type]!;
                        List<FlSpot> spots = List.generate(dates.length, (index) => FlSpot(index.toDouble(), values[index]));
                        if (spots.every((s) => s.y == 0)) {
                          spots.clear();
                        } else {
                          while (spots.length > 1 && spots.first.y == 0 && spots[1].y == 0) {
                            spots.removeAt(0);
                          }
                          while (spots.length > 1 && spots.last.y == 0 && spots[spots.length - 2].y == 0) {
                            spots.removeLast();
                          }
                        }
                        final c = _getColorForType(type);
                        return LineChartBarData(
                          spots: spots,
                          isCurved: true,
                          preventCurveOverShooting: true,
                          color: c,
                          barWidth: 2.5,
                          isStrokeCapRound: true,
                          dotData: FlDotData(
                            show: true,
                            getDotPainter: (FlSpot spot, double percent, LineChartBarData barData, int index) {
                              if (spot.y == 0) {
                                return FlDotCirclePainter(radius: 0, color: Colors.transparent, strokeWidth: 0);
                              }
                              return FlDotCirclePainter(radius: 3.5, color: c, strokeWidth: 1.5, strokeColor: T.card);
                            },
                          ),
                          belowBarData: BarAreaData(
                            show: true,
                            gradient: LinearGradient(
                              colors: [c.withValues(alpha: 0.0), c.withValues(alpha: 0.28)],
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                            ),
                          ),
                        );
                      }).toList(),
                      maxY: yAxisMaxValue,
                      lineTouchData: LineTouchData(
                        touchCallback: (FlTouchEvent event, LineTouchResponse? response) {
                          final double? x = (!event.isInterestedForInteractions ||
                                  response == null ||
                                  response.lineBarSpots == null ||
                                  response.lineBarSpots!.isEmpty)
                              ? null
                              : response.lineBarSpots![0].x;
                          if (x != _touchX) {
                            if (x != null) haptic();
                            setState(() => _touchX = x);
                          }
                        },
                        getTouchedSpotIndicator: (LineChartBarData barData, List<int> spotIndexes) {
                          return spotIndexes.map((int index) {
                            return TouchedSpotIndicatorData(
                              FlLine(color: Colors.transparent, strokeWidth: 2),
                              FlDotData(
                                show: true,
                                getDotPainter: (FlSpot spot, double percent, LineChartBarData barData, int index) {
                                  return FlDotCirclePainter(
                                      radius: 6, color: barData.color ?? T.tint, strokeWidth: 2.5, strokeColor: T.card);
                                },
                              ),
                            );
                          }).toList();
                        },
                        touchTooltipData: LineTouchTooltipData(
                          tooltipRoundedRadius: 12.0,
                          showOnTopOfTheChartBoxArea: true,
                          fitInsideHorizontally: true,
                          fitInsideVertically: true,
                          tooltipPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          getTooltipColor: (touchedSpot) => T.card,
                          tooltipBorder: BorderSide(color: T.separator, width: 1),
                          getTooltipItems: (List<LineBarSpot> touchedSpots) {
                            if (touchedSpots.isEmpty) {
                              return [];
                            }
                            final filteredTypes = _displayDatesByType.entries
                                .where((entry) => _selectedTypes.contains(entry.key))
                                .map((entry) => entry.key)
                                .toList();
                            return touchedSpots
                                .map((barSpot) {
                                  final int barIndex = barSpot.barIndex;
                                  if (barIndex < 0 || barIndex >= filteredTypes.length) {
                                    return null;
                                  }
                                  final String type = filteredTypes[barIndex];
                                  final int dataIndex = barSpot.x.toInt();
                                  if (dataIndex < 0 || dataIndex >= _displayDatesByType[type]!.length) {
                                    return null;
                                  }
                                  final DateTime timestamp = _displayDatesByType[type]![dataIndex];
                                  final double value = _displayValuesByType[type]![dataIndex];
                                  return LineTooltipItem(
                                    '${_formatTooltipTimestamp(timestamp)}: ${_selectedSummaryMode != "Stock" ? _formatYAxisValue(value, 1) : value}',
                                    TS.money(TS.subheadStrong).copyWith(color: _getColorForType(type), fontSize: 14),
                                  );
                                })
                                .whereType<LineTooltipItem>()
                                .toList();
                          },
                        ),
                      ),
                    ),
              duration: _animate ? const Duration(milliseconds: 250) : Duration.zero,
            ),
                ),
                const SizedBox(width: 15),
              ],
            ),
            ...overlayLabels,
          ],
        );
      },
    );
  }

  Widget _listView() {
    final csvRows = _prepareCsvData();
    if (csvRows.isEmpty) {
      return Center(child: Text('No transactions in this period', style: TS.subhead.copyWith(color: T.label2)));
    }
    final headers = _getOrderedColumns(csvRows.first).where((header) => header != 'rawDate').toList();
    return LayoutBuilder(builder: (context, box) => _listTable(csvRows, headers, box.maxWidth));
  }

  Widget _listTable(List<Map<String, dynamic>> csvRows, List<String> headers, double maxWidth) {
    // Time, Type and Value always fit the screen; extra columns (Merchant…) scroll in from the right.
    final core = ((maxWidth - 16) / 3).floorToDouble().clamp(90.0, 140.0);
    double widthOf(String h) => ['timestamp', 'type', 'value'].contains(h.toLowerCase()) ? core : 170;
    final headStyle = TS.caption2.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.4);
    final cellStyle = TS.money(TS.subhead);
    final rows = csvRows.where((row) => _selectedTypes.contains(row['Type'])).toList();
    return Scrollbar(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 6, left: 8, right: 8),
              padding: const EdgeInsets.symmetric(vertical: 10.0, horizontal: 0),
              decoration: BoxDecoration(color: T.card2, borderRadius: BorderRadius.circular(R.group)),
              child: Row(
                children: headers
                    .map((header) => Container(
                          width: widthOf(header),
                          padding: const EdgeInsets.symmetric(horizontal: 8.0),
                          child: Text((header == 'Timestamp' ? 'Time' : header).toUpperCase(), style: headStyle, textAlign: TextAlign.center),
                        ))
                    .toList(),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.vertical,
                physics: const BouncingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var r = 0; r < rows.length; r++)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 8),
                        padding: const EdgeInsets.symmetric(vertical: 10.0),
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: T.separator.withValues(alpha: 0.6), width: 0.5)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: headers.map((header) {
                            final row = rows[r];
                            if (header == "Timestamp") {
                              final linked = _selectedPeriod != '1D';
                              return InkWell(
                                onTap: () => _handleTimestampTap(row['rawDate']),
                                child: Container(
                                  width: widthOf(header),
                                  padding: const EdgeInsets.symmetric(horizontal: 8.0),
                                  child: Text(
                                    row[header].toString(),
                                    style: cellStyle.copyWith(
                                      color: linked ? T.tint : T.label2,
                                      fontWeight: linked ? FontWeight.w600 : FontWeight.w400,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              );
                            } else if (header == "Category") {
                              final parts = row[header].toString().split(',\n');
                              final merchantParts = row['Merchant'].toString().split(',\n');
                              final linked = _selectedPeriod == '1D';
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (int i = 0; i < parts.length; i++)
                                    InkWell(
                                      onTap: () {
                                        _handleCategoryTap(merchantParts[i < merchantParts.length ? i : merchantParts.length - 1].trim());
                                      },
                                      child: Container(
                                        width: widthOf(header),
                                        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 1),
                                        child: Text(
                                          parts[i].trim() + (i != parts.length - 1 ? ',' : ''),
                                          style: cellStyle.copyWith(
                                            color: linked ? T.tint : T.label2,
                                            fontWeight: linked ? FontWeight.w600 : FontWeight.w400,
                                          ),
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            } else {
                              final isValue = header == 'Value';
                              return Container(
                                width: widthOf(header),
                                padding: const EdgeInsets.symmetric(horizontal: 8.0),
                                child: Text(
                                  row[header].toString(),
                                  style: cellStyle.copyWith(
                                    color: isValue ? _getColorForType(row['Type'].toString()) : T.label,
                                    fontWeight: isValue ? FontWeight.w600 : FontWeight.w400,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              );
                            }
                          }).toList(),
                        ),
                      ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Reads each row's source currency and category, then applies the currency and
  /// category filters: hidden rows get no value, and with one currency picked the
  /// values are that currency's own amounts (not converted).
  void _applyFilters() {
    final n = _values.length;
    final app = appCurrencyCode();
    final stock = _selectedSummaryMode == "Stock";
    final curCol = (widget.data['Currency'] ?? const []).map((e) => '${e ?? ''}'.trim()).toList();
    final origCol = (widget.data['Original Amount'] ?? const []).map((e) => '${e ?? ''}').toList();
    final catCol = (_lastData['Category'] ?? const []).map((e) => '$e').toList();
    final found = <String>{};
    var anyConverted = false;
    _inCurrency = List.filled(n, true);
    _visible = List.filled(n, true);
    _rowCategory = List.filled(n, 'Uncategorised');
    for (var i = 0; i < n; i++) {
      var src = i < curCol.length ? _code(curCol[i], app) : app;
      double? own = _values[i]; // amount in the source currency
      double? converted = _values[i]; // amount in the app currency (null: no rate)
      final orig = i < origCol.length ? origCol[i].trim() : '';
      if (orig.isNotEmpty && orig != 'N/A') {
        final (code, v) = _splitOriginal(orig);
        if (code != null) src = code; // older imports kept the source only here
        own = v ?? own;
      } else if (src != app) {
        // Not converted when imported (no internet then): use the last known rate if there is one.
        final r = Rates.cached(src, app);
        converted = r == null ? null : _values[i] * r;
      }
      found.add(src);
      if (converted != null) anyConverted = true;
      var cat = i < catCol.length ? catCol[i] : 'N/A';
      if (cat == 'N/A' || cat == 'NA' || cat == 'null' || cat.isEmpty) cat = 'Uncategorised';
      _rowCategory[i] = cat;
      if (stock) continue;
      final f = _currencyFilter;
      _inCurrency[i] = f == null ? converted != null : src == f;
      _values[i] = (f == null ? converted : own) ?? 0;
      _visible[i] = _inCurrency[i] && (_categoryFilter == null || cat == _categoryFilter);
      if (!_visible[i]) _values[i] = 0;
    }
    _currencies = [
      if (found.contains(app)) app,
      ...(found.where((c) => c != app).toList()..sort()),
    ];
    if (_currencyFilter != null && !_currencies.contains(_currencyFilter)) {
      _currencyFilter = null;
      _values = List<double>.from(widget.data['values'] as List);
      _applyFilters();
      return;
    }
    // Nothing could be converted (no rates yet): show the chart in its own currency
    // instead of an empty chart.
    if (!stock && _currencyFilter == null && !anyConverted && n > 0 && found.isNotEmpty) {
      final counts = <String, int>{};
      for (var i = 0; i < n && i < curCol.length; i++) {
        final c = _code(curCol[i], app);
        counts[c] = (counts[c] ?? 0) + 1;
      }
      if (counts.isNotEmpty) {
        _currencyFilter = (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
        _values = List<double>.from(widget.data['values'] as List);
        _applyFilters();
        return;
      }
    }
    final shownCode = _currencyFilter ?? (stock && found.length == 1 ? found.first : null);
    final c = currencyByCode(shownCode);
    _chartSymbol = shownCode == null || c == null || c.symbols.isEmpty ? '' : c.symbols.first;
  }

  /// A currency cell ("INR", "inr", "₹", "Rs.") → ISO code; empty or unknown → [app].
  static String _code(String cell, String app) {
    final c = cell.trim();
    if (c.isEmpty || c == 'N/A' || c == 'NA') return app;
    if (currencyByCode(c.toUpperCase()) != null) return c.toUpperCase();
    return currencyInText(c, app) ?? app;
  }

  /// Shows only one currency's transactions (in that currency), or all of them converted.
  Future<void> _pickCurrencyFilter() async {
    final app = appCurrencyCode();
    final v = await showIosActionSheet<String>(context,
        title: 'Show transactions in',
        message: 'Currencies found in this chart\'s SMS or file.',
        actions: [
          SheetAction('All, converted to $app', '*', icon: CupertinoIcons.globe),
          for (final c in _currencies)
            SheetAction('Only $c${c == app ? ' (app currency)' : ''}', c, icon: CupertinoIcons.money_dollar_circle),
        ]);
    if (v == null || !mounted) return;
    haptic();
    setState(() {
      _currencyFilter = v == '*' ? null : v;
      _updateDisplayData();
    });
  }

  void _setCategoryFilter(String? c) {
    haptic();
    _remember();
    setState(() {
      _categoryFilter = _categoryFilter == c ? null : c;
      _pieTouched = -1;
      _updateDisplayData();
    });
  }

  /// Categories of the shown period (selected tiles, picked currency) as tiles to filter by.
  Widget _categoryTiles() {
    final keyOf = _pieKey;
    if (keyOf == null || _selectedSummaryMode == "Stock") return const SizedBox.shrink();
    final sums = <String, double>{};
    for (var i = 0; i < _dates.length && i < _rowCategory.length; i++) {
      if (i < _inCurrency.length && !_inCurrency[i]) continue;
      if (!_selectedTypes.contains(_types[i])) continue;
      if (!_pieBuckets.contains(keyOf(_dates[i]))) continue;
      sums[_rowCategory[i]] = (sums[_rowCategory[i]] ?? 0) + _ownValue(i).abs();
    }
    if (_categoryFilter != null) sums.putIfAbsent(_categoryFilter!, () => 0);
    if (sums.isEmpty) return const SizedBox.shrink();
    final list = sums.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    Widget tile(String label, String? value, Color c, bool on, VoidCallback tap) => Pressable(
          onTap: tap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: on ? c.withValues(alpha: T.dark ? 0.22 : 0.14) : T.card2,
              borderRadius: BorderRadius.circular(R.pill),
              border: Border.all(color: on ? c : T.separator.withValues(alpha: 0.5), width: on ? 1.2 : 0.6),
              boxShadow: T.dark ? null : [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 6, offset: const Offset(0, 2))],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text(label, style: TS.footnote.copyWith(color: on ? T.label : T.label2, fontWeight: on ? FontWeight.w600 : FontWeight.w500)),
              if (value != null) ...[
                const SizedBox(width: 6),
                Text(value, style: TS.money(TS.footnote).copyWith(color: T.label, fontWeight: FontWeight.w600)),
              ],
            ]),
          ),
        );
    Color colorOf(String k) => k == 'Uncategorised' ? T.gray : T.forCategory(k);
    // Centred when they fit; scrolls when there are more than the screen holds.
    return SizedBox(
      height: 34,
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 3, 16, 3),
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: (box.maxWidth - 32).clamp(0.0, double.infinity)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
          tile('All', null, T.tint, _categoryFilter == null, () => _setCategoryFilter(null)),
          for (final e in list) ...[
            const SizedBox(width: 8),
            tile(e.key, '${_chartSym()}${_formatYAxisValue(e.value, 1)}', colorOf(e.key), _categoryFilter == e.key,
                () => _setCategoryFilter(e.key)),
          ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A row's value as counted in the current currency view, ignoring the category filter.
  double _ownValue(int i) {
    if (_categoryFilter == null || i >= _visible.length || _visible[i]) return _values[i];
    // Hidden only by the category filter: work its value out again.
    final raw = (widget.data['values'] ?? const [])[i];
    final v = raw is num ? raw.toDouble() : 0.0;
    if (_currencyFilter == null) return v;
    final orig = '${(widget.data['Original Amount'] ?? const []).elementAtOrNull(i) ?? ''}'.trim();
    if (orig.isNotEmpty && orig != 'N/A') return _splitOriginal(orig).$2 ?? v;
    return v;
  }

  String _typeName(String type) =>
      type.toLowerCase() == "debit" ? "Outflow" : (type.toLowerCase() == "credit" ? "Income" : type);

  /// Pie of the shown period (1D/7D/1M/1Y/5Y and ‹ › navigation), split by category,
  /// for the tiles selected above (Income, Outflow…). Same totals as the tiles.
  Widget _pieView() {
    final keyOf = _pieKey;
    final cats = (_lastData['Category'] ?? const []).map((c) => '$c').toList();
    final selected = _types.toSet().where(_selectedTypes.contains).toList();
    if (keyOf == null || _dates.isEmpty) {
      return Center(child: Text('Nothing to show', style: TS.subhead.copyWith(color: T.label2)));
    }
    if (selected.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(Gap.xl),
          child: Text('Select Income, Outflow or another tile above to see it by category.',
              style: TS.subhead.copyWith(color: T.label2), textAlign: TextAlign.center),
        ),
      );
    }
    final multi = selected.length > 1;
    // With a category picked below, the pie splits it by merchant instead.
    final byMerchant = _categoryFilter != null;
    final merchants = (_lastData['Merchant'] ?? const []).map((m) => '${m ?? ''}'.trim()).toList();
    final sums = <String, double>{};
    final colorKey = <String, String>{};
    for (var i = 0; i < _dates.length && i < _values.length && i < _types.length; i++) {
      if (!_show(i)) continue;
      if (!_selectedTypes.contains(_types[i])) continue;
      if (!_pieBuckets.contains(keyOf(_dates[i]))) continue;
      var cat = i < cats.length ? cats[i] : 'N/A';
      if (cat == 'N/A' || cat == 'NA' || cat == 'null' || cat.isEmpty) cat = 'Uncategorised';
      if (byMerchant) {
        var m = i < merchants.length ? merchants[i] : '';
        if (m.isEmpty || m == 'N/A' || m == 'NA') m = 'Unknown';
        cat = m;
      }
      final key = multi ? '$cat · ${_typeName(_types[i])}' : cat;
      colorKey[key] = cat;
      sums[key] = (sums[key] ?? 0) + _values[i];
    }
    sums.removeWhere((k, v) => v.abs() < 0.005);
    if (sums.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(Gap.xl),
          child: Text('No ${selected.map(_typeName).join(' or ').toLowerCase()} in this period',
              style: TS.subhead.copyWith(color: T.label2), textAlign: TextAlign.center),
        ),
      );
    }
    var entries = sums.entries.map((e) => MapEntry(e.key, e.value.abs())).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (entries.length > 8) {
      final rest = entries.sublist(7).fold(0.0, (a, e) => a + e.value);
      entries = [...entries.take(7), MapEntry('Other', rest)];
      colorKey['Other'] = 'Other';
    }
    final total = entries.fold(0.0, (a, e) => a + e.value);
    const palette = [
      Color(0xFF0A84FF), Color(0xFFFF9F0A), Color(0xFF30D158), Color(0xFFBF5AF2),
      Color(0xFFFF375F), Color(0xFF64D2FF), Color(0xFFFFD60A), Color(0xFFAC8E68),
    ];
    Color colorOf(String k) {
      final c = colorKey[k] ?? k;
      if (c == 'Uncategorised' || c == 'Other' || c == 'Unknown') return T.gray;
      if (byMerchant) return palette[entries.indexWhere((e) => e.key == k).clamp(0, palette.length - 1)];
      return T.forCategory(c);
    }
    final sym = _chartSym();
    final centreLabel = byMerchant ? _categoryFilter! : selected.map(_typeName).join(' + ');
    if (_pieTouched >= entries.length) _pieTouched = -1;

    return LayoutBuilder(builder: (context, box) {
      final pieSize = (box.maxHeight * 0.52).clamp(120.0, 240.0);
      final radius = pieSize / 2;
      return Column(children: [
        SizedBox(
          height: pieSize + Gap.m,
          child: Stack(alignment: Alignment.center, children: [
            PieChart(
              PieChartData(
                sectionsSpace: 2,
                centerSpaceRadius: radius * 0.58,
                startDegreeOffset: -90,
                pieTouchData: PieTouchData(
                  touchCallback: (event, resp) {
                    final i = (!event.isInterestedForInteractions || resp?.touchedSection == null)
                        ? -1
                        : resp!.touchedSection!.touchedSectionIndex;
                    if (i != _pieTouched) {
                      if (i >= 0) haptic();
                      setState(() => _pieTouched = i);
                    }
                  },
                ),
                sections: [
                  for (var i = 0; i < entries.length; i++)
                    PieChartSectionData(
                      value: entries[i].value,
                      color: colorOf(entries[i].key),
                      radius: radius * (i == _pieTouched ? 0.48 : 0.40),
                      showTitle: false,
                    ),
                ],
              ),
              duration: _animate ? const Duration(milliseconds: 250) : Duration.zero,
            ),
            Column(mainAxisSize: MainAxisSize.min, children: [
              Text(
                _pieTouched >= 0 && _pieTouched < entries.length ? entries[_pieTouched].key : centreLabel,
                style: TS.caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$sym${_formatYAxisValue(_pieTouched >= 0 && _pieTouched < entries.length ? entries[_pieTouched].value : total, 1)}',
                  style: TS.money(TS.title3).copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ]),
          ]),
        ),
        Expanded(
          child: ListView.builder(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.s),
            itemCount: entries.length,
            itemBuilder: (c, i) {
              final e = entries[i];
              final pct = total <= 0 ? 0 : (e.value / total * 100).round();
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _pieTouched = _pieTouched == i ? -1 : i),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 7, horizontal: Gap.s),
                  decoration: BoxDecoration(
                    color: i == _pieTouched ? T.fill : Colors.transparent,
                    borderRadius: BorderRadius.circular(R.small),
                  ),
                  child: Row(children: [
                    Container(width: 10, height: 10, decoration: BoxDecoration(color: colorOf(e.key), shape: BoxShape.circle)),
                    const SizedBox(width: Gap.s),
                    Expanded(child: Text(e.key, style: TS.subhead, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    Text('$pct%', style: TS.money(TS.footnote)),
                    const SizedBox(width: Gap.m),
                    Text('$sym${_formatYAxisValue(e.value, 1)}', style: TS.money(TS.subheadStrong)),
                  ]),
                ),
              );
            },
          ),
        ),
      ]);
    });
  }

  Widget _summaryStrip() {
    final typeEntries = _displayValuesByType.entries.toList();
    // Up to two tiles share the width, centred (nothing to scroll); three or more scroll.
    return SizedBox(
      height: 116,
      child: LayoutBuilder(builder: (context, box) {
        const pad = 16.0, gap = 12.0;
        final n = typeEntries.length;
        final fits = n <= 2;
        final width = fits && n > 0 ? ((box.maxWidth - pad * 2 - gap * (n - 1)) / n).clamp(100.0, 220.0) : 172.0;
        Widget tileAt(int colIndex) {
          final entry = typeEntries[colIndex];
          String type = entry.key;
          List<double> values = entry.value;

          double sum = values.fold(0.0, (total, value) => total + value);
          double max = values.isEmpty ? 0 : values.reduce((a, b) => a > b ? a : b);
          double avg = values.isNotEmpty ? sum / values.length : 0.0;

          double opening = 0;
          double closing = 0;
          for (var v in values) {
            if (v != 0) {
              opening = v;
              break;
            }
          }
          for (var i = values.length - 1; i >= 0; i--) {
            if (values[i] != 0) {
              closing = values[i];
              break;
            }
          }
          double change = closing - opening;
          double percentChange = opening != 0 ? double.parse(((change / opening) * 100).toStringAsFixed(1)) : 100;
          List<double> nonZeroValues = values.where((v) => v != 0).toList();
          double low = nonZeroValues.isNotEmpty ? nonZeroValues.reduce((a, b) => a < b ? a : b) : 0;

          final stock = _selectedSummaryMode == "Stock";
          final selected = _selectedTypes.contains(type);
          final c = _getColorForType(type);
          final name = type.toLowerCase() == "debit" ? "Outflow" : (type.toLowerCase() == "credit" ? "Income" : type);

          // What one bar is, for the small stats ("Top day", "Avg month"…).
          final unit = switch (_selectedPeriod) {
            '1D' => 'hour',
            '1Y' || '5Y' => 'month',
            'MAX' => switch (_maxType) { 'hourly' => 'hour', 'daily' => 'day', 'monthly' => 'month', _ => 'year' },
            _ => 'day',
          };
          Widget stat(String label, String value) => Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TS.caption2.copyWith(color: T.label2)),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(value, style: TS.money(TS.footnote).copyWith(color: T.label, fontWeight: FontWeight.w600)),
                  ),
                ]),
              );
          final up = change >= 0;
          final changeColor = up ? T.green : T.red;

          return Pressable(
            onTap: () {
              setState(() {
                if (_pieShown) {
                  // Pie: one tile at a time; tapping another switches to it.
                  _selectedTypes = {type};
                  _pieTouched = -1;
                } else if (_selectedTypes.contains(type)) {
                  _selectedTypes.remove(type);
                } else {
                  _selectedTypes.add(type);
                }
              });
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: width,
              padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
              decoration: BoxDecoration(
                color: selected ? c.withValues(alpha: T.dark ? 0.16 : 0.10) : T.card2,
                borderRadius: BorderRadius.circular(R.group),
                border: Border.all(color: selected ? c.withValues(alpha: 0.7) : Colors.transparent, width: 1.2),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: selected ? c : T.label3, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TS.subheadStrong.copyWith(fontSize: 14, color: selected ? c : T.label2)),
                    ),
                    if (stock && opening != 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: changeColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(R.pill),
                        ),
                        child: Text('${up ? '▲' : '▼'} ${percentChange.abs().toStringAsFixed(1)}%',
                            style: TS.money(TS.caption2).copyWith(color: changeColor, fontWeight: FontWeight.w700)),
                      ),
                  ]),
                  const Spacer(),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      stock ? '${_chartSym()}${_formatYAxisValue(closing, 2)}' : '${_chartSym()}${_formatYAxisValue(sum, 1)}',
                      style: TS.money(TS.title3).copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(children: [
                    if (stock) ...[
                      stat('High', _formatYAxisValue(max, 2)),
                      const SizedBox(width: 8),
                      stat('Low', _formatYAxisValue(low, 2)),
                    ] else ...[
                      stat('Top $unit', '${_chartSym()}${_formatYAxisValue(max, 1)}'),
                      const SizedBox(width: 8),
                      stat('Avg $unit', '${_chartSym()}${_formatYAxisValue(avg, 1)}'),
                    ],
                  ]),
                ],
              ),
            ),
          );
        }

        if (fits) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(pad, 2, pad, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < n; i++) ...[
                  if (i > 0) const SizedBox(width: gap),
                  tileAt(i),
                ],
              ],
            ),
          );
        }
        return ListView.separated(
          controller: _scrollController,
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(pad, 2, pad, 8),
          itemCount: n,
          separatorBuilder: (_, __) => const SizedBox(width: gap),
          itemBuilder: (context, i) => tileAt(i),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    if ((_dates.isEmpty || _values.isEmpty || _types.isEmpty) && _customCount == 0) {
      return Center(
        child: EmptyState(
          icon: CupertinoIcons.chart_bar_alt_fill,
          title: 'Nothing to show',
          message: 'Import transactions or add a custom one to start this chart.',
        ),
      );
    }
    if (_dates.isEmpty) {
      return Center(child: Text("Nothing to show", style: TS.subhead.copyWith(color: T.label2)));
    }
    final filteredValues = _displayValuesByType.entries
        .where((entry) => _selectedTypes.contains(entry.key))
        .map((entry) => entry.value)
        .expand((values) => values)
        .toList();
    double maxY = filteredValues.isNotEmpty ? filteredValues.reduce((a, b) => a > b ? a : b) : 0.0;
    double margin = maxY * 0.5;
    double yAxisMaxValue = maxY + margin;
    final chartTitle = _chartTitle();
    final canBack = _currentIndex > 0;
    final canNext = _currentIndex < _dates.length - 1;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _closeCardIfOutside,
      child: Stack(
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(Gap.page, Gap.s, Gap.page, Gap.m),
          decoration: BoxDecoration(
            color: T.card,
            borderRadius: BorderRadius.circular(R.card),
            boxShadow: T.dark ? null : [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 16, offset: const Offset(0, 4))],
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 8, 6),
                child: Row(children: [
                  // Back to where you were (period, place, view): e.g. after "List ›" on a bar.
                  AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    child: _history.isEmpty
                        ? const SizedBox(width: 0)
                        : Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: NavIconButton(icon: CupertinoIcons.chevron_left_circle, tooltip: 'Back', onPressed: _goBack),
                          ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      key: TourKeys.chartTitle,
                      behavior: HitTestBehavior.opaque,
                      onTap: _handleOpenDatePicker,
                      child: Row(children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(chartTitle, maxLines: 1, style: TS.title3),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(CupertinoIcons.chevron_down, size: 14, color: T.tint),
                      ]),
                    ),
                  ),
                  if (_selectedSummaryMode != "Stock" &&
                      (_currencies.length > 1 || (_currencies.length == 1 && _currencies.first != appCurrencyCode())))
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Pressable(
                        key: TourKeys.currency,
                        onTap: _pickCurrencyFilter,
                        child: Container(
                          width: 30,
                          height: 30,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _currencyFilter != null ? T.tint.withValues(alpha: 0.16) : T.fill,
                            shape: BoxShape.circle,
                          ),
                          child: _currencyFilter == null
                              ? Icon(CupertinoIcons.globe, size: 17, color: T.label2)
                              : FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Padding(
                                    padding: const EdgeInsets.all(5),
                                    child: Text(_chartSym(),
                                        style: TS.footnote.copyWith(color: T.tint, fontWeight: FontWeight.w700)),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  tourTarget(TourKeys.chartMenu,
                      NavIconButton(icon: CupertinoIcons.ellipsis_circle, tooltip: 'Edit chart', onPressed: _openEditMenu)),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: SizedBox(
                  key: TourKeys.periods,
                  width: double.infinity,
                  child: Segmented<String>(
                    value: _selectedPeriod,
                    children: {
                      for (final p in const ['1D', '7D', '1M', '1Y', '5Y']) p: Text(p),
                      'MAX': const Text('M'), // everything
                    },
                    onChanged: _handlePeriodButtonPressed,
                  ),
                ),
              ),
              Expanded(
                child: tourTarget(TourKeys.chart, AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: KeyedSubtree(
                    key: ValueKey(_selectedChartView),
                    child: _selectedChartView == 'Line' || (_selectedChartView == 'Pie' && _selectedSummaryMode == "Stock")
                        ? Padding(
                            padding: const EdgeInsets.only(top: 2, right: 4),
                            child: _barChart())
                        : _selectedChartView == 'Pie'
                            ? _pieView()
                            : _listView(),
                  ),
                )),
              ),
              tourTarget(TourKeys.categories, _categoryTiles()),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                child: Row(
                  children: [
                    NavIconButton(icon: CupertinoIcons.chevron_left_circle_fill, tooltip: 'Previous', onPressed: canBack ? () => _navigate(-1) : null),
                    const Spacer(),
                    SizedBox(
                      key: TourKeys.views,
                      width: _selectedSummaryMode == "Stock" ? 120 : 168,
                      child: PillSegmented<String>(
                        value: _selectedSummaryMode == "Stock" && _selectedChartView == 'Pie' ? 'Line' : _selectedChartView,
                        children: {
                          'Line': Icon(_selectedSummaryMode == "Stock" ? CupertinoIcons.graph_square : CupertinoIcons.chart_bar, size: 18),
                          if (_selectedSummaryMode != "Stock") 'Pie': const Icon(CupertinoIcons.chart_pie, size: 18),
                          'List': const Icon(CupertinoIcons.list_bullet, size: 18),
                        },
                        onChanged: _handleChartViewChange,
                      ),
                    ),
                    const Spacer(),
                    NavIconButton(icon: CupertinoIcons.chevron_right_circle_fill, tooltip: 'Next', onPressed: canNext ? () => _navigate(1) : null),
                  ],
                ),
              ),
              tourTarget(TourKeys.tiles, _summaryStrip()),
            ],
          ),
        ),
        if (_isLoading)
          Positioned.fill(child: Center(child: CupertinoActivityIndicator(radius: 14, color: T.label2))),
      ],
    ));
  }
}

// ============================================================================
// Screens opened from the chart's ⋯ menu
// ============================================================================

String _cellText(Map<String, dynamic> t, String col) {
  var label = t[col]?.toString() ?? '';
  if (col == "Value" && label.isNotEmpty) label = "${getPrimaryCurrencySymbol()}$label";
  if (col == "Timestamp") label = label.replaceAll(",", "");
  return label;
}

class CustomTransactionsScreen extends StatefulWidget {
  final String chartName;
  final List<String> existingColumns;
  const CustomTransactionsScreen({super.key, required this.chartName, required this.existingColumns});

  @override
  State<CustomTransactionsScreen> createState() => _CustomTransactionsScreenState();
}

class _CustomTransactionsScreenState extends State<CustomTransactionsScreen> {
  List<Map<String, dynamic>> customTransactions = [];

  @override
  void initState() {
    super.initState();
    customTransactions = CustomTransactionStorage.load(widget.chartName);
  }

  Future<void> _save() => CustomTransactionStorage.save(widget.chartName, customTransactions);

  Future<void> _handleDeleteTransaction(Map<String, dynamic> txn) async {
    final ok = await showIosConfirm(context,
        title: "Delete transaction?", message: "This custom transaction will be removed from the chart.", confirm: "Delete", destructive: true);
    if (!ok) return;
    setState(() => customTransactions.remove(txn));
    await _save();
  }

  Future<void> _handleDeleteAllTransactions() async {
    final ok = await showIosConfirm(context,
        title: "Delete all?", message: "Are you sure you want to delete all custom transactions?", confirm: "Delete All", destructive: true);
    if (!ok) return;
    setState(() => customTransactions.clear());
    await _save();
  }

  Future<void> _handleAddTransaction() async {
    final newTransaction = await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => AddCustomTransactionScreen(existingColumns: widget.existingColumns)),
    );
    if (newTransaction != null) {
      setState(() => customTransactions.add(newTransaction));
      await _save();
    }
  }

  @override
  Widget build(BuildContext context) {
    final sorted = List<Map<String, dynamic>>.from(customTransactions)
      ..sort((a, b) {
        final aTime = a['rawDate'] is DateTime ? a['rawDate'] as DateTime : DateTime.fromMillisecondsSinceEpoch(0);
        final bTime = b['rawDate'] is DateTime ? b['rawDate'] as DateTime : DateTime.fromMillisecondsSinceEpoch(0);
        return bTime.compareTo(aTime); // Newest first
      });
    final extraCols = widget.existingColumns.where((c) => !['Timestamp', 'Type', 'Value'].contains(c)).toList();

    return BackScope(
      onBack: () async {
        await _save();
        return true;
      },
      child: LargeTitlePage(
        title: "Custom Transactions",
        actions: [
          if (customTransactions.isNotEmpty)
            TextButton(onPressed: _handleDeleteAllTransactions, child: Text('Delete All', style: TS.body.copyWith(color: T.red))),
        ],
        bottomBar: BottomActionBar(children: [
          PrimaryButton('Add Transaction', icon: CupertinoIcons.plus, onPressed: _handleAddTransaction),
        ]),
        slivers: [
          if (sorted.isEmpty)
            const SliverToBoxAdapter(
              child: EmptyState(
                icon: CupertinoIcons.square_stack_3d_up,
                title: 'No custom transactions',
                message: 'Add cash payments, missing entries or anything else to this chart.',
              ),
            )
          else
            SliverToBoxAdapter(
              child: Section(
                footer: 'Swipe left to delete.',
                dividerIndent: 60,
                children: [
                  for (final t in sorted)
                    Dismissible(
                      key: ObjectKey(t),
                      direction: DismissDirection.endToStart,
                      confirmDismiss: (_) async {
                        await _handleDeleteTransaction(t);
                        return false;
                      },
                      background: Container(
                        color: T.red,
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 20),
                        child: const Icon(CupertinoIcons.delete, color: Colors.white),
                      ),
                      child: Tile(
                        leading: IconBadge(
                          '${t['Type']}'.toLowerCase() == 'credit' ? CupertinoIcons.arrow_down_left : CupertinoIcons.arrow_up_right,
                          T.forType('${t['Type'] ?? ''}'),
                        ),
                        title: [
                          if ((t['Merchant'] ?? '').toString().isNotEmpty && t['Merchant'] != 'N/A') '${t['Merchant']}' else '${t['Type'] ?? ''}',
                        ].first,
                        subtitle: [
                          _cellText(t, 'Timestamp'),
                          '${t['Type'] ?? ''}',
                          for (final c in extraCols)
                            if ((t[c] ?? '').toString().isNotEmpty && t[c].toString() != 'N/A' && c != 'Merchant') '$c: ${t[c]}',
                        ].where((s) => s.isNotEmpty).join(' · '),
                        subtitleLines: 3,
                        value: _cellText(t, 'Value'),
                        trailing: GestureDetector(
                          onTap: () => _handleDeleteTransaction(t),
                          child: Icon(CupertinoIcons.minus_circle_fill, color: T.red, size: 22),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class AddCustomTransactionScreen extends StatefulWidget {
  final List<String> existingColumns;
  const AddCustomTransactionScreen({super.key, required this.existingColumns});
  @override
  State<AddCustomTransactionScreen> createState() => _AddCustomTransactionScreenState();
}

class _AddCustomTransactionScreenState extends State<AddCustomTransactionScreen> {
  late Map<String, TextEditingController> controllers;
  final Map<String, FocusNode> focusNodes = {};
  DateTime? _when;

  @override
  void initState() {
    super.initState();
    controllers = {};
    for (var col in widget.existingColumns) {
      controllers[col] = TextEditingController();
      focusNodes[col] = FocusNode();
    }
    if (controllers.containsKey("Type")) controllers["Type"]!.text = "Debit";
  }

  @override
  void dispose() {
    focusNodes.forEach((key, node) => node.dispose());
    controllers.forEach((key, controller) => controller.dispose());
    super.dispose();
  }

  Future<void> _handleTimestampFieldTap(String col) async {
    FocusScope.of(context).unfocus();
    DateTime? selected = await DateTimeHelper.selectDateTime(context, initial: _when ?? DateTime.now());
    if (selected != null) {
      setState(() {
        _when = selected;
        controllers[col]!.text = selected.toIso8601String();
      });
    }
  }

  void _handleSubmit() {
    final problems = <String>[];
    for (var col in widget.existingColumns) {
      final v = controllers[col]!.text.trim();
      if (col == "Timestamp" && DateTime.tryParse(v) == null) problems.add("Choose the date and time.");
      if (col == "Value" && double.tryParse(v.replaceAll(',', '.')) == null) problems.add("Enter the amount as a number.");
      if (col == "Type" && v.isEmpty) problems.add("Choose or enter a type.");
    }
    if (problems.isNotEmpty) {
      showIosAlert(context, title: "Almost there", message: problems.join("\n"));
      return;
    }
    Map<String, dynamic> newTransaction = {};
    for (var col in widget.existingColumns) {
      if (col == "Timestamp") {
        DateTime parsedTimestamp = DateTime.parse(controllers[col]!.text);
        newTransaction[col] = DateFormat('d MMM yyyy, HH:mm').format(parsedTimestamp);
        newTransaction['rawDate'] = parsedTimestamp;
      } else if (col == "Value") {
        newTransaction[col] = double.parse(controllers[col]!.text.trim().replaceAll(',', '.'));
      } else {
        newTransaction[col] = controllers[col]!.text;
      }
    }
    newTransaction['Source'] = 'custom';
    Navigator.pop(context, newTransaction);
  }

  Widget _row(String label, Widget field) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.l, vertical: 6),
          child: Row(children: [
            SizedBox(width: 108, child: Text(label, style: TS.body)),
            Expanded(child: field),
          ]),
        ),
      );

  Widget _text(String col, {String? hint, TextInputType? kb, bool money = false}) {
    final index = widget.existingColumns.indexOf(col);
    return CupertinoTextField(
      controller: controllers[col],
      focusNode: focusNodes[col],
      keyboardType: kb,
      textAlign: TextAlign.end,
      placeholder: hint ?? col,
      style: money ? TS.money(TS.body) : TS.body,
      placeholderStyle: TS.body.copyWith(color: T.label3),
      decoration: const BoxDecoration(),
      padding: const EdgeInsets.symmetric(vertical: 8),
      textInputAction: index < widget.existingColumns.length - 1 ? TextInputAction.next : TextInputAction.done,
      onSubmitted: (_) {
        if (index < widget.existingColumns.length - 1) {
          focusNodes[widget.existingColumns[index + 1]]?.requestFocus();
        } else {
          FocusScope.of(context).unfocus();
        }
      },
    );
  }

  Widget _field(String col) {
    if (col == "Timestamp") {
      return InkWell(
        onTap: () => _handleTimestampFieldTap(col),
        child: _row(
          "Date",
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: T.fill, borderRadius: BorderRadius.circular(R.small)),
              child: Text(
                _when == null ? "Choose" : DateFormat('d MMM yyyy  HH:mm').format(_when!),
                style: TS.body.copyWith(color: _when == null ? T.tint : T.label),
              ),
            ),
          ),
        ),
      );
    }
    if (col == "Type") {
      final v = controllers[col]!.text;
      final preset = v == "Debit" || v == "Credit";
      return Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.l, Gap.s),
          child: SizedBox(
            width: double.infinity,
            child: Segmented<String>(
              value: preset ? v : "Other",
              children: const {"Debit": Text("Money out"), "Credit": Text("Money in"), "Other": Text("Other")},
              onChanged: (k) => setState(() => controllers[col]!.text = k == "Other" ? "" : k),
            ),
          ),
        ),
        if (!preset) _row("Type", _text(col, hint: "e.g. a stock name")),
      ]);
    }
    if (col == "Value") {
      return _row("Amount", _text(col, hint: "0.00", kb: const TextInputType.numberWithOptions(decimal: true), money: true));
    }
    if (col == "Acc Type") return _row(col, _text(col, hint: "ACCOUNT / CARD"));
    return _row(col, _text(col, hint: "Optional"));
  }

  @override
  Widget build(BuildContext context) {
    return BackScope(
      child: IosPage(
        title: "New Transaction",
        actions: [
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: Gap.s),
            onPressed: _handleSubmit,
            child: Text("Save", style: TS.headline.copyWith(color: T.tint)),
          ),
        ],
        body: ListView(
          physics: const BouncingScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.only(top: Gap.l, bottom: Gap.xl),
          children: [
            Section(
              footer: "Amounts are in ${getPrimaryCurrencySymbol()}. Extra columns are optional.",
              children: [for (final col in widget.existingColumns) _field(col)],
            ),
          ],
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

    return LargeTitlePage(
      title: "Recurring",
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
            child: Text('Same amount, same merchant, 3 or more times.', style: TS.subhead.copyWith(color: T.label2)),
          ),
        ),
        SliverToBoxAdapter(
          child: Section(
            dividerIndent: 60,
            children: [
              for (final t in sortedByValueRecurringTxns)
                Tile(
                  leading: IconBadge(CupertinoIcons.repeat, T.forType('${t['Type']}')),
                  title: '${t['Merchant'] ?? ''}'.isEmpty ? '${t['Type']}' : '${t['Merchant']}',
                  subtitle: '${t['Recurring']} · ${t['Type']}',
                  value: '${getPrimaryCurrencySymbol()}${t['Value']}',
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class SetMerchantCategoryScreen extends StatefulWidget {
  final String merchantName;
  const SetMerchantCategoryScreen({super.key, required this.merchantName});

  @override
  State<SetMerchantCategoryScreen> createState() => _SetMerchantCategoryScreenState();
}

class _SetMerchantCategoryScreenState extends State<SetMerchantCategoryScreen> {
  Map<String, String> customMerchantCategories = {};
  String selectedMerchantCategory = "";

  List<String> categories = allCategories + CustomCategoryStorage.load();

  @override
  void initState() {
    super.initState();
    customMerchantCategories = CustomMerchantCategoryStorage.load();
    if (!customMerchantCategories.containsKey(widget.merchantName.trim())) {
      selectedMerchantCategory = "N/A";
    } else {
      selectedMerchantCategory = customMerchantCategories[widget.merchantName.trim()]!;
    }
  }

  @override
  Widget build(BuildContext context) {
    return LargeTitlePage(
      title: "Category",
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
            child: Text('For "${widget.merchantName}". Used in the chart and by Ask AI.',
                style: TS.subhead.copyWith(color: T.label2)),
          ),
        ),
        SliverToBoxAdapter(
          child: Section(
            dividerIndent: 60,
            children: [
              for (final category in categories)
                Tile(
                  leading: IconBadge(
                      category == "N/A" ? CupertinoIcons.wand_stars : T.iconForCategory(category),
                      category == "N/A" ? T.gray : T.forCategory(category)),
                  title: category != "N/A" ? category : "Auto-detect",
                  subtitle: category == "N/A" ? "Let the app pick from the merchant name" : null,
                  trailing: category == selectedMerchantCategory
                      ? Icon(CupertinoIcons.checkmark_alt, color: T.tint, size: 22)
                      : null,
                  onTap: () {
                    setState(() => selectedMerchantCategory = category);
                    customMerchantCategories[widget.merchantName.trim()] = selectedMerchantCategory;
                    CustomMerchantCategoryStorage.save(customMerchantCategories);
                    Navigator.pop(context, true);
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class CustomCategoriesScreen extends StatefulWidget {
  final String chartName;
  final List<String> existingColumns;
  const CustomCategoriesScreen({super.key, required this.chartName, required this.existingColumns});

  @override
  State<CustomCategoriesScreen> createState() => _CustomCategoriesScreenState();
}

class _CustomCategoriesScreenState extends State<CustomCategoriesScreen> {
  List<String> customCategories = [];

  @override
  void initState() {
    super.initState();
    customCategories = CustomCategoryStorage.load();
  }

  Future<void> _handleDeleteCategory(String name) async {
    final ok = await showIosConfirm(context,
        title: 'Delete "$name"?', message: "Are you sure you want to delete this category?", confirm: "Delete", destructive: true);
    if (!ok) return;
    setState(() => customCategories.remove(name));
    await CustomCategoryStorage.save(customCategories);
  }

  Future<void> _handleDeleteAllCategories() async {
    final ok = await showIosConfirm(context,
        title: "Delete all?", message: "Are you sure you want to delete all custom categories?", confirm: "Delete All", destructive: true);
    if (!ok) return;
    setState(() => customCategories.clear());
    await CustomCategoryStorage.save(customCategories);
  }

  Future<void> _handleAddCategory() async {
    final categoryName = (await showIosPrompt(context, title: "Add Category", placeholder: "Enter a name", confirm: "Add"))?.trim();
    if (categoryName != null && categoryName.isNotEmpty) {
      if (allCategories.contains(categoryName) || customCategories.contains(categoryName)) {
        return;
      }
      setState(() => customCategories.add(categoryName));
      await CustomCategoryStorage.save(customCategories);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BackScope(
      onBack: () async {
        await CustomCategoryStorage.save(customCategories);
        return true;
      },
      child: LargeTitlePage(
        title: "Categories",
        actions: [
          if (customCategories.isNotEmpty)
            TextButton(onPressed: _handleDeleteAllCategories, child: Text('Delete All', style: TS.body.copyWith(color: T.red))),
        ],
        bottomBar: BottomActionBar(children: [
          PrimaryButton('Add Category', icon: CupertinoIcons.plus, onPressed: _handleAddCategory),
        ]),
        slivers: [
          SliverToBoxAdapter(
            child: Section(
              header: 'Your categories',
              dividerIndent: 60,
              children: customCategories.isEmpty
                  ? [const Tile(title: 'None yet', subtitle: 'Add your own categories, then tap a category in the list view to use them.')]
                  : [
                      for (final c in customCategories)
                        Tile(
                          leading: IconBadge(CupertinoIcons.tag_fill, T.forType(c)),
                          title: c,
                          trailing: GestureDetector(
                            onTap: () => _handleDeleteCategory(c),
                            child: Icon(CupertinoIcons.minus_circle_fill, color: T.red, size: 22),
                          ),
                        ),
                    ],
            ),
          ),
          SliverToBoxAdapter(
            child: Section(
              header: 'Built in',
              dividerIndent: 60,
              children: [
                for (final c in allCategories.where((c) => c != 'N/A'))
                  Tile(leading: IconBadge(T.iconForCategory(c), T.forCategory(c)), title: c),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
