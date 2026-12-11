import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ai/ai_tools.dart';
import '../ai/ai_service.dart';
import '../ai/cloud_ai.dart';
import '../ai/embeddings.dart';
import '../ai/gemini_ai.dart';
import '../ai/local_embedder.dart';
import '../ai/model_catalog.dart';
import '../theme.dart';
import '../ui/ios.dart';

/// Ask AI settings: on-device model and bring-your-own API keys
/// (Gemini, Groq, OpenRouter, OpenAI, Claude), as in DotBot and ClipChop.
class AiSettingsScreen extends StatefulWidget {
  const AiSettingsScreen({super.key});

  @override
  State<AiSettingsScreen> createState() => _AiSettingsScreenState();
}

class _AiSettingsScreenState extends State<AiSettingsScreen> {
  bool testing = false;
  String? testResult;

  @override
  void initState() {
    super.initState();
    ai.load();
  }

  Future<void> _test() async {
    if (!ai.isReady) {
      setState(() => testResult = 'No AI is set up yet.');
      return;
    }
    setState(() {
      testing = true;
      testResult = null;
    });
    try {
      final out = await ai.complete(
        system: 'Reply in one short sentence.',
        turns: const [AiTurn(true, 'Say hello and say which AI model you are.')],
      );
      testResult = '${ai.activeLabel}: $out';
    } catch (e) {
      testResult = 'Error: ${'$e'.replaceFirst('Exception: ', '')}';
    }
    if (mounted) setState(() => testing = false);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ai,
      builder: (context, _) {
        final emb = ['gemini', 'openai', 'openrouter'].any((p) => ai.keysOf(p).isNotEmpty);
        return LargeTitlePage(
          title: 'Ask AI',
          slivers: [
            SliverToBoxAdapter(
              child: CollapsibleGroup(
                title: 'Which AI to use',
                summary: ai.isReady ? ai.activeLabel : 'Not set up yet',
                icon: CupertinoIcons.sparkles,
                color: T.purple,
                initiallyOpen: true,
                child: Section(
                footer: ai.provider == AiProvider.auto
                    ? 'Automatic uses your API key (${cloudProvider(ai.cloud).name}) when one is added, otherwise the on-device model.'
                    : ai.provider == AiProvider.local
                        ? 'Answers are made on this phone. Nothing is sent anywhere.'
                        : 'Answers come from ${cloudProvider(ai.cloud).name} with your key. Only the transactions a question needs are sent.',
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Segmented<AiProvider>(
                      value: ai.provider,
                      children: const {
                        AiProvider.auto: Text('Automatic'),
                        AiProvider.local: Text('On-device'),
                        AiProvider.gemini: Text('API key'),
                      },
                      onChanged: ai.setProvider,
                    ),
                  ),
                  Tile(
                    leading: IconBadge(ai.isReady ? CupertinoIcons.checkmark_seal_fill : CupertinoIcons.exclamationmark_triangle_fill,
                        ai.isReady ? T.green : T.orange),
                    title: ai.isReady ? 'In use' : 'Not set up yet',
                    subtitle: ai.isReady ? ai.activeLabel : 'Add a free API key below, or download an on-device model.',
                    trailing: testing
                        ? const CupertinoActivityIndicator()
                        : TextButton(onPressed: ai.isReady ? _test : null, child: const Text('Test')),
                  ),
                  if (testResult != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                      child: SelectableText(testResult!, style: TS.footnote.copyWith(color: T.label)),
                    ),
                ],
              ),
              ),
            ),
            SliverToBoxAdapter(
              child: CollapsibleGroup(
                title: 'BYOK models',
                summary: () {
                  final n = cloudProviders.where((c) => ai.keysOf(c.id).isNotEmpty).map((c) => c.name).toList();
                  return n.isEmpty ? 'Use your own API key (free ones too)' : 'Keys: ${n.join(', ')}';
                }(),
                icon: CupertinoIcons.cloud_fill,
                color: T.tint,
                child: const _KeysSection(),
              ),
            ),
            SliverToBoxAdapter(
              child: CollapsibleGroup(
                title: 'On-device models',
                summary: ai.localState == LocalState.ready ? 'Ready · private, works offline' : 'Private, free, works offline',
                icon: CupertinoIcons.device_phone_portrait,
                color: T.green,
                child: const _ModelSection(),
              ),
            ),
            SliverToBoxAdapter(
              child: CollapsibleGroup(
                title: 'Smart search (RAG)',
                summary: ai.smartSearch ? 'Match by meaning: on' : 'Match by meaning: off',
                icon: CupertinoIcons.search_circle_fill,
                color: T.indigo,
                child: _smartSearch(context, emb),
              ),
            ),
            SliverToBoxAdapter(
              child: CollapsibleGroup(
                title: 'AI assist',
                summary: AiTools.assist ? 'Let AI fill gaps: on' : 'Let AI fill gaps: off',
                icon: CupertinoIcons.wand_stars,
                color: T.orange,
                child: StatefulBuilder(
                builder: (context, setLocal) => Section(
                  footer: 'After an import, AI sorts merchants the app couldn\'t categorise, suggests column mapping for '
                      'statements and CSVs, and lets you add or recategorise transactions by typing in Ask AI. '
                      'With a cloud key, merchant names, column headers and the first 5 rows of a file are sent; on-device AI sends nothing.',
                  children: [
                    SwitchTile(
                      icon: CupertinoIcons.wand_stars,
                      iconColor: T.purple,
                      title: 'Let AI fill gaps',
                      value: AiTools.assist,
                      onChanged: (v) {
                        AiTools.setAssist(v);
                        setLocal(() {});
                        setState(() {});
                      },
                    ),
                  ],
                ),
              ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _smartSearch(BuildContext context, bool emb) {
    return Section(
                                dividerIndent: 60,
                footer: 'The app always finds transactions itself: dates, amounts, categories and a merchant list '
                    '("food" → Zomato, Swiggy, Uber Eats…), and adds them up exactly. Meaning search adds merchants '
                    'whose names mean the same thing ("coffee" → "Third Wave"). '
                    '${emb ? 'With a Gemini, OpenAI or OpenRouter key it uses that provider; otherwise' : 'It uses'} '
                    'the on-device search model, which never sends anything.',
                children: [
                  SwitchTile(
                    icon: CupertinoIcons.search_circle_fill,
                    iconColor: T.indigo,
                    title: 'Match by meaning',
                    value: ai.smartSearch,
                    onChanged: ai.setSmartSearch,
                  ),
                  if (ai.localEmbedderReady)
                    Tile(
                      leading: IconBadge(CupertinoIcons.checkmark_shield_fill, T.green),
                      title: 'On-device search model ready',
                      subtitle: LocalEmbedder.name,
                      trailing: TextButton(onPressed: ai.removeEmbedder, child: Text('Turn Off', style: TS.body.copyWith(color: T.red))),
                    )
                  else
                    Tile(
                      leading: IconBadge(CupertinoIcons.arrow_down_circle_fill, T.purple),
                      title: ai.embedderBusy ? 'Downloading search model…' : 'Get On-device Search Model',
                      subtitle: ai.embedderError ?? '${LocalEmbedder.name} · ${LocalEmbedder.sizeLabel} · private, works offline',
                      subtitleLines: 3,
                      trailing: ai.embedderBusy ? const CupertinoActivityIndicator() : null,
                      onTap: ai.embedderBusy ? null : ai.downloadEmbedder,
                    ),
                  Tile(
                    icon: CupertinoIcons.trash_fill,
                    iconColor: T.gray,
                    title: 'Clear Search Memory',
                    onTap: () async {
                      await EmbeddingCache.clear();
                      if (context.mounted) toast(context, 'Cleared.');
                    },
                  ),
                ],
              );
  }
}

// =====================================================================
// API keys: pick a provider, open its key page, auto-paste, several keys
// =====================================================================

class _KeysSection extends StatefulWidget {
  const _KeysSection();

  @override
  State<_KeysSection> createState() => _KeysSectionState();
}

class _KeysSectionState extends State<_KeysSection> with WidgetsBindingObserver {
  final _key = TextEditingController();
  bool validating = false;
  bool autoDetected = false;
  String? error;
  late String pid = ai.cloud;

  CloudProvider get prov => cloudProvider(pid);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _key.dispose();
    super.dispose();
  }

  // Picks up a key copied in the browser when the user comes back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkClipboard();
  }

  Future<void> _checkClipboard() async {
    await Future.delayed(const Duration(milliseconds: 500));
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      final looksLikeKey = RegExp(r'^\S{30,}$').hasMatch(text);
      if (looksLikeKey && !ai.keysOf(pid).contains(text) && mounted && _key.text != text) {
        setState(() {
          _key.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
          autoDetected = true;
          error = null;
        });
      }
    } catch (_) {}
  }

  Future<void> _openKeyPage() async {
    try {
      await launchUrl(Uri.parse(prov.keyUrl), mode: LaunchMode.inAppBrowserView);
    } catch (_) {
      if (mounted) toast(context, 'Could not open the browser. Visit ${prov.keyUrl}');
    }
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) return;
    setState(() {
      _key.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
      autoDetected = false;
      error = null;
    });
  }

  Future<void> _add() async {
    FocusScope.of(context).unfocus();
    setState(() {
      validating = true;
      error = null;
    });
    final err = await ai.addKey(pid, _key.text);
    if (!mounted) return;
    setState(() {
      validating = false;
      error = err;
      if (err == null) {
        _key.clear();
        autoDetected = false;
      }
    });
    if (err == null) {
      HapticFeedback.mediumImpact();
      toast(context, '${prov.name} connected.');
    }
  }

  Future<void> _pickModel() async {
    final models = ai.modelsOf(pid);
    final sel = ai.selectedModelOf(pid)?.id;
    var filter = '';
    final chosen = await showIosSheet<String>(
      context,
      expand: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final f = filter.toLowerCase();
          final list = models.where((m) => f.isEmpty || m.label.toLowerCase().contains(f) || m.id.toLowerCase().contains(f)).toList();
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('${prov.name} models (${models.length})', style: TS.headline),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: CupertinoSearchTextField(style: TS.body, onChanged: (v) => set(() => filter = v)),
            ),
            Expanded(
              child: ListView(
                children: [
                  Section(children: [
                    for (final m in list)
                      CheckTile(
                        title: pid == 'gemini' ? m.name : m.label,
                        subtitle: m.name == m.id ? null : m.id,
                        checked: m.id == sel,
                        onTap: () => Navigator.pop(c, m.id),
                      ),
                  ]),
                ],
              ),
            ),
          ]);
        },
      ),
    );
    if (chosen != null) await ai.selectModel(pid, chosen);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ai,
      builder: (context, _) {
        final keys = ai.keysOf(pid);
        final selModel = ai.selectedModelOf(pid);
        final gsel = ai.selectedGeminiModel;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Section(
            footer: '${prov.blurb} Calls go straight from this phone to ${prov.name}. Keys are kept in secure storage.',
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final c in cloudProviders)
                    _ProviderChip(
                      provider: c,
                      selected: pid == c.id,
                      connected: ai.keysOf(c.id).isNotEmpty,
                      onTap: () {
                        setState(() {
                          pid = c.id;
                          error = null;
                          autoDetected = false;
                          _key.clear();
                        });
                        ai.setCloud(c.id);
                      },
                    ),
                ]),
              ),
              Tile(
                icon: CupertinoIcons.arrow_up_right_square_fill,
                iconColor: T.tint,
                title: '1. Get a ${prov.free ? 'free ' : ''}key at ${prov.site}',
                subtitle: 'Sign in, create a key and tap Copy. Come back and it is pasted for you.',
                chevron: true,
                onTap: _openKeyPage,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 12, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('2. Paste it here', style: TS.subhead.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                      child: CupertinoTextField(
                        controller: _key,
                        autocorrect: false,
                        enableSuggestions: false,
                        placeholder: '${prov.keyHint} key',
                        style: TS.subhead.copyWith(fontFamily: 'monospace'),
                        placeholderStyle: TS.subhead.copyWith(color: T.label3),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        decoration: BoxDecoration(color: T.card2, borderRadius: BorderRadius.circular(R.group)),
                        suffix: GestureDetector(
                          onTap: _paste,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Icon(CupertinoIcons.doc_on_clipboard, color: T.tint, size: 20),
                          ),
                        ),
                        onChanged: (_) {
                          if (autoDetected || error != null) {
                            setState(() {
                              autoDetected = false;
                              error = null;
                            });
                          }
                        },
                        onSubmitted: (_) => _add(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 72,
                      child: PrimaryButton('Add', busy: validating, onPressed: _add),
                    ),
                  ]),
                  if (autoDetected)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('Key found on the clipboard. Tap Add.',
                          style: TS.footnote.copyWith(color: T.greenText, fontWeight: FontWeight.w600)),
                    ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(error!, style: TS.footnote.copyWith(color: T.red)),
                    ),
                ]),
              ),
            ],
          ),
          if (keys.isNotEmpty)
            Section(
              header: '${prov.name} keys',
              footer: 'When a key reaches its limit, the next one is used.',
              dividerIndent: 60,
              children: [
                for (final k in keys)
                  Tile(
                    leading: IconBadge(CupertinoIcons.lock_shield_fill, T.green),
                    title: k.length > 15 ? '${k.substring(0, 8)}…${k.substring(k.length - 4)}' : k,
                    trailing: GestureDetector(
                      onTap: () async {
                        final ok = await showIosConfirm(context,
                            title: 'Remove this key?', confirm: 'Remove', destructive: true);
                        if (ok) await ai.removeKey(pid, k);
                      },
                      child: Icon(CupertinoIcons.minus_circle_fill, color: T.red, size: 22),
                    ),
                  ),
                Tile(
                  icon: CupertinoIcons.cube_box_fill,
                  iconColor: T.indigo,
                  title: 'Model',
                  value: selModel == null ? 'Choose' : (pid == 'gemini' ? selModel.name : selModel.label),
                  chevron: true,
                  onTap: _pickModel,
                ),
                if (pid == 'gemini')
                  SwitchTile(
                    icon: CupertinoIcons.lightbulb_fill,
                    iconColor: T.yellow,
                    title: 'Thinking mode',
                    subtitle: gsel?.supportsThinking == false ? 'Not supported by this model' : 'Better reasoning, slower answers',
                    value: ai.thinking && gsel?.supportsThinking != false,
                    onChanged: gsel?.supportsThinking == false ? null : ai.setThinking,
                  ),
              ],
            ),
        ]);
      },
    );
  }
}

class _ProviderChip extends StatelessWidget {
  final CloudProvider provider;
  final bool selected;
  final bool connected;
  final VoidCallback onTap;
  const _ProviderChip({required this.provider, required this.selected, required this.connected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? T.tint : T.card2,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(provider.name,
              style: TS.subheadStrong.copyWith(color: selected ? Colors.white : T.label)),
          if (provider.free) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(color: selected ? Colors.white24 : T.green, borderRadius: BorderRadius.circular(6)),
              child: Text('FREE', style: TS.caption2.copyWith(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700)),
            ),
          ],
          if (connected) ...[
            const SizedBox(width: 5),
            Icon(CupertinoIcons.checkmark_circle_fill, size: 15, color: selected ? Colors.white : T.green),
          ],
        ]),
      ),
    );
  }
}

// =====================================================================
// On-device model: download / import / delete
// =====================================================================

class _ModelSection extends StatelessWidget {
  const _ModelSection();

  Future<void> _import() async {
    final files = await FilePicker.pickFiles(type: FileType.any);
    final f = files.firstOrNull;
    if (f == null || f.path == null) return;
    await ai.importFile(f.path!, f.name);
  }

  static String _gb(double bytes) => (bytes / 1e9).toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ai,
      builder: (context, _) {
        final d = ai.device;
        final rows = <Widget>[];
        switch (ai.localState) {
          case LocalState.ready:
            rows.add(Tile(
              leading: IconBadge(CupertinoIcons.checkmark_shield_fill, T.green),
              title: '${ai.readyName ?? 'Model'} is ready',
              subtitle: 'Runs offline. Nothing you ask leaves the phone.',
            ));
            rows.add(Tile(
              icon: CupertinoIcons.trash_fill,
              iconColor: T.red,
              title: 'Delete Model',
              destructive: true,
              onTap: () async {
                final ok = await showIosConfirm(context,
                    title: 'Delete ${ai.readyName}?',
                    message: 'Frees the space on this phone. You can download a different model afterwards.',
                    confirm: 'Delete',
                    destructive: true);
                if (ok) await ai.deleteLocal();
              },
            ));
          case LocalState.downloading:
            final m = ai.downloading!;
            final done = m.sizeBytes * ai.downloadPercent / 100;
            rows.add(Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Downloading ${m.name}…', style: TS.headline),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    minHeight: 6,
                    value: ai.downloadPercent <= 0 ? null : ai.downloadPercent / 100,
                  ),
                ),
                const SizedBox(height: 8),
                Text('${ai.downloadPercent}% · ${_gb(done)} of ${_gb(m.sizeBytes.toDouble())} GB', style: TS.footnote),
                Text('You can leave the app; Android keeps downloading in the background.', style: TS.footnote),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(onPressed: ai.cancelDownload, child: Text('Cancel Download', style: TS.body.copyWith(color: T.red))),
                ),
              ]),
            ));
          case LocalState.none:
          case LocalState.failed:
            final rec = d.recommended();
            for (final m in LocalModels.all) {
              rows.add(_ModelRow(m, recommended: m == rec));
            }
            rows.add(SwitchTile(
              icon: CupertinoIcons.wifi,
              iconColor: T.tint,
              title: 'Download on Wi‑Fi only',
              value: ai.wifiOnly,
              onChanged: ai.setWifiOnly,
            ));
            rows.add(Tile(
              icon: CupertinoIcons.folder_fill,
              iconColor: T.orange,
              title: ai.importing ? 'Copying the model…' : 'Import a .litertlm File',
              subtitle: 'A model downloaded on a computer',
              onTap: ai.importing ? null : _import,
            ));
        }
        return Section(
          dividerIndent: 60,
          footer: [
            if (d.known) 'This phone: ${d.ramGb.toStringAsFixed(0)} GB memory · ${d.freeGb.toStringAsFixed(1)} GB free.',
            if (ai.localError != null) ai.localError!,
            'Private and free, works offline. Smaller models give simpler answers.',
          ].join('\n'),
          children: rows,
        );
      },
    );
  }
}

class _ModelRow extends StatelessWidget {
  final LocalModelInfo m;
  final bool recommended;
  const _ModelRow(this.m, {required this.recommended});

  @override
  Widget build(BuildContext context) {
    final fits = ai.device.fits(m);
    final can = fits && m.url != null;
    return Tile(
      leading: IconBadge(CupertinoIcons.cube_fill, recommended ? T.purple : T.gray),
      title: '${m.name} · ${m.sizeLabel}${recommended ? '  ★' : ''}',
      subtitle: !fits
          ? 'Needs about ${m.minRamGb} GB memory and ${m.sizeLabel} free space.'
          : m.url == null
              ? 'Not downloadable yet (Gemma licence). Use "Import" below.'
              : m.blurb,
      subtitleLines: 3,
      trailing: can
          ? CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: const Size(30, 30),
              color: T.fill,
              borderRadius: BorderRadius.circular(999),
              onPressed: ai.downloading != null ? null : () => ai.download(m),
              child: Text('GET', style: TS.subheadStrong.copyWith(color: T.tint, fontWeight: FontWeight.w700)),
            )
          : null,
    );
  }
}
