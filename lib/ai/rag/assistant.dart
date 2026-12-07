import 'package:flutter/foundation.dart';
import 'package:get_storage/get_storage.dart';

import '../../ui/ios.dart' show Money;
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

  ChatMessage(this.user, this.text, {DateTime? at, this.scope, this.matched, this.model, this.error = false, List<Txn>? sources})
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
      };

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        j['u'] == true,
        '${j['t'] ?? ''}',
        at: DateTime.tryParse('${j['at']}'),
        scope: j['s'] as String?,
        matched: (j['m'] as num?)?.toInt(),
        model: j['model'] as String?,
        error: j['e'] == true,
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

  Future<void> ask(String question, Ledger ledger) async {
    final text = question.trim();
    if (text.isEmpty || busy) return;
    busy = true;
    final history = messages.where((m) => !m.error).toList();
    messages.add(ChatMessage(true, text));
    final answer = ChatMessage(false, '', model: ai.activeLabel);
    messages.add(answer);
    notifyListeners();

    try {
      await ai.load();
      if (!ai.isReady) {
        throw Exception('Ask AI isn\'t set up yet. Add a free API key or download an on-device model in Settings → Ask AI.');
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
