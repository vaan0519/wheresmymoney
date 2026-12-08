import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme.dart';
import '../ui/ios.dart';

class HowToScreen extends StatefulWidget {
  const HowToScreen({super.key});

  @override
  State<HowToScreen> createState() => _HowToScreenState();
}

class _HowToScreenState extends State<HowToScreen> {
  final keys = List.generate(8, (_) => GlobalKey());
  final _taps = <TapGestureRecognizer>[];

  static const titles = [
    "Introduction",
    "Import Bank Data from SMS",
    "Import Bank Statement File",
    "Import Any CSV File",
    "Import Stock Price CSV File",
    "Create New Chart",
    "View Saved Charts",
    "Ask AI",
  ];

  static const icons = [
    CupertinoIcons.info_circle_fill,
    CupertinoIcons.chat_bubble_text_fill,
    CupertinoIcons.building_2_fill,
    CupertinoIcons.table_fill,
    CupertinoIcons.graph_square_fill,
    CupertinoIcons.plus_rectangle_fill,
    CupertinoIcons.star_fill,
    CupertinoIcons.sparkles,
  ];

  @override
  void dispose() {
    for (final t in _taps) {
      t.dispose();
    }
    super.dispose();
  }

  void scrollTo(GlobalKey key) {
    final ctx = key.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic, alignment: 0.05);
    }
  }

  Future<void> _launchURL(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  TapGestureRecognizer _tap(String url) {
    final t = TapGestureRecognizer()..onTap = () => _launchURL(url);
    _taps.add(t);
    return t;
  }

  Widget _title(int i) => Padding(
        key: keys[i],
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 8),
        child: Row(children: [
          IconBadge(icons[i], [T.tint, T.green, T.tint, T.orange, T.purple, T.indigo, T.yellow, T.pink][i]),
          const SizedBox(width: 12),
          Expanded(child: Text(titles[i], style: TS.title3)),
        ]),
      );

  Widget _p(String s) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
        child: Text(s, style: TS.callout.copyWith(height: 1.45, color: T.label)),
      );

  Widget _img(String asset) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(R.card),
              border: Border.all(color: T.separator),
              boxShadow: T.dark ? null : [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 18, offset: const Offset(0, 6))],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(R.card),
              child: Image.asset(asset, height: 500, fit: BoxFit.cover, cacheHeight: 1000),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AdBackScope(
      child: LargeTitlePage(
        title: "How To",
        slivers: [
          SliverToBoxAdapter(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Section(
                header: 'Contents',
                dividerIndent: 60,
                children: [
                  for (var i = 0; i < titles.length; i++)
                    Tile(
                      icon: icons[i],
                      iconColor: [T.tint, T.green, T.tint, T.orange, T.purple, T.indigo, T.yellow, T.pink][i],
                      title: titles[i],
                      chevron: true,
                      onTap: () => scrollTo(keys[i]),
                    ),
                ],
              ),
              _title(0),
              _p("Begin by selecting your preferred currency under 'Settings' if it's not set automatically.\n\nFeatures:\n\n"
                  "a. Import transactions from SMS or Bank Statement.\n\nb. Import transactions or stock price from any CSV file.\n\n"
                  "c. Create a new transaction or stock price chart.\n\nd. Ask AI about your spending, on your phone or with your own API key.\n\n"
                  "You can create custom transactions inside these charts and analyze them in Chart or List view.\n\n"
                  "Moreover you can save charts, export to CSV and even import charts shared by your friends!"),
              _title(1),
              _p("Reads transactions from SMS and identifies the user's Credit-Cards and Bank-Accounts.\n\nYou can select and view the transactions for some or all of them:"),
              _img('assets/howto1.png'),
              _p("You can add / remove custom transactions to the chart from the ⋯ menu of the chart:"),
              _img('assets/howto2.png'),
              _p("For SMS transactions, values for Account Type can be either 'ACCOUNT' or 'CARD'."),
              _title(2),
              _p("Import Bank-Account or Credit-Card Statement file in CSV/XLSX format.\n\nIf there are multiple tables in the spreadsheet, you will be asked to confirm the header row, or tap Next until it is found:"),
              _img('assets/howto3.png'),
              _p("The spreadsheet *must* contain below mandatory columns and their values should be in acceptable ISO format:"),
              _img('assets/howto4.png'),
              _title(3),
              _p("Import any spreadsheet file in CSV/XLSX format.\n\nThe spreadsheet *must* contain below mandatory columns and values should be in acceptable ISO format:"),
              _img('assets/howto5.png'),
              _p("Note: A new line will be plotted in the chart for each unique 'Type'. 'Type' is not limited to Credit/Debit for transactions, and can be used creatively.\n\nFor example: 'Type' can be mapped to 'Stock Name' column in a CSV to visualize multiple stock price movement as below:"),
              _img('assets/howto6.png'),
              _title(4),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: RichText(
                  text: TextSpan(
                    style: TS.callout.copyWith(height: 1.45, color: T.label),
                    children: [
                      const TextSpan(
                          text:
                              'Import any spreadsheet file in CSV/XLSX format containing stock price data.\n\nYou can view and download historical stock prices from public sources, for example:\n\n'),
                      TextSpan(
                        text: 'https://www.bseindia.com/corporates/List_Scrips.html\n\n',
                        style: TS.callout.copyWith(color: T.tint),
                        recognizer: _tap('https://www.bseindia.com/corporates/List_Scrips.html'),
                      ),
                      TextSpan(
                        text: 'https://www.bseindia.com/stock-share-price/infosys-ltd/INFY/500209/\n\n',
                        style: TS.callout.copyWith(color: T.tint),
                        recognizer: _tap('https://www.bseindia.com/stock-share-price/infosys-ltd/INFY/500209/'),
                      ),
                      const TextSpan(
                          text: 'The spreadsheet *must* contain below mandatory columns and values should be in acceptable ISO format:'),
                    ],
                  ),
                ),
              ),
              _img('assets/howto7.png'),
              _title(5),
              _p("Create a new chart containing a dummy custom transaction with temporary entries for 'Datetime', 'Type' and 'Value'. You can add more Types and custom transactions to it.\n\nEach Type will have a separate line. Type could be Credit / Debit / Stock Name etc depending on your usecase:"),
              _img('assets/howto8.png'),
              _title(6),
              _p("View any chart saved on your device in the Charts tab. Touch and hold a saved chart (or tap ⋯) to delete or export it.\n\nNote: Saved charts can be exported to a file for easy sharing. A shared file can then be imported again easily using the 'Import Any CSV File' feature:"),
              _img('assets/howto9.png'),
              _title(7),
              _p("Ask questions about the open chart in plain words: \"How much did I spend on food last month?\", \"What are my subscriptions?\", \"Where can I save?\".\n\n"
                  "The app finds the matching transactions itself (it knows that Zomato, Swiggy and Uber Eats are food, Uber and Ola are travel, and so on), "
                  "adds them up exactly, and gives only those facts to the AI.\n\n"
                  "Choose the AI in Settings → Ask AI:\n\n"
                  "• On-device: download a model once; it works offline and nothing leaves your phone.\n\n"
                  "• Your own API key (free from Google Gemini, Groq or OpenRouter; or OpenAI / Claude): smarter answers. "
                  "The matching transactions are sent to that provider to answer."),
            ]),
          ),
        ],
      ),
    );
  }
}
