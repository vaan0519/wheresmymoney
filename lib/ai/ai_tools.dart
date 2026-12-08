import 'dart:convert';

import 'package:get_storage/get_storage.dart';
import 'package:intl/intl.dart';

import 'ai_service.dart';
import 'gemini_ai.dart';

/// Small AI jobs that fill gaps for the user: categorising merchants, mapping
/// file columns on import, and turning "add €20 lunch yesterday" into a change.
/// Each works with whichever AI is set up (on-device or the user's API key).
class AiTools {
  static final _box = GetStorage();

  /// "Let AI fill gaps" (categories after import, column mapping). On by default.
  static bool get assist => _box.read('ai_assist') ?? true;
  static Future<void> setAssist(bool v) => _box.write('ai_assist', v);

  static bool get available => ai.isReady && assist;

  /// The first JSON object or array in a model reply (models sometimes add text or ``` fences).
  static dynamic _json(String text) {
    final t = text.replaceAll('```json', '').replaceAll('```', '');
    for (final pair in const [('{', '}'), ('[', ']')]) {
      final a = t.indexOf(pair.$1);
      final b = t.lastIndexOf(pair.$2);
      if (a >= 0 && b > a) {
        try {
          return jsonDecode(t.substring(a, b + 1));
        } catch (_) {}
      }
    }
    return null;
  }

  static Future<String> _ask(String system, String user) =>
      ai.complete(system: system, turns: [AiTurn(true, user)]);

  // ---------------------------------------------------------------------------
  // Categories
  // ---------------------------------------------------------------------------

  /// Picks a category for each merchant name (raw bank text is fine).
  /// Returns only valid answers: merchant → one of [categories].
  static Future<Map<String, String>> categorize(
    List<String> merchants, {
    required List<String> categories,
    void Function(int done, int total)? onProgress,
  }) async {
    await ai.load();
    if (!ai.isReady || merchants.isEmpty) return {};
    final out = <String, String>{};
    final size = ai.usesCloud ? 60 : 12;
    final lower = {for (final c in categories) c.toLowerCase(): c};
    final system = 'You sort bank transaction merchants into spending categories. '
        'Merchant names may be raw bank text (UPI ids, card descriptors, abbreviations); use your knowledge of '
        'companies and places worldwide. Categories (use exactly one of these words): ${categories.join(' | ')}. '
        'People\'s names and bank transfers to people are "Miscellaneous" unless clearly rent or salary. '
        'Reply with only a JSON object: {"<merchant exactly as given>": "<category>", ...}.';
    for (var i = 0; i < merchants.length; i += size) {
      final part = merchants.sublist(i, i + size > merchants.length ? merchants.length : i + size);
      try {
        final reply = await _ask(system, 'Merchants:\n${part.map((m) => '- $m').join('\n')}');
        final j = _json(reply);
        if (j is Map) {
          j.forEach((k, v) {
            final m = '$k'.trim();
            final c = lower['$v'.trim().toLowerCase()];
            if (c != null && part.contains(m)) out[m] = c;
          });
        }
      } catch (_) {
        if (i == 0) rethrow; // nothing worked: let the caller say so
      }
      onProgress?.call(i + part.length, merchants.length);
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // SMS: who was paid (the rules often pick up bank text instead)
  // ---------------------------------------------------------------------------

  static const _smsKey = 'ai_sms_reads';

  /// Key of one SMS in the cache (date + text, so the same text on another day is separate).
  static String smsKey(String date, String body) => '${body.hashCode}_${body.length}_$date';

  /// Earlier answers: key → {"m": merchant, "t": "debit"/"credit", "x": true when not a transaction}.
  static Map<String, Map<String, dynamic>> smsReads() {
    final raw = _box.read(_smsKey);
    if (raw is! Map) return {};
    return {
      for (final e in raw.entries)
        if (e.value is Map) '${e.key}': Map<String, dynamic>.from(e.value as Map)
    };
  }

  static Future<void> clearSmsReads() => _box.remove(_smsKey);

  /// Hides long numbers (account, card and reference numbers) before an SMS leaves the phone.
  static String _mask(String body) =>
      body.replaceAllMapped(RegExp(r'\d{8,}'), (m) => '#' * 6).replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Reads bank SMS with AI: the merchant or person paid (or who paid), debit/credit,
  /// and whether it is a real transaction at all (not an OTP, offer or reminder).
  /// [sms]: key → body. Answers are cached, so each SMS is read once.
  static Future<Map<String, Map<String, dynamic>>> readSms(
    Map<String, String> sms, {
    void Function(int done, int total)? onProgress,
  }) async {
    await ai.load();
    final cache = smsReads();
    final todo = sms.keys.where((k) => !cache.containsKey(k)).toList();
    if (!ai.isReady || todo.isEmpty) return cache;
    final size = ai.usesCloud ? 25 : 6;
    const system = 'You read bank and card SMS from any country and language. For each numbered SMS give: '
        '"m": the merchant, shop, service or person the money went to (for a debit) or came from (for a credit), '
        'as a short clean name people use ("Swiggy", "Amazon", "REWE", "Netflix", "Rahul Sharma"). '
        'Use the payee in UPI ids or card descriptors (paytmqr.swiggy@ybl -> Swiggy, AMZN Mktp -> Amazon). '
        'Never use the bank, card or account name, "UPI", "POS" or "NEFT" as the merchant; if no payee is named, '
        'use what the money was for ("ATM Withdrawal", "Salary", "Interest", "Card Bill") or "Unknown". '
        '"t": "debit" or "credit". '
        '"x": true only if it is not a completed transaction (OTP, offer, request, reminder, failed or declined). '
        'Reply with only a JSON object: {"1": {"m": "...", "t": "debit"}, "2": {...}}.';
    var changed = false;
    for (var i = 0; i < todo.length; i += size) {
      final part = todo.sublist(i, i + size > todo.length ? todo.length : i + size);
      final text = [for (var j = 0; j < part.length; j++) '${j + 1}. ${_mask(sms[part[j]]!)}'].join('\n');
      try {
        final j = _json(await _ask(system, 'SMS:\n$text'));
        if (j is Map) {
          for (var n = 0; n < part.length; n++) {
            final a = j['${n + 1}'];
            if (a is! Map) continue;
            final m = '${a['m'] ?? ''}'.trim();
            final t = '${a['t'] ?? ''}'.trim().toLowerCase();
            cache[part[n]] = {
              if (m.isNotEmpty && m.length <= 60) 'm': m,
              if (t == 'debit' || t == 'credit') 't': t,
              if (a['x'] == true) 'x': true,
            };
            changed = true;
          }
        }
      } catch (_) {
        if (i == 0 && !changed) rethrow;
      }
      onProgress?.call(i + part.length, todo.length);
      if (changed) await _box.write(_smsKey, cache);
    }
    return cache;
  }

  /// Puts AI's reading of each SMS (see [readSms]) into parsed SMS transactions
  /// (with "_sms" = body): a better Merchant, and drops what isn't a transaction.
  /// Returns how many changed.
  static int applySmsReads(List<Map<String, String>> txns, [Map<String, Map<String, dynamic>>? reads]) {
    final r = reads ?? smsReads();
    if (r.isEmpty) return 0;
    var changed = 0;
    txns.removeWhere((t) {
      final a = r[smsKey(t['datetime'] ?? '', t['_sms'] ?? '')];
      if (a == null) return false;
      if (a['x'] == true) {
        changed++;
        return true;
      }
      final m = a['m'] as String?;
      if (m != null && m != 'Unknown' && m != t['Merchant']) {
        t['Merchant'] = m;
        changed++;
      }
      return false;
    });
    return changed;
  }

  // ---------------------------------------------------------------------------
  // Import: which column is which
  // ---------------------------------------------------------------------------

  /// Suggests a file column for each wanted field ([fields]: key → description).
  /// Returns key → column name (only names that exist in [headers]).
  static Future<Map<String, String>> mapColumns({
    required List<String> headers,
    required List<List<dynamic>> table,
    required Map<String, String> fields,
    Map<String, List<String>> extraChoices = const {},
  }) async {
    await ai.load();
    if (!available) return {};
    final sample = table.skip(1).take(5).map((r) => r.map((c) => '$c').join(' | ')).join('\n');
    final fieldList = fields.entries.map((e) => '- "${e.key}": ${e.value}').join('\n');
    final extra = extraChoices.entries
        .map((e) => 'For "${e.key}" you may also answer: ${e.value.map((v) => '"$v"').join(', ')}.')
        .join(' ');
    final reply = await _ask(
      'You map columns of a bank or spreadsheet file. Reply with only a JSON object from field to the exact column name. $extra',
      'Columns: ${headers.map((h) => '"$h"').join(', ')}\n\nFirst rows (same order):\n$sample\n\nFields:\n$fieldList',
    );
    final j = _json(reply);
    final out = <String, String>{};
    if (j is Map) {
      j.forEach((k, v) {
        final key = '$k';
        final col = '$v';
        if (!fields.containsKey(key)) return;
        if (headers.contains(col) || (extraChoices[key]?.contains(col) ?? false)) out[key] = col;
      });
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Changes from chat ("add 12.50 lunch at Rewe yesterday", "put Netflix under Leisure")
  // ---------------------------------------------------------------------------

  static final _addRe = RegExp(
      r"^\s*(please\s+)?(add|log|record|note|track|enter|i\s+(just\s+)?(spent|paid|bought|got|received|earned)|spent|paid|received|got paid)\b",
      caseSensitive: false);
  static final _catRe = RegExp(
      r"\b(categor(y|ise|ize|ies)|put|move|mark|set|change|classify)\b.*\b(as|to|under|into|category)\b",
      caseSensitive: false);

  /// True when the message looks like a change rather than a question.
  static bool looksLikeChange(String text) =>
      !text.trim().endsWith('?') && (_addRe.hasMatch(text) && RegExp(r'\d').hasMatch(text) || _catRe.hasMatch(text));

  /// Turns a request into a change to confirm:
  /// {"action":"add","date":"yyyy-MM-dd HH:mm","amount":12.5,"type":"Debit|Credit","merchant":"…","category":"…"}
  /// {"action":"set_category","merchant":"<one of merchants>","category":"…"}
  /// Null when it isn't a change.
  static Future<Map<String, dynamic>?> parseChange(
    String text, {
    required List<String> merchants,
    required List<String> categories,
    required String currency,
  }) async {
    final now = DateTime.now();
    final reply = await _ask(
      'You turn a user\'s request about their money records into one JSON object, nothing else. Today is '
          '${DateFormat('EEEE yyyy-MM-dd HH:mm').format(now)}. Amounts are in $currency.\n'
          'To add a transaction: {"action":"add","date":"yyyy-MM-dd HH:mm","amount":<positive number>,'
          '"type":"Debit" (money out) or "Credit" (money in),"merchant":"<who/where>","category":"<one of the categories or empty>"}\n'
          'To change the category of a merchant: {"action":"set_category","merchant":"<exactly one of the known merchants>",'
          '"category":"<one of the categories>"}\n'
          'If it is neither: {"action":"none"}.\n'
          'Categories: ${categories.join(' | ')}\n'
          'Known merchants: ${merchants.take(150).join(' | ')}',
      text,
    );
    final j = _json(reply);
    if (j is! Map) return null;
    final m = Map<String, dynamic>.from(j);
    final action = '${m['action']}';
    final catLower = {for (final c in categories) c.toLowerCase(): c};
    if (action == 'add') {
      final amount = (m['amount'] is num) ? (m['amount'] as num).toDouble() : double.tryParse('${m['amount']}');
      if (amount == null || amount <= 0) return null;
      final date = DateTime.tryParse('${m['date']}'.replaceFirst(' ', 'T')) ?? now;
      final type = '${m['type']}'.toLowerCase().startsWith('c') ? 'Credit' : 'Debit';
      return {
        'action': 'add',
        'date': date.toIso8601String(),
        'amount': amount,
        'type': type,
        'merchant': '${m['merchant'] ?? ''}'.trim(),
        'category': catLower['${m['category'] ?? ''}'.trim().toLowerCase()] ?? '',
      };
    }
    if (action == 'set_category') {
      final merchant = '${m['merchant'] ?? ''}'.trim();
      final cat = catLower['${m['category'] ?? ''}'.trim().toLowerCase()];
      if (merchant.isEmpty || cat == null) return null;
      return {'action': 'set_category', 'merchant': merchant, 'category': cat};
    }
    return null;
  }
}
