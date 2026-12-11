import 'dart:convert';

import 'package:get_storage/get_storage.dart';
import 'package:intl/intl.dart';

import 'local_ai.dart';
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

  /// Automatic AI (categories, SMS, column mapping). Not on an on-device model that closed
  /// the app last time, until it has worked again.
  static bool get available => ai.isReady && assist && (ai.usesCloud || !LocalAi.suspect);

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
  // Import from file: what kind of table, which sheet, tables out of PDF text
  // ---------------------------------------------------------------------------

  /// Which sheet of a workbook holds the transactions or prices. Null if unsure.
  static Future<String?> pickSheet(Map<String, List<List<dynamic>>> sheets) async {
    if (sheets.length < 2) return sheets.keys.firstOrNull;
    final desc = sheets.entries
        .map((e) => '"${e.key}" (${e.value.length} rows): ${e.value.take(4).map((r) => r.take(8).join(' | ')).join(' / ')}')
        .join('\n');
    final j = _json(await _ask(
        'Pick the sheet that holds dated money transactions or prices. Reply only {"sheet":"<name>"}.', desc));
    final name = j is Map ? '${j['sheet']}' : '';
    return sheets.containsKey(name) ? name : null;
  }

  /// "statement" (bank/card statement: description with debit/credit or signed amount),
  /// "transactions" (has a type column like Credit/Debit plus one amount), or "stock" (prices).
  static Future<String?> classifyTable(List<String> headers, List<List<dynamic>> table) async {
    final sample = table.skip(1).take(6).map((r) => r.map((c) => '$c').join(' | ')).join('\n');
    final j = _json(await _ask(
        'Classify a table the user imports into a money app. Reply only {"kind":"statement"|"transactions"|"stock"}: '
            '"statement" = bank or card statement (description plus debit/credit columns, withdrawal/deposit, or one signed amount); '
            '"transactions" = one amount column plus a type column (Credit/Debit, income/expense or names of things); '
            '"stock" = stock or fund prices over time (open/high/low/close, NAV).',
        'Columns: ${headers.join(' | ')}\nFirst rows:\n$sample'));
    final k = j is Map ? '${j['kind']}' : '';
    return const ['statement', 'transactions', 'stock'].contains(k) ? k : null;
  }

  /// Reads transactions (or prices) out of a statement's text (PDF or pasted), in parts.
  /// Returns a table: [Date, Description, Debit, Credit, Currency] (statements) or
  /// [Date, Close] (prices); null when nothing was found.
  static Future<({String kind, List<List<dynamic>> table})?> tableFromText(
    String text, {
    void Function(int done, int total)? onProgress,
  }) async {
    await ai.load();
    if (!ai.isReady) return null;
    // On-device: a part plus the rows written back must fit the model's context.
    final size = ai.usesCloud ? 12000 : (ai.contextBudget * 0.45).round().clamp(1200, 4000);
    final parts = <String>[];
    for (var i = 0; i < text.length; i += size) {
      // Cut at a line end so a transaction isn't split between parts.
      var end = i + size >= text.length ? text.length : text.lastIndexOf('\n', i + size);
      if (end <= i) end = (i + size).clamp(0, text.length);
      parts.add(text.substring(i, end));
      i = end - size; // the loop adds size
    }
    const system = 'You extract money transactions from bank, card or broker statement text (any country or language). '
        'Text from PDFs may have columns run together; use the dates, amounts and running balance to tell debits from credits. '
        'Reply only JSON: {"kind":"statement","rows":[["yyyy-MM-dd HH:mm","description","debit","credit","currency code"],...]} '
        'with debit or credit empty, plain numbers (no thousands separators), and the ISO currency code (EUR, INR, USD...). '
        'For price lists (stock, fund NAV) use {"kind":"stock","rows":[["yyyy-MM-dd","closing price"],...]}. '
        'Skip opening/closing balances, totals, headers and page footers. If there are no transactions: {"kind":"none","rows":[]}.';
    var kind = 'none';
    final rows = <List<dynamic>>[];
    for (var p = 0; p < parts.length; p++) {
      try {
        final j = _json(await _ask(system, parts[p]));
        if (j is Map && j['rows'] is List) {
          final k = '${j['kind']}';
          if (k == 'statement' || k == 'stock') kind = k;
          for (final r in j['rows'] as List) {
            if (r is List && r.length >= 2) rows.add(r.map((c) => '${c ?? ''}'.trim()).toList());
          }
        }
      } catch (_) {
        if (p == 0 && rows.isEmpty) rethrow;
      }
      onProgress?.call(p + 1, parts.length);
    }
    if (rows.isEmpty || kind == 'none') return null;
    final header = kind == 'stock'
        ? <dynamic>['Date', 'Close']
        : <dynamic>['Date', 'Description', 'Debit', 'Credit', 'Currency'];
    return (
      kind: kind,
      table: [
        header,
        for (final r in rows) [for (var c = 0; c < header.length; c++) c < r.length ? r[c] : ''],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Chat that runs the app: turn a request into steps the user confirms
  // ---------------------------------------------------------------------------

  static final _cmdRe = RegExp(
      r'\b(add|log|record|track|enter|spent|paid|bought|received|remove|delete|drop|erase|edit|change|update|fix|rename|'
      r'set|put|move|mark|classify|categori[sz]e|categor(y|ies)|create|make|build|start|new|import|load|read|open|show me the|'
      r'switch|save|export|share|chart|plot|graph|turn)\b',
      caseSensitive: false);

  /// True when a message probably asks the app to do something (not just a question).
  static bool looksLikeCommand(String text) {
    final t = text.trim();
    if (RegExp(r'https?://', caseSensitive: false).hasMatch(t)) return true;
    final first = t.split(RegExp(r'\s+')).take(3).join(' ');
    if (RegExp(r'^(how|what|which|when|where|who|why|is|are|do|does|did|can i|should|compare|list|show)\b', caseSensitive: false)
            .hasMatch(t) &&
        !RegExp(r'^(can you|could you|please)\b', caseSensitive: false).hasMatch(t)) {
      return false;
    }
    return _cmdRe.hasMatch(first) || _cmdRe.hasMatch(t) && !t.endsWith('?');
  }

  /// The steps the app can take for the user, with their fields.
  static const actionsHelp = '''
Steps you can use (field values in <>):
{"do":"create_chart","name":"<new chart name>","mode":"Transaction"|"Stock","rows":[ROW,...]}  makes and opens a new saved chart
{"do":"add_transactions","rows":[ROW,...]}  adds to the open chart
{"do":"remove_transactions","match":MATCH}  removes the open chart's transactions that match
{"do":"edit_transactions","match":MATCH,"set":{"date":"yyyy-MM-dd HH:mm","type":"Debit|Credit","amount":<n>,"merchant":"..."}}  (only the fields to change)
{"do":"set_category","merchant":"<merchant as in the data>","category":"<category>"}  all its transactions
{"do":"add_category","name":"<new category>"}   {"do":"remove_category","name":"<custom category>"}
{"do":"auto_categorize"}  AI sorts merchants without a category (and re-reads SMS merchants)
{"do":"import_file"}  user picks a file (statement CSV/Excel/PDF, stock prices); AI maps its columns
{"do":"import_attachment"}  imports the file attached to this message the same way (best for tables and PDF statements)
{"do":"import_sms"}  reads bank SMS
{"do":"open_chart","name":"<saved chart>"}   {"do":"delete_chart","name":"<saved chart>"}
{"do":"save_chart","name":"<name>"}  saves the open chart   {"do":"export"}  shares the open chart as CSV
{"do":"set_chart_mode","mode":"Transaction"|"Stock"}   {"do":"set_currency","code":"<ISO code>"}  the app currency
{"do":"get_prices","symbols":["<Yahoo Finance symbol: NVDA, AAPL, SAP.DE, RELIANCE.NS, ^GSPC, BTC-USD, EURUSD=X>"],"from":"yyyy-MM-dd","to":"yyyy-MM-dd","name":"<chart name>"}  downloads real daily closing prices and opens them as a Stock chart
{"do":"read_web","url":"<a page that has the data the user wants>"}  the app reads the page and gives you its text, then you plan again (use for public data you don't have)
ROW = {"date":"yyyy-MM-dd HH:mm","type":"Debit" (money out)|"Credit" (money in)|"<name of the series, e.g. a stock>","amount":<positive number>,"merchant":"<who/what>","category":"<category or empty>","currency":"<ISO code or empty>"}
MATCH = {"merchant":"<text in the merchant>","date":"yyyy-MM-dd" or "yyyy-MM","amount":<n>,"type":"Debit|Credit"} (only fields the user named)''';

  /// The same steps, short, for on-device models (small context).
  static const actionsHelpShort = '''
Steps:
{"do":"add_transactions","rows":[ROW]}  {"do":"create_chart","name":"..","rows":[ROW]}
{"do":"remove_transactions","match":M}  {"do":"edit_transactions","match":M,"set":{"amount":1,"merchant":".."}}
{"do":"set_category","merchant":"..","category":".."}  {"do":"add_category","name":".."}  {"do":"remove_category","name":".."}
{"do":"auto_categorize"} {"do":"import_file"} {"do":"import_attachment"} {"do":"import_sms"} {"do":"export"}
{"do":"open_chart","name":".."} {"do":"save_chart","name":".."} {"do":"delete_chart","name":".."}
{"do":"set_chart_mode","mode":"Stock"} {"do":"set_currency","code":"EUR"}
{"do":"get_prices","symbols":["NVDA"],"from":"yyyy-MM-dd","to":"yyyy-MM-dd","name":".."} real stock/crypto prices
{"do":"read_web","url":"https://..."} read a page, then plan again
ROW={"date":"yyyy-MM-dd HH:mm","type":"Debit"|"Credit","amount":12.5,"merchant":"..","category":".."}
M={"merchant":"..","date":"yyyy-MM-dd","amount":1}''';

  /// Clear commands done without asking a model (fast, and the same with any AI).
  static List<Map<String, dynamic>>? quickSteps(String text, {bool hasFile = false}) {
    final raw = text.trim().replaceAll(RegExp(r'[.!]+$'), '');
    final t = raw.toLowerCase();
    RegExpMatch? m(String re) => RegExp(re, caseSensitive: false).firstMatch(raw);
    String name(RegExpMatch x) => x.group(1)!.trim().replaceAll(RegExp(r'''^["'“”]+|["'“”]+$'''), '');
    if (hasFile && (t.isEmpty || RegExp(r'^(please )?(import|load|add|read|use|make|create|turn|chart)\b').hasMatch(t))) {
      return [
        {'do': 'import_attachment'}
      ];
    }
    if (RegExp(r'^(please )?(auto[ -]?categori[sz]e|categori[sz]e (my |all |the )?(transactions|merchants|spending|everything)|fix (my |the )?(merchants|categories))')
        .hasMatch(t)) {
      return [
        {'do': 'auto_categorize'}
      ];
    }
    if (RegExp(r'^(please )?(import|read|load|get|fetch) (my |the )?(bank )?(sms|messages|texts)\b').hasMatch(t)) {
      return [
        {'do': 'import_sms'}
      ];
    }
    if (RegExp(r'^(please )?(import|load|read|upload) (a |my |the |an )?(bank |card )?(statement|file|pdf|csv|excel|spreadsheet|sheet|stock)').hasMatch(t)) {
      return [
        {'do': 'import_file'}
      ];
    }
    if (RegExp(r'^(please )?(export|share) (this |the |my )?chart').hasMatch(t)) {
      return [
        {'do': 'export'}
      ];
    }
    final mode = RegExp(r'\b(switch|set|change|put)\b.*\b(stock|transaction)s? mode').firstMatch(t);
    if (mode != null) {
      return [
        {'do': 'set_chart_mode', 'mode': mode.group(2) == 'stock' ? 'Stock' : 'Transaction'}
      ];
    }
    final save = m(r'^(?:please )?save (?:this |the |my )?chart (?:as|named|called) (.+)$');
    if (save != null) {
      return [
        {'do': 'save_chart', 'name': name(save)}
      ];
    }
    final addCat = m(r'^(?:please )?(?:add|create|make|new) (?:a )?(?:new )?category (?:called |named )?(.+)$');
    if (addCat != null) {
      return [
        {'do': 'add_category', 'name': name(addCat)}
      ];
    }
    final rmCat = m(r'^(?:please )?(?:remove|delete) (?:the )?category (?:called |named )?(.+)$');
    if (rmCat != null) {
      return [
        {'do': 'remove_category', 'name': name(rmCat)}
      ];
    }
    final open = m(r'^(?:please )?open (?:the |my )?(?:saved )?chart (?:called |named )?(.+)$');
    if (open != null) {
      return [
        {'do': 'open_chart', 'name': name(open)}
      ];
    }
    return null;
  }

  /// Plans what to do for a request: {"reply": "<short text>", "steps": [ {...}, ... ]}.
  /// No steps means it is a question (the caller answers it from the data).
  static Future<({String reply, List<Map<String, dynamic>> steps})> plan(
    String request, {
    required String appState,
    required List<String> categories,
    String? attachment,
    List<({bool user, String text})> history = const [],
  }) async {
    final now = DateTime.now();
    final small = !ai.usesCloud;
    final system = 'You run the money app "Where\'s My Money" for the user. Turn their request into steps the app performs. '
        'Today is ${DateFormat('EEEE yyyy-MM-dd HH:mm').format(now)}.\n${small ? actionsHelpShort : actionsHelp}\n'
        'Categories: ${categories.join(' | ')}\n'
        'Rules: be helpful and do what the user asks with the steps above. The user\'s own transactions come only from '
        'the request, attached data and APP STATE (never make up their spending). Public data is fine: prices of stocks, '
        'funds, indexes, crypto or currencies → get_prices (pick the ticker yourself, work out dates like "last month"); '
        'other public data → read_web with a page you know has it, or use well-known facts and say so in "reply". '
        'For data in the message, a link or an attachment, put every row in the steps (or use import_attachment for a '
        'table/statement file). If the user only asks a question about their own money, reply {"reply":"","steps":[]}. '
        'Ask in "reply" (no steps) only when you really can\'t guess.\n'
        'Reply only JSON: {"reply":"<one short sentence saying what you will do>","steps":[...]}.\n\nAPP STATE:\n$appState';
    final turns = <AiTurn>[
      for (final h in history) AiTurn(h.user, h.text),
      AiTurn(true, attachment == null ? request : '$request\n\nATTACHED:\n$attachment'),
    ];
    var out = await ai.complete(system: system, turns: turns);
    var j = _json(out);
    if (j is! Map) {
      // Small on-device models sometimes answer in prose: ask once more for JSON only.
      out = await ai.complete(system: system, turns: [
        ...turns,
        AiTurn(false, out),
        AiTurn(true, 'Reply with only the JSON object {"reply":"...","steps":[...]} and nothing else.'),
      ]);
      j = _json(out);
    }
    if (j is! Map) return (reply: '', steps: <Map<String, dynamic>>[]);
    final steps = <Map<String, dynamic>>[
      for (final s in (j['steps'] is List ? j['steps'] as List : const []))
        if (s is Map && s['do'] is String) Map<String, dynamic>.from(s),
    ];
    return (reply: '${j['reply'] ?? ''}'.trim(), steps: steps);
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
