import 'dart:ui' show FontFeature;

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

/// Spacing scale (points). Pages use [page] side margins everywhere.
class Gap {
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double page = 16;
}

/// Corner radii, used the same way on every screen.
class R {
  static const double small = 8; // chips inside rows, icon badges
  static const double group = 12; // grouped lists, fields
  static const double card = 18; // cards, the chart
  static const double sheet = 14;
  static const double pill = 999;
}

/// The type scale: iOS sizes set in Inter (the closest open font to SF Pro), with
/// Inter's size-dependent tracking. Display cut for 20 pt and up, as iOS does.
/// Amounts use tabular figures so digits line up and don't jump.
class TS {
  static const _text = 'Inter';
  static const _display = 'InterDisplay';
  static const tabular = [FontFeature.tabularFigures()];

  static TextStyle _t(double size, FontWeight w, double tracking, {double? height, Color? color}) => TextStyle(
        fontFamily: size >= 20 ? _display : _text,
        fontSize: size,
        fontWeight: w,
        letterSpacing: tracking,
        height: height,
        color: color ?? T.label,
      );

  static TextStyle get largeTitle => _t(34, FontWeight.w700, -0.74, height: 1.15);
  static TextStyle get title1 => _t(28, FontWeight.w700, -0.59, height: 1.18);
  static TextStyle get title2 => _t(22, FontWeight.w700, -0.40, height: 1.2);
  static TextStyle get title3 => _t(20, FontWeight.w600, -0.33, height: 1.25);
  static TextStyle get headline => _t(17, FontWeight.w600, -0.22, height: 1.3);
  static TextStyle get body => _t(17, FontWeight.w400, -0.22, height: 1.3);
  static TextStyle get bodyStrong => _t(17, FontWeight.w500, -0.22, height: 1.3);
  static TextStyle get callout => _t(16, FontWeight.w400, -0.18, height: 1.35);
  static TextStyle get subhead => _t(15, FontWeight.w400, -0.13, height: 1.35);
  static TextStyle get subheadStrong => _t(15, FontWeight.w600, -0.13, height: 1.35);
  static TextStyle get footnote => _t(13, FontWeight.w400, -0.04, height: 1.35, color: T.label2);
  static TextStyle get footnoteStrong => _t(13, FontWeight.w600, -0.04, height: 1.35, color: T.label2);
  static TextStyle get caption => _t(12, FontWeight.w400, 0, height: 1.3, color: T.label2);
  static TextStyle get caption2 => _t(11, FontWeight.w500, 0.05, height: 1.3, color: T.label2);
  static TextStyle get sectionHeader => _t(13, FontWeight.w500, 0.1, color: T.label2);

  /// Money: same sizes, tabular digits.
  static TextStyle money(TextStyle base) => base.copyWith(fontFeatures: tabular);
  static TextStyle get heroAmount =>
      _t(40, FontWeight.w800, -1.0, height: 1.1, color: Colors.white).copyWith(fontFeatures: tabular);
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

  /// Cupertino widgets (nav bars, dialogs, pickers) in the same fonts and colours.
  static CupertinoThemeData cupertino() => CupertinoThemeData(
        brightness: T.dark ? Brightness.dark : Brightness.light,
        primaryColor: T.tint,
        scaffoldBackgroundColor: T.bg,
        barBackgroundColor: T.bar,
        textTheme: CupertinoTextThemeData(
          primaryColor: T.tint,
          textStyle: TS.body,
          actionTextStyle: TS.body.copyWith(color: T.tint),
          navTitleTextStyle: TS.headline,
          navLargeTitleTextStyle: TS.largeTitle,
          navActionTextStyle: TS.body.copyWith(color: T.tint),
          tabLabelTextStyle: TS.caption2,
          pickerTextStyle: TS.title3.copyWith(fontWeight: FontWeight.w400),
          dateTimePickerTextStyle: TS.title3.copyWith(fontWeight: FontWeight.w400),
        ),
      );

  static ThemeData build() {
    final base = ThemeData(
      useMaterial3: true,
      fontFamily: 'Inter',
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
      textTheme: base.textTheme.apply(fontFamily: 'Inter', bodyColor: T.label, displayColor: T.label).copyWith(
            headlineMedium: TS.largeTitle,
            titleLarge: TS.headline,
            titleMedium: TS.bodyStrong,
            bodyLarge: TS.body,
            bodyMedium: TS.subhead,
            bodySmall: TS.footnote,
            labelLarge: TS.subheadStrong,
          ),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      }),
      cupertinoOverrideTheme: cupertino(),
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(R.card)),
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
          textStyle: TS.body,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: T.tint,
          foregroundColor: Colors.white,
          minimumSize: const Size(44, 50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: TS.headline,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: T.tint,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(44, 50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: TS.headline,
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
        contentTextStyle: TS.subhead.copyWith(color: Colors.white),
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
