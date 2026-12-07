import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../ai/rag/ledger.dart';
import '../ai/rag/retriever.dart';
import '../theme.dart';
import '../ui/ios.dart';

/// The numbers at the top of Overview: this month's spending and pace,
/// categories, what's coming up. Computed from the open chart.
class InsightsData {
  final DateTime month;
  final bool current;
  final double spent;
  final double spentBefore; // same days of the previous month
  final double income;
  final double today;
  final double week;
  final int count;
  final List<MapEntry<String, double>> categories;
  final Txn? biggest;
  final List<RecurringItem> upcoming;
  final List<double> daily; // spending per day of the month so far

  const InsightsData({
    required this.month,
    required this.current,
    required this.spent,
    required this.spentBefore,
    required this.income,
    required this.today,
    required this.week,
    required this.count,
    required this.categories,
    required this.biggest,
    required this.upcoming,
    required this.daily,
  });

  static InsightsData? compute(Ledger l, DateTime now) {
    if (!l.hasMoneyFlow) return null;
    final debits = l.txns.where((t) => t.isDebit).toList();
    if (debits.isEmpty) return null;
    final thisMonth = DateTime(now.year, now.month, 1);
    final hasNow = l.txns.any((t) => !t.date.isBefore(thisMonth) && t.date.isBefore(DateTime(now.year, now.month + 1, 1)));
    final ref = hasNow ? now : l.last!;
    final mStart = DateTime(ref.year, ref.month, 1);
    final mEnd = DateTime(ref.year, ref.month + 1, 1);
    final prevStart = DateTime(ref.year, ref.month - 1, 1);
    // Compare like with like: the first N days of last month when this month isn't over.
    final dayCut = hasNow ? DateTime(prevStart.year, prevStart.month, now.day + 1) : mStart;
    final prevEnd = dayCut.isAfter(mStart) ? mStart : dayCut;

    double sum(Iterable<Txn> x) => x.fold(0.0, (a, t) => a + t.amount);
    final inMonth = l.txns.where((t) => !t.date.isBefore(mStart) && t.date.isBefore(mEnd)).toList();
    final spentList = inMonth.where((t) => t.isDebit).toList();
    final spent = sum(spentList);
    final before = sum(debits.where((t) => !t.date.isBefore(prevStart) && t.date.isBefore(prevEnd)));
    final income = sum(inMonth.where((t) => t.isCredit));

    final day0 = DateTime(now.year, now.month, now.day);
    final monday = day0.subtract(Duration(days: now.weekday - 1));
    final today = hasNow ? sum(debits.where((t) => !t.date.isBefore(day0))) : 0.0;
    final week = hasNow ? sum(debits.where((t) => !t.date.isBefore(monday))) : 0.0;

    final cats = <String, double>{};
    for (final t in spentList) {
      cats[t.category] = (cats[t.category] ?? 0) + t.amount;
    }
    final catList = cats.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    Txn? big;
    for (final t in spentList) {
      if (big == null || t.amount > big.amount) big = t;
    }

    final days = hasNow ? now.day : DateTime(ref.year, ref.month + 1, 0).day;
    final daily = List<double>.filled(days, 0);
    for (final t in spentList) {
      final i = t.date.day - 1;
      if (i >= 0 && i < days) daily[i] += t.amount;
    }

    final rec = Retriever.recurring(debits, now)
        .where((r) => r.next != null && !r.next!.isBefore(day0) && r.next!.difference(day0).inDays <= 14)
        .toList()
      ..sort((a, b) => a.next!.compareTo(b.next!));

    return InsightsData(
      month: mStart,
      current: hasNow,
      spent: spent,
      spentBefore: before,
      income: income,
      today: today,
      week: week,
      count: spentList.length,
      categories: catList,
      biggest: big,
      upcoming: rec,
      daily: daily,
    );
  }
}

class InsightsHeader extends StatelessWidget {
  final InsightsData d;
  final ValueChanged<String> onAsk;
  const InsightsHeader({super.key, required this.d, required this.onAsk});

  String get _monthName => DateFormat('MMMM').format(d.month);
  String get _period => d.current ? 'this month' : 'in ${DateFormat('MMMM yyyy').format(d.month)}';

  @override
  Widget build(BuildContext context) {
    final delta = d.spentBefore > 0 ? (d.spent - d.spentBefore) / d.spentBefore : null;
    final less = delta != null && delta <= 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // ---------- hero ----------
      IosCard(
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        radius: 22,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: T.dark
              ? const [Color(0xFF1F3A8A), Color(0xFF3B1F7A)]
              : const [Color(0xFF2563EB), Color(0xFF7C3AED)],
        ),
        onTap: () => onAsk('Where did my money go $_period?'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(d.current ? 'Spent this month' : 'Spent in $_monthName',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 15, fontWeight: FontWeight.w500)),
            const Spacer(),
            Icon(CupertinoIcons.sparkles, color: Colors.white.withValues(alpha: 0.85), size: 18),
          ]),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(Money.fmt(d.spent, decimals: 0),
                style: const TextStyle(
                    color: Colors.white, fontSize: 40, fontWeight: FontWeight.w700, letterSpacing: -1.2, height: 1.1)),
          ),
          const SizedBox(height: 10),
          if (delta != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(less ? CupertinoIcons.arrow_down_right : CupertinoIcons.arrow_up_right, color: Colors.white, size: 14),
                const SizedBox(width: 5),
                Text(
                  '${(delta.abs() * 100).round()}% ${less ? 'less' : 'more'} than ${d.current ? 'this time last month' : 'the month before'}',
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ]),
            ),
          const SizedBox(height: 14),
          _Spark(values: d.daily),
          const SizedBox(height: 12),
          Row(children: [
            _heroStat('Income', Money.short(d.income)),
            _heroStat('Net', Money.short(d.income - d.spent)),
            _heroStat('Payments', '${d.count}'),
          ]),
        ]),
      ),

      // ---------- today / week, or biggest ----------
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          if (d.current) ...[
            Expanded(
              child: _MiniCard(
                icon: CupertinoIcons.sun_max_fill,
                color: T.orange,
                label: 'Today',
                value: Money.fmt(d.today, decimals: 0),
                onTap: () => onAsk('What did I spend today?'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MiniCard(
                icon: CupertinoIcons.calendar,
                color: T.teal,
                label: 'This week',
                value: Money.fmt(d.week, decimals: 0),
                onTap: () => onAsk('How much did I spend this week, and on what?'),
              ),
            ),
          ] else ...[
            Expanded(
              child: _MiniCard(
                icon: CupertinoIcons.flame_fill,
                color: T.red,
                label: 'Biggest',
                value: d.biggest == null ? '–' : Money.fmt(d.biggest!.amount, decimals: 0),
                onTap: () => onAsk('What were my biggest expenses $_period?'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MiniCard(
                icon: CupertinoIcons.number,
                color: T.teal,
                label: 'Per payment',
                value: d.count == 0 ? '–' : Money.fmt(d.spent / d.count, decimals: 0),
                onTap: () => onAsk('What is my average spend per payment $_period?'),
              ),
            ),
          ],
        ]),
      ),

      // ---------- categories ----------
      if (d.categories.isNotEmpty)
        Section(
          header: d.current ? 'Where it went this month' : 'Where it went in $_monthName',
          dividerIndent: 60,
          margin: const EdgeInsets.fromLTRB(16, 22, 16, 6),
          children: [
            for (final c in d.categories.take(5))
              _CategoryRow(
                name: c.key,
                amount: c.value,
                share: d.spent <= 0 ? 0 : c.value / d.spent,
                onTap: () => onAsk('How much did I spend on ${c.key == 'Other' ? 'uncategorised things' : c.key} $_period, and where?'),
              ),
          ],
        ),

      // ---------- coming up ----------
      if (d.upcoming.isNotEmpty)
        Section(
          header: 'Coming up',
          dividerIndent: 60,
          margin: const EdgeInsets.fromLTRB(16, 18, 16, 6),
          children: [
            for (final r in d.upcoming.take(4))
              Tile(
                leading: IconBadge(CupertinoIcons.repeat, T.purple),
                title: r.merchant,
                subtitle: '${r.pattern} · due ${_when(r.next!)}',
                value: Money.fmt(r.amount, decimals: 0),
                onTap: () => onAsk('Tell me about my recurring payments to ${r.merchant}.'),
              ),
          ],
        ),

      // ---------- quick questions ----------
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        child: Text('ASK AI', style: TS.sectionHeader),
      ),
      SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (final s in [
              'Where can I save money?',
              'How much on food $_period?',
              'My subscriptions',
              'Biggest expenses $_period',
              'Compare with last month',
            ])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Chip2(s, icon: CupertinoIcons.sparkles, onTap: () => onAsk(s)),
              ),
          ],
        ),
      ),
    ]);
  }

  static String _when(DateTime d) {
    final today = DateTime.now();
    final t0 = DateTime(today.year, today.month, today.day);
    final n = DateTime(d.year, d.month, d.day).difference(t0).inDays;
    if (n == 0) return 'today';
    if (n == 1) return 'tomorrow';
    return 'in $n days (${DateFormat('d MMM').format(d)})';
  }

  Widget _heroStat(String label, String value) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12)),
          const SizedBox(height: 2),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
        ]),
      );
}

class _MiniCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final VoidCallback onTap;
  const _MiniCard({required this.icon, required this.color, required this.label, required this.value, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return IosCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 6),
          Text(label, style: TS.footnote.copyWith(fontWeight: FontWeight.w600, color: color)),
        ]),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: TS.title2),
        ),
      ]),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  final String name;
  final double amount;
  final double share;
  final VoidCallback onTap;
  const _CategoryRow({required this.name, required this.amount, required this.share, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = T.forCategory(name);
    return InkWell(
      onTap: () {
        haptic();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(children: [
          IconBadge(T.iconForCategory(name), c),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(name == 'Other' ? 'Other / uncategorised' : name, style: TS.body, maxLines: 1, overflow: TextOverflow.ellipsis)),
                Text(Money.fmt(amount, decimals: 0), style: TS.body.copyWith(fontWeight: FontWeight.w600)),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Stack(children: [
                      Container(height: 6, color: T.fill),
                      FractionallySizedBox(
                        widthFactor: share.clamp(0.0, 1.0).toDouble(),
                        child: Container(height: 6, color: c),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 38,
                  child: Text('${(share * 100).round()}%', style: TS.caption, textAlign: TextAlign.end),
                ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// A tiny line of daily spending inside the hero card.
class _Spark extends StatelessWidget {
  final List<double> values;
  const _Spark({required this.values});

  @override
  Widget build(BuildContext context) {
    return SizedBox(height: 36, width: double.infinity, child: CustomPaint(painter: _SparkPainter(values)));
  }
}

class _SparkPainter extends CustomPainter {
  final List<double> v;
  _SparkPainter(this.v);

  @override
  void paint(Canvas canvas, Size size) {
    if (v.isEmpty) return;
    final maxV = v.fold<double>(0, math.max);
    final n = v.length;
    final barW = size.width / math.max(n, 1);
    final paint = Paint()..color = Colors.white.withValues(alpha: 0.85);
    final faint = Paint()..color = Colors.white.withValues(alpha: 0.22);
    for (var i = 0; i < n; i++) {
      final h = maxV <= 0 ? 0.0 : (v[i] / maxV) * size.height;
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(i * barW + barW * 0.18, size.height - math.max(h, 2), barW * 0.64, math.max(h, 2)),
        const Radius.circular(2),
      );
      canvas.drawRRect(r, v[i] > 0 ? paint : faint);
    }
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) => old.v != v;
}
