import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../globals.dart';
import '../theme.dart';
import '../ui/ios.dart';
import 'howto_screen.dart';

/// The side menu (as in the original app): import (file, SMS, tell AI), create,
/// saved charts, Settings and How To.
class HomeDrawer extends StatelessWidget {
  final List<String> savedCharts;
  final String? openChart;
  final VoidCallback onImportSms;
  final VoidCallback onImportFile;
  final VoidCallback onTellAi;
  final VoidCallback onCreate;
  final ValueChanged<String> onOpenSaved;
  final ValueChanged<String> onSavedMenu;
  final VoidCallback onSettings;

  const HomeDrawer({
    super.key,
    required this.savedCharts,
    required this.openChart,
    required this.onImportSms,
    required this.onImportFile,
    required this.onTellAi,
    required this.onCreate,
    required this.onOpenSaved,
    required this.onSavedMenu,
    required this.onSettings,
  });

  @override
  Widget build(BuildContext context) {
    final file = Tile(
      icon: CupertinoIcons.doc_text_fill,
      iconColor: T.tint,
      title: 'Import from File',
      subtitle: 'Bank statement (PDF, CSV, Excel), stock prices or any sheet: AI reads it',
      subtitleLines: 2,
      chevron: true,
      onTap: onImportFile,
    );
    final sms = Tile(
      icon: CupertinoIcons.chat_bubble_text_fill,
      iconColor: T.green,
      title: 'Import from SMS',
      subtitle: 'Your accounts and cards from bank SMS, in any currency',
      subtitleLines: 2,
      chevron: true,
      onTap: onImportSms,
    );
    final tell = Tile(
      icon: CupertinoIcons.wand_stars,
      iconColor: T.purple,
      title: 'Tell AI What to Do',
      subtitle: 'Paste text, attach a file or a link; AI makes the chart or changes it',
      subtitleLines: 2,
      chevron: true,
      onTap: onTellAi,
    );

    final imports = [file, sms, tell];

    final width = MediaQuery.of(context).size.width;
    return Drawer(
      width: width * 0.86 > 360 ? 360 : width * 0.86,
      backgroundColor: T.bg,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.horizontal(right: Radius.circular(R.card))),
      child: CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(child: SizedBox(height: MediaQuery.of(context).padding.top + Gap.m)),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gap.page + 4, 0, Gap.page, Gap.m),
            child: Text("Where's My Money", style: TS.title2),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(R.card),
              child: AspectRatio(
                aspectRatio: 1.7,
                child: Container(
                  color: Colors.white, // the drawings have a white background: show them whole
                  child: Image.asset(
                  drawerImage,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => Container(color: T.card),
                  ),
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(child: Section(header: 'Import', dividerIndent: 60, children: imports)),
        SliverToBoxAdapter(
          child: Section(
            header: 'Create',
            dividerIndent: 60,
            footer: 'Starts an empty chart with one sample entry. Add types (Credit, Debit, a stock…) and transactions to it.',
            children: [
              Tile(
                icon: CupertinoIcons.plus_rectangle_fill,
                iconColor: T.indigo,
                title: 'Create New Chart',
                chevron: true,
                onTap: onCreate,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Section(
            header: 'Saved charts',
            dividerIndent: 60,
            footer: savedCharts.isEmpty
                ? 'Save the open chart from its ⋯ menu → Save.'
                : 'Tap to open. Touch and hold (or ⋯) to export as CSV or delete.',
            children: savedCharts.isEmpty
                ? [const Tile(title: 'No saved charts yet', subtitle: 'Saved charts appear here.')]
                : [
                    for (final name in savedCharts)
                      Tile(
                        leading: IconBadge(CupertinoIcons.star_fill, T.yellow),
                        title: name,
                        subtitle: name == openChart ? 'Open now' : null,
                        onTap: () => onOpenSaved(name),
                        onLongPress: () => onSavedMenu(name),
                        trailing: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onSavedMenu(name),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(CupertinoIcons.ellipsis_circle, color: T.tint, size: 24),
                          ),
                        ),
                      ),
                  ],
          ),
        ),
        SliverToBoxAdapter(
          child: Section(
            header: 'More',
            dividerIndent: 60,
            children: [
              Tile(
                icon: CupertinoIcons.gear_alt_fill,
                iconColor: T.gray,
                title: 'Settings',
                subtitle: 'Currency, App Lock, appearance, AI',
                chevron: true,
                onTap: onSettings,
              ),
              Tile(
                icon: CupertinoIcons.question_circle_fill,
                iconColor: T.gray,
                title: 'How To',
                chevron: true,
                onTap: () {
                  final nav = Navigator.of(context);
                  nav.pop();
                  nav.push(MaterialPageRoute(builder: (_) => const HowToScreen()));
                },
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(child: SizedBox(height: Gap.xl + MediaQuery.of(context).padding.bottom)),
      ],
      ),
    );
  }
}
