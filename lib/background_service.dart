import 'dart:async';
import 'dart:math'; // For Random

import 'package:flutter_background_service/flutter_background_service.dart'; // For computing and scheduling notifications (FlutterBackgroundService)
import 'notifications_service.dart'; // For displaying notification (showInstantNotification)
import 'transaction_parser.dart'; // For sms parsing (fetchTransactions)
import 'package:intl/intl.dart'; // For custom date parsing in sms (parseStrict)

import 'currency_helper.dart'; // For getPrimaryCurrencySymbol

/// Two friendly nudges a day, at times people are happy to look at their phone:
/// a light one at lunch (12:30) and a recap after dinner (20:15). Each fires once a
/// day even if the timer runs a bit late; the text changes every day.
const _slots = [(12, 30, 'noon'), (20, 15, 'evening')];
final Map<String, String> _firedOn = {}; // slot → yyyy-MM-dd it last fired

void onStart(ServiceInstance service) async {
  Timer.periodic(const Duration(minutes: 1), (_) async {
    final now = DateTime.now();
    final today = DateFormat('yyyy-MM-dd').format(now);
    for (final (h, m, slot) in _slots) {
      final at = DateTime(now.year, now.month, now.day, h, m);
      // Within 45 minutes after the slot (phones can pause the timer), once a day.
      if (now.isBefore(at) || now.difference(at).inMinutes > 45 || _firedOn[slot] == today) continue;
      _firedOn[slot] = today;
      try {
        final n = await buildNudge(slot, now);
        await showInstantNotification(
          id: now.millisecondsSinceEpoch.remainder(100000),
          title: n.title,
          body: n.body,
        );
      } catch (_) {}
    }
  });
}

/// The day's message: the same all day (by date), different each day.
Future<({String title, String body})> buildNudge(String slot, DateTime now) async {
  final sym = getPrimaryCurrencySymbol();
  String money(double v) => '$sym${v >= 1000 ? NumberFormat('#,##0').format(v) : v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2)}';
  final seed = now.year * 400 + int.parse(DateFormat('D').format(now)) + (slot == 'noon' ? 0 : 7);
  T pick<T>(List<T> list) => list[seed % list.length];

  double today = 0, yesterday = 0;
  try {
    today = await calculateExpenseForDate(now);
    yesterday = await calculateExpenseForDate(now.subtract(const Duration(days: 1)));
  } catch (_) {}

  final weekend = now.weekday >= DateTime.saturday;
  final monthStart = now.day <= 2;
  final monthEnd = now.day >= DateTime(now.year, now.month + 1, 0).day - 2;

  if (slot == 'noon') {
    if (monthStart) {
      return pick([
        (title: '🌱 New month, fresh wallet', body: 'Take 30 seconds to see how last month ended. Future you says thanks.'),
        (title: '📅 Month one, day one', body: 'Last month\'s spending story is ready. Spoiler: there are plot twists.'),
      ]);
    }
    if (weekend) {
      return pick([
        (title: '🛍️ Weekend mode: on', body: 'Treat yourself… then peek at where the money went. Deal?'),
        (title: '☕ Lazy Saturday check-in', body: 'One quick look at your week. No judgement, just numbers.'),
        (title: '🎉 It\'s the weekend!', body: 'Your wallet wants to know your plans. Tap to see this week so far.'),
      ]);
    }
    if (yesterday > 0) {
      return pick([
        (title: '🍜 Lunch-break money check', body: 'Yesterday cost ${money(yesterday)}. Where did it go? Tap to find out.'),
        (title: '🕵️ Case of the missing ${money(yesterday)}', body: 'That\'s what left your account yesterday. Want to see the suspects?'),
        (title: '🥪 Sandwich and a stat?', body: '${money(yesterday)} spent yesterday. Ask AI where it went, it\'s quick.'),
      ]);
    }
    return pick([
      (title: '🍜 Lunch-break money check', body: 'A 30-second look at your spending beats a month-end surprise.'),
      (title: '💡 Quick tip', body: 'Ask AI "how much did I spend on food this month?" You might be surprised.'),
      (title: '🧾 Got a receipt or a statement?', body: 'Send it to AI and it turns into a chart in seconds.'),
      (title: '👀 Curious where your money goes?', body: 'Your categories are waiting. One tap, no maths.'),
    ]);
  }

  // Evening recap
  if (today > 0 && yesterday > 0 && today < yesterday) {
    return pick([
      (title: '👏 ${money(today)} today, less than yesterday', body: 'Nice going! Tap to see what you skipped.'),
      (title: '📉 Spending down today', body: '${money(today)} vs ${money(yesterday)} yesterday. Keep the streak going?'),
    ]);
  }
  if (today > 0) {
    return pick([
      (title: '💸 ${money(today)} escaped today', body: 'Want to know where it ran off to? Tap for the details.'),
      (title: '🌙 Today\'s damage: ${money(today)}', body: 'Two taps to see where it went and sort it into categories.'),
      (title: '🧮 Day done: ${money(today)} spent', body: 'Quick recap before bed? Your chart is ready.'),
    ]);
  }
  if (monthEnd) {
    return pick([
      (title: '🏁 Month\'s almost over', body: 'See how this month stacks up before it ends. Any surprises?'),
      (title: '📊 Month-end sneak peek', body: 'Your top categories this month are ready. Brace yourself.'),
    ]);
  }
  return pick([
    (title: '🧘 No spending spotted today', body: 'A zero-spend day? Your wallet is doing a happy dance. Add anything we missed?'),
    (title: '🌙 Evening check-in', body: 'Paid cash today? Tell AI "add 12 coffee" and it\'s logged.'),
    (title: '✨ Your money, sorted', body: 'Tap to see this week at a glance. It takes 10 seconds.'),
  ]);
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
    'Keeping an eye on your money 👀',
    'Your money sidekick is on duty 💸',
    'Watching your wallet so you don\'t have to 🦸',
  ];

  FlutterBackgroundService().configure(
    androidConfiguration: AndroidConfiguration(
      onStart: onStart,
      isForegroundMode: true,
      autoStart: false,
      notificationChannelId: 'daily_expense_channel',
      initialNotificationTitle:
      moneyQuotes[Random().nextInt(moneyQuotes.length)],
      initialNotificationContent: 'A quick nudge at lunch and after dinner.',
    ),
    iosConfiguration: IosConfiguration(
      onForeground: onStart,
      onBackground: (service) async => true,
    ),
  );

  await FlutterBackgroundService().startService();
}