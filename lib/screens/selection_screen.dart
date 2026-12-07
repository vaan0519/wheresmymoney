import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import '../ui/ios.dart';

/// Shows the bank accounts and cards found in SMS, to pick which ones to import.
class SelectionScreen extends StatefulWidget {
  final List<Map<String, String>> transactions;
  const SelectionScreen({super.key, required this.transactions});

  @override
  State<SelectionScreen> createState() => _SelectionScreenState();
}

class _SelectionScreenState extends State<SelectionScreen> {
  List<String> accounts = [];
  List<String> cards = [];
  Set<String> selectedAccounts = {};
  Set<String> selectedCards = {};
  final Map<String, int> _counts = {};

  bool get combinedAccounts => accounts.isNotEmpty && selectedAccounts.length == accounts.length;
  bool get combinedCards => cards.isNotEmpty && selectedCards.length == cards.length;
  bool get combinedAll => combinedAccounts && (cards.isEmpty || combinedCards) || (accounts.isEmpty && combinedCards);

  @override
  void initState() {
    super.initState();
    accounts = widget.transactions
        .where((txn) => txn["Acc Type"] == "ACCOUNT")
        .map((txn) => txn["Acc No"] ?? "N/A")
        .toSet()
        .toList()
      ..sort();
    cards = widget.transactions
        .where((txn) => txn["Acc Type"] == "CARD")
        .map((txn) => txn["Acc No"] ?? "N/A")
        .toSet()
        .toList()
      ..sort();
    for (final t in widget.transactions) {
      final k = '${t["Acc Type"]}|${t["Acc No"] ?? "N/A"}';
      _counts[k] = (_counts[k] ?? 0) + 1;
    }
  }

  void _toggle(Set<String> set, String id) {
    setState(() {
      if (!set.remove(id)) set.add(id);
    });
  }

  void _handleImportSelection() {
    if (selectedAccounts.isEmpty && selectedCards.isEmpty) return;
    Navigator.pop(context, {
      'selectedAccounts': selectedAccounts.toList(),
      'selectedCards': selectedCards.toList(),
    });
  }

  Widget _row(String type, String id, Set<String> set) {
    final n = _counts['$type|$id'] ?? 0;
    final on = set.contains(id);
    return Tile(
      leading: IconBadge(type == 'CARD' ? CupertinoIcons.creditcard_fill : CupertinoIcons.building_2_fill,
          type == 'CARD' ? T.indigo : T.teal),
      title: id,
      subtitle: '$n transaction${n == 1 ? '' : 's'}',
      onTap: () => _toggle(set, id),
      trailing: Icon(on ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
          color: on ? T.tint : T.label3, size: 24),
    );
  }

  @override
  Widget build(BuildContext context) {
    final none = selectedAccounts.isEmpty && selectedCards.isEmpty;
    final count = selectedAccounts.length + selectedCards.length;
    return AdBackScope(
      child: LargeTitlePage(
        title: "Accounts & Cards",
        actions: [
          TextButton(
            onPressed: () => setState(() {
              if (combinedAll) {
                selectedAccounts.clear();
                selectedCards.clear();
              } else {
                selectedAccounts = accounts.toSet();
                selectedCards = cards.toSet();
              }
            }),
            child: Text(combinedAll ? "Deselect All" : "Select All"),
          ),
        ],
        bottomBar: BottomActionBar(children: [
          PrimaryButton(none ? 'Import' : 'Import $count', icon: CupertinoIcons.arrow_down_doc_fill,
              onPressed: none ? null : _handleImportSelection),
        ]),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Found in your SMS. Pick the ones to see in the chart.',
                  style: TS.subhead.copyWith(color: T.label2)),
            ),
          ),
          if (accounts.isEmpty && cards.isEmpty)
            const SliverToBoxAdapter(
              child: EmptyState(
                icon: CupertinoIcons.chat_bubble_text,
                title: 'No bank SMS found',
                message: 'Bank and card SMS with amounts were not found on this phone. '
                    'You can import a bank statement file instead.',
              ),
            ),
          if (accounts.isNotEmpty)
            SliverToBoxAdapter(
              child: Section(
                header: 'Bank accounts',
                dividerIndent: 60,
                headerTrailing: GestureDetector(
                  onTap: () => setState(() => selectedAccounts = combinedAccounts ? <String>{} : accounts.toSet()),
                  child: Text(combinedAccounts ? 'Deselect All' : 'Select All',
                      style: TS.footnote.copyWith(color: T.tint)),
                ),
                children: [for (final a in accounts) _row('ACCOUNT', a, selectedAccounts)],
              ),
            ),
          if (cards.isNotEmpty)
            SliverToBoxAdapter(
              child: Section(
                header: 'Credit & debit cards',
                dividerIndent: 60,
                headerTrailing: GestureDetector(
                  onTap: () => setState(() => selectedCards = combinedCards ? <String>{} : cards.toSet()),
                  child: Text(combinedCards ? 'Deselect All' : 'Select All', style: TS.footnote.copyWith(color: T.tint)),
                ),
                children: [for (final c in cards) _row('CARD', c, selectedCards)],
              ),
            ),
        ],
      ),
    );
  }
}
