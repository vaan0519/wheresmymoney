import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../currency_helper.dart';
import '../theme.dart';

/// Light tap feedback, like iOS.
void haptic() => HapticFeedback.selectionClick();

/// Shows a short message at the bottom of the screen.
void toast(BuildContext context, String msg) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

// ----------------------------------------------------------------------------
// Money formatting
// ----------------------------------------------------------------------------

class Money {
  static String get symbol => getPrimaryCurrencySymbol();

  static bool get _indian => symbol == '₹' || symbol == 'Rs';

  /// ₹1,23,456 or $123,456 (2 decimals only when there are paise/cents and the value is small).
  static String fmt(double v, {bool sign = false, int? decimals}) {
    final d = decimals ?? ((v.abs() < 1000 && v != v.roundToDouble()) ? 2 : 0);
    final f = NumberFormat.currency(locale: _indian ? 'en_IN' : 'en_US', symbol: symbol, decimalDigits: d);
    final s = f.format(v.abs());
    if (v < 0) return '-$s';
    return sign && v > 0 ? '+$s' : s;
  }

  /// Short form for tight places: ₹1.2L, ₹45K, $1.2M.
  static String short(double v) {
    final a = v.abs();
    String n;
    if (_indian) {
      if (a >= 1e7) {
        n = '${_trim(a / 1e7)}Cr';
      } else if (a >= 1e5) {
        n = '${_trim(a / 1e5)}L';
      } else if (a >= 1e3) {
        n = '${_trim(a / 1e3)}K';
      } else {
        n = a.toStringAsFixed(0);
      }
    } else {
      if (a >= 1e9) {
        n = '${_trim(a / 1e9)}B';
      } else if (a >= 1e6) {
        n = '${_trim(a / 1e6)}M';
      } else if (a >= 1e3) {
        n = '${_trim(a / 1e3)}K';
      } else {
        n = a.toStringAsFixed(0);
      }
    }
    return '${v < 0 ? '-' : ''}$symbol$n';
  }

  static String _trim(double x) {
    final s = x.toStringAsFixed(x >= 100 ? 0 : 1);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }
}

// ----------------------------------------------------------------------------
// Back handling
// ----------------------------------------------------------------------------

/// Runs [onBack] (e.g. save) before leaving the screen and pops with its result.
/// Without [onBack] it does nothing, so the iOS swipe-back gesture keeps working.
class BackScope extends StatefulWidget {
  final Widget child;
  final Future<Object?> Function()? onBack;
  const BackScope({super.key, required this.child, this.onBack});

  @override
  State<BackScope> createState() => _BackScopeState();
}

class _BackScopeState extends State<BackScope> {
  bool _leaving = false;

  @override
  Widget build(BuildContext context) {
    if (widget.onBack == null) return widget.child;
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop || _leaving) return;
        _leaving = true;
        final out = await widget.onBack!();
        if (context.mounted) Navigator.of(context).pop(out);
        _leaving = false;
      },
      child: widget.child,
    );
  }
}

// ----------------------------------------------------------------------------
// Page scaffolds
// ----------------------------------------------------------------------------

/// The iOS large-title navigation bar (collapses into a frosted bar on scroll).
/// Used by every page so titles, back buttons and actions look the same.
Widget largeNavBar(
  BuildContext context, {
  required String title,
  List<Widget> actions = const [],
  Widget? leading,
  bool showBack = true,
}) {
  final canPop = showBack && (ModalRoute.of(context)?.canPop ?? false);
  return CupertinoSliverNavigationBar(
    largeTitle: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    leading: leading ?? (canPop ? const IosBackButton() : null),
    automaticallyImplyLeading: false,
    automaticallyImplyTitle: false,
    transitionBetweenRoutes: false,
    backgroundColor: T.bar,
    border: Border(bottom: BorderSide(color: T.separator.withValues(alpha: 0.6), width: 0.5)),
    padding: const EdgeInsetsDirectional.only(start: 4, end: 8),
    trailing: actions.isEmpty ? null : Row(mainAxisSize: MainAxisSize.min, children: actions),
  );
}

/// A page with an iOS large title that shrinks into the bar as you scroll.
class LargeTitlePage extends StatelessWidget {
  final String title;
  final List<Widget> slivers;
  final List<Widget> actions;
  final Widget? leading;
  final bool showBack;
  final Widget? bottomBar;
  final ScrollController? controller;
  final Future<void> Function()? onRefresh;

  const LargeTitlePage({
    super.key,
    required this.title,
    required this.slivers,
    this.actions = const [],
    this.leading,
    this.showBack = true,
    this.bottomBar,
    this.controller,
    this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final scroll = CustomScrollView(
      controller: controller,
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      slivers: [
        largeNavBar(context, title: title, actions: actions, leading: leading, showBack: showBack),
        if (onRefresh != null) CupertinoSliverRefreshControl(onRefresh: onRefresh),
        const SliverToBoxAdapter(child: SizedBox(height: Gap.s)),
        ...slivers,
        SliverToBoxAdapter(child: SizedBox(height: Gap.xxl + MediaQuery.of(context).padding.bottom)),
      ],
    );
    return Scaffold(
      backgroundColor: T.bg,
      body: scroll,
      bottomNavigationBar: bottomBar,
    );
  }
}

/// A regular page with a small centred title (for pickers and forms).
class IosPage extends StatelessWidget {
  final String title;
  final Widget body;
  final List<Widget> actions;
  final Widget? bottomBar;
  final Widget? leading;
  const IosPage({super.key, required this.title, required this.body, this.actions = const [], this.bottomBar, this.leading});

  @override
  Widget build(BuildContext context) {
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    return Scaffold(
      backgroundColor: T.bg,
      appBar: CupertinoNavigationBar(
        middle: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        leading: leading ?? (canPop ? const IosBackButton() : null),
        automaticallyImplyLeading: false,
        transitionBetweenRoutes: false,
        backgroundColor: T.bar,
        border: Border(bottom: BorderSide(color: T.separator.withValues(alpha: 0.6), width: 0.5)),
        padding: const EdgeInsetsDirectional.only(start: 4, end: 8),
        trailing: actions.isEmpty ? null : Row(mainAxisSize: MainAxisSize.min, children: actions),
      ),
      body: body,
      bottomNavigationBar: bottomBar,
    );
  }
}

/// "‹ Back" in the tint colour.
class IosBackButton extends StatelessWidget {
  final String label;
  const IosBackButton({super.key, this.label = 'Back'});

  @override
  Widget build(BuildContext context) {
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(44, 44),
      onPressed: () => Navigator.of(context).maybePop(),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(CupertinoIcons.back, color: T.tint, size: 28),
        Flexible(child: Text(label, style: TS.body.copyWith(color: T.tint), overflow: TextOverflow.ellipsis)),
      ]),
    );
  }
}

/// A round icon button for nav bars (e.g. ⊕, …).
class NavIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color? color;
  const NavIconButton({super.key, required this.icon, this.onPressed, this.tooltip, this.color});

  @override
  Widget build(BuildContext context) {
    final b = CupertinoButton(
      padding: const EdgeInsets.all(6),
      minimumSize: const Size(40, 40),
      onPressed: onPressed == null
          ? null
          : () {
              haptic();
              onPressed!();
            },
      child: Icon(icon, color: onPressed == null ? T.label3 : (color ?? T.tint), size: 25),
    );
    return tooltip == null ? b : Tooltip(message: tooltip!, child: b);
  }
}

// ----------------------------------------------------------------------------
// Inset grouped lists (iOS Settings style)
// ----------------------------------------------------------------------------

class Section extends StatelessWidget {
  final String? header;
  final String? footer;
  final List<Widget> children;
  final EdgeInsets margin;
  final double dividerIndent;
  final Widget? headerTrailing;

  const Section({
    super.key,
    this.header,
    this.footer,
    required this.children,
    this.margin = const EdgeInsets.fromLTRB(Gap.page, Gap.s, Gap.page, Gap.xl),
    this.dividerIndent = 16,
    this.headerTrailing,
  });

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      items.add(children[i]);
      if (i < children.length - 1) {
        items.add(Padding(
          padding: EdgeInsets.only(left: dividerIndent),
          child: Container(height: 0.5, color: T.separator),
        ));
      }
    }
    return Padding(
      padding: margin,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (header != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, 7),
            child: Row(children: [
              Expanded(child: Text(header!.toUpperCase(), style: TS.sectionHeader)),
              if (headerTrailing != null) headerTrailing!,
            ]),
          ),
        ClipRRect(
          borderRadius: BorderRadius.circular(R.group),
          child: Material(color: T.card, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: items)),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, 7, Gap.l, 0),
            child: Text(footer!, style: TS.footnote),
          ),
      ]),
    );
  }
}

/// A rounded-square coloured icon, like the ones in iOS Settings.
class IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  const IconBadge(this.icon, this.color, {super.key, this.size = 30});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(size * 0.23)),
      child: Icon(icon, color: Colors.white, size: size * 0.62),
    );
  }
}

class Tile extends StatelessWidget {
  final IconData? icon;
  final Color? iconColor;
  final Widget? leading;
  final String title;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool chevron;
  final bool destructive;
  final bool tinted;
  final int subtitleLines;

  const Tile({
    super.key,
    this.icon,
    this.iconColor,
    this.leading,
    required this.title,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.chevron = false,
    this.destructive = false,
    this.tinted = false,
    this.subtitleLines = 2,
  });

  @override
  Widget build(BuildContext context) {
    final color = destructive ? T.red : (tinted ? T.tint : T.label);
    return InkWell(
      onTap: onTap == null
          ? null
          : () {
              haptic();
              onTap!();
            },
      onLongPress: onLongPress == null
          ? null
          : () {
              HapticFeedback.mediumImpact();
              onLongPress!();
            },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Row(children: [
            if (leading != null) ...[leading!, const SizedBox(width: 14)],
            if (leading == null && icon != null) ...[IconBadge(icon!, iconColor ?? T.tint), const SizedBox(width: 14)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title, style: TS.body.copyWith(color: color), maxLines: 2, overflow: TextOverflow.ellipsis),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: TS.footnote, maxLines: subtitleLines, overflow: TextOverflow.ellipsis),
                ],
              ]),
            ),
            if (value != null) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(value!, style: TS.body.copyWith(color: T.label2), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            if (chevron) ...[
              const SizedBox(width: 6),
              Icon(CupertinoIcons.chevron_forward, size: 18, color: T.label3),
            ],
          ]),
        ),
      ),
    );
  }
}

class SwitchTile extends StatelessWidget {
  final IconData? icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  const SwitchTile({super.key, this.icon, this.iconColor, required this.title, this.subtitle, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Tile(
      icon: icon,
      iconColor: iconColor,
      title: title,
      subtitle: subtitle,
      subtitleLines: 3,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      trailing: CupertinoSwitch(value: value, activeTrackColor: T.green, onChanged: onChanged),
    );
  }
}

class CheckTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool checked;
  final VoidCallback onTap;
  const CheckTile({super.key, required this.title, this.subtitle, required this.checked, required this.onTap});

  @override
  Widget build(BuildContext context) => Tile(
        title: title,
        subtitle: subtitle,
        onTap: onTap,
        trailing: AnimatedOpacity(
          duration: const Duration(milliseconds: 120),
          opacity: checked ? 1 : 0,
          child: Icon(CupertinoIcons.checkmark_alt, color: T.tint, size: 22),
        ),
      );
}

// ----------------------------------------------------------------------------
// Cards, buttons, small parts
// ----------------------------------------------------------------------------

class IosCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets margin;
  final Color? color;
  final Gradient? gradient;
  final VoidCallback? onTap;
  final double radius;
  const IosCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = EdgeInsets.zero,
    this.color,
    this.gradient,
    this.onTap,
    this.radius = R.card,
  });

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: gradient == null ? (color ?? T.card) : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: T.dark
            ? null
            : [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 12, offset: const Offset(0, 3))],
      ),
      child: child,
    );
    return Padding(
      padding: margin,
      child: onTap == null ? box : Pressable(onTap: onTap!, child: box),
    );
  }
}

/// Scales down slightly while pressed (iOS-like button feel).
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const Pressable({super.key, required this.child, required this.onTap, this.onLongPress});

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: () {
        haptic();
        widget.onTap();
      },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              HapticFeedback.mediumImpact();
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: _down ? 0.97 : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          opacity: _down ? 0.85 : 1,
          duration: const Duration(milliseconds: 110),
          child: widget.child,
        ),
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;
  final Color? color;
  final bool filled;
  const PrimaryButton(this.label, {super.key, this.icon, this.onPressed, this.busy = false, this.color, this.filled = true});

  @override
  Widget build(BuildContext context) {
    final c = color ?? T.tint;
    final enabled = onPressed != null && !busy;
    return Pressable(
      onTap: enabled ? onPressed! : () {},
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: 50,
        decoration: BoxDecoration(
          color: filled ? (enabled ? c : T.fill) : c.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(R.group),
        ),
        alignment: Alignment.center,
        child: busy
            ? CupertinoActivityIndicator(color: filled ? Colors.white : c)
            : Row(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) ...[
                  Icon(icon, size: 19, color: filled ? (enabled ? Colors.white : T.label3) : c),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(label,
                      overflow: TextOverflow.ellipsis,
                      style: TS.headline.copyWith(color: filled ? (enabled ? Colors.white : T.label3) : c)),
                ),
              ]),
      ),
    );
  }
}

/// Bottom area for a primary action (sits above the home indicator).
class BottomActionBar extends StatelessWidget {
  final List<Widget> children;
  const BottomActionBar({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gap.page, Gap.s, Gap.page, Gap.m),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    );
  }
}

class Chip2 extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool selected;
  final Color? color;
  const Chip2(this.label, {super.key, this.icon, this.onTap, this.selected = false, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? T.tint;
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: selected ? c : T.card,
        borderRadius: BorderRadius.circular(R.pill),
        border: Border.all(color: selected ? c : T.separator, width: 0.8),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 15, color: selected ? Colors.white : c), const SizedBox(width: 6)],
        Flexible(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TS.subhead.copyWith(fontWeight: FontWeight.w500, color: selected ? Colors.white : T.label)),
        ),
      ]),
    );
    return onTap == null ? child : Pressable(onTap: onTap!, child: child);
  }
}

/// iOS segmented control with app colours.
class Segmented<K extends Object> extends StatelessWidget {
  final Map<K, Widget> children;
  final K value;
  final ValueChanged<K> onChanged;
  const Segmented({super.key, required this.children, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return CupertinoSlidingSegmentedControl<K>(
      groupValue: value,
      backgroundColor: T.fill,
      thumbColor: T.dark ? const Color(0xFF636366) : Colors.white,
      padding: const EdgeInsets.all(2),
      children: {
        for (final e in children.entries)
          e.key: DefaultTextStyle(
            style: TS.footnoteStrong.copyWith(color: T.label),
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: e.value),
          ),
      },
      onValueChanged: (v) {
        if (v == null) return;
        haptic();
        onChanged(v);
      },
    );
  }
}

/// Segmented control with fully rounded (pill) ends and a sliding thumb.
class PillSegmented<K extends Object> extends StatelessWidget {
  final Map<K, Widget> children;
  final K value;
  final ValueChanged<K> onChanged;
  final double height;
  const PillSegmented({super.key, required this.children, required this.value, required this.onChanged, this.height = 34});

  @override
  Widget build(BuildContext context) {
    final keys = children.keys.toList();
    final index = keys.indexOf(value).clamp(0, keys.length - 1);
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      final segW = (w - 4) / keys.length;
      return Container(
        height: height,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: T.fill, borderRadius: BorderRadius.circular(height / 2)),
        child: Stack(children: [
          AnimatedPositioned(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            left: segW * index,
            top: 0,
            bottom: 0,
            width: segW,
            child: Container(
              decoration: BoxDecoration(
                color: T.dark ? const Color(0xFF636366) : Colors.white,
                borderRadius: BorderRadius.circular(height / 2),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.10), blurRadius: 6, offset: const Offset(0, 2))],
              ),
            ),
          ),
          Row(children: [
            for (final k in keys)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (k == value) return;
                    haptic();
                    onChanged(k);
                  },
                  child: Center(
                    child: IconTheme(
                      data: IconThemeData(color: k == value ? T.label : T.label2, size: 18),
                      child: DefaultTextStyle(style: TS.footnoteStrong.copyWith(color: T.label), child: children[k]!),
                    ),
                  ),
                ),
              ),
          ]),
        ]),
      );
    });
  }
}

/// A settings group that folds: a tappable header row (icon, title, one-line state,
/// turning chevron) and its content below when open.
class CollapsibleGroup extends StatefulWidget {
  final String title;
  final String? summary;
  final IconData icon;
  final Color color;
  final bool initiallyOpen;
  final Widget child;
  const CollapsibleGroup({
    super.key,
    required this.title,
    required this.icon,
    required this.color,
    required this.child,
    this.summary,
    this.initiallyOpen = false,
  });

  @override
  State<CollapsibleGroup> createState() => _CollapsibleGroupState();
}

class _CollapsibleGroupState extends State<CollapsibleGroup> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(Gap.page, Gap.s, Gap.page, Gap.s),
        child: Pressable(
          onTap: () {
            haptic();
            setState(() => _open = !_open);
          },
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
            decoration: BoxDecoration(color: T.card, borderRadius: BorderRadius.circular(R.group)),
            child: Row(children: [
              IconBadge(widget.icon, widget.color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(widget.title, style: TS.headline),
                  if (widget.summary != null && widget.summary!.isNotEmpty)
                    Text(widget.summary!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TS.footnote.copyWith(color: T.label2)),
                ]),
              ),
              AnimatedRotation(
                turns: _open ? 0.25 : 0,
                duration: const Duration(milliseconds: 200),
                child: Icon(CupertinoIcons.chevron_right, size: 16, color: T.label3),
              ),
            ]),
          ),
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: _open ? widget.child : const SizedBox(width: double.infinity),
      ),
    ]);
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final List<Widget> actions;
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(color: T.tint.withValues(alpha: 0.12), shape: BoxShape.circle),
          child: Icon(icon, size: 36, color: T.tint),
        ),
        const SizedBox(height: 16),
        Text(title, style: TS.title3, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(message, style: TS.subhead.copyWith(color: T.label2, height: 1.4), textAlign: TextAlign.center),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 20),
          for (final a in actions) Padding(padding: const EdgeInsets.only(bottom: 10), child: a),
        ],
      ]),
    );
  }
}

/// Frosted glass, like iOS bars.
class Glass extends StatelessWidget {
  final Widget child;
  final BorderRadius? radius;
  final Color? color;
  const Glass({super.key, required this.child, this.radius, this.color});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: radius ?? BorderRadius.zero,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(color: color ?? T.bar, child: child),
      ),
    );
  }
}

/// A full-screen "working…" cover with a spinner.
/// Full-screen "working" card. AI work (labels starting with ✨) gets a glowing,
/// breathing sparkle and a hint that it can take a moment; other work a spinner.
class BusyOverlay extends StatefulWidget {
  final String? label;
  const BusyOverlay({super.key, this.label});

  @override
  State<BusyOverlay> createState() => _BusyOverlayState();
}

class _BusyOverlayState extends State<BusyOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final raw = (widget.label ?? 'Loading…').trim();
    final isAi = raw.startsWith('✨');
    final text = raw.replaceFirst('✨', '').trim();
    // "… 3/7" at the end → a progress bar.
    final m = RegExp(r'(\d+)/(\d+)$').firstMatch(text);
    final progress = m == null ? null : int.parse(m.group(1)!) / int.parse(m.group(2)!).clamp(1, 1 << 30);
    final title = m == null ? text : text.substring(0, m.start).trim();
    return Positioned.fill(
      child: AbsorbPointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 220),
          builder: (context, t, child) => Opacity(opacity: t, child: child),
          child: Container(
            color: Colors.black.withValues(alpha: T.dark ? 0.45 : 0.22),
            alignment: Alignment.center,
            child: Glass(
              radius: BorderRadius.circular(22),
              child: Container(
                width: 250,
                padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (isAi)
                    AnimatedBuilder(
                      animation: _pulse,
                      builder: (context, _) {
                        final v = Curves.easeInOut.transform(_pulse.value);
                        return Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF7C5CFF), Color(0xFF0A84FF)],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF7C5CFF).withValues(alpha: 0.25 + 0.30 * v),
                                blurRadius: 12 + 14 * v,
                                spreadRadius: 1 + 3 * v,
                              ),
                            ],
                          ),
                          child: Transform.scale(
                            scale: 0.92 + 0.12 * v,
                            child: const Icon(CupertinoIcons.sparkles, color: Colors.white, size: 28),
                          ),
                        );
                      },
                    )
                  else
                    const SizedBox(height: 40, child: CupertinoActivityIndicator(radius: 14)),
                  const SizedBox(height: 16),
                  Text(title.isEmpty ? 'Working…' : title,
                      textAlign: TextAlign.center, style: TS.subheadStrong.copyWith(color: T.label, height: 1.3)),
                  if (isAi) ...[
                    const SizedBox(height: 4),
                    Text('AI is on it. This can take a moment.',
                        textAlign: TextAlign.center, style: TS.footnote.copyWith(color: T.label2)),
                  ],
                  if (progress != null) ...[
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(R.pill),
                      child: LinearProgressIndicator(
                        value: progress.clamp(0.0, 1.0),
                        minHeight: 5,
                        backgroundColor: T.fill,
                        valueColor: const AlwaysStoppedAnimation(Color(0xFF7C5CFF)),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text('Part ${m!.group(1)} of ${m.group(2)}', style: TS.caption2),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------------------
// Dialogs and sheets (iOS style)
// ----------------------------------------------------------------------------

CupertinoThemeData _cupertinoTheme() =>
    CupertinoThemeData(brightness: T.dark ? Brightness.dark : Brightness.light, primaryColor: T.tint);

Future<bool> showIosConfirm(
  BuildContext context, {
  required String title,
  String? message,
  String confirm = 'OK',
  String cancel = 'Cancel',
  bool destructive = false,
}) async {
  final r = await showCupertinoDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (c) => CupertinoTheme(
      data: _cupertinoTheme(),
      child: CupertinoAlertDialog(
        title: Text(title),
        content: message == null ? null : Padding(padding: const EdgeInsets.only(top: 4), child: Text(message)),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(c, false), child: Text(cancel)),
          CupertinoDialogAction(
            isDefaultAction: !destructive,
            isDestructiveAction: destructive,
            onPressed: () => Navigator.pop(c, true),
            child: Text(confirm),
          ),
        ],
      ),
    ),
  );
  return r == true;
}

Future<void> showIosAlert(BuildContext context, {required String title, String? message}) {
  return showCupertinoDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (c) => CupertinoTheme(
      data: _cupertinoTheme(),
      child: CupertinoAlertDialog(
        title: Text(title),
        content: message == null ? null : Padding(padding: const EdgeInsets.only(top: 4), child: Text(message)),
        actions: [CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    ),
  );
}

/// Asks for a line of text. Returns null when cancelled.
Future<String?> showIosPrompt(
  BuildContext context, {
  required String title,
  String? message,
  String initial = '',
  String placeholder = '',
  String confirm = 'Save',
}) {
  final ctl = TextEditingController(text: initial);
  return showCupertinoDialog<String>(
    context: context,
    barrierDismissible: true,
    builder: (c) => CupertinoTheme(
      data: _cupertinoTheme(),
      child: CupertinoAlertDialog(
        title: Text(title),
        content: Column(children: [
          if (message != null) Padding(padding: const EdgeInsets.only(top: 4, bottom: 8), child: Text(message)),
          const SizedBox(height: 8),
          CupertinoTextField(
            controller: ctl,
            autofocus: true,
            placeholder: placeholder,
            clearButtonMode: OverlayVisibilityMode.editing,
            onSubmitted: (v) => Navigator.pop(c, v),
          ),
        ]),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(c, ctl.text), child: Text(confirm)),
        ],
      ),
    ),
  );
}

class SheetAction<R> {
  final String label;
  final R value;
  final IconData? icon;
  final bool destructive;
  final bool isDefault;
  const SheetAction(this.label, this.value, {this.icon, this.destructive = false, this.isDefault = false});
}

/// iOS action sheet. Returns the chosen action's value, or null.
Future<R?> showIosActionSheet<R>(
  BuildContext context, {
  String? title,
  String? message,
  required List<SheetAction<R>> actions,
}) {
  return showCupertinoModalPopup<R>(
    context: context,
    builder: (c) => CupertinoTheme(
      data: _cupertinoTheme(),
      child: CupertinoActionSheet(
        title: title == null ? null : Text(title),
        message: message == null ? null : Text(message),
        actions: [
          for (final a in actions)
            CupertinoActionSheetAction(
              isDestructiveAction: a.destructive,
              isDefaultAction: a.isDefault,
              onPressed: () => Navigator.pop(c, a.value),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (a.icon != null) ...[
                  Icon(a.icon, size: 20, color: a.destructive ? T.red : T.tint),
                  const SizedBox(width: 10),
                ],
                Flexible(child: Text(a.label, overflow: TextOverflow.ellipsis)),
              ]),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
      ),
    ),
  );
}

/// A rounded bottom sheet with a grabber, sized to its content.
Future<R?> showIosSheet<R>(BuildContext context, {required WidgetBuilder builder, bool expand = false}) {
  return showModalBottomSheet<R>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: T.bg,
    builder: (c) => expand
        ? FractionallySizedBox(heightFactor: 0.92, child: builder(c))
        : Padding(padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom), child: builder(c)),
  );
}

/// iOS wheel date (or date + time) picker in a sheet with Cancel / Done.
Future<DateTime?> showIosDatePicker(
  BuildContext context, {
  DateTime? initial,
  DateTime? min,
  DateTime? max,
  bool withTime = false,
  String title = 'Choose a Date',
}) {
  var value = initial ?? DateTime.now();
  if (min != null && value.isBefore(min)) value = min;
  if (max != null && value.isAfter(max)) value = max;
  if (!withTime) value = DateTime(value.year, value.month, value.day);
  final lo = min == null ? null : (withTime ? min : DateTime(min.year, min.month, min.day));
  final hi = max == null ? null : (withTime ? max : DateTime(max.year, max.month, max.day, 23, 59));
  return showModalBottomSheet<DateTime>(
    context: context,
    backgroundColor: T.card,
    showDragHandle: false,
    useSafeArea: true,
    builder: (c) => CupertinoTheme(
      data: AppTheme.cupertino(),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.s, Gap.s, Gap.s, 0),
            child: Row(children: [
              CupertinoButton(onPressed: () => Navigator.pop(c), child: Text('Cancel', style: TS.body.copyWith(color: T.tint))),
              Expanded(child: Text(title, style: TS.headline, textAlign: TextAlign.center)),
              CupertinoButton(
                onPressed: () => Navigator.pop(c, value),
                child: Text('Done', style: TS.headline.copyWith(color: T.tint)),
              ),
            ]),
          ),
          SizedBox(
            height: 216,
            child: CupertinoDatePicker(
              mode: withTime ? CupertinoDatePickerMode.dateAndTime : CupertinoDatePickerMode.date,
              initialDateTime: value,
              minimumDate: lo,
              maximumDate: hi,
              use24hFormat: true,
              onDateTimeChanged: (d) => value = d,
            ),
          ),
          const SizedBox(height: Gap.s),
        ]),
      ),
    ),
  );
}
