import 'rag/ledger.dart';

/// What the Ask AI chat can see and do in the app (the home screen provides it):
/// a text snapshot of the app for the AI, and the steps it may take once the
/// user taps Apply.
abstract class AppControl {
  /// The open chart's transactions (kept current after each step).
  Ledger get ledger;

  /// The open chart, its columns and recent rows, saved charts, categories, currency…
  /// [compact]: a short version for on-device models with a small context.
  String stateText({bool compact = false});

  /// Runs one step ({"do": "add_transactions", ...}); returns what happened, for the chat.
  Future<String> perform(Map<String, dynamic> step, {Object? attachment});
}

/// One line per step, for the confirmation card.
String describeStep(Map<String, dynamic> s) {
  String rows(Object? r) {
    final n = r is List ? r.length : 0;
    return '$n transaction${n == 1 ? '' : 's'}';
  }

  String match(Object? m) {
    if (m is! Map || m.isEmpty) return 'all transactions';
    return m.entries.map((e) => '${e.key} **${e.value}**').join(', ');
  }

  switch (s['do']) {
    case 'create_chart':
      return 'Create chart **${s['name'] ?? 'New Chart'}** with ${rows(s['rows'])}';
    case 'add_transactions':
      final r = s['rows'];
      if (r is List && r.length == 1 && r.first is Map) {
        final t = r.first as Map;
        return 'Add ${'${t['type']}'.toLowerCase().startsWith('c') ? 'money in' : 'money out'} of **${t['amount']}**'
            '${'${t['merchant'] ?? ''}'.isEmpty ? '' : ' at **${t['merchant']}**'} on **${t['date']}**'
            '${'${t['category'] ?? ''}'.isEmpty ? '' : ' (${t['category']})'}';
      }
      return 'Add ${rows(r)} to this chart';
    case 'remove_transactions':
      return 'Remove transactions with ${match(s['match'])}';
    case 'edit_transactions':
      return 'Change transactions with ${match(s['match'])} → ${match(s['set'])}';
    case 'set_category':
      return 'Put **${s['merchant']}** under **${s['category']}**';
    case 'add_category':
      return 'Add category **${s['name']}**';
    case 'remove_category':
      return 'Remove category **${s['name']}**';
    case 'auto_categorize':
      return 'Auto-categorise merchants with AI';
    case 'import_file':
      return 'Import a file (you pick it)';
    case 'import_attachment':
      return 'Import the attached file';
    case 'import_sms':
      return 'Import your bank SMS';
    case 'open_chart':
      return 'Open chart **${s['name']}**';
    case 'delete_chart':
      return 'Delete saved chart **${s['name']}**';
    case 'save_chart':
      return 'Save this chart as **${s['name']}**';
    case 'export':
      return 'Export this chart as CSV';
    case 'set_chart_mode':
      return 'Switch the chart to **${s['mode']}** mode';
    case 'set_currency':
      return 'Set the app currency to **${s['code']}**';
    case 'get_prices':
      final syms = s['symbols'] is List ? (s['symbols'] as List).join(', ') : '${s['symbol'] ?? ''}';
      return 'Download daily prices of **$syms** from ${s['from'] ?? '?'} to ${s['to'] ?? 'today'} (Yahoo Finance) '
          'and chart them${'${s['name'] ?? ''}'.isEmpty ? '' : ' as **${s['name']}**'}';
    case 'read_web':
      return 'Read ${s['url']}';
  }
  return '${s['do']}';
}
