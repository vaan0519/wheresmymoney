import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'local_embedder.dart';

/// Turns short texts (merchant names, a question's topic) into vectors with the
/// user's own API key, so "coffee" can find "Third Wave" or "Blue Tokai" even
/// when the words don't match. Supported: Gemini, OpenAI, OpenRouter.
/// Groq and Claude have no embedding API; then search stays keyword-based.
/// Provider 'local' is the on-device EmbeddingGemma model (nothing leaves the phone).
class Embedder {
  final String provider;
  final String key;
  const Embedder(this.provider, this.key);

  static const supported = {'gemini', 'openai', 'openrouter'};

  String get model => switch (provider) {
        'local' => 'embeddinggemma-2-270m',
        'gemini' => 'gemini-embedding-001',
        'openai' => 'text-embedding-3-small',
        _ => 'openai/text-embedding-3-small',
      };

  String get cacheId => '${provider}_${model.replaceAll('/', '-')}';

  /// Vectors for [texts] (same order), or null when the call failed.
  Future<List<List<double>>?> embed(List<String> texts) async {
    if (texts.isEmpty) return const [];
    final out = <List<double>>[];
    const batch = 96;
    for (var i = 0; i < texts.length; i += batch) {
      final part = texts.sublist(i, math.min(i + batch, texts.length));
      final v = await _call(part);
      if (v == null || v.length != part.length) return null;
      out.addAll(v);
    }
    return out;
  }

  Future<List<List<double>>?> _call(List<String> texts) async {
    if (provider == 'local') {
      final v = await LocalEmbedder.embed(texts);
      return v == null ? null : [for (final x in v) _norm(x)];
    }
    try {
      if (provider == 'gemini') {
        final res = await http
            .post(
              Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$model:batchEmbedContents'),
              headers: {'Content-Type': 'application/json', 'x-goog-api-key': key.trim()},
              body: jsonEncode({
                'requests': [
                  for (final t in texts)
                    {
                      'model': 'models/$model',
                      'content': {
                        'parts': [
                          {'text': t}
                        ]
                      },
                      'outputDimensionality': 256,
                    }
                ]
              }),
            )
            .timeout(const Duration(seconds: 30));
        if (res.statusCode != 200) return null;
        final list = (jsonDecode(res.body)['embeddings'] as List?) ?? const [];
        return [for (final e in list) _norm(((e as Map)['values'] as List).map((x) => (x as num).toDouble()).toList())];
      }
      final url = provider == 'openai' ? 'https://api.openai.com/v1/embeddings' : 'https://openrouter.ai/api/v1/embeddings';
      final res = await http
          .post(
            Uri.parse(url),
            headers: {
              'Authorization': 'Bearer ${key.trim()}',
              'Content-Type': 'application/json',
              if (provider == 'openrouter') 'X-Title': 'WheresMyMoney',
            },
            body: jsonEncode({
              'model': model,
              'input': texts,
              if (provider == 'openai') 'dimensions': 256,
            }),
          )
          .timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) return null;
      final data = (jsonDecode(res.body)['data'] as List?) ?? const [];
      final sorted = data.whereType<Map>().toList()
        ..sort((a, b) => ((a['index'] as num?) ?? 0).compareTo((b['index'] as num?) ?? 0));
      return [for (final e in sorted) _norm((e['embedding'] as List).map((x) => (x as num).toDouble()).toList())];
    } catch (_) {
      return null;
    }
  }

  static List<double> _norm(List<double> v) {
    var s = 0.0;
    for (final x in v) {
      s += x * x;
    }
    final n = math.sqrt(s);
    if (n == 0) return v;
    return [for (final x in v) x / n];
  }

  static double cosine(List<double> a, List<double> b) {
    final n = math.min(a.length, b.length);
    var s = 0.0;
    for (var i = 0; i < n; i++) {
      s += a[i] * b[i];
    }
    return s;
  }
}

/// Merchant-name vectors, kept in a file per model so each merchant is sent once.
class EmbeddingCache {
  static final Map<String, Map<String, List<double>>> _mem = {};

  static Future<File> _file(String id) async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/wmm_vectors_$id.json');
  }

  static Future<Map<String, List<double>>> _load(String id) async {
    final m = _mem[id];
    if (m != null) return m;
    final out = <String, List<double>>{};
    try {
      final f = await _file(id);
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        j.forEach((k, v) => out[k] = (v as List).map((x) => (x as num).toDouble()).toList());
      }
    } catch (_) {}
    _mem[id] = out;
    return out;
  }

  static Future<void> _save(String id, Map<String, List<double>> m) async {
    try {
      final f = await _file(id);
      final j = {for (final e in m.entries) e.key: [for (final x in e.value) double.parse(x.toStringAsFixed(4))]};
      await f.writeAsString(jsonEncode(j));
    } catch (_) {}
  }

  /// Vectors for every text (fetching only the missing ones). Null if the API failed.
  static Future<Map<String, List<double>>?> vectors(Embedder e, Iterable<String> texts) async {
    final id = e.cacheId;
    final cache = await _load(id);
    final missing = texts.where((t) => !cache.containsKey(t)).toSet().toList();
    if (missing.isNotEmpty) {
      // Keep the first run quick: at most 600 new merchants per question.
      final todo = missing.take(600).toList();
      final v = await e.embed(todo);
      if (v == null) return null;
      for (var i = 0; i < todo.length; i++) {
        cache[todo[i]] = v[i];
      }
      await _save(id, cache);
    }
    return {for (final t in texts) if (cache.containsKey(t)) t: cache[t]!};
  }

  static Future<void> clear() async {
    _mem.clear();
    try {
      final dir = await getApplicationSupportDirectory();
      for (final f in dir.listSync().whereType<File>()) {
        if (f.path.contains('wmm_vectors_')) await f.delete();
      }
    } catch (_) {}
  }
}
