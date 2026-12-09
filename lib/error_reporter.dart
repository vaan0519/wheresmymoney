import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'globals.dart';
import 'theme.dart';

/// Shows errors to the user (and testers) instead of failing silently or crashing:
/// a small popup at the bottom with "Details" for the full text, which can be copied.
class ErrorReporter {
  static String? _last;
  static DateTime _lastAt = DateTime(2000);
  static final List<String> _pending = [];

  /// Errors from before the app could show anything; shown once it can.
  static void flushPending() {
    if (_pending.isEmpty) return;
    final all = _pending.join('\n\n');
    _pending.clear();
    _show('Problems while starting', all);
  }

  static String _short(Object e) {
    var s = '$e'.replaceFirst('Exception: ', '').trim();
    final nl = s.indexOf('\n');
    if (nl > 0) s = s.substring(0, nl);
    return s.length > 140 ? '${s.substring(0, 140)}…' : s;
  }

  /// [where]: what the app was doing ("Importing file", "Starting"…).
  static void report(Object error, [StackTrace? stack, String? where]) {
    final title = where ?? 'Something went wrong';
    final details = '$title\n$error${stack == null ? '' : '\n\n${stack.toString().split('\n').take(12).join('\n')}'}';
    debugPrint('[WMM error] $details');
    final key = '$title|${_short(error)}';
    final now = DateTime.now();
    if (key == _last && now.difference(_lastAt) < const Duration(seconds: 4)) return; // same error again
    _last = key;
    _lastAt = now;
    if (scaffoldMessengerKey.currentState == null) {
      _pending.add(details);
      return;
    }
    _show('$title: ${_short(error)}', details);
  }

  static void _show(String message, String details) {
    final m = scaffoldMessengerKey.currentState;
    if (m == null) return;
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 8),
      backgroundColor: const Color(0xFF2C2C2E),
      content: Row(children: [
        const Icon(CupertinoIcons.exclamationmark_triangle_fill, color: Color(0xFFFF9F0A), size: 18),
        const SizedBox(width: 10),
        Expanded(child: Text(message, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white))),
      ]),
      action: SnackBarAction(label: 'Details', textColor: const Color(0xFF64D2FF), onPressed: () => showDetails(details)),
    ));
  }

  static void showDetails(String details) {
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;
    showCupertinoDialog(
      context: ctx,
      barrierDismissible: true,
      builder: (c) => CupertinoAlertDialog(
        title: const Text('Error details'),
        content: SizedBox(
          height: 220,
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(details, textAlign: TextAlign.left, style: TS.caption.copyWith(fontFamily: 'monospace')),
            ),
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: details));
              Navigator.pop(c);
            },
            child: const Text('Copy'),
          ),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(c), child: const Text('OK')),
        ],
      ),
    );
  }

  /// Shows a plain alert (for things the user must read, not a passing popup).
  static Future<void> alert(String title, String message) async {
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;
    await showCupertinoDialog(
      context: ctx,
      builder: (c) => CupertinoAlertDialog(
        title: Text(title),
        content: Padding(padding: const EdgeInsets.only(top: 6), child: Text(message)),
        actions: [CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
  }

  /// Runs [f]; on error reports it and returns [fallback].
  static Future<T?> guard<T>(String where, Future<T> Function() f, {T? fallback}) async {
    try {
      return await f();
    } catch (e, st) {
      report(e, st, where);
      return fallback;
    }
  }
}

/// Shown instead of the red error screen when a part of the screen can't be drawn.
Widget friendlyErrorWidget(FlutterErrorDetails d) {
  return Container(
    margin: const EdgeInsets.all(8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: const Color(0x22FF9F0A), borderRadius: BorderRadius.circular(12)),
    child: Text(
      "This part couldn't be shown: ${'${d.exception}'.split('\n').first}",
      style: const TextStyle(color: Color(0xFFFF9F0A), fontSize: 13, decoration: TextDecoration.none),
    ),
  );
}
