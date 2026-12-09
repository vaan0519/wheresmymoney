import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart' show CancelToken, DownloadCancelledException, ModelType;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get_storage/get_storage.dart';

import 'cloud_ai.dart';
import 'embeddings.dart';
import 'gemini_ai.dart';
import 'local_ai.dart';
import 'local_embedder.dart';
import 'model_catalog.dart';

enum AiProvider { auto, local, gemini }

enum LocalState { none, downloading, ready, failed }

/// The one AI service of the app.
final ai = AiService();

/// Picks the AI for each call: the on-device model, a cloud API with the user's
/// own keys (Gemini, Groq, OpenRouter, OpenAI or Claude), or "auto" (the API
/// when a key is set, otherwise on-device). Same design as DotBot and ClipChop.
class AiService extends ChangeNotifier {
  static const _secure = FlutterSecureStorage();
  final _box = GetStorage();

  bool loaded = false;
  AiProvider provider = AiProvider.auto;

  // ---- Gemini (BYOK) ----
  List<String> geminiKeys = [];
  List<GeminiModel> geminiModels = List.of(GeminiModel.defaults);
  String? geminiModel;
  bool thinking = false;

  // ---- Other API providers (BYOK): Groq, OpenRouter, OpenAI, Claude ----
  String cloud = 'gemini'; // the provider used for API calls
  final Map<String, List<String>> cloudKeys = {};
  final Map<String, List<CloudModel>> cloudModels = {};
  final Map<String, String> cloudModel = {};

  /// Meaning-based search of merchants (embeddings) when an API key that supports it is set.
  bool smartSearch = true;

  // ---- On-device ----
  DeviceCheck device = DeviceCheck.unknown;
  bool wifiOnly = true;
  LocalState localState = LocalState.none;
  String? localError;
  LocalModelInfo? downloading;
  int downloadPercent = 0;
  CancelToken? _cancel;
  bool importing = false;

  // the active on-device model
  String? readyId; // catalog id, or null for an imported file
  String? readyName;
  String? readyFile; // file name (what uninstall takes)
  String? readyPath; // imported file path
  int readyTokens = 2048;
  String readyType = 'gemmaIt';

  T? _get<T>(String k) {
    final v = _box.read(k);
    return v is T ? v : null;
  }

  Future<void> load() async {
    if (loaded) return;
    provider = AiProvider.values.firstWhere((v) => v.name == _get<String>('ai_provider'), orElse: () => AiProvider.auto);
    thinking = _get<bool>('gemini_thinking') ?? false;
    wifiOnly = _get<bool>('ai_wifi_only') ?? true;
    smartSearch = _get<bool>('ai_smart_search') ?? true;
    geminiModel = _get<String>('gemini_model');
    try {
      final models = jsonDecode(_get<String>('gemini_models') ?? '[]') as List;
      final list = models.map((e) => GeminiModel.fromJson(Map<String, dynamic>.from(e))).toList();
      if (list.isNotEmpty) geminiModels = list;
    } catch (_) {}
    try {
      final raw = await _secure.read(key: 'gemini_keys');
      if (raw != null) geminiKeys = List<String>.from(jsonDecode(raw));
    } catch (_) {
      geminiKeys = [];
    }
    cloud = _get<String>('ai_cloud') ?? 'gemini';
    for (final c in cloudProviders.where((c) => c.id != 'gemini')) {
      try {
        final raw = await _secure.read(key: 'keys_${c.id}');
        cloudKeys[c.id] = raw == null ? [] : List<String>.from(jsonDecode(raw));
        final models = jsonDecode(_get<String>('models_${c.id}') ?? '[]') as List;
        cloudModels[c.id] = models.map((e) => CloudModel.fromJson(Map<String, dynamic>.from(e))).toList();
        final sel = _get<String>('model_${c.id}');
        if (sel != null) cloudModel[c.id] = sel;
      } catch (_) {}
    }

    readyFile = _get<String>('local_file');
    readyId = _get<String>('local_id');
    readyName = _get<String>('local_name');
    readyPath = _get<String>('local_path');
    readyTokens = _get<int>('local_tokens') ?? 2048;
    readyType = _get<String>('local_type') ?? 'gemmaIt';
    if (readyFile != null) localState = LocalState.ready;
    loaded = true;
    notifyListeners();

    device = await DeviceCheck.read();
    notifyListeners();

    // The plugin restores the active model at start; re-activate quietly in case it didn't (no re-download).
    // Not after it closed the app (it's loaded when the user asks instead), and never as a
    // background (notification) download at start, which some phones refuse by closing the app.
    if (localState == LocalState.ready && !LocalAi.suspect) {
      try {
        final m = LocalModels.byId(readyId);
        if (m?.url != null) {
          await LocalAi.installFromNetwork(m!.url!, type: m.modelType, foreground: false);
        } else if (readyPath != null) {
          await LocalAi.installFromFile(readyPath!, type: _type(readyType));
        }
      } catch (e) {
        localError = 'The on-phone AI could not start: $e';
      }
      notifyListeners();
    }
  }

  Future<void> refreshDevice() async {
    device = await DeviceCheck.read();
    notifyListeners();
  }

  // ---------------- status ----------------

  bool get hasGemini => geminiKeys.isNotEmpty;
  bool get localReady => localState == LocalState.ready;

  /// The chosen API provider has a key.
  bool get hasCloud => keysOf(cloud).isNotEmpty;

  /// AiProvider.gemini means "use the API provider" (any of them, not just Gemini).
  bool get usesCloud => switch (provider) {
        AiProvider.gemini => hasCloud,
        AiProvider.local => false,
        AiProvider.auto => hasCloud,
      };

  bool get isReady => usesCloud || localReady;

  /// True when answers are made on this phone (nothing is sent anywhere).
  bool get onDevice => !usesCloud && localReady;

  GeminiModel? get selectedGeminiModel {
    for (final m in geminiModels) {
      if (m.name == geminiModel) return m;
    }
    return geminiModels.isEmpty ? null : geminiModels.first;
  }

  String get activeLabel {
    if (usesCloud) {
      if (cloud == 'gemini') return 'Gemini · ${selectedGeminiModel?.displayName ?? 'Flash'}';
      return '${cloudProvider(cloud).name} · ${selectedModelOf(cloud)?.name ?? 'model'}';
    }
    if (localReady) return 'On-device · ${readyName ?? 'model'}';
    return 'Not set up';
  }

  /// How much transaction context (characters) fits the current model.
  int get contextBudget {
    if (usesCloud) return 48000;
    // ≈4 characters per token; leave room for the question and the answer.
    return (readyTokens * 4 * 0.5).round().clamp(1800, 9000);
  }

  // ---- On-device embedding model (local RAG) ----
  bool embedderBusy = false;
  String? embedderError;
  bool get localEmbedderReady => LocalEmbedder.installed;

  Future<void> downloadEmbedder() async {
    if (embedderBusy) return;
    embedderBusy = true;
    embedderError = null;
    notifyListeners();
    try {
      if (wifiOnly) {
        final c = await Connectivity().checkConnectivity();
        if (!c.contains(ConnectivityResult.wifi) && !c.contains(ConnectivityResult.ethernet)) {
          throw Exception('Waiting for Wi‑Fi (or turn off "Download on Wi‑Fi only").');
        }
      }
      await LocalEmbedder.install();
    } catch (e) {
      embedderError = '$e'.replaceFirst('Exception: ', '');
    } finally {
      embedderBusy = false;
      notifyListeners();
    }
  }

  Future<void> removeEmbedder() async {
    await LocalEmbedder.forget();
    notifyListeners();
  }

  /// Embeddings for smarter (meaning-based) matching of merchants:
  /// - answers on this phone: the on-device embedding model, if downloaded;
  /// - answers from an API: that provider's embeddings (Gemini, OpenAI, OpenRouter),
  ///   else the on-device model.
  Embedder? get embedder {
    if (!smartSearch) return null;
    if (!usesCloud) return LocalEmbedder.installed ? const Embedder('local', '') : null;
    for (final id in [cloud, 'gemini', 'openai', 'openrouter']) {
      if (Embedder.supported.contains(id) && keysOf(id).isNotEmpty) return Embedder(id, keysOf(id).first);
    }
    return LocalEmbedder.installed ? const Embedder('local', '') : null;
  }

  Future<void> setProvider(AiProvider p) async {
    provider = p;
    notifyListeners();
    await _box.write('ai_provider', p.name);
  }

  Future<void> setSmartSearch(bool v) async {
    smartSearch = v;
    notifyListeners();
    await _box.write('ai_smart_search', v);
  }

  // ---------------- any API provider ----------------

  Future<void> setCloud(String id) async {
    cloud = id;
    notifyListeners();
    await _box.write('ai_cloud', id);
  }

  List<String> keysOf(String id) => id == 'gemini' ? geminiKeys : (cloudKeys[id] ?? const []);

  List<CloudModel> modelsOf(String id) => id == 'gemini'
      ? [for (final m in geminiModels) CloudModel(m.name, m.displayName, free: true)]
      : (cloudModels[id] ?? const []);

  CloudModel? selectedModelOf(String id) {
    final list = modelsOf(id);
    final sel = id == 'gemini' ? selectedGeminiModel?.name : cloudModel[id];
    return list.where((m) => m.id == sel).firstOrNull ?? list.firstOrNull;
  }

  /// Validates and adds a key for any provider. Returns an error message, or null when it worked.
  Future<String?> addKey(String id, String key) async {
    if (id == 'gemini') return addGeminiKey(key);
    key = key.trim();
    if (key.isEmpty) return 'Paste a key first.';
    final keys = cloudKeys[id] ??= [];
    if (keys.contains(key)) return null;
    final models = await CloudAi.listModels(id, key);
    if (models == null) return 'That key didn\'t work. Check it and try again.';
    if (models.isEmpty) return 'This key works, but has no chat models.';
    keys.add(key);
    cloudModels[id] = models;
    if (!models.any((m) => m.id == cloudModel[id])) cloudModel[id] = models.first.id;
    await _saveCloud(id);
    notifyListeners();
    return null;
  }

  Future<void> removeKey(String id, String key) async {
    if (id == 'gemini') return removeGeminiKey(key);
    cloudKeys[id]?.remove(key);
    await _saveCloud(id);
    notifyListeners();
  }

  Future<void> selectModel(String id, String model) async {
    if (id == 'gemini') return selectGeminiModel(model);
    cloudModel[id] = model;
    await _saveCloud(id);
    notifyListeners();
  }

  Future<void> _saveCloud(String id) async {
    await _secure.write(key: 'keys_$id', value: jsonEncode(cloudKeys[id] ?? const []));
    await _box.write('models_$id', jsonEncode((cloudModels[id] ?? const []).map((m) => m.toJson()).toList()));
    final sel = cloudModel[id];
    if (sel != null) await _box.write('model_$id', sel);
  }

  // ---------------- Gemini ----------------

  /// Validates and adds a key. Returns an error message, or null when it worked.
  Future<String?> addGeminiKey(String key) async {
    key = key.trim();
    if (key.isEmpty) return 'Paste a key first.';
    if (geminiKeys.contains(key)) return null;
    final models = await GeminiAi.validateAndFetchModels(key);
    if (models == null || models.isEmpty) return 'Invalid API key or no supported models found.';
    geminiKeys.add(key);
    geminiModels = models;
    if (geminiModel == null || !models.any((m) => m.name == geminiModel)) geminiModel = models.first.name;
    await _saveGemini();
    notifyListeners();
    return null;
  }

  Future<void> removeGeminiKey(String key) async {
    geminiKeys.remove(key);
    await _saveGemini();
    notifyListeners();
  }

  Future<void> selectGeminiModel(String name) async {
    geminiModel = name;
    await _saveGemini();
    notifyListeners();
  }

  Future<void> setThinking(bool v) async {
    thinking = v;
    await _box.write('gemini_thinking', v);
    notifyListeners();
  }

  Future<void> _saveGemini() async {
    await _secure.write(key: 'gemini_keys', value: jsonEncode(geminiKeys));
    await _box.write('gemini_models', jsonEncode(geminiModels.map((m) => m.toJson()).toList()));
    if (geminiModel != null) await _box.write('gemini_model', geminiModel!);
  }

  // ---------------- on-device ----------------

  Future<void> setWifiOnly(bool v) async {
    wifiOnly = v;
    await _box.write('ai_wifi_only', v);
    notifyListeners();
  }

  Future<void> download(LocalModelInfo m) async {
    final url = m.url;
    if (url == null) {
      localError = '${m.name} isn\'t available for download yet. Use "Import a file".';
      notifyListeners();
      return;
    }
    if (downloading != null) return;
    if (wifiOnly) {
      final c = await Connectivity().checkConnectivity();
      if (!c.contains(ConnectivityResult.wifi) && !c.contains(ConnectivityResult.ethernet)) {
        localError = 'Waiting for Wi‑Fi. Connect to Wi‑Fi, or turn off "Download on Wi‑Fi only".';
        localState = LocalState.failed;
        notifyListeners();
        return;
      }
    }
    downloading = m;
    downloadPercent = 0;
    localError = null;
    localState = LocalState.downloading;
    _cancel = CancelToken();
    notifyListeners();
    try {
      await LocalAi.installFromNetwork(url, type: m.modelType, cancel: _cancel, onProgress: (p) {
        downloadPercent = p;
        notifyListeners();
      });
      await _activate(id: m.id, name: m.name, file: m.file, tokens: m.maxTokens, type: m.modelType.name);
    } on DownloadCancelledException {
      localState = readyFile == null ? LocalState.none : LocalState.ready;
    } catch (e) {
      final s = '$e';
      localError = (s.contains('401') || s.contains('403'))
          ? 'This model needs to be hosted by the app. Use "Import a file".'
          : 'Download failed. Check your connection and try again. ($s)';
      localState = LocalState.failed;
    } finally {
      downloading = null;
      _cancel = null;
      notifyListeners();
    }
  }

  void cancelDownload() => _cancel?.cancel('Cancelled by user');

  /// Copies in a ".litertlm" model file the user picked.
  Future<void> importFile(String path, String name) async {
    if (!name.toLowerCase().endsWith('.litertlm')) {
      localError = 'Please pick a ".litertlm" model file.';
      notifyListeners();
      return;
    }
    importing = true;
    localError = null;
    notifyListeners();
    try {
      final known = LocalModels.byFile(name);
      final type = known?.modelType ?? LocalModels.typeForFile(name);
      await LocalAi.installFromFile(path, type: type);
      await _activate(
        id: known?.id,
        name: known?.name ?? name.replaceAll(RegExp(r'\.litertlm$', caseSensitive: false), ''),
        file: name,
        tokens: known?.maxTokens ?? 2048,
        type: type.name,
        path: path,
      );
    } catch (e) {
      localError = 'Couldn\'t use that file: $e';
      localState = readyFile == null ? LocalState.failed : LocalState.ready;
    } finally {
      importing = false;
      notifyListeners();
    }
  }

  Future<void> deleteLocal() async {
    final f = readyFile;
    if (f != null) {
      try {
        await LocalAi.uninstall(f);
      } catch (e) {
        debugPrint('WMM: uninstall: $e');
      }
    }
    for (final k in ['local_file', 'local_id', 'local_name', 'local_path', 'local_tokens', 'local_type']) {
      await _box.remove(k);
    }
    readyFile = readyId = readyName = readyPath = null;
    localState = LocalState.none;
    localError = null;
    await refreshDevice();
  }

  Future<void> _activate({
    String? id,
    required String name,
    required String file,
    required int tokens,
    required String type,
    String? path,
  }) async {
    readyId = id;
    readyName = name;
    readyFile = file;
    readyTokens = tokens;
    readyType = type;
    readyPath = path;
    localState = LocalState.ready;
    if (id != null) {
      await _box.write('local_id', id);
    } else {
      await _box.remove('local_id');
    }
    await _box.write('local_name', name);
    await _box.write('local_file', file);
    await _box.write('local_tokens', tokens);
    await _box.write('local_type', type);
    if (path != null) {
      await _box.write('local_path', path);
    } else {
      await _box.remove('local_path');
    }
    device = await DeviceCheck.read();
  }

  static ModelType _type(String name) =>
      ModelType.values.firstWhere((t) => t.name == name, orElse: () => ModelType.gemmaIt);

  // ---------------- calls ----------------

  /// One AI call. [turns] is the conversation so far, ending with the user's message.
  Future<String> complete({
    required String system,
    required List<AiTurn> turns,
    void Function(String partial)? onPartial,
  }) async {
    if (usesCloud && cloud != 'gemini') {
      final sel = selectedModelOf(cloud)?.id;
      final out = await CloudAi.complete(
        provider: cloud,
        keys: keysOf(cloud),
        models: [if (sel != null) sel, ...modelsOf(cloud).map((m) => m.id).where((m) => m != sel).take(2)],
        system: system,
        turns: [for (final t in turns) (t.user, t.text)],
        temperature: 0.2,
      );
      onPartial?.call(out);
      return out;
    }
    if (usesCloud) {
      final sel = selectedGeminiModel?.name;
      final models = <String>[if (sel != null) sel, ...geminiModels.map((m) => m.name).where((n) => n != sel).take(2)];
      final out = await GeminiAi.complete(
        keys: geminiKeys,
        models: models.isEmpty ? ['models/gemini-flash-latest'] : models,
        thinking: thinking,
        system: system,
        turns: turns,
      );
      onPartial?.call(out);
      return out;
    }
    if (!localReady) {
      throw Exception('No AI is set up yet. Open Ask AI settings to download an on-device model or add an API key.');
    }
    // Small on-device context: the facts (system) come first and are already sized
    // by [contextBudget]; keep the newest turns that still fit (≈4 chars per token).
    final budget = (readyTokens * 0.75 * 4).round();
    final sys = system.length > budget * 0.8 ? system.substring(0, (budget * 0.8).round()) : system;
    final kept = <AiTurn>[];
    var used = sys.length;
    for (final t in turns.reversed) {
      var text = t.text;
      if (used + text.length > budget) {
        if (kept.isEmpty) {
          final room = budget - used;
          final cut = room < 200 ? 200 : room;
          if (cut < text.length) text = text.substring(text.length - cut);
        } else {
          break;
        }
      }
      kept.insert(0, AiTurn(t.user, text));
      used += text.length;
    }
    final prompt = StringBuffer()
      ..writeln(sys)
      ..writeln();
    for (final t in kept) {
      prompt.writeln('${t.user ? 'User' : 'Assistant'}: ${t.text}');
    }
    prompt.write('Assistant:');
    return LocalAi.complete(prompt.toString(), maxTokens: readyTokens, onPartial: onPartial);
  }
}
