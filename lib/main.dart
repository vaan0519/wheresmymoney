import 'dart:async';
import 'dart:math' show Random;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_storage/get_storage.dart';
import 'package:permission_handler/permission_handler.dart';

import 'ai/ai_service.dart';
import 'app_lock.dart';
import 'background_service.dart';
import 'ai/local_ai.dart';
import 'currency_helper.dart';
import 'error_reporter.dart';
import 'globals.dart';
import 'notifications_service.dart';
import 'screens/home_shell.dart';
import 'theme.dart';

Future<void> main() async {
  // Every error is caught and shown in a small popup (with details to copy) instead of
  // closing the app or failing silently.
  runZonedGuarded(_main, (e, st) => ErrorReporter.report(e, st));
}

/// One start step; a failure is reported and the app goes on.
Future<void> _step(String what, FutureOr<void> Function() f) async {
  try {
    await f();
  } catch (e, st) {
    ErrorReporter.report(e, st, 'Starting: $what');
  }
}

Future<void> _main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (d) {
    FlutterError.presentError(d);
    ErrorReporter.report(d.exception, d.stack, d.context?.toDescription() ?? 'Screen');
  };
  WidgetsBinding.instance.platformDispatcher.onError = (e, st) {
    ErrorReporter.report(e, st);
    return true; // handled: don't close the app
  };
  ErrorWidget.builder = friendlyErrorWidget;

  await _step('storage', GetStorage.init);
  await _step('theme', AppTheme.resolve);
  // Did the on-device model close the app last time? (checked before anything loads it)
  await _step('AI check', LocalAi.checkLastRun);

  // Currency from where the phone is (unless the user picked one), and the country.
  await _step('currency', AppCurrency.applyAutomatic);
  await _step('country', () async => isIndia = await isUserInIndia());

  // Randomize the banner image once at app start.
  drawerImage = "assets/wheres_my_money_image${Random().nextInt(3) + 1}.png";

  // Lock orientation to portrait only
  await _step('screen', () async {
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  });

  runApp(const MyApp());

  // Everything else starts after the first frame, so the app opens instantly.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    ErrorReporter.flushPending();
    final crash = LocalAi.lastCrash;
    if (crash != null) {
      ErrorReporter.alert(
        'On-device AI closed the app',
        'Last time the app closed while the on-device model was $crash. It is paused so the app can open: '
            'automatic AI (categories, SMS) won\'t use it until it works again.\n\n'
            'Try Settings → Ask AI → Test. If it closes again, pick a smaller model or use an API key.',
      );
    }
  });
  unawaited(_startServices());
}

Future<void> _startServices() async {
  await _step('AI', ai.load);
  await _step('notifications', initializeNotifications);
  await _step('daily summary', initializeBackgroundService); // nudges at 12:30 and 20:15
  await _step('permissions', _askPermissions);
}

/// SMS (India), notification and storage permissions, as before: asked again
/// on every 3rd start if the user declined.
Future<void> _askPermissions() async {
  final box = GetStorage();
  int? restartCount = box.read('restartCount');
  if (restartCount == null) {
    restartCount = 1;
  } else {
    restartCount++;
    if (restartCount > 2) restartCount = 0;
  }
  box.write('restartCount', restartCount);

  try {
    // 1. SMS permission (if in India)
    final sms = await Permission.sms.status;
    if (isIndia && !sms.isGranted && (!sms.isDenied || restartCount == 1)) {
      await Permission.sms.request();
    }
    // 2. Notification permission
    final notif = await Permission.notification.status;
    if (!notif.isGranted && (!notif.isDenied || restartCount == 1)) {
      await Permission.notification.request();
    }
    // 3. Storage permission
    final st = await Permission.storage.status;
    if (!st.isGranted && !st.isDenied) {
      await Permission.storage.request();
    }
  } catch (_) {}
}

/// MyApp: The root widget.
class MyApp extends StatefulWidget {
  const MyApp({super.key});
  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Follow the phone's light/dark setting when "Automatic" is chosen.
  @override
  void didChangePlatformBrightness() {
    if (AppTheme.mode == AppThemeMode.system) AppTheme.apply();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AppTheme.changes,
      builder: (context, _, __) => MaterialApp(
        debugShowCheckedModeBanner: false,
        supportedLocales: const [
          Locale('en', 'US'),
          Locale('en', 'IN'),
          Locale('hi', 'IN'),
        ],
        title: "Where's My Money",
        scaffoldMessengerKey: scaffoldMessengerKey,
        navigatorKey: navigatorKey,
        theme: AppTheme.build(),
        home: const AppLockGate(child: HomeScreen()),
        builder: (context, child) => ColoredBox(color: T.bg, child: child!),
      ),
    );
  }
}
