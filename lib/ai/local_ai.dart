import 'dart:async';

import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:get_storage/get_storage.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';

/// Thin wrapper around flutter_edge_ai (formerly flutter_gemma), LiteRT-LM engine.
class LocalAi {
  static bool _initialized = false;
  static Future<void>? _lock;

  // A crash inside the native model can't be caught in Dart: it closes the app. So a mark
  // is saved before each native step and removed after it; finding it at the next start
  // means that step closed the app, and the model is paused until it works again.
  static const _markKey = 'local_native_step';

  /// What the model was doing when it closed the app last time (null: it didn't).
  static String? lastCrash;

  /// True after a crash, until a run on the model succeeds (then background AI may use it again).
  static bool get suspect => GetStorage().read('local_suspect') == true;

  static Future<void> checkLastRun() async {
    final box = GetStorage();
    final step = box.read(_markKey);
    if (step is String) {
      lastCrash = step;
      await box.write('local_suspect', true);
      await box.remove(_markKey);
    }
  }

  static Future<T> _native<T>(String step, Future<T> Function() f) async {
    final box = GetStorage();
    await box.write(_markKey, step); // awaited: on disk before the native call
    try {
      final r = await f();
      return r;
    } finally {
      await box.remove(_markKey);
    }
  }

  static Future<void> init() async {
    if (_initialized) return;
    await _native('starting', _init);
  }

  static Future<void> _init() async {
    if (_initialized) return;
    // Chat models and the on-device embedding model (local RAG) both run on LiteRT-LM.
    await FlutterEdgeAi.initialize(
      inferenceEngines: const [LiteRtLmEngine()],
      embeddingBackends: const [LiteRtEmbeddingBackend()],
    );
    _initialized = true;
  }

  /// Downloads a model (or, if it's already on the phone, just makes it active).
  /// Android shows a notification while downloading, so big files can finish in the background.
  static Future<void> installFromNetwork(
    String url, {
    required ModelType type,
    void Function(int percent)? onProgress,
    CancelToken? cancel,
    bool foreground = true,
  }) async {
    await init();
    Future<void> run(bool foreground) async {
      var b = FlutterEdgeAi.installModel(modelType: type, fileType: ModelFileType.litertlm)
          .fromNetwork(url, foreground: foreground)
          .withProgress((p) => onProgress?.call(p));
      if (cancel != null) b = b.withCancelToken(cancel);
      await b.install();
    }

    if (!foreground) return _native('getting ready', () => run(false));
    try {
      await run(true);
    } on DownloadCancelledException {
      rethrow;
    } catch (_) {
      // The background (notification) download can be refused by the phone (notifications
      // or background work not allowed): download inside the app instead.
      await run(false);
    }
  }

  /// Uses a model file the user picked (e.g. downloaded on a computer).
  static Future<void> installFromFile(String path, {required ModelType type}) async {
    await init();
    await FlutterEdgeAi.installModel(modelType: type, fileType: ModelFileType.litertlm).fromFile(path).install();
  }

  static Future<void> uninstall(String fileName) async {
    await init();
    await FlutterEdgeAi.uninstallModel(fileName);
  }

  /// One stateless completion. Calls are queued: the phone runs one at a time.
  static Future<String> complete(String prompt, {required int maxTokens, void Function(String partial)? onPartial}) async {
    while (_lock != null) {
      await _lock;
    }
    final done = Completer<void>();
    _lock = done.future;
    try {
      await init();
      final out = await _native('answering', () async {
        final model = await FlutterEdgeAi.getActiveModel(maxTokens: maxTokens);
        final session = await model.createSession();
        try {
          await session.addQueryChunk(Message.text(text: prompt, isUser: true));
          final buf = StringBuffer();
          await for (final token in session.getResponseAsync()) {
            buf.write(token);
            onPartial?.call(stripThinking(buf.toString()));
          }
          return stripThinking(buf.toString()).trim();
        } finally {
          await session.close();
        }
      });
      if (suspect) await GetStorage().remove('local_suspect'); // works again
      return out;
    } finally {
      _lock = null;
      done.complete();
    }
  }

  /// Qwen3 "thinking" files write <think>…</think> before the answer.
  static String stripThinking(String s) {
    var out = s.replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '');
    final open = out.indexOf('<think>');
    if (open >= 0) out = out.substring(0, open);
    return out;
  }
}
