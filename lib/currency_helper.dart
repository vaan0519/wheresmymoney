import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/services.dart';
import 'package:get_storage/get_storage.dart';
import 'package:http/http.dart' as http;

class Currency {
  final String code;
  final List<String> symbols;
  final String name;
  Currency(this.code, this.symbols, [this.name = '']);
}

final List<Currency> allCurrencies = [
  Currency("USD", ['\$', 'US\$'], 'US Dollar'),
  Currency("EUR", ['€'], 'Euro'),
  Currency("INR", ['₹', 'Rs'], 'Indian Rupee'),
  Currency("GBP", ['£'], 'British Pound'),
  Currency("JPY", ['¥'], 'Japanese Yen'),
  Currency("CNY", ['¥', '元'], 'Chinese Yuan'),
  Currency("AUD", ['A\$', '\$AU'], 'Australian Dollar'),
  Currency("CAD", ['C\$', '\$CA'], 'Canadian Dollar'),
  Currency("CHF", ['CHF'], 'Swiss Franc'),
  Currency("SGD", ['S\$', '\$SG'], 'Singapore Dollar'),
  Currency("KRW", ['₩'], 'South Korean Won'),
  Currency("ZAR", ['R'], 'South African Rand'),
  Currency("BRL", ['R\$'], 'Brazilian Real'),
  Currency("RUB", ['₽'], 'Russian Ruble'),
  Currency("MXN", ['\$', 'Mex\$'], 'Mexican Peso'),
  Currency("HKD", ['HK\$', '\$HK'], 'Hong Kong Dollar'),
  Currency("SEK", ['kr'], 'Swedish Krona'),
  Currency("NOK", ['kr'], 'Norwegian Krone'),
  Currency("DKK", ['kr'], 'Danish Krone'),
  Currency("NZD", ['NZ\$', '\$NZ'], 'New Zealand Dollar'),
  Currency("THB", ['฿'], 'Thai Baht'),
  Currency("MYR", ['RM'], 'Malaysian Ringgit'),
  Currency("IDR", ['Rp'], 'Indonesian Rupiah'),
  Currency("PHP", ['₱'], 'Philippine Peso'),
  Currency("PLN", ['zł'], 'Polish Złoty'),
  Currency("TRY", ['₺'], 'Turkish Lira'),
  Currency("ILS", ['₪'], 'Israeli Shekel'),
  Currency("CZK", ['Kč'], 'Czech Koruna'),
  Currency("HUF", ['Ft'], 'Hungarian Forint'),
  Currency("RON", ['lei'], 'Romanian Leu'),
  Currency("BGN", ['лв'], 'Bulgarian Lev'),
  Currency("ISK", ['kr'], 'Icelandic Króna'),
  Currency("UAH", ['₴'], 'Ukrainian Hryvnia'),
  Currency("AED", ['د.إ', 'AED'], 'UAE Dirham'),
  Currency("SAR", ['﷼', 'SAR'], 'Saudi Riyal'),
  Currency("QAR", ['﷼', 'QAR'], 'Qatari Riyal'),
  Currency("EGP", ['£', 'E£'], 'Egyptian Pound'),
  Currency("NGN", ['₦'], 'Nigerian Naira'),
  Currency("KES", ['KSh'], 'Kenyan Shilling'),
  Currency("GHS", ['GH₵'], 'Ghanaian Cedi'),
  Currency("PKR", ['Rs', '₨'], 'Pakistani Rupee'),
  Currency("LKR", ['Rs', '₨'], 'Sri Lankan Rupee'),
  Currency("NPR", ['Rs', 'रु'], 'Nepalese Rupee'),
  Currency("BDT", ['৳'], 'Bangladeshi Taka'),
  Currency("VND", ['₫'], 'Vietnamese Dong'),
  Currency("KWD", ['KD'], 'Kuwaiti Dinar'),
  Currency("BHD", ['BD'], 'Bahraini Dinar'),
  Currency("OMR", ['OMR'], 'Omani Rial'),
  Currency("JOD", ['JD'], 'Jordanian Dinar'),
  Currency("MAD", ['MAD'], 'Moroccan Dirham'),
  Currency("TWD", ['NT\$', 'TWD'], 'New Taiwan Dollar'),
  Currency("ARS", ['ARS'], 'Argentine Peso'),
  Currency("CLP", ['CLP'], 'Chilean Peso'),
  Currency("COP", ['COP'], 'Colombian Peso'),
  Currency("PEN", ['S/'], 'Peruvian Sol'),
];

Currency? currencyByCode(String? code) {
  for (final c in allCurrencies) {
    if (c.code == code) return c;
  }
  return null;
}

String getPrimaryCurrencySymbol() {
  final box = GetStorage();
  final selectedCurrencyCode = box.read('selectedCurrency') ?? 'USD';

  final currency = allCurrencies.firstWhere(
    (c) => c.code == selectedCurrencyCode,
    orElse: () => Currency('USD', ['\$']),
  );

  return currency.symbols.isNotEmpty ? currency.symbols.first : currency.code;
}

String appCurrencyCode() => GetStorage().read('selectedCurrency') ?? 'USD';

Future<bool> isUserInIndia() async {
  final c = await AppCurrency.country();
  if (c != null) return c == 'IN';
  // No country known: IST offset is +5:30.
  return DateTime.now().timeZoneOffset == const Duration(hours: 5, minutes: 30);
}

// ---------------------------------------------------------------------------
// Currency from where the user is
// ---------------------------------------------------------------------------

/// The app's currency follows the country the phone is in (mobile network,
/// else SIM, else language settings) until the user picks one by hand.
class AppCurrency {
  static final _box = GetStorage();
  static String? _country;

  /// Two-letter country code of where the phone is, e.g. "DE". Null if unknown.
  static Future<String?> country() async {
    if (_country != null) return _country;
    String? c;
    if (Platform.isAndroid) {
      try {
        final m = await const MethodChannel('wmm/device').invokeMapMethod<String, dynamic>('country');
        for (final k in ['network', 'sim']) {
          final v = (m?[k] as String?)?.trim().toUpperCase();
          if (v != null && v.length == 2) {
            c = v;
            break;
          }
        }
      } catch (_) {}
    }
    c ??= PlatformDispatcher.instance.locale.countryCode?.toUpperCase();
    if (c != null && c.length != 2) c = null;
    _country = c;
    return c;
  }

  static bool get automatic => _box.read('currencyAuto') ?? true;

  static Future<void> setManual(String code) async {
    await _box.write('selectedCurrency', code);
    await _box.write('currencyAuto', false);
  }

  /// The currency of where the phone is (null when unknown or not supported).
  static Future<String?> detected() async {
    final c = await country();
    final code = c == null ? null : kCountryCurrency[c];
    return currencyByCode(code) == null ? null : code;
  }

  /// Called at start: sets the currency from the location when automatic.
  static Future<void> applyAutomatic() async {
    if (!automatic) {
      if (_box.read('selectedCurrency') == null) await _box.write('selectedCurrency', 'USD');
      return;
    }
    final code = await detected();
    await _box.write('selectedCurrency', code ?? _box.read('selectedCurrency') ?? 'USD');
  }

  static Future<void> setAutomatic() async {
    await _box.write('currencyAuto', true);
    await applyAutomatic();
  }
}

/// Country → currency (ISO 3166 → ISO 4217).
const Map<String, String> kCountryCurrency = {
  'IN': 'INR', 'US': 'USD', 'GB': 'GBP', 'JP': 'JPY', 'CN': 'CNY', 'AU': 'AUD', 'CA': 'CAD', 'CH': 'CHF', 'LI': 'CHF',
  'SG': 'SGD', 'KR': 'KRW', 'ZA': 'ZAR', 'BR': 'BRL', 'RU': 'RUB', 'MX': 'MXN', 'HK': 'HKD', 'SE': 'SEK', 'NO': 'NOK',
  'DK': 'DKK', 'NZ': 'NZD', 'TH': 'THB', 'MY': 'MYR', 'ID': 'IDR', 'PH': 'PHP', 'PL': 'PLN', 'TR': 'TRY', 'IL': 'ILS',
  'CZ': 'CZK', 'HU': 'HUF', 'RO': 'RON', 'BG': 'BGN', 'IS': 'ISK', 'UA': 'UAH', 'AE': 'AED', 'SA': 'SAR', 'QA': 'QAR',
  'EG': 'EGP', 'NG': 'NGN', 'KE': 'KES', 'GH': 'GHS', 'PK': 'PKR', 'LK': 'LKR', 'NP': 'NPR', 'BD': 'BDT', 'VN': 'VND',
  'KW': 'KWD', 'BH': 'BHD', 'OM': 'OMR', 'JO': 'JOD', 'MA': 'MAD', 'TW': 'TWD', 'AR': 'ARS', 'CL': 'CLP', 'CO': 'COP',
  'PE': 'PEN', 'EC': 'USD', 'SV': 'USD', 'PA': 'USD', 'PR': 'USD',
  // Euro area
  'DE': 'EUR', 'FR': 'EUR', 'IT': 'EUR', 'ES': 'EUR', 'NL': 'EUR', 'BE': 'EUR', 'AT': 'EUR', 'IE': 'EUR', 'PT': 'EUR',
  'FI': 'EUR', 'GR': 'EUR', 'LU': 'EUR', 'SK': 'EUR', 'SI': 'EUR', 'EE': 'EUR', 'LV': 'EUR', 'LT': 'EUR', 'MT': 'EUR',
  'CY': 'EUR', 'HR': 'EUR', 'MC': 'EUR', 'SM': 'EUR', 'VA': 'EUR', 'AD': 'EUR', 'ME': 'EUR', 'XK': 'EUR',
};

// ---------------------------------------------------------------------------
// Exchange rates (free, no key): ECB rates via Frankfurter, with daily
// history; other currencies from open.er-api.com (latest only).
// ---------------------------------------------------------------------------

class Rates {
  static final _box = GetStorage();

  /// Currencies with daily history (ECB reference rates).
  static const ecb = {
    'AUD', 'BGN', 'BRL', 'CAD', 'CHF', 'CNY', 'CZK', 'DKK', 'EUR', 'GBP', 'HKD', 'HUF', 'IDR', 'ILS', 'INR', 'ISK',
    'JPY', 'KRW', 'MXN', 'MYR', 'NOK', 'NZD', 'PHP', 'PLN', 'RON', 'SEK', 'SGD', 'THB', 'TRY', 'USD', 'ZAR',
  };

  // from|to → {yyyy-MM-dd → rate}
  static final Map<String, Map<String, double>> _daily = {};

  static String _d(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Latest rate from → to (cached for 12 hours, also for the background service). Null if unavailable.
  static Future<double?> latest(String from, String to) async {
    if (from == to) return 1;
    final key = 'fx_$from$to';
    final cached = _box.read(key);
    if (cached is Map && cached['t'] is int && cached['r'] is num) {
      final age = DateTime.now().millisecondsSinceEpoch - (cached['t'] as int);
      if (age < const Duration(hours: 12).inMilliseconds) return (cached['r'] as num).toDouble();
    }
    double? r;
    try {
      if (ecb.contains(from) && ecb.contains(to)) {
        final res = await http
            .get(Uri.parse('https://api.frankfurter.dev/v1/latest?base=$from&symbols=$to'))
            .timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) r = ((jsonDecode(res.body)['rates'] as Map)[to] as num?)?.toDouble();
      }
      if (r == null) {
        final res =
            await http.get(Uri.parse('https://open.er-api.com/v6/latest/$from')).timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) r = ((jsonDecode(res.body)['rates'] as Map)[to] as num?)?.toDouble();
      }
    } catch (_) {}
    if (r != null) {
      await _box.write(key, {'t': DateTime.now().millisecondsSinceEpoch, 'r': r});
    } else if (cached is Map && cached['r'] is num) {
      return (cached['r'] as num).toDouble(); // stale is better than nothing
    }
    return r;
  }

  /// Last known rate without any network (for the background service).
  static double? cached(String from, String to) {
    if (from == to) return 1;
    final c = _box.read('fx_$from$to');
    return (c is Map && c['r'] is num) ? (c['r'] as num).toDouble() : null;
  }

  /// Loads daily rates from → to between two dates (ECB currencies only).
  static Future<void> loadHistory(String from, String to, DateTime start, DateTime end) async {
    if (from == to || !ecb.contains(from) || !ecb.contains(to)) return;
    final key = '$from|$to';
    final s = start.subtract(const Duration(days: 7));
    try {
      final res = await http
          .get(Uri.parse('https://api.frankfurter.dev/v1/${_d(s)}..${_d(end)}?base=$from&symbols=$to'))
          .timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) return;
      final rates = (jsonDecode(res.body)['rates'] as Map?) ?? const {};
      final m = _daily[key] ??= {};
      rates.forEach((day, v) {
        final r = (v as Map)[to];
        if (r is num) m['$day'] = r.toDouble();
      });
    } catch (_) {}
  }

  /// The rate on [date] (or the last working day before it), else the latest rate.
  static Future<double?> on(String from, String to, DateTime date) async {
    if (from == to) return 1;
    final m = _daily['$from|$to'];
    if (m != null && m.isNotEmpty) {
      var d = DateTime(date.year, date.month, date.day);
      for (var i = 0; i < 10; i++) {
        final r = m[_d(d)];
        if (r != null) return r;
        d = d.subtract(const Duration(days: 1));
      }
    }
    return latest(from, to);
  }
}

/// Amount strings in a mix of currencies → one currency.
class Converter {
  /// Converts rows (maps with [amountKey], [currencyKey], [dateKey]) into [to], with the
  /// rate of each row's day (or, when [quick], the last known rate: no waiting at start).
  /// The original value is kept in "Original Amount" (e.g. "INR 500.00").
  /// Returns how many rows could not be converted (left as they were).
  /// With [keepSource] the currency column keeps the source currency (imports: the
  /// chart can then show one currency's transactions); otherwise it becomes [to] (exports).
  static Future<int> convertRows(
    List<Map<String, String>> rows, {
    required String to,
    bool keepSource = false,
    String amountKey = 'amount',
    String currencyKey = 'Currency',
    String dateKey = 'datetime',
    bool quick = false,
  }) async {
    final groups = <String, List<Map<String, String>>>{};
    for (final r in rows) {
      final cur = r[currencyKey];
      if (cur == null || cur.isEmpty || cur == to) continue;
      if (keepSource && (r['Original Amount'] ?? '').isNotEmpty) continue; // already converted
      (groups[cur] ??= []).add(r);
    }
    var failed = 0;
    for (final e in groups.entries) {
      DateTime? lo, hi;
      for (final r in e.value) {
        final d = DateTime.tryParse(r[dateKey] ?? '');
        if (d == null) continue;
        if (lo == null || d.isBefore(lo)) lo = d;
        if (hi == null || d.isAfter(hi)) hi = d;
      }
      // Remember a latest rate too (the background service uses it offline).
      final latest = quick ? (Rates.cached(e.key, to) ?? await Rates.latest(e.key, to)) : await Rates.latest(e.key, to);
      if (!quick && lo != null && hi != null) await Rates.loadHistory(e.key, to, lo, hi);
      for (final r in e.value) {
        final v = double.tryParse((r[amountKey] ?? '').replaceAll(',', ''));
        if (v == null) continue;
        final rate = quick ? latest : await Rates.on(e.key, to, DateTime.tryParse(r[dateKey] ?? '') ?? DateTime.now());
        if (rate == null) {
          failed++;
          continue;
        }
        r['Original Amount'] = '${e.key} ${v.toStringAsFixed(2)}';
        r[amountKey] = (v * rate).toStringAsFixed(2);
        if (!keepSource) r[currencyKey] = to;
      }
    }
    return failed;
  }
}

// ---------------------------------------------------------------------------
// Currency of an imported file
// ---------------------------------------------------------------------------

/// A currency named in [text]: an ISO code in capitals ("EUR", "Amount (INR)")
/// or a symbol (€, £, ₹, $, Rs…). Ambiguous symbols mean [appCode] when it uses them.
String? currencyInText(String text, String appCode) {
  for (final c in allCurrencies) {
    if (RegExp('(?<![A-Za-z])${c.code}(?![A-Za-z])').hasMatch(text)) return c.code;
  }
  final found = <String>[];
  for (final c in allCurrencies) {
    for (final s in c.symbols) {
      final symbolLike = RegExp(r'[^A-Za-z]').hasMatch(s) || s == 'Rs';
      if (!symbolLike || s.length > 3) continue;
      final re = RegExp(s == 'Rs' ? r'(?<![A-Za-z])Rs\.?(?![A-Za-z])' : RegExp.escape(s));
      if (re.hasMatch(text)) found.add(c.code);
    }
  }
  if (found.isEmpty) return null;
  if (found.contains(appCode)) return appCode;
  return found.first;
}

/// The currency of an imported table: a currency column, a currency in a header
/// ("Betrag (EUR)"), or symbols in the cells. Also returns the currency column, if any.
({String? code, String? column}) detectFileCurrency(List<String> headers, List<List<dynamic>> table, String appCode) {
  final colRe = RegExp(r'^\s*(currency|ccy|curr\.?|cur|währung|waehrung|devise|moneda|valuta|valuuta)\b', caseSensitive: false);
  for (var i = 0; i < headers.length; i++) {
    if (!colRe.hasMatch(headers[i])) continue;
    final counts = <String, int>{};
    for (final r in table.skip(1).take(200)) {
      if (i >= r.length) continue;
      final v = '${r[i]}'.trim().toUpperCase();
      if (currencyByCode(v) != null) counts[v] = (counts[v] ?? 0) + 1;
    }
    if (counts.isNotEmpty) {
      final best = counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
      return (code: best, column: headers[i]);
    }
  }
  final inHeaders = currencyInText(headers.join(' | '), appCode);
  if (inHeaders != null) return (code: inHeaders, column: null);
  final cells = table.skip(1).take(30).map((r) => r.map((c) => '$c').join(' ')).join(' ');
  return (code: currencyInText(cells, appCode), column: null);
}
