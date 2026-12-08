import '../../data/categories.dart';
import '../../data/stores.dart';
import 'knowledge.dart';

/// One transaction, in the shape the insights and Ask AI work with.
class Txn {
  final DateTime date;
  final double amount;
  final String type;
  final String merchant;
  final String category;
  final bool custom;
  late final List<String> mTokens = Knowledge.tokens(merchant);
  late final String mCompact = Knowledge.compact(merchant);

  Txn({
    required this.date,
    required this.amount,
    required this.type,
    required this.merchant,
    required this.category,
    this.custom = false,
  });

  bool get isDebit => type.toLowerCase() == 'debit';
  bool get isCredit => type.toLowerCase() == 'credit';
}

/// All transactions of the chart that is open (imported rows + custom ones),
/// with a category for each (the user's choice, else the knowledge base, else
/// the chart's own auto-detection).
class Ledger {
  final String name;
  final List<Txn> txns; // oldest first
  final bool stockMode;
  Ledger(this.name, this.txns, {this.stockMode = false});

  static final empty = Ledger('', const []);

  bool get isEmpty => txns.isEmpty;
  bool get hasMoneyFlow => !stockMode && txns.any((t) => t.isDebit || t.isCredit);
  DateTime? get first => txns.isEmpty ? null : txns.first.date;
  DateTime? get last => txns.isEmpty ? null : txns.last.date;

  /// The category of a merchant: the user's choice, else the knowledge base
  /// (Zomato → Food…), else the chart's pattern rules, else what AI chose.
  /// Null when nothing knows it. Used by the chart, the pie and Ask AI alike.
  static String? resolve(String merchant, Map<String, String> overrides, Map<String, String> aiChoices) {
    final m = merchant.trim();
    if (m.isEmpty || m == 'null' || m == 'N/A') return null;
    final o = overrides[m];
    if (o != null && o != 'N/A') return o;
    return Knowledge.classify(m) ?? autoDetectCategory(m) ?? aiChoices[m];
  }

  static String categoryFor(String merchant, Map<String, String> overrides, [Map<String, String>? aiChoices]) =>
      resolve(merchant, overrides, aiChoices ?? AiMerchantCategoryStorage.load()) ?? 'Other';

  static double? _num(dynamic v) {
    if (v is num) return v.toDouble();
    if (v == null) return null;
    return double.tryParse(v.toString().replaceAll(',', '').replaceAll(RegExp(r'[^0-9.\-]'), ''));
  }

  static DateTime? _date(dynamic v) {
    if (v is DateTime) return v;
    if (v == null) return null;
    return DateTime.tryParse(v.toString());
  }

  /// Builds the ledger from the chart's columns ([dates], [values], [types],
  /// extra columns such as "Merchant") plus the chart's custom transactions.
  static Ledger build({
    required String name,
    required List<DateTime> dates,
    required List<double> values,
    required List<String> types,
    required Map<String, List<dynamic>> extra,
    bool stockMode = false,
  }) {
    final overrides = CustomMerchantCategoryStorage.load();
    final aiChoices = AiMerchantCategoryStorage.load();
    final merchants = extra['Merchant'];
    final out = <Txn>[];
    for (var i = 0; i < dates.length && i < values.length && i < types.length; i++) {
      final m = (merchants != null && i < merchants.length) ? '${merchants[i] ?? ''}'.trim() : '';
      out.add(Txn(
        date: dates[i],
        amount: values[i],
        type: types[i],
        merchant: m,
        category: categoryFor(m, overrides, aiChoices),
      ));
    }
    for (final tx in CustomTransactionStorage.load(name)) {
      final d = _date(tx['rawDate']);
      final v = _num(tx['Value']);
      if (d == null || v == null) continue;
      final m = '${tx['Merchant'] ?? ''}'.trim();
      final mm = m == 'N/A' ? '' : m;
      out.add(Txn(
        date: d,
        amount: v,
        type: '${tx['Type'] ?? ''}',
        merchant: mm,
        category: categoryFor(mm, overrides, aiChoices),
        custom: true,
      ));
    }
    out.sort((a, b) => a.date.compareTo(b.date));
    return Ledger(name, out, stockMode: stockMode);
  }
}
