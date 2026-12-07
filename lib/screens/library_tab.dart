import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../globals.dart';
import '../theme.dart';
import '../ui/ios.dart';
import 'howto_screen.dart';

/// The "Charts" tab: everything that was in the old side drawer —
/// import (SMS, statement, any CSV, stock prices), create, saved charts, How To.
class LibraryTab extends StatelessWidget {
  final List<String> savedCharts;
  final String? openChart;
  final VoidCallback onImportSms;
  final VoidCallback onImportStatement;
  final VoidCallback onImportCsv;
  final VoidCallback onImportStock;
  final VoidCallback onCreate;
  final ValueChanged<String> onOpenSaved;
  final ValueChanged<String> onSavedMenu;

  const LibraryTab({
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
  });

  @override
  Widget build(BuildContext context) {
    final sms = Tile(
      icon: CupertinoIcons.chat_bubble_text_fill,
      iconColor: T.green,
      title: 'Bank SMS',
      subtitle: isIndia ? 'Finds your accounts and cards automatically' : 'Works best with Indian bank SMS',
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

    // SMS works in India only, so it goes last elsewhere (as before).
    final imports = isIndia ? [sms, statement, csv, stock] : [statement, csv, stock, sms];

    return LargeTitlePage(
      title: 'Charts',
      showBack: false,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: AspectRatio(
                aspectRatio: 2.6,
                child: Image.asset(
                  drawerImage,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(color: T.card),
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
                ? 'Save the open chart with the ⤓ button on Overview.'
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
            header: 'Help',
            dividerIndent: 60,
            children: [
              Tile(
                icon: CupertinoIcons.question_circle_fill,
                iconColor: T.gray,
                title: 'How To',
                chevron: true,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HowToScreen())),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
