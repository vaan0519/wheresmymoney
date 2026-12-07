import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get_storage/get_storage.dart';
import 'package:local_auth/local_auth.dart';

import 'theme.dart';
import 'ui/ios.dart';

/// Covers the app until the user unlocks it, when App Lock is on.
class AppLockGate extends StatefulWidget {
  final Widget child;
  const AppLockGate({super.key, required this.child});

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> {
  bool _locked = GetStorage().read('enableAppLock') ?? false;
  bool _trying = false;

  @override
  void initState() {
    super.initState();
    if (_locked) WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  Future<void> _unlock() async {
    if (_trying) return;
    setState(() => _trying = true);
    try {
      final ok = await LocalAuthentication().authenticate(
        localizedReason: 'Unlock to access the app',
        options: const AuthenticationOptions(biometricOnly: false),
      );
      if (ok && mounted) setState(() => _locked = false);
    } catch (_) {
      // e.g. no screen lock set on the phone: don't lock the user out.
      if (mounted) setState(() => _locked = false);
    } finally {
      if (mounted) setState(() => _trying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      widget.child,
      if (_locked)
        Positioned.fill(
          child: Material(
            color: T.bg,
            child: SafeArea(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(color: T.tint.withValues(alpha: 0.12), shape: BoxShape.circle),
                  child: Icon(CupertinoIcons.lock_fill, color: T.tint, size: 38),
                ),
                const SizedBox(height: 18),
                Text("Where's My Money is locked", style: TS.title3),
                const SizedBox(height: 6),
                Text('Use your fingerprint, face or PIN.', style: TS.subhead.copyWith(color: T.label2)),
                const SizedBox(height: 26),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 60),
                  child: PrimaryButton('Unlock', icon: CupertinoIcons.lock_open_fill, busy: _trying, onPressed: _unlock),
                ),
              ]),
            ),
          ),
        ),
    ]);
  }
}
