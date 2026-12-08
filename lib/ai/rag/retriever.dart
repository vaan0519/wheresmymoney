import 'dart:math' as math;

import 'package:intl/intl.dart';

import '../../ui/ios.dart' show Money;
import '../embeddings.dart';
import 'knowledge.dart';
import 'ledger.dart';
import 'query_parser.dart';

/// What was found for a question: the matching transactions, the facts given
/// to the AI, and a short description for the "Based on…" line under the answer.
class Retrieval {
  final ParsedQuery query;
  final List<Txn> matched;
  final List<Txn> shown;
  final String context;
  final String scope;
  final List<String> related;
  const Retrieval({
    required this.query,
    required this.matched,
    required this.shown,
    required this.context,
    required this.scope,
    this.related = const [],
  });
}

/// Retrieval-augmented answers over the user's transactions:
///  1. the question is parsed (time, in/out, categories, merchants, amounts),
///  2. the knowledge base links topics to merchants ("food" → Zomato, Uber Eats),
///     fuzzy matching catches spellings, and, with an API key that supports it,
///     embeddings link meanings ("coffee" → "Third Wave"),
///  3. totals, breakdowns and comparisons are computed here, exactly,
///  4. only those facts and the most relevant transactions go to the model.
class Retriever {
  static final _d = DateFormat('yyyy-MM-dd');
  static final _mon = DateFormat('MMM yyyy');

  static Future<Retrieval> run(
    Ledger ledger,
    ParsedQuery q, {
    required int budget,
    Embedder? embedder,
    DateTime? now,
  }) async {
    final today = now ?? DateTime.now();
    final money = ledger.hasMoneyFlow;
    final notes = <String>[];

    // Advice without a period: look at the last 3 months of data.
    var range = q.range;
    if (range == null && q.advice && ledger.last != null) {
      final end = ledger.last!.add(const Duration(days: 1));
      final e = DateTime(end.year, end.month, end.day);
      range = DateRange(DateTime(e.year, e.month - 3, e.day), e, 'the last 3 months of data');
    }

    bool flowOk(Txn t) {
      if (!money) return true;
      return switch (q.flow) {
        MoneyFlow.spent => t.isDebit,
        MoneyFlow.received => t.isCredit,
        MoneyFlow.any => true,
      };
    }

    bool amountOk(Txn t) =>
        (q.minAmount == null || t.amount >= q.minAmount!) && (q.maxAmount == null || t.amount <= q.maxAmount!);

    // ---------- topic ----------
    final aliasCat = {for (final a in q.merchants) a: Knowledge.categoryOfAlias(a)};
    bool merchantHit(Txn t) {
      for (final a in q.merchants) {
        if (Knowledge.merchantMatches(t.mTokens, t.mCompact, a)) {
          final kc = Knowledge.classify(t.merchant);
          final ac = aliasCat[a];
          if (kc == null || ac == null || kc == ac) return true;
        }
      }
      return false;
    }

    bool freeHit(Txn t, String term) {
      if (t.merchant.isEmpty) return false;
      if (term.length >= 5 && t.mCompact.contains(term)) return true;
      for (final tok in t.mTokens) {
        if (tok == term) return true;
        if (term.length >= 4 && tok.length >= 4 && (tok.startsWith(term) || term.startsWith(tok))) return true;
        if (term.length >= 5 && tok.length >= 4 && _trigram(term, tok) >= 0.55) return true;
      }
      return false;
    }

    final freeMatched = <String>{};
    for (final term in q.freeTerms) {
      if (ledger.txns.any((t) => freeHit(t, term))) freeMatched.add(term);
    }
    final unmatchedTerms = q.freeTerms.where((t) => !freeMatched.contains(t)).toList();

    // Meaning-based matches (embeddings), only for words the other matching missed.
    final semantic = <String>{};
    final related = <String>[];
    if (embedder != null && (unmatchedTerms.isNotEmpty || q.categories.isNotEmpty)) {
      try {
        final found = await _semantic(ledger, [...unmatchedTerms, ...q.categories], embedder);
        for (final m in found) {
          final alreadyIn = ledger.txns.any((t) =>
              t.merchant == m && (q.categories.contains(t.category) || merchantHit(t)));
          if (!alreadyIn) {
            semantic.add(m);
            related.add(m);
          }
        }
      } catch (_) {}
    }

    var topic = q.categories.isNotEmpty || q.merchants.isNotEmpty || freeMatched.isNotEmpty || semantic.isNotEmpty;
    if (!topic && q.freeTerms.isNotEmpty) {
      notes.add('The words "${q.freeTerms.join('", "')}" did not match any merchant, so all transactions were used.');
    } else if (unmatchedTerms.isNotEmpty && topic) {
      notes.add('No merchant matched "${unmatchedTerms.join('", "')}".');
    }
    bool topicOk(Txn t) =>
        !topic ||
        q.categories.contains(t.category) ||
        merchantHit(t) ||
        freeMatched.any((term) => freeHit(t, term)) ||
        semantic.contains(t.merchant);

    // ---------- filter ----------
    final base = ledger.txns.where((t) => flowOk(t) && amountOk(t) && topicOk(t)).toList();
    final matched = range == null ? base : base.where((t) => range!.contains(t.date)).toList();

    // ---------- facts ----------
    final b = StringBuffer();
    final sym = Money.symbol;
    b.writeln('TODAY: ${_d.format(today)}. CURRENCY: $sym.');
    if (ledger.isEmpty) {
      b.writeln('There are no transactions in the open chart.');
    } else {
      b.writeln('DATA: chart "${ledger.name}", ${ledger.txns.length} transactions from ${_d.format(ledger.first!)} '
          'to ${_d.format(ledger.last!)}.');
      if (money) {
        final mNow = DateTime(today.year, today.month, 1);
        final mPrev = DateTime(today.year, today.month - 1, 1);
        final sNow = _sum(ledger.txns.where((t) => t.isDebit && !t.date.isBefore(mNow)));
        final sPrev = _sum(ledger.txns.where((t) => t.isDebit && !t.date.isBefore(mPrev) && t.date.isBefore(mNow)));
        b.writeln('OVERALL: spent ${Money.fmt(sNow)} this month so far, ${Money.fmt(sPrev)} last month.');
      }
    }

    final scope = q.describe().replaceFirst(q.range == null ? 'all time' : q.range!.label, range?.label ?? 'all time');
    b.writeln();
    b.writeln('QUESTION SCOPE: $scope.');
    if (related.isNotEmpty) b.writeln('Merchants related by meaning (included): ${related.join(', ')}.');
    for (final n in notes) {
      b.writeln('NOTE: $n');
    }

    if (matched.isEmpty) {
      b.writeln('MATCHED: no transactions match this.');
      if (range != null && ledger.last != null && range.start.isAfter(ledger.last!)) {
        b.writeln('NOTE: the data ends on ${_d.format(ledger.last!)}, before ${range.label}.');
      }
      if (topic && ledger.txns.isNotEmpty) {
        final top = _byKey(ledger.txns.where((t) => t.merchant.isNotEmpty), (t) => t.merchant).take(12).map((e) => e.key);
        b.writeln('Most common merchants in the data: ${top.join(', ')}.');
      }
    } else if (money) {
      final out = matched.where((t) => t.isDebit).toList();
      final inn = matched.where((t) => t.isCredit).toList();
      final other = matched.length - out.length - inn.length;
      b.writeln('MATCHED: ${matched.length} transactions'
          '${out.isNotEmpty ? ' · spent ${Money.fmt(_sum(out))} in ${out.length}' : ''}'
          '${inn.isNotEmpty ? ' · received ${Money.fmt(_sum(inn))} in ${inn.length}' : ''}'
          '${other > 0 ? ' · $other other' : ''}.');
      final span = _span(matched);
      if (out.isNotEmpty) {
        b.writeln('Average spend per transaction: ${Money.fmt(_sum(out) / out.length)}'
            '${span.inDays >= 45 ? ' · per month: ${Money.fmt(_sum(out) / (span.inDays / 30.4))}' : ''}'
            '${span.inDays >= 2 && span.inDays < 45 ? ' · per day: ${Money.fmt(_sum(out) / math.max(1, span.inDays))}' : ''}.');
      }
      // Compare with the period before.
      if (range != null) {
        final prev = range.previous();
        final before = base.where((t) => prev.contains(t.date)).toList();
        final pOut = _sum(before.where((t) => t.isDebit));
        final pIn = _sum(before.where((t) => t.isCredit));
        if (before.isNotEmpty) {
          final cur = _sum(out);
          final pct = pOut > 0 ? ((cur - pOut) / pOut * 100).round() : null;
          b.writeln('COMPARED WITH ${prev.label} (${_d.format(prev.start)} to ${_d.format(prev.end.subtract(const Duration(days: 1)))}): '
              'spent ${Money.fmt(pOut)}${pIn > 0 ? ', received ${Money.fmt(pIn)}' : ''}'
              '${pct != null ? ' (now ${pct >= 0 ? '+' : ''}$pct%)' : ''}.');
        }
      }
      final cats = _byKey(out, (t) => t.category);
      if (cats.length > 1) {
        b.writeln('SPENT BY CATEGORY: ${cats.take(10).map((e) => '${e.key} ${Money.fmt(e.value.$1)} (${e.value.$2})').join('; ')}.');
      }
      final merch = _byKey(out.where((t) => t.merchant.isNotEmpty), (t) => t.merchant);
      if (merch.isNotEmpty) {
        b.writeln('SPENT BY MERCHANT (top): ${merch.take(10).map((e) => '${e.key} ${Money.fmt(e.value.$1)} (${e.value.$2}x)').join('; ')}.');
      }
      final inMerch = _byKey(inn.where((t) => t.merchant.isNotEmpty), (t) => t.merchant);
      if (inMerch.isNotEmpty && q.flow != MoneyFlow.spent) {
        b.writeln('RECEIVED FROM (top): ${inMerch.take(6).map((e) => '${e.key} ${Money.fmt(e.value.$1)} (${e.value.$2}x)').join('; ')}.');
      }
      if (span.inDays >= 40) {
        final months = <String, (double, double)>{};
        for (final t in matched) {
          final k = DateFormat('yyyy-MM').format(t.date);
          final v = months[k] ?? (0.0, 0.0);
          months[k] = (v.$1 + (t.isDebit ? t.amount : 0), v.$2 + (t.isCredit ? t.amount : 0));
        }
        final keys = months.keys.toList()..sort();
        final shownKeys = keys.length > 12 ? keys.sublist(keys.length - 12) : keys;
        b.writeln('BY MONTH (spent/received): ${shownKeys.map((k) => '${_mon.format(DateTime.parse('$k-01'))} ${Money.fmt(months[k]!.$1)}/${Money.fmt(months[k]!.$2)}').join('; ')}.');
      }
    } else {
      // Not money in/out (stock prices or custom types): per type.
      final byType = <String, List<Txn>>{};
      for (final t in matched) {
        (byType[t.type] ??= []).add(t);
      }
      b.writeln('MATCHED: ${matched.length} values.');
      byType.forEach((type, list) {
        final vals = list.map((t) => t.amount).toList();
        b.writeln('$type: ${list.length} values, first ${list.first.amount} (${_d.format(list.first.date)}), '
            'last ${list.last.amount} (${_d.format(list.last.date)}), high ${vals.reduce(math.max)}, '
            'low ${vals.reduce(math.min)}, sum ${_round(vals.fold(0.0, (a, b) => a + b))}.');
      });
    }

    // Recurring payments (over all time, with the same filters).
    if (q.recurring || q.advice) {
      final rec = recurring(base.where((t) => !money || t.isDebit).toList(), today);
      if (rec.isEmpty) {
        b.writeln('RECURRING: none found (needs the same amount to the same merchant 3+ times).');
      } else {
        b.writeln('RECURRING PAYMENTS (${rec.length}):');
        for (final r in rec.take(15)) {
          b.writeln('- ${r.merchant}: ${Money.fmt(r.amount)} ${r.pattern}, ${r.count}x, last ${_d.format(r.last)}'
              '${r.next != null ? ', next about ${_d.format(r.next!)}' : ''}');
        }
      }
    }

    // ---------- the transactions themselves (as many as fit) ----------
    final sorted = List<Txn>.from(matched);
    switch (q.sort) {
      case SortBy.largest:
        sorted.sort((a, b) => b.amount.compareTo(a.amount));
      case SortBy.smallest:
        sorted.sort((a, b) => a.amount.compareTo(b.amount));
      case SortBy.recent:
        sorted.sort((a, b) => b.date.compareTo(a.date));
    }
    final shown = <Txn>[];
    if (sorted.isNotEmpty) {
      final what = switch (q.sort) { SortBy.largest => 'largest first', SortBy.smallest => 'smallest first', _ => 'newest first' };
      b.writeln();
      b.writeln('TRANSACTIONS ($what; date | amount | merchant | category):');
      final cap = q.limit ?? 400;
      for (final t in sorted) {
        if (shown.length >= cap) break;
        final line = '${_d.format(t.date)} | ${_signed(t, money)} | ${t.merchant.isEmpty ? '-' : t.merchant} | ${t.category}';
        if (b.length + line.length + 1 > budget) break;
        b.writeln(line);
        shown.add(t);
      }
      if (shown.length < sorted.length) b.writeln('(${sorted.length - shown.length} more not listed; totals above include them.)');
    }

    return Retrieval(query: q, matched: matched, shown: shown, context: b.toString(), scope: scope, related: related);
  }

  static String _signed(Txn t, bool money) {
    if (!money) return '${t.type} ${_round(t.amount)}';
    if (t.isDebit) return '-${Money.fmt(t.amount)}';
    if (t.isCredit) return '+${Money.fmt(t.amount)}';
    return '${t.type} ${Money.fmt(t.amount)}';
  }

  static double _sum(Iterable<Txn> l) => l.fold(0.0, (a, t) => a + t.amount);
  static String _round(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  static Duration _span(List<Txn> l) {
    if (l.isEmpty) return Duration.zero;
    var a = l.first.date, b = l.first.date;
    for (final t in l) {
      if (t.date.isBefore(a)) a = t.date;
      if (t.date.isAfter(b)) b = t.date;
    }
    return b.difference(a);
  }

  /// Sum and count per key, biggest sum first.
  static List<MapEntry<String, (double, int)>> _byKey(Iterable<Txn> l, String Function(Txn) key) {
    final m = <String, (double, int)>{};
    for (final t in l) {
      final k = key(t);
      final v = m[k] ?? (0.0, 0);
      m[k] = (v.$1 + t.amount, v.$2 + 1);
    }
    return m.entries.toList()..sort((a, b) => b.value.$1.compareTo(a.value.$1));
  }

  static Set<String> _grams(String s) {
    final p = '  $s ';
    return {for (var i = 0; i + 3 <= p.length; i++) p.substring(i, i + 3)};
  }

  static double _trigram(String a, String b) {
    final x = _grams(a), y = _grams(b);
    final inter = x.intersection(y).length;
    return inter / (x.length + y.length - inter);
  }

  /// Merchants whose names mean something close to [terms] (via embeddings).
  static Future<List<String>> _semantic(Ledger ledger, List<String> terms, Embedder e) async {
    final counts = <String, int>{};
    for (final t in ledger.txns) {
      if (t.merchant.isEmpty) continue;
      counts[t.merchant] = (counts[t.merchant] ?? 0) + 1;
    }
    if (counts.isEmpty || terms.isEmpty) return const [];
    final merchants = (counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!))).take(1500).toList();
    final queryText = terms.join(', ');
    final vecs = await EmbeddingCache.vectors(e, [...merchants, 'Q: $queryText']);
    if (vecs == null) return const [];
    final qv = vecs['Q: $queryText'];
    if (qv == null) return const [];
    final scored = <MapEntry<String, double>>[];
    for (final m in merchants) {
      final v = vecs[m];
      if (v != null) scored.add(MapEntry(m, Embedder.cosine(qv, v)));
    }
    if (scored.isEmpty) return const [];
    scored.sort((a, b) => b.value.compareTo(a.value));
    final floor = switch (e.provider) { 'gemini' => 0.62, 'local' => 0.55, _ => 0.40 };
    final best = scored.first.value;
    return scored.where((s) => s.value >= floor && s.value >= best - 0.07).take(10).map((s) => s.key).toList();
  }

  /// Payments repeated 3+ times with the same amount to the same merchant
  /// (the chart's rule), with how often they come and when the next is due.
  static List<RecurringItem> recurring(List<Txn> txns, DateTime now) {
    final groups = <String, List<Txn>>{};
    for (final t in txns) {
      if (t.merchant.isEmpty) continue;
      (groups['${t.amount}|${t.type}|${t.merchant}'] ??= []).add(t);
    }
    final out = <RecurringItem>[];
    for (final g in groups.values) {
      if (g.length < 3) continue;
      g.sort((a, b) => a.date.compareTo(b.date));
      final gaps = <int>[];
      for (var i = 1; i < g.length; i++) {
        gaps.add(g[i].date.difference(g[i - 1].date).inDays);
      }
      final avg = gaps.reduce((a, b) => a + b) / gaps.length;
      final last = g.last.date;
      String pattern;
      DateTime? next;
      if (avg.round() <= 1) {
        pattern = 'daily';
        next = last.add(const Duration(days: 1));
      } else if (avg >= 5.5 && avg <= 8.5) {
        pattern = 'weekly (${DateFormat.EEEE().format(last)})';
        next = last.add(const Duration(days: 7));
      } else if (avg >= 25 && avg <= 35) {
        pattern = 'monthly (around day ${last.day})';
        next = DateTime(last.year, last.month + 1, last.day);
      } else if (avg >= 320 && avg <= 380) {
        pattern = 'yearly (${DateFormat.MMM().format(last)})';
        next = DateTime(last.year + 1, last.month, last.day);
      } else {
        pattern = 'every ~${avg.round()} days';
      }
      // A pattern that stopped long ago is not "coming up".
      if (next != null && now.difference(next).inDays > math.max(14, avg * 1.5)) next = null;
      out.add(RecurringItem(g.last.merchant, g.last.amount, pattern, g.length, last, next, g.last.category));
    }
    out.sort((a, b) => b.amount.compareTo(a.amount));
    return out;
  }
}

class RecurringItem {
  final String merchant;
  final double amount;
  final String pattern;
  final int count;
  final DateTime last;
  final DateTime? next;
  final String category;
  const RecurringItem(this.merchant, this.amount, this.pattern, this.count, this.last, this.next, this.category);
}
