import 'knowledge.dart';

enum MoneyFlow { spent, received, any }

enum SortBy { recent, largest, smallest }

class DateRange {
  final DateTime start;
  final DateTime end; // exclusive
  final String label;
  const DateRange(this.start, this.end, this.label);

  bool contains(DateTime d) => !d.isBefore(start) && d.isBefore(end);
  Duration get length => end.difference(start);

  /// The same-length period just before this one (for comparisons).
  DateRange previous() {
    // Whole calendar months compare with the previous calendar month(s).
    if (start.day == 1 && end.day == 1 && start.hour == 0 && end.hour == 0) {
      final months = (end.year - start.year) * 12 + end.month - start.month;
      if (months >= 1) {
        final s = DateTime(start.year, start.month - months, 1);
        return DateRange(s, start, 'the $months month${months == 1 ? '' : 's'} before');
      }
    }
    return DateRange(start.subtract(length), start, 'the period before');
  }
}

/// What a question asks for, read without AI: time range, money in/out,
/// categories, merchants, amount limits and the kind of answer wanted.
class ParsedQuery {
  final String text;
  MoneyFlow flow;
  DateRange? range;
  Set<String> categories;
  List<String> merchants;
  List<String> freeTerms;
  double? minAmount;
  double? maxAmount;
  SortBy sort;
  bool recurring;
  bool count;
  bool compare;
  bool advice;
  int? limit;

  ParsedQuery({
    required this.text,
    this.flow = MoneyFlow.any,
    this.range,
    Set<String>? categories,
    List<String>? merchants,
    List<String>? freeTerms,
    this.minAmount,
    this.maxAmount,
    this.sort = SortBy.recent,
    this.recurring = false,
    this.count = false,
    this.compare = false,
    this.advice = false,
    this.limit,
  })  : categories = categories ?? {},
        merchants = merchants ?? [],
        freeTerms = freeTerms ?? [];

  bool get hasTopic => categories.isNotEmpty || merchants.isNotEmpty || freeTerms.isNotEmpty;

  /// Fills what a short follow-up ("and last month?", "what about Swiggy?")
  /// leaves out from the previous question.
  void inheritFrom(ParsedQuery prev) {
    if (!hasTopic) {
      categories = {...prev.categories};
      merchants = [...prev.merchants];
      freeTerms = [...prev.freeTerms];
    }
    range ??= prev.range;
    if (flow == MoneyFlow.any) flow = prev.flow;
    minAmount ??= prev.minAmount;
    maxAmount ??= prev.maxAmount;
  }

  String describe() {
    final parts = <String>[];
    parts.add(switch (flow) { MoneyFlow.spent => 'money spent', MoneyFlow.received => 'money received', _ => 'all transactions' });
    if (categories.isNotEmpty) parts.add('category: ${categories.join(', ')}');
    if (merchants.isNotEmpty) parts.add('merchant: ${merchants.join(', ')}');
    if (freeTerms.isNotEmpty) parts.add('words: ${freeTerms.join(', ')}');
    parts.add(range == null ? 'all time' : range!.label);
    if (minAmount != null) parts.add('over ${_n(minAmount!)}');
    if (maxAmount != null) parts.add('under ${_n(maxAmount!)}');
    return parts.join(' · ');
  }

  static String _n(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}

class QueryParser {
  static const _months = {
    'january': 1, 'jan': 1, 'february': 2, 'feb': 2, 'march': 3, 'mar': 3, 'april': 4, 'apr': 4, 'may': 5,
    'june': 6, 'jun': 6, 'july': 7, 'jul': 7, 'august': 8, 'aug': 8, 'september': 9, 'sep': 9, 'sept': 9,
    'october': 10, 'oct': 10, 'november': 11, 'nov': 11, 'december': 12, 'dec': 12,
  };
  static const _numbers = {
    'one': 1, 'a': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8, 'nine': 9,
    'ten': 10, 'eleven': 11, 'twelve': 12, 'few': 3, 'couple': 2, 'couple of': 2,
  };
  static const _monthNames = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November',
    'December'
  ];

  static const _stop = {
    'how', 'much', 'many', 'did', 'do', 'does', 'i', 'me', 'my', 'mine', 'we', 'our',
    'you', 'your', 'the', 'a', 'an', 'on', 'in', 'at', 'for', 'to', 'from', 'of',
    'and', 'or', 'with', 'what', 'whats', 's', 'which', 'who', 'where', 'when', 'is', 'are',
    'was', 'were', 'be', 'been', 'have', 'has', 'had', 'it', 'its', 'this', 'that', 'these',
    'those', 'there', 'than', 'then', 'so', 'far', 'total', 'totally', 'overall', 'all', 'any', 'some',
    'show', 'list', 'tell', 'give', 'find', 'get', 'see', 'can', 'could', 'would', 'should', 'please',
    'about', 'spend', 'spent', 'spending', 'spends', 'expense', 'expenses', 'expenditure', 'paid', 'pay', 'paying', 'payment',
    'payments', 'cost', 'costs', 'outflow', 'debit', 'debits', 'debited', 'money', 'amount', 'amounts', 'transaction', 'transactions',
    'txn', 'txns', 'income', 'earn', 'earned', 'earnings', 'received', 'receive', 'got', 'credit', 'credits', 'credited',
    'refund', 'refunds', 'inflow', 'deposit', 'deposits', 'today', 'yesterday', 'week', 'weeks', 'month', 'months', 'year',
    'years', 'day', 'days', 'last', 'past', 'previous', 'current', 'since', 'biggest', 'largest', 'highest', 'most',
    'top', 'smallest', 'lowest', 'least', 'cheapest', 'expensive', 'recent', 'latest', 'recently', 'compare', 'compared', 'vs',
    'versus', 'more', 'less', 'over', 'under', 'above', 'below', 'times', 'number', 'count', 'average', 'avg',
    'per', 'per month', 'trend', 'change', 'up', 'down', 'mostly', 'go', 'goes', 'went', 'gone', 'categories',
    'category', 'merchant', 'merchants', 'place', 'places', 'shop', 'shops', 'store', 'stores', 'am', 'im', 'm',
    'doing', 'just', 'only', 'also', 'again', 'still', 'recurring', 'subscription', 'subscriptions', 'monthly', 'every', 'regular',
    'regularly', 'save', 'saving', 'cut', 'reduce', 'budget', 'advice', 'tips', 'tip', 'help', 'way', 'ways',
    'better', 'worse', 'big', 'small', 'value', 'values', 'buy', 'bought', 'purchase', 'purchases', 'purchased', 'items',
    'stuff', 'things', 'thing', 'ytd', 'mtd', 'til', 'till', 'until', 'between', 'during', 'like', 'mean',
    'means', 'out', 'into', 'by', 'not', 'no', 'yes', 'ok', 'okay', 'hey', 'hi', 'hello',
    'thanks', 'thank', 'k', 'l', 'lakh', 'lakhs', 'thousand', 'grand', 'rs', 'inr', 'usd', 'eur',
    'euro', 'euros', 'dollars', 'rupees', 'bucks', 'quarter', 'weekend', 'morning', 'night', 'evening', 'time', 'first',
    'second', 'previously', 'before', 'after', 'ago',
  };

  static ParsedQuery parse(String question, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final text = question.trim();
    final low = ' ${text.toLowerCase().replaceAll(RegExp(r"[’‘]"), "'")} ';
    final q = ParsedQuery(text: text);

    // ---- money in / out ----
    final spent = RegExp(r"\b(spen[dt]|spending|expens\w*|paid|pay(ing|ments?)?|cost|outflow|debit\w*|bought|buy|purchas\w*|splurg\w*|burn\w*|wast\w*|lost)\b")
        .hasMatch(low);
    final received = RegExp(r"\b(income|earn\w*|receiv\w*|got paid|salary|credit(ed|s)?\b(?! card)|refund\w*|cashback|deposit\w*|inflow|made money)\b")
        .hasMatch(low);
    if (spent && !received) q.flow = MoneyFlow.spent;
    if (received && !spent) q.flow = MoneyFlow.received;

    // ---- intent ----
    q.recurring = RegExp(r"\b(recurring|subscriptions?|every month|monthly (payments?|bills?|charges?)|auto ?pay|autodebit|auto debit|standing|emis?|repeat\w*)\b")
        .hasMatch(low);
    q.count = RegExp(r"\b(how many|number of|count|how often|times)\b").hasMatch(low);
    q.compare = RegExp(r"\b(compare\w*|vs\.?|versus|than (last|previous|before)|change\w*|trend\w*|increase\w*|decrease\w*|more than last|less than last|went up|went down|growing|grew)\b")
        .hasMatch(low);
    q.advice = RegExp(r"\b(save|saving|cut|reduce|budget\w*|advice|tips?|should i|overspend\w*|habits?|improve|lower my)\b")
        .hasMatch(low);
    if (RegExp(r"\b(biggest|largest|highest|most expensive|top|maximum|max|costliest|big)\b").hasMatch(low)) {
      q.sort = SortBy.largest;
    } else if (RegExp(r"\b(smallest|lowest|cheapest|least expensive|minimum|min)\b").hasMatch(low)) {
      q.sort = SortBy.smallest;
    }
    final lim = RegExp(r"\b(?:top|last|latest|recent|biggest|largest|first)\s+(\d{1,3})\b").firstMatch(low);
    if (lim != null && !RegExp(r"\b(?:last|past)\s+\d{1,3}\s+(day|week|month|year)").hasMatch(low)) {
      q.limit = int.tryParse(lim.group(1)!);
    }

    // ---- amounts ----
    double? amount(String s, String? unit) {
      var v = double.tryParse(s.replaceAll(',', ''));
      if (v == null) return null;
      final u = (unit ?? '').trim();
      if (u == 'k' || u == 'thousand' || u == 'grand') v *= 1000;
      if (u == 'l' || u == 'lakh' || u == 'lakhs' || u == 'lac') v *= 100000;
      if (u == 'cr' || u == 'crore') v *= 10000000;
      if (u == 'm' || u == 'million') v *= 1000000;
      return v;
    }

    const unit = r"\s*(k|thousand|grand|l|lakhs?|lac|cr|crore|m|million)?\b";
    final over = RegExp(r"(?:over|above|more than|greater than|exceeding|bigger than|at least|>=?)\s*(?:rs\.?|inr|₹|\$|€|£|usd|eur)?\s*(\d[\d,]*(?:\.\d+)?)" + unit)
        .firstMatch(low);
    if (over != null) q.minAmount = amount(over.group(1)!, over.group(2));
    final under = RegExp(r"(?:under|below|less than|smaller than|at most|up to|upto|<=?)\s*(?:rs\.?|inr|₹|\$|€|£|usd|eur)?\s*(\d[\d,]*(?:\.\d+)?)" + unit)
        .firstMatch(low);
    if (under != null) q.maxAmount = amount(under.group(1)!, under.group(2));

    // ---- time ----
    q.range = _range(low, n);

    // ---- topic: categories, merchants, other words ----
    final scan = Knowledge.scan(text);
    q.categories = scan.categories;
    q.merchants = scan.merchants;
    // The word "salary" also says money came in.
    if (q.categories.contains('Salary') && q.flow == MoneyFlow.any) q.flow = MoneyFlow.received;
    final monthWords = _months.keys.toSet();
    q.freeTerms = scan.rest
        .split(' ')
        .where((w) =>
            w.length >= 3 &&
            !_stop.contains(w) &&
            !monthWords.contains(w) &&
            !_numbers.containsKey(w) &&
            !RegExp(r'^\d').hasMatch(w))
        .toSet()
        .toList();
    return q;
  }

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static DateRange? _range(String low, DateTime now) {
    final today = _day(now);
    final tomorrow = today.add(const Duration(days: 1));
    DateTime monday(DateTime d) => _day(d).subtract(Duration(days: d.weekday - DateTime.monday));

    if (RegExp(r"\btoday\b").hasMatch(low)) return DateRange(today, tomorrow, 'today');
    if (RegExp(r"\byesterday\b").hasMatch(low)) {
      return DateRange(today.subtract(const Duration(days: 1)), today, 'yesterday');
    }
    if (RegExp(r"\b(this|current) week\b|\bso far this week\b").hasMatch(low)) {
      return DateRange(monday(now), tomorrow, 'this week');
    }
    if (RegExp(r"\b(last|previous|past) week\b").hasMatch(low)) {
      final m = monday(now);
      return DateRange(m.subtract(const Duration(days: 7)), m, 'last week');
    }
    if (RegExp(r"\b(this|current) month\b|\bso far this month\b|\bmtd\b").hasMatch(low)) {
      return DateRange(DateTime(now.year, now.month, 1), DateTime(now.year, now.month + 1, 1), 'this month');
    }
    if (RegExp(r"\b(last|previous|past) month\b").hasMatch(low)) {
      return DateRange(DateTime(now.year, now.month - 1, 1), DateTime(now.year, now.month, 1), 'last month');
    }
    if (RegExp(r"\b(this|current) year\b|\bytd\b|\bso far this year\b").hasMatch(low)) {
      return DateRange(DateTime(now.year, 1, 1), DateTime(now.year + 1, 1, 1), 'this year (${now.year})');
    }
    if (RegExp(r"\b(last|previous|past) year\b").hasMatch(low)) {
      return DateRange(DateTime(now.year - 1, 1, 1), DateTime(now.year, 1, 1), 'last year (${now.year - 1})');
    }
    // "last 3 months", "past ten days", "last few weeks"
    final rel = RegExp(r"\b(?:last|past|previous)\s+(\d{1,3}|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|few|couple(?: of)?)\s+(day|week|month|year)s?\b")
        .firstMatch(low);
    if (rel != null) {
      final raw = rel.group(1)!;
      final k = int.tryParse(raw) ?? _numbers[raw] ?? 1;
      final unit = rel.group(2)!;
      final start = switch (unit) {
        'day' => tomorrow.subtract(Duration(days: k)),
        'week' => tomorrow.subtract(Duration(days: 7 * k)),
        'month' => DateTime(now.year, now.month - k, now.day + 1),
        _ => DateTime(now.year - k, now.month, now.day + 1),
      };
      return DateRange(start, tomorrow, 'the last $k ${unit}s');
    }
    // "since March", "since 2024"
    final since = RegExp(r"\bsince\s+([a-z]+)(?:\s+(\d{4}))?\b|\bsince\s+(\d{4})\b").firstMatch(low);
    if (since != null) {
      if (since.group(3) != null) {
        final y = int.parse(since.group(3)!);
        return DateRange(DateTime(y, 1, 1), tomorrow, 'since $y');
      }
      final m = _months[since.group(1)!];
      if (m != null) {
        final y = since.group(2) != null ? int.parse(since.group(2)!) : (m <= now.month ? now.year : now.year - 1);
        return DateRange(DateTime(y, m, 1), tomorrow, 'since ${_monthNames[m - 1]} $y');
      }
    }
    // "in March", "March 2025", "for june"
    final mon = RegExp(r"\b(january|february|march|april|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sept|sep|oct|nov|dec)\b(?:,?\s+((?:19|20)\d{2})\b|\s*'(\d{2})\b)?")
            .firstMatch(low) ??
        RegExp(r"\b(?:in|during|for|of)\s+(may)\b(?:,?\s+((?:19|20)\d{2})\b|\s*'(\d{2})\b)?").firstMatch(low);
    if (mon != null) {
      final m = _months[mon.group(1)!]!;
      int y;
      final ys = mon.group(2) ?? mon.group(3);
      if (ys != null) {
        y = int.parse(ys);
        if (y < 100) y += 2000;
      } else {
        y = m <= now.month ? now.year : now.year - 1;
      }
      return DateRange(DateTime(y, m, 1), DateTime(y, m + 1, 1), '${_monthNames[m - 1]} $y');
    }
    // "in 2024"
    final yr = RegExp(r"\b(?:in|during|for|of|year)\s+((?:19|20)\d{2})\b").firstMatch(low);
    if (yr != null) {
      final y = int.parse(yr.group(1)!);
      return DateRange(DateTime(y, 1, 1), DateTime(y + 1, 1, 1), 'the year $y');
    }
    return null;
  }

  /// True for short follow-ups that lean on the previous question.
  static bool isFollowUp(String text) {
    final low = text.trim().toLowerCase();
    if (RegExp(r"^(and|what about|how about|same|also|ok and|okay and|then|now|for|in|on|vs|versus|compared)\b").hasMatch(low)) {
      return true;
    }
    return low.split(RegExp(r'\s+')).length <= 4;
  }
}
