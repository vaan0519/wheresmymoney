import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get_storage/get_storage.dart';
import 'package:local_auth/local_auth.dart';

import '../ai/ai_service.dart';
import '../currency_helper.dart';
import '../globals.dart';
import '../theme.dart';
import '../ui/ios.dart';
import 'ai_settings_screen.dart';
import 'currency_picker.dart';
import '../ui/tour.dart';

/// The Settings tab.
class SettingsView extends StatefulWidget {
  /// Called after something that changes how the chart looks (currency).
  final VoidCallback? onChanged;
  final bool showBack;
  const SettingsView({super.key, this.onChanged, this.showBack = false});

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  final box = GetStorage();
  bool isAppLockEnabled = false;
  String? selectedCurrencyCode;

  // For App lock
  final LocalAuthentication auth = LocalAuthentication();

  Future<bool> _authenticateWithBiometrics() async {
    try {
      bool canCheckBiometrics = await auth.canCheckBiometrics;
      bool isDeviceSupported = await auth.isDeviceSupported();
      if (!canCheckBiometrics && !isDeviceSupported) return false;

      return await auth.authenticate(
        localizedReason: 'Please authenticate to enable App Lock',
        options: const AuthenticationOptions(
          biometricOnly: false, // Allows PIN/Pattern too
          stickyAuth: true,
        ),
      );
    } catch (e) {
      scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(content: Text("Biometric auth error: ${e.toString()}")));
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    isAppLockEnabled = box.read('enableAppLock') ?? false;
    selectedCurrencyCode = box.read('selectedCurrency') ?? '';
    ai.addListener(_onAi);
  }

  @override
  void dispose() {
    ai.removeListener(_onAi);
    super.dispose();
  }

  void _onAi() {
    if (mounted) setState(() {});
  }

  Future<void> _toggleLock(bool value) async {
    if (value) {
      final ok = await _authenticateWithBiometrics();
      if (ok) {
        setState(() => isAppLockEnabled = true);
        box.write('enableAppLock', true);
      }
    } else {
      setState(() => isAppLockEnabled = false);
      box.write('enableAppLock', false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = AppTheme.mode;
    final cur = allCurrencies.where((c) => c.code == selectedCurrencyCode).firstOrNull;
    return LargeTitlePage(
      title: 'Settings',
      showBack: widget.showBack,
      slivers: [
        SliverToBoxAdapter(
          child: Section(
            header: 'Ask AI',
            dividerIndent: 60,
            children: [
              Tile(
                icon: CupertinoIcons.sparkles,
                iconColor: T.purple,
                title: 'AI Model & API Keys',
                subtitle: ai.activeLabel,
                chevron: true,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AiSettingsScreen())),
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Section(
            header: 'General',
            dividerIndent: 60,
            children: [
              Tile(
                icon: CupertinoIcons.money_dollar_circle_fill,
                iconColor: T.green,
                title: 'Currency',
                value: '${cur == null ? (selectedCurrencyCode ?? '') : '${cur.code} ${cur.symbols.first}'}${AppCurrency.automatic ? ' · Auto' : ''}',
                chevron: true,
                onTap: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => const SetCurrencyScreen()));
                  final before = selectedCurrencyCode;
                  setState(() => selectedCurrencyCode = appCurrencyCode());
                  if (before != selectedCurrencyCode) widget.onChanged?.call();
                },
              ),
              SwitchTile(
                icon: CupertinoIcons.lock_fill,
                iconColor: T.gray,
                title: 'App Lock',
                subtitle: 'Ask for fingerprint, face or PIN when the app opens',
                value: isAppLockEnabled,
                onChanged: _toggleLock,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Section(
            header: 'Appearance',
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Segmented<AppThemeMode>(
                  value: mode,
                  children: const {
                    AppThemeMode.system: Text('Automatic'),
                    AppThemeMode.light: Text('Light'),
                    AppThemeMode.dark: Text('Dark'),
                  },
                  onChanged: (m) async {
                    await AppTheme.setMode(m);
                    if (mounted) setState(() {});
                  },
                ),
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Section(
            header: 'About',
            dividerIndent: 60,
            footer: "Where's My Money keeps your transactions on this phone. "
                "Ask AI sends data only when you choose an API key, and only the transactions a question needs.",
            children: [
              Tile(
                icon: CupertinoIcons.hand_point_right_fill,
                iconColor: T.tint,
                title: 'Show App Tour',
                subtitle: 'The quick tour of the app and its charts',
                chevron: true,
                onTap: () async {
                  await OnboardingWalkthrough.reset();
                  if (!context.mounted) return;
                  Navigator.of(context).popUntil((r) => r.isFirst); // the tour runs on the home screen
                },
              ),
              Tile(
                icon: CupertinoIcons.bell_fill,
                iconColor: T.red,
                title: 'Daily Summary',
                subtitle: 'A friendly nudge at lunch (12:30) and a recap after dinner (20:15), with your spending from SMS',
                subtitleLines: 3,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
