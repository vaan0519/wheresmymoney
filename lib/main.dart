import 'dart:async';
import 'dart:math' show Random;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_storage/get_storage.dart';
import 'package:permission_handler/permission_handler.dart';

import 'ai/ai_service.dart';
import 'app_lock.dart';
import 'background_service.dart';
import 'currency_helper.dart';
import 'globals.dart';
import 'notifications_service.dart';
import 'screens/home_shell.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await GetStorage.init();
  AppTheme.resolve();

  // Currency from where the phone is (unless the user picked one), and the country.
  await AppCurrency.applyAutomatic();
  isIndia = await isUserInIndia();

  // Randomize the banner image once at app start.
  drawerImage = "assets/wheres_my_money_image${Random().nextInt(3) + 1}.png";

  // Lock orientation to portrait only
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  runApp(const MyApp());

  // Everything else starts after the first frame, so the app opens instantly.
  unawaited(_startServices());
}

Future<void> _startServices() async {
  unawaited(ai.load());
  try {
    await initializeNotifications();
    await initializeBackgroundService(); // daily 7:30 PM summary
  } catch (_) {}
  await _askPermissions();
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
        theme: AppTheme.build(),
        home: const AppLockGate(child: HomeScreen()),
        builder: (context, child) => ColoredBox(color: T.bg, child: child!),
      ),
    );
  }
}
