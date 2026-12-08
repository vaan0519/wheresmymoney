import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_storage/get_storage.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:permission_handler/permission_handler.dart';

import 'adaptive_banner_ad.dart';
import 'ai/ai_service.dart';
import 'app_lock.dart';
import 'background_service.dart';
import 'currency_helper.dart';
import 'globals.dart';
import 'interstitial_ad_manager.dart';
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
  try {
    MobileAds.instance.initialize(); // adaptive banner ads
    AdManager.loadRewardedInterstitialAd(); // rewarded interstitial ads
  } catch (_) {}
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
  double _adBannerHeight = 60;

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
        builder: (context, child) {
          // The banner ad sits at the bottom (above the system bar); the app gets the space above it.
          final mq = MediaQuery.of(context);
          final reserved = _adBannerHeight + mq.padding.bottom;
          return ColoredBox(
            color: T.bg,
            child: Stack(
              children: [
                Padding(
                  padding: EdgeInsets.only(bottom: reserved),
                  child: MediaQuery(
                    data: mq.copyWith(
                      padding: mq.padding.copyWith(bottom: 0),
                      viewPadding: mq.viewPadding.copyWith(bottom: 0),
                      viewInsets: mq.viewInsets.copyWith(bottom: max(0.0, mq.viewInsets.bottom - reserved)),
                    ),
                    child: child!,
                  ),
                ),
                Positioned(
                  bottom: mq.padding.bottom,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: AdaptiveBannerAdWidget(
                      onAdHeightChanged: (height) {
                        if (height != _adBannerHeight) {
                          setState(() => _adBannerHeight = height);
                        }
                      },
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
