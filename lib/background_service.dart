import 'dart:async';
import 'dart:math'; // For Random

import 'package:flutter_background_service/flutter_background_service.dart'; // For computing and scheduling notifications (FlutterBackgroundService)
import 'notifications_service.dart'; // For displaying notification (showInstantNotification)
import 'transaction_parser.dart'; // For sms parsing (fetchTransactions)
import 'package:intl/intl.dart'; // For custom date parsing in sms (parseStrict)

import 'currency_helper.dart'; // For getPrimaryCurrencySymbol

/// In the background service, periodically check time and show notification at 7.30PM with total expense amounts for today and yesterday.
void onStart(ServiceInstance service) async {
  Timer.periodic(const Duration(minutes: 1), (_) async {
    final now = DateTime.now();
    final int hour = now.hour;
    final int minute = now.minute;

    // Fire 7:30 PM notification
    if (hour == 19 && minute == 30) {
      final totalToday = await calculateExpenseForDate(now);
      final totalYesterday =
          await calculateExpenseForDate(now.subtract(const Duration(days: 1)));

      final currencySymbol = getPrimaryCurrencySymbol();

      final title = totalToday != 0
          ? "$currencySymbol${totalToday.toStringAsFixed(2)} spent today till now."
          : "Show me the money!";
      final body = totalYesterday != 0
          ? "You spent total $currencySymbol${totalYesterday.toStringAsFixed(2)} yesterday. Review your transactions today!"
          : "Add and review your transactions today!";

      await showInstantNotification(
        id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
        title: title,
        body: body,
      );
    }
  });
}

/// Calculate expense for today and yesterday for showing in notification.
Future<double> calculateExpenseForDate(DateTime date) async {
  final List<Map<String, String>> transactions =
      await TransactionParser.fetchTransactions();

  double total = 0;

  //print("transactions");
  //print(transactions);

  for (final txn in transactions) {
    final String? rawDateStr = txn["datetime"];
    final String? amountStr = txn["amount"];
    final String? typeStr = txn["type"];

    if (rawDateStr == null || amountStr == null || typeStr == null) continue;

    //print("txn");
    //print(txn);

    DateTime? txnDate;
    try {
      txnDate = DateFormat('yyyy-MM-dd HH:mm:ss.SSS').parseStrict(rawDateStr);
    } catch (_) {
      continue;
    }

    //print("txnDate");
    //print(txnDate);

    if (txnDate.year == date.year &&
        txnDate.month == date.month &&
        txnDate.day == date.day &&
        typeStr.toLowerCase() != "credit") {
      final amount = double.tryParse(amountStr.replaceAll(",", ""));
      if (amount == null) continue;

      // SMS can be in another currency: convert with the last known rate (no network here).
      final from = txn["Currency"] ?? appCurrencyCode();
      final rate = Rates.cached(from, appCurrencyCode());
      if (rate != null) total += amount * rate;
    }
  }

  return total;
}

// Initialize background service for showing notification
Future<void>  initializeBackgroundService() async {

  final List<String> moneyQuotes = [
    'No Money, No Honey!',
    'No Green? No Scene!',
    'No Dough, No Go!',
  ];

  FlutterBackgroundService().configure(
    androidConfiguration: AndroidConfiguration(
      onStart: onStart,
      isForegroundMode: true,
      autoStart: false,
      notificationChannelId: 'daily_expense_channel',
      initialNotificationTitle:
      moneyQuotes[Random().nextInt(moneyQuotes.length)],
      initialNotificationContent: 'Add and track your expenses for the day.',
    ),
    iosConfiguration: IosConfiguration(
      onForeground: onStart,
      onBackground: (service) async => true,
    ),
  );

  await FlutterBackgroundService().startService();
}