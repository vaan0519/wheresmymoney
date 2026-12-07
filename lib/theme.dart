import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_storage/get_storage.dart';

/// Light, dark, or follow the phone. Remembered in GetStorage ('theme_mode').
enum AppThemeMode { system, light, dark }

/// The app's colours: iOS system colours, in light and dark.
/// Widgets read them directly (T.card, T.label…); on a theme change the whole
/// widget tree is rebuilt in place (state is kept), see [AppTheme.apply].
class T {
  static bool dark = false;

  // Backgrounds (iOS "grouped" style)
  static Color get bg => dark ? const Color(0xFF000000) : const Color(0xFFF2F2F7);
  static Color get card => dark ? const Color(0xFF1C1C1E) : const Color(0xFFFFFFFF);
  static Color get card2 => dark ? const Color(0xFF2C2C2E) : const Color(0xFFF2F2F7);
  static Color get card3 => dark ? const Color(0xFF3A3A3C) : const Color(0xFFE5E5EA);
  static Color get fill => dark ? const Color(0x3D767680) : const Color(0x1F767680);
  static Color get bar => dark ? const Color(0xCC1C1C1E) : const Color(0xE6F9F9F9);

  // Lines
  static Color get separator => dark ? const Color(0xFF38383A) : const Color(0xFFD8D8DC);

  // Text
  static Color get label => dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000);
  static Color get label2 => dark ? const Color(0xFF98989F) : const Color(0xFF6C6C70);
  static Color get label3 => dark ? const Color(0xFF5A5A5F) : const Color(0xFFAEAEB2);

  // Tints
  static Color get tint => dark ? const Color(0xFF0A84FF) : const Color(0xFF007AFF);
  static Color get green => dark ? const Color(0xFF30D158) : const Color(0xFF34C759);
  static Color get greenText => dark ? const Color(0xFF30D158) : const Color(0xFF248A3D);
  static Color get red => dark ? const Color(0xFFFF453A) : const Color(0xFFFF3B30);
  static Color get orange => dark ? const Color(0xFFFF9F0A) : const Color(0xFFFF9500);
  static Color get yellow => dark ? const Color(0xFFFFD60A) : const Color(0xFFFFCC00);
  static Color get purple => dark ? const Color(0xFFBF5AF2) : const Color(0xFFAF52DE);
  static Color get indigo => dark ? const Color(0xFF5E5CE6) : const Color(0xFF5856D6);
  static Color get teal => dark ? const Color(0xFF40C8E0) : const Color(0xFF30B0C7);
  static Color get pink => dark ? const Color(0xFFFF375F) : const Color(0xFFFF2D55);
  static Color get mint => dark ? const Color(0xFF63E6E2) : const Color(0xFF00C7BE);
  static Color get brown => dark ? const Color(0xFFAC8E68) : const Color(0xFFA2845E);
  static Color get gray => dark ? const Color(0xFF8E8E93) : const Color(0xFF8E8E93);

  /// Money in (green) / out (red) / anything else (a stable colour per name).
  static Color forType(String type) {
    final t = type.toLowerCase();
    if (t == 'debit') return red;
    if (t == 'credit') return green;
    final palette = [tint, orange, purple, teal, pink, indigo, mint, brown, yellow];
    var h = 0;
    for (final c in type.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return palette[h % palette.length];
  }

  /// A colour per spending category.
  static Color forCategory(String c) => switch (c) {
        'Food & Dining' => orange,
        'Shopping & Groceries' => pink,
        'Travel' => tint,
        'Bills & Utilities' => yellow,
        'Leisure & Entertainment' => purple,
        'Medical' => red,
        'Personal Care' => mint,
        'Investments' => green,
        'Insurance' => indigo,
        'Education' => teal,
        'Rent' => brown,
        'Taxes' => gray,
        'Salary' => green,
        _ => forType(c),
      };

  static IconData iconForCategory(String c) => switch (c) {
        'Food & Dining' => CupertinoIcons.cart_fill,
        'Shopping & Groceries' => CupertinoIcons.bag_fill,
        'Travel' => CupertinoIcons.car_detailed,
        'Bills & Utilities' => CupertinoIcons.bolt_fill,
        'Leisure & Entertainment' => CupertinoIcons.film_fill,
        'Medical' => CupertinoIcons.heart_fill,
        'Personal Care' => CupertinoIcons.sparkles,
        'Investments' => CupertinoIcons.chart_bar_alt_fill,
        'Insurance' => CupertinoIcons.shield_fill,
        'Education' => CupertinoIcons.book_fill,
        'Rent' => CupertinoIcons.house_fill,
        'Taxes' => CupertinoIcons.doc_text_fill,
        'Salary' => CupertinoIcons.money_dollar_circle_fill,
        'Donations' => CupertinoIcons.gift_fill,
        'Coupons' => CupertinoIcons.tag_fill,
        'Sales' => CupertinoIcons.arrow_down_circle_fill,
        _ => CupertinoIcons.circle_grid_3x3_fill,
      };
}

/// iOS text sizes (SF Pro sizes, rendered with the platform font).
class TS {
  static TextStyle get largeTitle =>
      TextStyle(fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: -0.8, color: T.label, height: 1.15);
  static TextStyle get title1 => TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.6, color: T.label);
  static TextStyle get title2 => TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: T.label);
  static TextStyle get title3 => TextStyle(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: -0.3, color: T.label);
  static TextStyle get headline => TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.3, color: T.label);
  static TextStyle get body => TextStyle(fontSize: 17, fontWeight: FontWeight.w400, letterSpacing: -0.3, color: T.label);
  static TextStyle get callout => TextStyle(fontSize: 16, fontWeight: FontWeight.w400, letterSpacing: -0.2, color: T.label);
  static TextStyle get subhead => TextStyle(fontSize: 15, fontWeight: FontWeight.w400, letterSpacing: -0.2, color: T.label);
  static TextStyle get footnote => TextStyle(fontSize: 13, fontWeight: FontWeight.w400, letterSpacing: -0.1, color: T.label2);
  static TextStyle get caption => TextStyle(fontSize: 12, fontWeight: FontWeight.w400, color: T.label2);
  static TextStyle get caption2 => TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: T.label2);
  static TextStyle get sectionHeader =>
      TextStyle(fontSize: 13, fontWeight: FontWeight.w400, letterSpacing: 0.2, color: T.label2);
}

class AppTheme {
  static final _box = GetStorage();

  /// Bumped on every theme change so listeners (the MaterialApp) rebuild.
  static final changes = ValueNotifier<int>(0);

  static AppThemeMode get mode =>
      AppThemeMode.values.firstWhere((m) => m.name == _box.read('theme_mode'), orElse: () => AppThemeMode.system);

  static bool get _systemDark =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;

  /// Works out light/dark from the setting (and the phone, for "system").
  static void resolve() {
    final m = mode;
    T.dark = m == AppThemeMode.dark || (m == AppThemeMode.system && _systemDark);
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: T.dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: T.dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: T.dark ? const Color(0xFF000000) : const Color(0xFFF9F9F9),
      systemNavigationBarIconBrightness: T.dark ? Brightness.light : Brightness.dark,
    ));
  }

  static Future<void> setMode(AppThemeMode m) async {
    await _box.write('theme_mode', m.name);
    apply();
  }

  /// Re-resolves colours and rebuilds every widget (keeping all state).
  static void apply() {
    final was = T.dark;
    resolve();
    changes.value++;
    if (was != T.dark) {
      WidgetsBinding.instance.addPostFrameCallback((_) => rebuildAll());
    }
  }

  static void rebuildAll() {
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    final root = WidgetsBinding.instance.rootElement;
    if (root != null) mark(root);
  }

  static ThemeData build() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: T.dark ? Brightness.dark : Brightness.light,
      colorSchemeSeed: T.tint,
    );
    final cs = base.colorScheme.copyWith(
      primary: T.tint,
      onPrimary: Colors.white,
      secondary: T.green,
      surface: T.card,
      onSurface: T.label,
      error: T.red,
      outline: T.separator,
      surfaceContainerHighest: T.card2,
    );
    return base.copyWith(
      colorScheme: cs,
      scaffoldBackgroundColor: T.bg,
      canvasColor: T.bg,
      cardColor: T.card,
      dividerColor: T.separator,
      splashFactory: NoSplash.splashFactory,
      highlightColor: T.fill,
      hoverColor: T.fill,
      textTheme: base.textTheme.apply(bodyColor: T.label, displayColor: T.label).copyWith(
            headlineMedium: TS.largeTitle,
            titleLarge: TS.headline,
          ),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      }),
      cupertinoOverrideTheme: CupertinoThemeData(
        brightness: T.dark ? Brightness.dark : Brightness.light,
        primaryColor: T.tint,
        scaffoldBackgroundColor: T.bg,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: T.bg,
        foregroundColor: T.tint,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: TS.headline,
        iconTheme: IconThemeData(color: T.tint),
        actionsIconTheme: IconThemeData(color: T.tint),
      ),
      iconTheme: IconThemeData(color: T.label2),
      listTileTheme: ListTileThemeData(
        iconColor: T.tint,
        textColor: T.label,
        tileColor: Colors.transparent,
        titleTextStyle: TS.body,
        subtitleTextStyle: TS.footnote,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: T.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        titleTextStyle: TS.headline,
        contentTextStyle: TS.subhead,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: T.bg,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(14))),
        showDragHandle: true,
        dragHandleColor: T.label3,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: T.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: TS.body,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: T.card2,
        hintStyle: TextStyle(color: T.label3),
        labelStyle: TextStyle(color: T.label2),
        floatingLabelStyle: TextStyle(color: T.tint),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: T.tint)),
        errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: T.red)),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: T.tint,
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w400, letterSpacing: -0.3),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: T.tint,
          foregroundColor: Colors.white,
          minimumSize: const Size(44, 50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: -0.3),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: T.tint,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(44, 50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: const CircleBorder(),
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? T.tint : Colors.transparent),
        side: BorderSide(color: T.label3, width: 1.5),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: T.tint, linearTrackColor: T.fill),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: T.dark ? const Color(0xFF2C2C2E) : const Color(0xFF1C1C1E),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: T.card,
        surfaceTintColor: Colors.transparent,
      ),
      timePickerTheme: TimePickerThemeData(backgroundColor: T.card),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.all(T.label3),
        radius: const Radius.circular(8),
      ),
    );
  }
}
