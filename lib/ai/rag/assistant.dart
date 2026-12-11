import 'package:flutter/foundation.dart';
import 'package:get_storage/get_storage.dart';
import 'package:http/http.dart' as http;

import 'package:intl/intl.dart';

import '../../currency_helper.dart';
import '../../data/categories.dart';
import '../../data/stores.dart';
import '../../import/file_reader.dart';
import '../app_control.dart';
import '../../ui/ios.dart' show Money;
import '../ai_tools.dart';
import '../ai_service.dart';
import '../gemini_ai.dart';
import 'ledger.dart';
import 'query_parser.dart';
import 'retriever.dart';

class ChatMessage {
  final bool user;
  String text;
  final DateTime at;
  String? scope;
  int? matched;
  String? model;
  bool error;
  List<Txn> sources;

  /// A change the AI proposes (add a transaction, set a category) and its state.
  Map<String, dynamic>? action;
  String? actionState; // pending | applied | cancelled

  /// A file sent with the message (kept while the app runs, for "import the attached file").
  ImportedFile? attachment;

  ChatMessage(this.user, this.text,
      {DateTime? at, this.scope, this.matched, this.model, this.error = false, List<Txn>? sources, this.action, this.actionState})
      : at = at ?? DateTime.now(),
        sources = sources ?? [];

  Map<String, dynamic> toJson() => {
        'u': user,
        't': text,
        'at': at.toIso8601String(),
        if (scope != null) 's': scope,
        if (matched != null) 'm': matched,
        if (model != null) 'model': model,
        if (error) 'e': true,
        if (action != null) 'a': action,
        if (actionState != null) 'as': actionState,
      };

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        j['u'] == true,
        '${j['t'] ?? ''}',
        at: DateTime.tryParse('${j['at']}'),
        scope: j['s'] as String?,
        matched: (j['m'] as num?)?.toInt(),
        model: j['model'] as String?,
        error: j['e'] == true,
        action: j['a'] is Map ? Map<String, dynamic>.from(j['a'] as Map) : null,
        actionState: j['as'] as String?,
      );
}

/// The "Ask AI" conversation: finds the facts for each question (RAG over the
/// open chart's transactions) and asks the chosen model (on-device or BYOK).
class MoneyAssistant extends ChangeNotifier {
  final _box = GetStorage();
  final List<ChatMessage> messages = [];
  bool busy = false;
  ParsedQuery? _last;
  bool _loaded = false;

  void load() {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = _box.read('ai_chat');
      if (raw is List) {
        for (final m in raw) {
          if (m is Map) messages.add(ChatMessage.fromJson(Map<String, dynamic>.from(m)));
        }
      }
    } catch (_) {}
  }

  void save() => _save();

  void _save() {
    final keep = messages.length > 60 ? messages.sublist(messages.length - 60) : messages;
    _box.write('ai_chat', keep.map((m) => m.toJson()).toList());
  }

  void clear() {
    messages.clear();
    _last = null;
    _save();
    notifyListeners();
  }

  static String systemPrompt(String facts, {required bool small}) {
    final sym = Money.symbol;
    if (small) {
      return 'You are the money assistant in the app "Where\'s My Money". Answer about the user\'s transactions '
          'using ONLY the FACTS. Totals in FACTS are exact: quote them, do not add numbers yourself. '
          'If nothing matched, say so. Use $sym for amounts. Answer in 1-4 short sentences.\n\nFACTS:\n$facts';
    }
    return '''You are the money assistant inside the app "Where's My Money". You answer questions about the user's own transactions.

Rules:
- Use ONLY the FACTS below. Totals, averages, comparisons and breakdowns in FACTS are already calculated exactly: quote them. Don't add up transactions yourself unless the question is about a few listed ones.
- If FACTS say nothing matched, say so plainly and suggest a better question (another period or merchant).
- Categories come from merchant names (e.g. Zomato, Swiggy and Uber Eats are Food & Dining). When it helps, name the merchants behind a total.
- Write amounts with the currency symbol $sym. Start with a direct answer in 1–2 sentences, then at most 5 short bullet points ("- ") if useful. Use **bold** for key numbers. No tables, no headings.
- For advice, be specific to these numbers (biggest categories, recurring payments, changes vs before) and practical.
- Never invent transactions, merchants, amounts or dates. Say what period the answer covers.

FACTS:
$facts''';
  }

  /// Text of the web pages linked in [text] (tags removed), or null.
  /// With on-device AI nothing goes online unless the user allows it ([allowOnline]).
  static Future<String?> _readLinks(String text, Future<bool> Function(List<String> urls)? allowOnline) async {
    final urls = RegExp(r'https?://[^\s<>"]+').allMatches(text).map((m) => m.group(0)!).take(3).toList();
    if (urls.isEmpty) return null;
    if (!ai.usesCloud && (allowOnline == null || !await allowOnline(urls))) {
      return '(The user did not allow opening the link, so its page was not read. Say so if the request needs it.)';
    }
    final b = StringBuffer();
    for (final u in urls) {
      try {
        final r = await http.get(Uri.parse(u)).timeout(const Duration(seconds: 15));
        var body = r.body;
        body = body
            .replaceAll(RegExp(r'<(script|style)[^>]*>[\s\S]*?</\1>', caseSensitive: false), ' ')
            .replaceAll(RegExp(r'<(br|/p|/tr|/li|/h\d|/div)[^>]*>', caseSensitive: false), '\n')
            .replaceAll(RegExp(r'</t[dh]>', caseSensitive: false), ' | ')
            .replaceAll(RegExp(r'<[^>]+>'), ' ')
            .replaceAll('&nbsp;', ' ')
            .replaceAll('&amp;', '&')
            .replaceAll(RegExp(r'[ \t]+'), ' ')
            .replaceAll(RegExp(r'\n\s*\n+'), '\n');
        b.writeln('--- $u ---\n${body.length > 15000 ? body.substring(0, 15000) : body}');
      } catch (e) {
        b.writeln('--- $u --- (could not open: $e)');
      }
    }
    return b.toString();
  }

  Future<void> ask(String question, Ledger ledger,
      {AppControl? control, ImportedFile? attachment, Future<bool> Function(List<String> urls)? allowOnline}) async {
    final text = question.trim();
    if ((text.isEmpty && attachment == null) || busy) return;
    busy = true;
    final history = messages.where((m) => !m.error).toList();
    messages.add(ChatMessage(true, attachment == null ? text : '📎 ${attachment.name}${text.isEmpty ? '' : '\n$text'}'));
    final answer = ChatMessage(false, '', model: ai.activeLabel);
    messages.add(answer);
    notifyListeners();

    try {
      await ai.load();
      if (!ai.isReady) {
        throw Exception('Ask AI isn\'t set up yet. Add a free API key or download an on-device model in Settings → Ask AI.');
      }
      // Something to do in the app ("add 12.50 lunch at Rewe", "import my statement", a file or a link
      // to turn into a chart)? Plan the steps; the user confirms them with Apply.
      final links = await _readLinks(text, allowOnline);
      if (control != null && (attachment != null || links != null || AiTools.looksLikeCommand(text))) {
        // Clear commands ("auto categorize", "import my SMS", "save this chart as X", a file
        // to import) need no model: same result with on-device AI and API keys.
        final quick = AiTools.quickSteps(text,
            hasFile: attachment != null && (attachment.isTable || attachment.ext == 'pdf') && links == null);
        if (quick != null) {
          answer
            ..action = {'action': 'plan', 'steps': quick}
            ..actionState = 'pending'
            ..attachment = attachment
            ..text = 'Here\'s what I\'ll do:';
          return;
        }
        answer.text = attachment != null ? 'Reading ${attachment.name}…' : (links != null ? 'Reading the link…' : '');
        notifyListeners();
        final small = !ai.usesCloud;
        final room = small ? (ai.contextBudget * 0.5).round().clamp(1000, 4000) : 24000;
        var data = [
          if (attachment != null) 'File "${attachment.name}":\n${attachment.asText(maxChars: room)}',
          if (links != null) links.length > room ? links.substring(0, room) : links,
        ].join('\n\n');
        Future<({String reply, List<Map<String, dynamic>> steps})> planNow() => AiTools.plan(
              text.isEmpty ? 'Make a chart from this.' : text,
              appState: control.stateText(compact: small),
              categories: [...allCategories.where((c) => c != 'N/A'), ...CustomCategoryStorage.load()],
              attachment: data.isEmpty ? null : data,
              history: [
                for (final m in history.skip(history.length > (small ? 2 : 4) ? history.length - (small ? 2 : 4) : 0))
                  (user: m.user, text: m.text.length > 600 ? m.text.substring(0, 600) : m.text),
              ],
            );
        var p = await planNow();
        // The AI may first want to read a web page with the data (read_web): read it and plan again.
        for (var hop = 0; hop < 2; hop++) {
          final urls = p.steps.where((st) => st['do'] == 'read_web').map((st) => '${st['url'] ?? ''}').where((u) => u.startsWith('http')).toList();
          if (urls.isEmpty) break;
          answer.text = 'Reading ${Uri.tryParse(urls.first)?.host ?? 'the page'}…';
          notifyListeners();
          final page = await _readLinks(urls.join(' '), allowOnline);
          if (page == null) break;
          final cut = page.length > room ? page.substring(0, room) : page;
          data = [if (data.isNotEmpty) data, 'Web page(s) you asked to read:\n$cut'].join('\n\n');
          p = await planNow();
        }
        p = (reply: p.reply, steps: p.steps.where((st) => st['do'] != 'read_web').toList());
        if (p.steps.isNotEmpty) {
          answer
            ..action = {'action': 'plan', 'steps': p.steps}
            ..actionState = 'pending'
            ..attachment = attachment
            ..text = p.reply.isEmpty ? 'Here\'s what I\'ll do:' : p.reply;
          return;
        }
        if (p.reply.isNotEmpty) {
          answer.text = p.reply; // a question back, or why it can't be done
          return;
        }
        answer.text = '';
      }

      final q = QueryParser.parse(text);
      if (_last != null && QueryParser.isFollowUp(text)) q.inheritFrom(_last!);
      _last = q;

      final r = await Retriever.run(ledger, q, budget: ai.contextBudget, embedder: ai.embedder);
      answer
        ..scope = r.scope
        ..matched = r.matched.length
        ..sources = r.matched;
      notifyListeners();

      final small = !ai.usesCloud;
      final turns = <AiTurn>[
        for (final m in history.skip(history.length > 6 ? history.length - 6 : 0)) AiTurn(m.user, m.text),
        AiTurn(true, text),
      ];
      final out = await ai.complete(
        system: systemPrompt(r.context, small: small),
        turns: turns,
        onPartial: (p) {
          answer.text = p;
          notifyListeners();
        },
      );
      answer.text = out.trim().isEmpty ? 'I couldn\'t find an answer for that.' : out.trim();
    } catch (e) {
      answer
        ..error = true
        ..text = '$e'.replaceFirst('Exception: ', '');
    } finally {
      busy = false;
      _save();
      notifyListeners();
    }
  }
}

final assistant = MoneyAssistant();

/// "Add **money out** of **€12.50** at **Rewe** on **Mon 8 Dec, 13:00**?"
String describeChange(Map<String, dynamic> a) {
  if (a['action'] == 'add') {
    final d = DateTime.tryParse('${a['date']}') ?? DateTime.now();
    final out = a['type'] == 'Debit';
    final m = '${a['merchant'] ?? ''}';
    final c = '${a['category'] ?? ''}';
    return 'Add ${out ? '**money out**' : '**money in**'} of **${Money.fmt((a['amount'] as num).toDouble())}**'
        '${m.isEmpty ? '' : ' ${out ? 'at' : 'from'} **$m**'} on **${DateFormat('EEE d MMM, HH:mm').format(d)}**'
        '${c.isEmpty ? '' : ' ($c)'}?';
  }
  return 'Put **${a['merchant']}** under **${a['category']}**? This applies to all its transactions.';
}
