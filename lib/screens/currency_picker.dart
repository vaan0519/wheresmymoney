import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../currency_helper.dart';
import '../theme.dart';
import '../ui/ios.dart';

/// A searchable list of currencies. [current] is marked and listed first.
class CurrencyList extends StatefulWidget {
  final String? current;
  final ValueChanged<String> onPick;
  final Widget? header;
  const CurrencyList({super.key, required this.current, required this.onPick, this.header});

  @override
  State<CurrencyList> createState() => _CurrencyListState();
}

class _CurrencyListState extends State<CurrencyList> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final f = _filter.toLowerCase().trim();
    final list = List<Currency>.of(allCurrencies)
      ..sort((a, b) {
        if (a.code == widget.current) return -1;
        if (b.code == widget.current) return 1;
        return a.code.compareTo(b.code);
      });
    final shown = list
        .where((c) =>
            f.isEmpty ||
            c.code.toLowerCase().contains(f) ||
            c.name.toLowerCase().contains(f) ||
            c.symbols.any((s) => s.toLowerCase() == f))
        .toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.s),
        child: CupertinoSearchTextField(
          placeholder: 'Search currency',
          style: TS.body,
          onChanged: (v) => setState(() => _filter = v),
        ),
      ),
      if (widget.header != null) widget.header!,
      Section(
        dividerIndent: 70,
        children: [
          for (final c in shown)
            Tile(
              leading: Container(
                width: 40,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: T.fill, borderRadius: BorderRadius.circular(R.small)),
                child: Text(c.symbols.first, style: TS.subheadStrong, maxLines: 1),
              ),
              title: c.name.isEmpty ? c.code : c.name,
              subtitle: c.code,
              trailing: c.code == widget.current ? Icon(CupertinoIcons.checkmark_alt, color: T.tint, size: 22) : null,
              onTap: () => widget.onPick(c.code),
            ),
        ],
      ),
    ]);
  }
}

/// Asks for a currency in a sheet. Returns its code, or null when closed.
Future<String?> pickCurrency(BuildContext context, {required String title, String? current, String? subtitle}) {
  return showIosSheet<String>(
    context,
    expand: true,
    builder: (c) => ListView(
      padding: const EdgeInsets.only(bottom: Gap.xl),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.xs),
          child: Text(title, style: TS.title3, textAlign: TextAlign.center),
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.m),
            child: Text(subtitle, style: TS.footnote, textAlign: TextAlign.center),
          ),
        CurrencyList(current: current, onPick: (code) => Navigator.pop(c, code)),
      ],
    ),
  );
}

/// Settings → Currency: automatic (from where the phone is) or a fixed choice.
class SetCurrencyScreen extends StatefulWidget {
  const SetCurrencyScreen({super.key});

  @override
  State<SetCurrencyScreen> createState() => _SetCurrencyScreenState();
}

class _SetCurrencyScreenState extends State<SetCurrencyScreen> {
  String? _country;
  String? _detected;

  @override
  void initState() {
    super.initState();
    () async {
      final c = await AppCurrency.country();
      final d = await AppCurrency.detected();
      if (mounted) {
        setState(() {
          _country = c;
          _detected = d;
        });
      }
    }();
  }

  @override
  Widget build(BuildContext context) {
    final auto = AppCurrency.automatic;
    final current = appCurrencyCode();
    return LargeTitlePage(
      title: 'Currency',
      slivers: [
        SliverToBoxAdapter(
          child: Section(
            footer: _detected == null
                ? "Your location's currency couldn't be found. Pick one below."
                : 'Follows the country your phone is in${_country == null ? '' : ' ($_country)'}. '
                    'SMS and exports in other currencies are converted with daily exchange rates.',
            children: [
              SwitchTile(
                icon: CupertinoIcons.location_fill,
                iconColor: T.tint,
                title: 'Automatic',
                subtitle: _detected == null ? null : 'Uses $_detected',
                value: auto,
                onChanged: (v) async {
                  if (v) {
                    await AppCurrency.setAutomatic();
                  } else {
                    await AppCurrency.setManual(current);
                  }
                  if (mounted) setState(() {});
                },
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: CurrencyList(
            current: current,
            onPick: (code) async {
              await AppCurrency.setManual(code);
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ),
      ],
    );
  }
}
