import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../ai/ai_service.dart';
import '../ai/rag/assistant.dart';
import '../ai/rag/ledger.dart';
import '../data/stores.dart';
import '../theme.dart';
import '../ui/ios.dart';
import 'ai_settings_screen.dart';

/// "Ask AI": chat about the open chart's transactions.
class AskTab extends StatefulWidget {
  final Ledger ledger;
  final String chartName;
  final VoidCallback onOpenCharts;
  final VoidCallback? onDataChanged;
  const AskTab({super.key, required this.ledger, required this.chartName, required this.onOpenCharts, this.onDataChanged});

  @override
  State<AskTab> createState() => AskTabState();
}

class AskTabState extends State<AskTab> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();

  static const _suggestions = [
    'How much did I spend on food this month?',
    'What are my biggest expenses last month?',
    'Which subscriptions do I pay for?',
    'Where can I save money?',
    'How much did I spend on travel this year?',
    'Compare this month with last month',
    'Add 12.50 lunch at Rewe today',
  ];

  @override
  void initState() {
    super.initState();
    assistant.load();
    ai.load();
    assistant.addListener(_changed);
    ai.addListener(_changed);
  }

  @override
  void dispose() {
    assistant.removeListener(_changed);
    ai.removeListener(_changed);
    _input.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _toBottom();
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOutCubic);
      }
    });
  }

  /// Asks a question (also used by Overview's shortcuts).
  Future<void> ask(String q) async {
    if (assistant.busy) return;
    HapticFeedback.lightImpact();
    _input.clear();
    await assistant.ask(q, widget.ledger);
    HapticFeedback.selectionClick();
  }

  /// Applies a change the AI proposed (after the user taps Apply).
  Future<void> _apply(ChatMessage m) async {
    final a = m.action;
    if (a == null) return;
    if (a['action'] == 'add') {
      final d = DateTime.tryParse('${a['date']}') ?? DateTime.now();
      final list = CustomTransactionStorage.load(widget.chartName);
      final merchant = '${a['merchant'] ?? ''}'.trim();
      list.add({
        'Timestamp': DateFormat('d MMM yyyy, HH:mm').format(d),
        'rawDate': d,
        'Value': (a['amount'] as num).toDouble(),
        'Type': a['type'],
        if (merchant.isNotEmpty) 'Merchant': merchant,
        'Source': 'custom',
      });
      await CustomTransactionStorage.save(widget.chartName, list);
      final cat = '${a['category'] ?? ''}';
      if (merchant.isNotEmpty && cat.isNotEmpty) {
        final o = CustomMerchantCategoryStorage.load();
        o.putIfAbsent(merchant, () => cat);
        await CustomMerchantCategoryStorage.save(o);
      }
    } else if (a['action'] == 'set_category') {
      final o = CustomMerchantCategoryStorage.load();
      o['${a['merchant']}'] = '${a['category']}';
      await CustomMerchantCategoryStorage.save(o);
    }
    m.actionState = 'applied';
    assistant.save();
    HapticFeedback.mediumImpact();
    if (mounted) setState(() {});
    widget.onDataChanged?.call();
  }

  void _openSettings() => Navigator.push(context, MaterialPageRoute(builder: (_) => const AiSettingsScreen()));

  void _showSources(ChatMessage m) {
    final list = List<Txn>.from(m.sources)..sort((a, b) => b.date.compareTo(a.date));
    final df = DateFormat('d MMM yyyy');
    showIosSheet<void>(
      context,
      expand: true,
      builder: (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text('${list.length} matching transactions', style: TS.headline),
        ),
        if (m.scope != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(m.scope!, style: TS.footnote),
          ),
        Expanded(
          child: ListView.builder(
            itemCount: list.length,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            itemBuilder: (c, i) {
              final t = list[i];
              final first = i == 0;
              final last = i == list.length - 1;
              return Container(
                decoration: BoxDecoration(
                  color: T.card,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(first ? 12 : 0),
                    bottom: Radius.circular(last ? 12 : 0),
                  ),
                ),
                child: Column(children: [
                  Tile(
                    leading: IconBadge(T.iconForCategory(t.category), T.forCategory(t.category)),
                    title: t.merchant.isEmpty ? t.type : t.merchant,
                    subtitle: '${df.format(t.date)} · ${t.category}',
                    value: '${t.isCredit ? '+' : (t.isDebit ? '−' : '')}${Money.fmt(t.amount)}',
                  ),
                  if (!last) Padding(padding: const EdgeInsets.only(left: 60), child: Container(height: 0.5, color: T.separator)),
                ]),
              );
            },
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final msgs = assistant.messages;
    // The keyboard covers the tab bar, so no room for it is needed while typing.
    final keyboard = View.of(context).viewInsets.bottom > 0;
    final bottomPad = keyboard ? 0.0 : MediaQuery.of(context).padding.bottom;
    final noData = widget.ledger.isEmpty;
    return Scaffold(
      backgroundColor: T.bg,
      resizeToAvoidBottomInset: true,
      body: Column(children: [
        Expanded(
          child: GestureDetector(
            onTap: () => _focus.unfocus(),
            child: CustomScrollView(
              controller: _scroll,
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              slivers: [
                largeNavBar(context, title: 'Ask AI', actions: [
                  if (msgs.isNotEmpty)
                    NavIconButton(
                      icon: CupertinoIcons.trash,
                      tooltip: 'Clear chat',
                      onPressed: () async {
                        final ok = await showIosConfirm(context, title: 'Clear the chat?', confirm: 'Clear', destructive: true);
                        if (ok) assistant.clear();
                      },
                    ),
                  NavIconButton(icon: CupertinoIcons.slider_horizontal_3, tooltip: 'AI settings', onPressed: _openSettings),
                ]),
                const SliverToBoxAdapter(child: SizedBox(height: Gap.s)),
                SliverToBoxAdapter(child: _statusBar()),
                if (!ai.isReady && ai.loaded) SliverToBoxAdapter(child: _setupCard()),
                if (noData)
                  SliverToBoxAdapter(
                    child: EmptyState(
                      icon: CupertinoIcons.tray,
                      title: 'No transactions yet',
                      message: 'Import transactions first. Ask AI answers about the chart that is open.',
                      actions: [PrimaryButton('Import Transactions', icon: CupertinoIcons.arrow_down_doc_fill, onPressed: widget.onOpenCharts)],
                    ),
                  )
                else if (msgs.isEmpty)
                  SliverToBoxAdapter(child: _intro()),
                SliverList.builder(
                  itemCount: msgs.length,
                  itemBuilder: (c, i) => _bubble(msgs[i], i == msgs.length - 1),
                ),
                if (msgs.isNotEmpty && !assistant.busy && !noData)
                  SliverToBoxAdapter(child: _followUps()),
                const SliverToBoxAdapter(child: SizedBox(height: 12)),
              ],
            ),
          ),
        ),
        _composer(bottomPad, enabled: !noData),
      ]),
    );
  }

  Widget _statusBar() {
    final local = ai.onDevice;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(children: [
        Flexible(
          child: GestureDetector(
            onTap: _openSettings,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: T.card, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(local ? CupertinoIcons.lock_shield_fill : CupertinoIcons.cloud_fill,
                    size: 14, color: local ? T.green : T.tint),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(ai.activeLabel,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TS.footnote.copyWith(color: T.label)),
                ),
                const SizedBox(width: 4),
                Icon(CupertinoIcons.chevron_forward, size: 12, color: T.label3),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (!widget.ledger.isEmpty)
          Flexible(
            child: Text('${widget.ledger.txns.length} transactions · ${widget.chartName}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TS.caption),
          ),
      ]),
    );
  }

  Widget _setupCard() {
    return IosCard(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          IconBadge(CupertinoIcons.sparkles, T.purple),
          const SizedBox(width: 12),
          Expanded(child: Text('Set up Ask AI', style: TS.headline)),
        ]),
        const SizedBox(height: 10),
        Text(
          'Pick how answers are made:\n'
          '• A free API key (Google Gemini, Groq or OpenRouter) gives the smartest answers.\n'
          '• An on-device model is private and works offline.',
          style: TS.subhead.copyWith(color: T.label2, height: 1.45),
        ),
        const SizedBox(height: 14),
        PrimaryButton('Set Up', icon: CupertinoIcons.gear_alt_fill, onPressed: _openSettings),
      ]),
    );
  }

  Widget _intro() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF2563EB), Color(0xFF7C3AED)]),
              borderRadius: BorderRadius.circular(22),
            ),
            child: const Icon(CupertinoIcons.sparkles, color: Colors.white, size: 34),
          ),
        ),
        const SizedBox(height: 14),
        Text('Ask about your money', style: TS.title2, textAlign: TextAlign.center),
        const SizedBox(height: 6),
        Text(
          'Plain questions work. "Food" finds Zomato, Swiggy, Uber Eats and more; totals are worked out exactly from your transactions.',
          style: TS.subhead.copyWith(color: T.label2, height: 1.4),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 18),
        Section(
          margin: EdgeInsets.zero,
          dividerIndent: 52,
          children: [
            for (final s in _suggestions)
              Tile(
                leading: Icon(CupertinoIcons.text_bubble, color: T.tint, size: 22),
                title: s,
                onTap: () => ask(s),
              ),
          ],
        ),
      ]),
    );
  }

  Widget _followUps() {
    final last = assistant.messages.lastWhere((m) => !m.user, orElse: () => ChatMessage(false, ''));
    if (last.error) return const SizedBox.shrink();
    final ideas = ['And last month?', 'Which merchants?', 'Biggest ones', 'How can I spend less?'];
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        children: [
          for (final s in ideas)
            Padding(padding: const EdgeInsets.only(right: 8), child: Chip2(s, onTap: () => ask(s))),
        ],
      ),
    );
  }

  Widget _bubble(ChatMessage m, bool isLast) {
    if (m.user) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
          margin: const EdgeInsets.fromLTRB(48, 6, 16, 6),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: T.tint,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
              bottomLeft: Radius.circular(20),
              bottomRight: Radius.circular(6),
            ),
          ),
          child: Text(m.text, style: TS.callout.copyWith(color: Colors.white)),
        ),
      );
    }
    final thinking = m.text.isEmpty && !m.error && isLast && assistant.busy;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.86),
        margin: const EdgeInsets.fromLTRB(16, 6, 32, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          GestureDetector(
            onLongPress: m.text.isEmpty
                ? null
                : () {
                    Clipboard.setData(ClipboardData(text: m.text));
                    HapticFeedback.mediumImpact();
                    toast(context, 'Copied');
                  },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: m.error ? T.red.withValues(alpha: 0.12) : T.card,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(20),
                  topRight: Radius.circular(20),
                  bottomLeft: Radius.circular(6),
                  bottomRight: Radius.circular(20),
                ),
              ),
              child: thinking
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      const CupertinoActivityIndicator(radius: 8),
                      const SizedBox(width: 10),
                      Text(m.matched == null ? 'Finding transactions…' : 'Thinking about ${m.matched} transactions…',
                          style: TS.subhead.copyWith(color: T.label2)),
                    ])
                  : m.error
                      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(m.text, style: TS.subhead.copyWith(color: T.red, height: 1.4)),
                          if (!ai.isReady) ...[
                            const SizedBox(height: 8),
                            GestureDetector(
                              onTap: _openSettings,
                              child: Text('Open AI settings', style: TS.subhead.copyWith(color: T.tint, fontWeight: FontWeight.w600)),
                            ),
                          ],
                        ])
                      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          RichMarkdown(m.text),
                          if (m.action != null) ...[
                            const SizedBox(height: Gap.m),
                            if (m.actionState == 'pending')
                              Row(children: [
                                Expanded(
                                  child: PrimaryButton('Apply', icon: CupertinoIcons.checkmark_alt, onPressed: () => _apply(m)),
                                ),
                                const SizedBox(width: Gap.s),
                                Expanded(
                                  child: PrimaryButton('Cancel', filled: false, onPressed: () {
                                    setState(() => m.actionState = 'cancelled');
                                    assistant.save();
                                  }),
                                ),
                              ])
                            else
                              Row(mainAxisSize: MainAxisSize.min, children: [
                                Icon(m.actionState == 'applied' ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.xmark_circle,
                                    size: 16, color: m.actionState == 'applied' ? T.green : T.label3),
                                const SizedBox(width: 6),
                                Text(m.actionState == 'applied' ? 'Done' : 'Cancelled', style: TS.footnoteStrong),
                              ]),
                          ],
                        ]),
            ),
          ),
          if (!m.error && m.matched != null && !thinking)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 5, 6, 0),
              child: GestureDetector(
                onTap: m.sources.isEmpty ? null : () => _showSources(m),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(CupertinoIcons.doc_text_search, size: 13, color: m.sources.isEmpty ? T.label3 : T.tint),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'Based on ${m.matched} transaction${m.matched == 1 ? '' : 's'}${m.sources.isEmpty ? '' : ' · show'}',
                      style: TS.caption.copyWith(color: m.sources.isEmpty ? T.label3 : T.tint),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ]),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _composer(double bottomPad, {required bool enabled}) {
    final busy = assistant.busy;
    return Glass(
      child: Container(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: T.separator, width: 0.5))),
        padding: EdgeInsets.fromLTRB(12, 8, 8, 8 + bottomPad),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: CupertinoTextField(
              controller: _input,
              focusNode: _focus,
              enabled: enabled,
              minLines: 1,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              placeholder: enabled ? 'Ask about your spending…' : 'Import transactions first',
              style: TS.callout,
              placeholderStyle: TS.callout.copyWith(color: T.label3),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: T.card,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: T.separator, width: 0.5),
              ),
              onSubmitted: (v) => ask(v),
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(width: 6),
          CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(40, 40),
            onPressed: (!enabled || busy || _input.text.trim().isEmpty) ? null : () => ask(_input.text),
            child: busy
                ? const SizedBox(width: 34, height: 34, child: CupertinoActivityIndicator())
                : Icon(CupertinoIcons.arrow_up_circle_fill,
                    size: 36, color: (!enabled || _input.text.trim().isEmpty) ? T.label3 : T.tint),
          ),
        ]),
      ),
    );
  }
}

/// Renders the small subset of Markdown models use: **bold**, "- " bullets,
/// numbered lines and "#" headings.
class RichMarkdown extends StatelessWidget {
  final String text;
  const RichMarkdown(this.text, {super.key});

  List<InlineSpan> _inline(String s, TextStyle base) {
    final spans = <InlineSpan>[];
    final re = RegExp(r'\*\*(.+?)\*\*|__(.+?)__|`([^`]+)`');
    var i = 0;
    for (final m in re.allMatches(s)) {
      if (m.start > i) spans.add(TextSpan(text: s.substring(i, m.start)));
      final bold = m.group(1) ?? m.group(2);
      if (bold != null) {
        spans.add(TextSpan(text: bold, style: base.copyWith(fontWeight: FontWeight.w700)));
      } else {
        spans.add(TextSpan(text: m.group(3), style: base.copyWith(fontFamily: 'monospace')));
      }
      i = m.end;
    }
    if (i < s.length) spans.add(TextSpan(text: s.substring(i)));
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final base = TS.callout.copyWith(height: 1.45, fontFeatures: TS.tabular);
    final lines = text.replaceAll('\r', '').split('\n');
    final out = <Widget>[];
    for (final raw in lines) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) {
        if (out.isNotEmpty) out.add(const SizedBox(height: 6));
        continue;
      }
      final bullet = RegExp(r'^\s*[-*•]\s+(.*)$').firstMatch(line);
      final numbered = RegExp(r'^\s*(\d+)[.)]\s+(.*)$').firstMatch(line);
      final heading = RegExp(r'^\s*#{1,4}\s+(.*)$').firstMatch(line);
      if (bullet != null) {
        out.add(Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 8, right: 8, left: 2),
              child: Container(width: 5, height: 5, decoration: BoxDecoration(color: T.label2, shape: BoxShape.circle)),
            ),
            Expanded(child: Text.rich(TextSpan(style: base, children: _inline(bullet.group(1)!, base)))),
          ]),
        ));
      } else if (numbered != null) {
        out.add(Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 22, child: Text('${numbered.group(1)}.', style: base.copyWith(color: T.label2))),
            Expanded(child: Text.rich(TextSpan(style: base, children: _inline(numbered.group(2)!, base)))),
          ]),
        ));
      } else if (heading != null) {
        out.add(Text.rich(TextSpan(
            style: base.copyWith(fontWeight: FontWeight.w700), children: _inline(heading.group(1)!, base.copyWith(fontWeight: FontWeight.w700)))));
      } else {
        out.add(Text.rich(TextSpan(style: base, children: _inline(line, base))));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: out);
  }
}
