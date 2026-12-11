import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

/// Daily closing prices of a stock, fund, index or crypto (Yahoo Finance symbols:
/// NVDA, AAPL, SAP.DE, RELIANCE.NS, ^GSPC, BTC-USD…). Free, no key.
class PriceSeries {
  final String symbol;
  final String currency;
  final List<(DateTime, double)> points;
  const PriceSeries(this.symbol, this.currency, this.points);
}

Future<PriceSeries> fetchDailyPrices(String symbol, DateTime from, DateTime to) async {
  final sym = symbol.trim().toUpperCase();
  final p1 = DateTime(from.year, from.month, from.day).millisecondsSinceEpoch ~/ 1000;
  final p2 = DateTime(to.year, to.month, to.day + 1).millisecondsSinceEpoch ~/ 1000;
  Object? yahooError;
  for (final host in const ['query1.finance.yahoo.com', 'query2.finance.yahoo.com']) {
    try {
      final r = await http.get(
        Uri.https(host, '/v8/finance/chart/$sym', {'period1': '$p1', 'period2': '$p2', 'interval': '1d', 'events': 'history'}),
        headers: {'User-Agent': 'Mozilla/5.0 (Linux; Android 14) WheresMyMoney', 'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 20));
      final j = jsonDecode(r.body);
      final err = j['chart']?['error'];
      if (err != null) throw Exception('${err['description'] ?? err}');
      final res = (j['chart']['result'] as List).first;
      final ts = (res['timestamp'] as List? ?? const []).cast<num>();
      final close = ((res['indicators']['quote'] as List).first['close'] as List? ?? const []);
      final adj = res['indicators']['adjclose'] is List ? (res['indicators']['adjclose'] as List).first['adjclose'] as List? : null;
      final pts = <(DateTime, double)>[];
      for (var i = 0; i < ts.length && i < close.length; i++) {
        final v = close[i] ?? adj?[i];
        if (v is num) pts.add((DateTime.fromMillisecondsSinceEpoch(ts[i].toInt() * 1000), v.toDouble()));
      }
      if (pts.isEmpty) throw Exception('no prices for $sym in that period');
      return PriceSeries(sym, '${res['meta']?['currency'] ?? ''}'.toUpperCase(), pts);
    } catch (e) {
      yahooError = e;
    }
  }
  // Fallback: Stooq daily CSV (US shares as nvda.us).
  try {
    final s = sym.contains('.') || sym.startsWith('^') ? sym.toLowerCase() : '${sym.toLowerCase()}.us';
    final f = DateFormat('yyyyMMdd');
    final r = await http
        .get(Uri.https('stooq.com', '/q/d/l/', {'s': s, 'd1': f.format(from), 'd2': f.format(to), 'i': 'd'}))
        .timeout(const Duration(seconds: 20));
    final lines = const LineSplitter().convert(r.body);
    final pts = <(DateTime, double)>[];
    for (final l in lines.skip(1)) {
      final c = l.split(',');
      if (c.length < 5) continue;
      final d = DateTime.tryParse(c[0]);
      final v = double.tryParse(c[4]);
      if (d != null && v != null) pts.add((DateTime(d.year, d.month, d.day, 16), v));
    }
    if (pts.isNotEmpty) return PriceSeries(sym, s.endsWith('.us') ? 'USD' : '', pts);
  } catch (_) {}
  throw Exception("Couldn't get prices for $sym ($yahooError)");
}
