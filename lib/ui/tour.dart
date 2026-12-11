import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:get_storage/get_storage.dart';

/// First-run tour: dims the screen, spotlights one control at a time with a pulsing
/// ring and explains it in a card (Next / Back / Skip). Steps whose control isn't on
/// screen are skipped, so the same tour fits the empty start screen and a chart.
class WalkthroughStep {
  const WalkthroughStep({
    required this.title,
    required this.body,
    this.targetKey,
    this.icon,
    this.skipIfTargetMissing = true,
    this.spotlightPadding = 8,
    this.circular = false,
  });

  final GlobalKey? targetKey;
  final String title;
  final String body;
  final IconData? icon;
  final bool skipIfTargetMissing;
  final double spotlightPadding;
  final bool circular;
}

/// The controls the tour points at (one app screen at a time, so shared keys).
class TourKeys {
  TourKeys._();
  static final menu = GlobalKey(debugLabel: 'tour_menu');
  static final askAi = GlobalKey(debugLabel: 'tour_ask');
  static final tellAi = GlobalKey(debugLabel: 'tour_tell');
  static final importFile = GlobalKey(debugLabel: 'tour_file');
  static final importSms = GlobalKey(debugLabel: 'tour_sms');
  static final chartTitle = GlobalKey(debugLabel: 'tour_title');
  static final chartMenu = GlobalKey(debugLabel: 'tour_chart_menu');
  static final currency = GlobalKey(debugLabel: 'tour_currency');
  static final periods = GlobalKey(debugLabel: 'tour_periods');
  static final chart = GlobalKey(debugLabel: 'tour_chart');
  static final views = GlobalKey(debugLabel: 'tour_views');
  static final categories = GlobalKey(debugLabel: 'tour_categories');
  static final tiles = GlobalKey(debugLabel: 'tour_tiles');
}

/// Wraps [child] so the tour can find it (adds no layout of its own).
Widget tourTarget(GlobalKey key, Widget child) => KeyedSubtree(key: key, child: child);

class OnboardingWalkthrough {
  OnboardingWalkthrough._();

  static bool _isShowing = false;
  static bool get isShowing => _isShowing;

  /// [tour]: 'start' (first screen) or 'chart' (first chart).
  static bool hasCompleted(String tour) => GetStorage().read('tour_done_$tour') == true;

  static Future<void> markCompleted(String tour) => GetStorage().write('tour_done_$tour', true);

  /// Shows both tours again (Settings → Show App Tour).
  static Future<void> reset() async {
    await GetStorage().remove('tour_done_start');
    await GetStorage().remove('tour_done_chart');
  }

  static Future<void> show(
    BuildContext context, {
    required String tour,
    required List<WalkthroughStep> steps,
    Color accent = const Color(0xFF7C5CFF),
    Color surface = const Color(0xFF1C1C1E),
  }) async {
    if (_isShowing || steps.isEmpty) return;
    _isShowing = true;
    try {
      await Navigator.of(context).push(PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: false,
        transitionDuration: const Duration(milliseconds: 250),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, __, ___) => _WalkthroughOverlay(steps: steps, accent: accent, surface: surface),
        transitionsBuilder: (_, animation, __, child) => FadeTransition(opacity: animation, child: child),
      ));
    } finally {
      _isShowing = false;
      await markCompleted(tour);
    }
  }
}

class _WalkthroughOverlay extends StatefulWidget {
  const _WalkthroughOverlay({required this.steps, required this.accent, required this.surface});

  final List<WalkthroughStep> steps;
  final Color accent;
  final Color surface;

  @override
  State<_WalkthroughOverlay> createState() => _WalkthroughOverlayState();
}

class _WalkthroughOverlayState extends State<_WalkthroughOverlay> with TickerProviderStateMixin {
  late final AnimationController _move = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  late final Ticker _tracker;

  int _index = 0;
  Rect? _fromRect; // spotlight rect at the start of the current transition
  Rect? _targetRect; // live rect of the current target (tracked every frame)
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tracker = createTicker((_) => _trackTarget())..start();
    final first = _nextAvailable(0, 1);
    _index = first ?? 0;
    WidgetsBinding.instance.addPostFrameCallback((_) => _goTo(_index, animateFrom: null));
  }

  @override
  void dispose() {
    _tracker.dispose();
    _move.dispose();
    _pulse.dispose();
    super.dispose();
  }

  WalkthroughStep get _step => widget.steps[_index];

  Rect? _rectFor(WalkthroughStep step) {
    final ctx = step.targetKey?.currentContext;
    if (ctx == null) return null;
    final ro = ctx.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize || ro.size.isEmpty) return null;
    final topLeft = ro.localToGlobal(Offset.zero);
    return (topLeft & ro.size).inflate(step.spotlightPadding);
  }

  bool _isAvailable(WalkthroughStep step) => step.targetKey == null || !step.skipIfTargetMissing || _rectFor(step) != null;

  /// Finds the next step index (in [direction]) whose target is available.
  int? _nextAvailable(int from, int direction) {
    for (var i = from; i >= 0 && i < widget.steps.length; i += direction) {
      if (_isAvailable(widget.steps[i])) return i;
    }
    return null;
  }

  void _trackTarget() {
    if (!mounted) return;
    final rect = _rectFor(_step);
    if (rect != _targetRect) setState(() => _targetRect = rect);
  }

  Rect? get _displayRect {
    final to = _targetRect;
    final from = _fromRect;
    if (to == null) return null;
    if (from == null) return to;
    return Rect.lerp(from, to, Curves.easeInOutCubic.transform(_move.value));
  }

  Future<void> _goTo(int index, {required Rect? animateFrom}) async {
    if (!mounted) return;
    _busy = true;
    final step = widget.steps[index];
    final ctx = step.targetKey?.currentContext;
    if (ctx != null) {
      try {
        await Scrollable.ensureVisible(ctx, alignment: 0.35, duration: const Duration(milliseconds: 350), curve: Curves.easeInOut);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _index = index;
      _fromRect = animateFrom;
      _targetRect = _rectFor(step);
    });
    _move.forward(from: 0);
    _busy = false;
  }

  void _next() {
    if (_busy) return;
    final next = _nextAvailable(_index + 1, 1);
    if (next == null) {
      _finish();
    } else {
      _goTo(next, animateFrom: _displayRect);
    }
  }

  void _back() {
    if (_busy) return;
    final prev = _nextAvailable(_index - 1, -1);
    if (prev != null) _goTo(prev, animateFrom: _displayRect);
  }

  void _finish() {
    if (mounted) Navigator.of(context).maybePop();
  }

  int get _visibleCount => widget.steps.where(_isAvailable).length;
  int get _visiblePosition => widget.steps.take(_index + 1).where(_isAvailable).length;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size;
    final isLast = _nextAvailable(_index + 1, 1) == null;
    final isFirst = _nextAvailable(_index - 1, -1) == null;

    return Material(
      type: MaterialType.transparency,
      child: AnimatedBuilder(
        animation: Listenable.merge([_move, _pulse]),
        builder: (context, _) {
          final hole = _displayRect;
          return Stack(
            children: [
              // Dimmed backdrop with spotlight cut-out. Absorbs taps on the app;
              // tapping inside the spotlight advances the tour.
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) {
                    if (hole != null && hole.contains(details.globalPosition)) _next();
                  },
                  child: CustomPaint(
                    painter: _SpotlightPainter(hole: hole, circular: _step.circular, pulse: _pulse.value, accent: widget.accent),
                  ),
                ),
              ),
              _buildCard(context, size, media.padding, hole, isFirst, isLast),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCard(BuildContext context, Size size, EdgeInsets safe, Rect? hole, bool isFirst, bool isLast) {
    const margin = 16.0;
    const gap = 14.0;
    final cardWidth = math.min(size.width - margin * 2, 360.0);
    final step = _step;

    final card = TweenAnimationBuilder<double>(
      key: ValueKey(_index),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, (1 - t) * 12), child: child)),
      child: Container(
        width: cardWidth,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
        decoration: BoxDecoration(
          color: widget.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: widget.accent.withValues(alpha: 0.45)),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 24, offset: const Offset(0, 10))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (step.icon != null) ...[
                  Container(
                    width: 30, height: 30,
                    decoration: BoxDecoration(color: widget.accent.withValues(alpha: 0.15), shape: BoxShape.circle),
                    child: Icon(step.icon, color: widget.accent, size: 17),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(child: Text(step.title, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700))),
                Text('$_visiblePosition / $_visibleCount', style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 11, fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 10),
            Text(step.body, style: TextStyle(color: Colors.white.withValues(alpha: 0.82), fontSize: 13, height: 1.4)),
            const SizedBox(height: 12),
            _buildDots(),
            const SizedBox(height: 6),
            Row(
              children: [
                if (!isLast)
                  TextButton(
                    onPressed: _finish,
                    style: TextButton.styleFrom(foregroundColor: Colors.white.withValues(alpha: 0.6), padding: const EdgeInsets.symmetric(horizontal: 8)),
                    child: const Text('Skip tour'),
                  ),
                const Spacer(),
                if (!isFirst)
                  TextButton(
                    onPressed: _back,
                    style: TextButton.styleFrom(foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 12)),
                    child: const Text('Back'),
                  ),
                const SizedBox(width: 4),
                ElevatedButton(
                  onPressed: _next,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: widget.accent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                  ),
                  child: Text(isLast ? "Let's go" : 'Next'),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    if (hole == null) {
      return Center(child: card);
    }

    final left = (hole.center.dx - cardWidth / 2).clamp(margin, math.max(margin, size.width - cardWidth - margin)).toDouble();
    final spaceBelow = size.height - safe.bottom - hole.bottom;
    final spaceAbove = hole.top - safe.top;
    const neededSpace = 230.0;

    if (spaceBelow >= neededSpace) {
      return Positioned(left: left, top: hole.bottom + gap, child: card);
    }
    if (spaceAbove >= neededSpace) {
      return Positioned(left: left, bottom: size.height - hole.top + gap, child: card);
    }
    // Large target (e.g. the preview): float the card over the bottom of the screen.
    return Positioned(left: left, bottom: safe.bottom + margin, child: card);
  }

  Widget _buildDots() {
    final total = _visibleCount;
    final current = _visiblePosition - 1;
    return Row(
      children: [
        for (var i = 0; i < total; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            margin: const EdgeInsets.only(right: 5),
            width: i == current ? 18 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: i == current ? widget.accent : Colors.white.withValues(alpha: i < current ? 0.5 : 0.2),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  _SpotlightPainter({required this.hole, required this.circular, required this.pulse, required this.accent});

  final Rect? hole;
  final bool circular;
  final double pulse;
  final Color accent;

  RRect _shape(Rect r) {
    if (circular) {
      final d = math.max(r.width, r.height);
      final sq = Rect.fromCenter(center: r.center, width: d, height: d);
      return RRect.fromRectAndRadius(sq, Radius.circular(d / 2));
    }
    return RRect.fromRectAndRadius(r, const Radius.circular(14));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final backdrop = Paint()..color = Colors.black.withValues(alpha: 0.72);
    final full = Path()..addRect(Offset.zero & size);
    final h = hole;
    if (h == null) {
      canvas.drawPath(full, backdrop);
      return;
    }
    final shape = _shape(h);
    canvas.drawPath(Path.combine(PathOperation.difference, full, Path()..addRRect(shape)), backdrop);

    // Solid accent ring around the spotlight.
    canvas.drawRRect(shape, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = accent);

    // Expanding, fading pulse ring to draw the eye.
    final grow = 4 + pulse * 14;
    canvas.drawRRect(shape.inflate(grow), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = accent.withValues(alpha: (1 - pulse) * 0.6));
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) => old.hole != hole || old.pulse != pulse || old.circular != circular || old.accent != accent;
}
