import 'package:flutter_test/flutter_test.dart';
import 'package:wheresmymoney/ai/rag/query_parser.dart';

void main() {
  test('parses a spending question about food last month', () {
    final q = QueryParser.parse('How much did I spend on food last month?', now: DateTime(2026, 3, 15));
    expect(q.flow, MoneyFlow.spent);
    expect(q.categories, contains('Food & Dining'));
    expect(q.range?.start, DateTime(2026, 2, 1));
  });
}
