import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:get_storage/get_storage.dart';

import 'local_ai.dart';

/// On-device embedding model (EmbeddingGemma 2, 270M, text) for local RAG:
/// turns merchant names and question topics into vectors on the phone, so
/// "coffee" can find "Third Wave" with nothing sent anywhere.
class LocalEmbedder {
  static const name = 'EmbeddingGemma 2 · 270M';
  static const sizeLabel = '≈ 300 MB';
  static const url = 'https://huggingface.co/litert-community/embeddinggemma-2-text-270m-litert-lm/resolve/'
      '9be6e8b90982095dc05c2bd162e4b954ee4dbac7/embeddinggemma-2-text-270m.litertlm';

  static final _box = GetStorage();
  static bool get installed => _box.read('local_embedder') == true;

  static Future<void> install() async {
    await LocalAi.init();
    await FlutterEdgeAi.installEmbedder().modelFromNetwork(url).install();
    await _box.write('local_embedder', true);
    _active = null;
  }

  static Future<void> forget() async {
    await _box.write('local_embedder', false);
    _active = null;
  }

  static Future<dynamic>? _active;

  /// Vectors for [texts], same order. Null when the model isn't available.
  static Future<List<List<double>>?> embed(List<String> texts) async {
    if (!installed || texts.isEmpty) return texts.isEmpty ? const [] : null;
    try {
      await LocalAi.init();
      _active ??= FlutterEdgeAi.getActiveEmbedder();
      final embedder = await _active;
      final out = <List<double>>[];
      const batch = 64;
      for (var i = 0; i < texts.length; i += batch) {
        final part = texts.sublist(i, i + batch > texts.length ? texts.length : i + batch);
        final List vectors = await embedder.embedAll(
          [for (final t in part) EmbeddingInput.text(t)],
          taskType: TaskType.sentenceSimilarity,
        );
        for (final v in vectors) {
          out.add([for (final x in v as List) (x as num).toDouble()]);
        }
      }
      return out;
    } catch (_) {
      _active = null;
      return null;
    }
  }
}
