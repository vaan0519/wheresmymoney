import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../globals.dart';
import '../theme.dart';
import '../ui/ios.dart';
import 'howto_screen.dart';

/// The side menu (as in the original app): import (SMS, statement, any CSV,
/// stock prices), create, saved charts, Ask AI, Settings and How To.
class HomeDrawer extends StatelessWidget {
  final List<String> savedCharts;
  final String? openChart;
  final VoidCallback onImportSms;
  final VoidCallback onImportStatement;
  final VoidCallback onImportCsv;
  final VoidCallback onImportStock;
  final VoidCallback onCreate;
  final ValueChanged<String> onOpenSaved;
  final ValueChanged<String> onSavedMenu;
  final VoidCallback onAsk;
  final VoidCallback onSettings;

  const HomeDrawer({
    super.key,
    required this.savedCharts,
    required this.openChart,
    required this.onImportSms,
    required this.onImportStatement,
    required this.onImportCsv,
    required this.onImportStock,
    required this.onCreate,
    required this.onOpenSaved,
    required this.onSavedMenu,
    required this.onAsk,
    required this.onSettings,
  });

  @override
  Widget build(BuildContext context) {
    final sms = Tile(
      icon: CupertinoIcons.chat_bubble_text_fill,
      iconColor: T.green,
      title: 'Bank SMS',
      subtitle: 'Finds your accounts and cards in bank SMS, in any currency',
      chevron: true,
      onTap: onImportSms,
    );
    final statement = Tile(
      icon: CupertinoIcons.building_2_fill,
      iconColor: T.tint,
      title: 'Bank Statement File',
      subtitle: 'CSV or Excel from your bank or card',
      chevron: true,
      onTap: onImportStatement,
    );
    final csv = Tile(
      icon: CupertinoIcons.table_fill,
      iconColor: T.orange,
      title: 'Any CSV File',
      subtitle: 'Your own sheet, or a chart a friend exported',
      chevron: true,
      onTap: onImportCsv,
    );
    final stock = Tile(
      icon: CupertinoIcons.graph_square_fill,
      iconColor: T.purple,
      title: 'Stock Price CSV File',
      subtitle: 'Closing prices, e.g. from BSE',
      chevron: true,
      onTap: onImportStock,
    );

    final imports = [sms, statement, csv, stock];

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
                ? 'Save the open chart with the ⤓ button at the top.'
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
                icon: CupertinoIcons.sparkles,
                iconColor: T.purple,
                title: 'Ask AI',
                subtitle: 'Questions about this chart',
                chevron: true,
                onTap: onAsk,
              ),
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
