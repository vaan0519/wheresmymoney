import 'package:flutter/material.dart';
import 'package:flutter_sms_inbox/flutter_sms_inbox.dart'; // For fetching SMS (SmsQuery)
import 'package:csv/csv.dart'; // For CSV handling (ListToCsvConverter)
import 'package:get_storage/get_storage.dart'; // For persisting/fetching setCurrency
import 'currency_helper.dart'; // For allCurrencies list and Currency class

final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
GlobalKey<ScaffoldMessengerState>();

class TransactionParser {
  static final SmsQuery query = SmsQuery();

  // Flags to control which transaction types to include.
  static bool includeAccountTransactions = true;
  static bool includeCardTransactions = true;
  static bool includeWalletTransactions = false;

  // ---------------------------------------------------------------------------
  // Amounts in any currency (all countries): "Rs. 1,23,456.00", "INR 500",
  // "€12,50", "12,50 EUR", "USD 20.00", "1.234,56 €", "£9.99" ...
  // ---------------------------------------------------------------------------

  /// A number in English/Indian (1,234.56 / 1,23,456.78) or European (1.234,56 / 12,50) style.
  static const String _num =
      r'(\d{1,3}(?:\.\d{3})+,\d{1,2}(?![\d,.])|\d{1,3}(?:\.\d{3})+(?![\d,.])|\d+,\d{1,2}(?![\d,.])|(?:\d{1,3}(?:,\d{2,3})+|\d+)(?:\.\d{1,2})?)';

  static Map<String, List<String>>? _tokens; // lower-case token → currency codes
  static String? _curPattern;

  static void _buildTokens() {
    if (_tokens != null) return;
    final t = <String, List<String>>{};
    void add(String token, String code) {
      final k = token.toLowerCase();
      if (k.length < 2 && !RegExp(r'[^a-z]').hasMatch(k)) return; // skip single letters like "R"
      (t[k] ??= []).add(code);
    }
    for (final c in allCurrencies) {
      add(c.code, c.code);
      for (final s in c.symbols) {
        add(s, c.code);
      }
    }
    add('rs.', 'INR');
    add('inr.', 'INR');
    add('us\$', 'USD');
    add('euro', 'EUR');
    add('euros', 'EUR');
    final keys = t.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
    _tokens = t;
    _curPattern = keys.map((k) => RegExp.escape(k)).join('|');
  }

  /// Which currency a matched symbol/code means. Ambiguous symbols ($, Rs, kr, £, ¥…)
  /// mean the app's currency when it uses that symbol, else the most common one.
  static String _codeFor(String token, String appCode) {
    _buildTokens();
    final codes = _tokens![token.toLowerCase()] ?? _tokens![token.toLowerCase().replaceAll('.', '')] ?? const <String>[];
    if (codes.isEmpty) return appCode;
    if (codes.contains(appCode)) return appCode;
    return codes.first;
  }

  static double? parseAmount(String raw) {
    var s = raw.trim();
    if (RegExp(r'^\d{1,3}(?:\.\d{3})+,\d{1,2}$').hasMatch(s) || RegExp(r'^\d+,\d{1,2}$').hasMatch(s)) {
      s = s.replaceAll('.', '').replaceAll(',', '.');
    } else if (RegExp(r'^\d{1,3}(?:\.\d{3})+$').hasMatch(s)) {
      s = s.replaceAll('.', '');
    } else {
      s = s.replaceAll(',', '');
    }
    return double.tryParse(s);
  }

  static final _balanceWords = RegExp(
      r'(avl|avbl|available|bal\b|bal\.|balance|limit|lmt|saldo|kontostand|outstanding|total due|min(?:imum)? due|due amount)',
      caseSensitive: false);

  /// Finds the transaction amount and its currency. Balances and limits are skipped.
  static ({String amount, String currency})? findAmount(String body, String appCode) {
    _buildTokens();
    final cur = '(?<![A-Za-z])(${_curPattern!})(?![A-Za-z])';
    final candidates = <({int start, String token, String number, bool anchored})>[];
    final anchoredRe = RegExp(
        r'\b(?:for|of|debited|credited|spent|paid|payment|purchase|charged|amount|amt|withdrawn|sent|received|transferred|betrag|über|ueber|von|de|por)\b\s*:?\s*(?:with\s+)?' +
            cur + r'\s?' + _num,
        caseSensitive: false);
    for (final m in anchoredRe.allMatches(body)) {
      candidates.add((start: m.start, token: m.group(1)!, number: m.group(2)!, anchored: true));
    }
    for (final m in RegExp(cur + r'\s?' + _num, caseSensitive: false).allMatches(body)) {
      candidates.add((start: m.start, token: m.group(1)!, number: m.group(2)!, anchored: false));
    }
    for (final m in RegExp(_num + r'\s?' + cur, caseSensitive: false).allMatches(body)) {
      candidates.add((start: m.start, token: m.group(2)!, number: m.group(1)!, anchored: false));
    }
    if (candidates.isEmpty) return null;
    bool isBalance(int start) {
      final from = start - 28 < 0 ? 0 : start - 28;
      return _balanceWords.hasMatch(body.substring(from, start));
    }

    final ok = candidates.where((c) => !isBalance(c.start)).toList()
      ..sort((a, b) {
        if (a.anchored != b.anchored) return a.anchored ? -1 : 1;
        return a.start.compareTo(b.start);
      });
    if (ok.isEmpty) return null;
    final best = ok.first;
    final v = parseAmount(best.number);
    if (v == null || v <= 0) return null;
    return (amount: v.toStringAsFixed(2), currency: _codeFor(best.token, appCode));
  }

  /// Available balance (any currency), e.g. "Avl Bal: INR 12,345.00".
  static String? findBalance(String body) {
    _buildTokens();
    final m = RegExp(
      r'(?:Avl\s*(?:Lmt|Bal(?:ance)?)|Avbl\s*Bal|Available\s+(?:Bal(?:ance)?|Limit)|Kontostand|Saldo)\s*(?:is)?\s*[:\-]?\s*'
              r'(?:(?<![A-Za-z])(?:' +
          _curPattern! +
          r')(?![A-Za-z]))?\s*' +
          _num,
      caseSensitive: false,
    ).firstMatch(body);
    final v = m == null ? null : parseAmount(m.group(1)!);
    return v?.toStringAsFixed(2);
  }

  /// Parse individual SMS and check if its a transaction. Extract txn info like type (debit/credit), amount, merchant etc.
  static Future<Map<String, String>?> _parseTransaction(
      SmsMessage message) async {
    String body = message.body ?? "";
    String sender = message.address ?? "Unknown";

    //print("Parsing SMS from: $sender\nBody: $body");

    // Filter out known bank transactions
    final List<String> acceptKeywords = [
      "debit",
      "credit",
      "bank",
      "a/c",
      "acc",
      "card",
      // other countries / languages
      "purchase",
      "payment",
      "spent",
      "paid",
      "transaction",
      "withdraw",
      "transfer",
      "konto",
      "karte",
      "zahlung",
      "lastschrift",
      "gutschrift",
      "abbuchung",
      "überweisung",
      "umsatz",
      "compra",
      "pago",
      "cargo",
      "achat",
      "paiement",
      "débit",
      "crédit",
    ];

    // Filter out known non-bank transactions (e.g. recharge SMS)
    final List<String> ignoreKeywords = [
      "recharge",
      "otp",
      "zipcash",
      "statement",
      "flipkart order",
      "gift card",
      "declined",
      "juspay",
      "car insurance",
      "zepto order",
      "will be debited",
      "revoked",
      "icici bank fastag",
      "godrej helpline",
      "olamoney postpaid bill",
      "swiggy order",
      "swiggy customer",
      "bill number",

      "thanks for fuelling",
      "we have initiated a refund of rs",
      "loan amount of rs",
      "team act",
      "team urbancompany",
      "team cars24",
      "team myntra",
      "team mmt",
      "team payu",
      "team act",
      "olamoney postpaid",
      "act fibernet bill",
      "act fibernet a/c",
      "mmt train booking",
      "pass code",
      "plus membership",
      "ignore if paid",
      "20 % off with icici credit card",
      "cars24 appointment",
      "loan amount of rs",
      "visit b.paytm.me",
      "nseil",
      "itdcpc",
      "standing instructions",
      "your sip purchase of rs",
      "your redemption transaction",
      "pre-approved loan of rs",
      "flipkart refund",
      "kenneth cole duffle bag",
      "can be approved",
      "for visiting social",
      "successfully processed your refund",
      "pre approved limit",
      "equity a/c",
      "-zomato",
      "-licious",
      "urbancompany!",
      "schedule a callback",
      "we confirm receipt of your request for new purchase of rs",
      "we're unable to reach you & confirm txn of inr",
      "cdsl: debit in a/c",
      "congrats! you can increase the limit on",
      "how did you like your payment experience?",
      "easebuzz",

      "dmat",
      "demat",
      "update: available bal in",
      "alert: your rbl credit card reward",
      "dear client code",
      "dear annuitant",
      "dear customer, a itr registered on your pan",
      "dear customer, maturity claim under policy no",
      "you have received reward",
      "failed! transaction amount",
      "has requested rs",
      "received a upi-mandate request",
      "airtel xstream",
      "idfc first bank fastag",
      "delight points",
      "toll paid from",
      "toll debited from",
      "shop for rs",
      "pharmeasy order",
      "claim approved",
      "future pay free cash",
      "thank you for hiring/renewing locker",
      "weekly update: available balance in a/c",
      "using paytm.",
      "redeem your points",
      "your unsuccessful atm transaction is reversed",
      "bank deposit acc",
    ];

    // Reject sms if it doesn't contain any acceptKeywords, or it does but also contains a ignoreKeyword.
    if (!acceptKeywords
            .any((keyword) => body.toLowerCase().contains(keyword)) ||
        ignoreKeywords.any((keyword) => body.toLowerCase().contains(keyword))) {
      return null;
    }

    // 1. Transaction Amount (any currency; the app currency decides ambiguous symbols like \$ or Rs)
    final storage = GetStorage();
    final String appCode = storage.read('selectedCurrency') ?? 'USD';

    // 2. Transaction Reference Number
    RegExp refRegex = RegExp(
      r'(?:(?:ref(?:erence)?(?:[\s.:\-]*no\.?)?|ref\.?|RRN|transaction\s+id|txn\s+id|IMPS|UPI|NEFT|RTGS)[\s:\-\.]*)'
      r'((?:upi|imps|neft|rtgs)?[:\-]?[A-Z0-9]{8,})',
      caseSensitive: false,
    );


    // 3. Transaction Merchant (or Second Party)
    RegExp merchantRegex = RegExp(
      r'(?:;\s*|from\s+|to\s+|by\s+|towards\s+|with\s+|&\s+|at\s+)' // accepted prefixes
      r'((?!(?:icici|hdfc|sbi|axis|pnb|kotak|bank|account|acct|a\/c|xx\d{2,}|customer|dear)\b)' // negative lookahead
      r'[A-Za-z0-9@&*.\- ]{3,50})' // merchant name
      r'(?=\s+(credited|debited|reversed|spent|on|for|via|through|through:)?\b)', // lookahead to confirm it's followed by a verb
      caseSensitive: false,
    );


    // 5. Account Number
    RegExp accountRegex = RegExp(
      r'(?:(?:Ac(?:ct|count)?|A\/c(?:ount)?|Acc(?:ount)?|Bank|Card|Karte|Konto|Tarjeta|Carte)\s*(?:no\.?|number|ending(?:\s+in)?)?\s*[:\-]?\s*([xX\*]+\d+|\d{4}(?!\d)))',
      caseSensitive: false,
    );


    // a. Determine Transaction Type.
    String? transactionType;
    final lowerBody = body.toLowerCase();
    if (
          lowerBody.contains("debited for") ||
          lowerBody.contains("debited") ||
          lowerBody.contains("spent using") ||
          RegExp(r"\b(debited|spent)\b", caseSensitive: false)
              .hasMatch(lowerBody) ||
          RegExp(r"\b(paid|charged|booked|purchased|purchase|sent|used|debit|deducted|withdrawn|withdrawal|abbuchung|lastschrift|belastet|zahlung|compra|pago|cargo|achat|paiement|débit)\b",
                  caseSensitive: false)
              .hasMatch(lowerBody)
        ) {

      if (!RegExp(r"(reversed|reversal)", caseSensitive: false).hasMatch(lowerBody)) {
        transactionType = "Debit";
      } else {
        transactionType = "Credit";
      }

    } else if (
        lowerBody.contains("credited") ||
            RegExp(r"(credited|received|reversal|reversed|payment)",
                    caseSensitive: false)
                .hasMatch(lowerBody) ||
            RegExp(r"(credit|deposited|added|refund|repayment|money\s+transfer|gutschrift|gutgeschrieben|eingang|abono|ingreso|versement|crédit)",
                    caseSensitive: false)
                .hasMatch(lowerBody)

        ) {
      transactionType = "Credit";
    }
    //print("transactionType");
    //print(transactionType);


    // b. Extract transaction amount and its currency.
    final found = findAmount(body, appCode);
    String? amount = found?.amount;
    final String currency = found?.currency ?? appCode;

    // c. Extract reference number.
    String? reference = refRegex.firstMatch(body)?.group(1);
    //print("reference");
    //print(reference);


    // d. Extract merchant or second party.
    String? merchant =
        merchantRegex.firstMatch(body)?.group(1)!.replaceAll(" credited.", "");

    //print("merchant1");
    //print(merchant);
    // If merchant computes to null or empty, and reference exists, use reference.
    if ((merchant == null || merchant.trim().isEmpty) && reference != null) {
      merchant = reference;
    }

    if (merchant != null) {
      List<String> merchantSplit = merchant!.split(" towards ");
      merchant = merchantSplit.length > 1 ? merchantSplit[1] : merchantSplit[0];

      List<String> merchantSplit1 = merchant!.split(" from ");
      merchant = merchantSplit1.length > 1 ? merchantSplit1[1] : merchantSplit1[0];
    }


    //print("merchant2");
    //print(merchant);


    // e. Extract available balance.
    String? balance = findBalance(body);

    // f. Determine account type.
    String? accountType;
    if (body.toLowerCase().contains("card") &&
        !body.toLowerCase().contains("auto debit") &&
        !body.toLowerCase().contains("towards annual maintenance")) {
      accountType = "CARD";
    } /*TBDO: Remove. This is causing Amazon pay wallet recharge to not show up.
    else if (body.toLowerCase().contains("wallet")) {
      accountType = "WALLET";
    }*/ else {
      accountType = "ACCOUNT";
    }


    // g. Extract account number.
    String? accountNumber = accountRegex.firstMatch(body)?.group(1);


    // Skip transactions based on flags.
    if (accountType == "WALLET" && !includeWalletTransactions) {
      return null;
    }
    if (accountType == "CARD" && !includeCardTransactions) {
      return null;
    }
    if (accountType == "ACCOUNT" && !includeAccountTransactions) {
      return null;
    }

    final Map<String, String> transaction = {
      "datetime": message.date.toString(),
      "type": transactionType ?? "N/A",
      "amount": amount ?? "N/A",
      "Merchant": merchant ?? sender,
      "Ref No": reference ?? "N/A",
      "Acc Type": accountType,
      "Acc No": accountNumber ?? "N/A",
      "Avl Bal": balance ?? "N/A",
      "Currency": currency,
      "_sms": body,
    };

    if (transactionType != null && amount != null) {
      return transaction;
    }
    return null;
  }


  /// Fetch a list of transactions (as maps) by parsing SMS.
  static Future<List<Map<String, String>>> fetchTransactions() async {

    List<SmsMessage> messages = await query.querySms();
    //print("Total SMS fetched: ${messages.length}");

    List<Map<String, String>> transactions = [];

    if (messages.isEmpty) {
      return transactions;
    }

    for (var message in messages) {
      //print("Checking SMS: ${message.body}");
      var transaction = await _parseTransaction(message);

      if (transaction != null) {
        transactions.add(transaction);

        //TBDO PRINT: if (!message.body.toString().toLowerCase().contains("debited for rs")) {
        //  count++;
        //}
      }
    }
    //print("count: " + count.toString());

    if (transactions.isEmpty) {
      //print("No transactions matched the regex patterns.");
    }


    //TBDO PRINT:
    /* print("Printing unique merchants");
    Set<String> uniqueMerchants = {};
    for (var tx in transactions) {
      if (tx.containsKey('Merchant')) {
        uniqueMerchants.add(tx['Merchant']!);
      }
    }
    List<String> merchantList = uniqueMerchants.toList();
    for (var v in merchantList) {
      print(v);
    }*/

    return transactions;
  }

  /// Similar to above function but returns a map of lists containing data for individual columns.
  static Future<Map<String, List<String>>> fetchTransactionLists() async {
    List<Map<String, String>> transactions = await fetchTransactions();

    // Initialize lists for each field.
    List<String> datetimeList = [];
    List<String> transactionTypeList = [];
    List<String> transactionAmountList = [];
    List<String> transactionRefNoList = [];
    List<String> transactionMerchantList = [];
    List<String> accountTypeList = [];
    List<String> accountNumberList = [];
    List<String> balanceAvailableList = [];

    // Populate each list from the transaction maps.
    for (var txn in transactions) {
      datetimeList.add(txn["datetime"] ?? "");
      transactionMerchantList.add(txn["Merchant"] ?? "");
      transactionTypeList.add(txn["Transaction type"] ?? "");
      transactionAmountList.add(txn["Transaction amount"] ?? "");
      transactionRefNoList.add(txn["Ref No"] ?? "");
      accountTypeList.add(txn["Acc Type"] ?? "");
      accountNumberList.add(txn["Acc No"] ?? "");
      balanceAvailableList.add(txn["Avl Bal"] ?? "");
    }

    return {
      "datetime": datetimeList,
      "Merchant": transactionMerchantList,
      "Transaction type": transactionTypeList,
      "Transaction amount": transactionAmountList,
      "Ref No": transactionRefNoList,
      "Acc Type": accountTypeList,
      "Acc No": accountNumberList,
      "Avl Bal": balanceAvailableList,
    };
  }

  static Future<String> exportToCSV(
      List<Map<String, String>> transactions) async {
    final withOriginal = transactions.any((t) => t.containsKey("Original Amount"));
    List<List<String>> rows = [
      [
        "datetime",
        "type",
        "amount",
        "Merchant",
        "Ref No",
        "Acc Type",
        "Acc No",
        "Avl Bal",
        "Currency",
        if (withOriginal) "Original Amount",
      ]
    ];

    for (var txn in transactions) {
      rows.add([
        txn["datetime"] ?? "",
        txn["type"] ?? "",
        txn["amount"] ?? "",
        txn["Merchant"] ?? "",
        txn["Ref No"] ?? "",
        txn["Acc Type"] ?? "",
        txn["Acc No"] ?? "",
        txn["Avl Bal"] ?? "",
        txn["Currency"] ?? "",
        if (withOriginal) txn["Original Amount"] ?? "",
      ]);
    }

    //print("Exported CSV Transactions:");
    //print(rows);

    return const ListToCsvConverter().convert(rows);
  }
}
