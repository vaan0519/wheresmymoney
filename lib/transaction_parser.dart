import 'package:flutter_sms_inbox/flutter_sms_inbox.dart'; // For fetching SMS (SmsQuery)
import 'package:csv/csv.dart'; // For CSV handling (ListToCsvConverter)

class TransactionParser {
  static final SmsQuery query = SmsQuery();

  // Flags to control which transaction types to include.
  static bool includeAccountTransactions = true;
  static bool includeCardTransactions = true;
  static bool includeWalletTransactions = false;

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

    // 1. Transaction Amount
    RegExp amountRegex = RegExp(
      r'(?<=\b(?:(?:for|of|debited|credited|spent)(?::)?\s*(?:with\s+)?\s*)?(?:INR|Rs\.?)\s*)'
      r'((?:\d{1,3}(?:,\d{2,3})+|\d+)(?:\.\d{1,2})?)\b',
      caseSensitive: false,
    );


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


    // 4. Available Balance
    RegExp balanceRegex = RegExp(
      r'(?:Avl\s*(?:Lmt|Bal(?:ance)?)|Available\s+Bal(?:ance)?)\s*[:\-]?\s*(?:INR|Rs\.?)?\s*'
      r'((?:\d{1,3}(?:,\d{2,3})+|\d+)(?:\.\d{1,2})?)(?=\D|$)',
      caseSensitive: false,
    );


    // 5. Account Number
    RegExp accountRegex = RegExp(
      r'(?:(?:Ac(?:ct|count)?|A\/c(?:ount)?|Acc(?:ount)?|Bank|Card)\s*(?:no\.?|number)?\s*[:\-]?\s*([xX\*]+\d+))',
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
          RegExp(r"\b(paid|charged|booked|purchased|sent|used|debit|deducted)\b",
                  caseSensitive: false)
              .hasMatch(lowerBody) ||
          !RegExp(r"(reversed|reversal)", caseSensitive: false)
              .hasMatch(lowerBody)
        ) {
      transactionType = "Debit";
    } else if (
        lowerBody.contains("credited") ||
            RegExp(r"(credited|received|reversal|reversed|payment)",
                    caseSensitive: false)
                .hasMatch(lowerBody) ||
            RegExp(r"(credit|deposited|added|refund|repayment|money\s+transfer)",
                    caseSensitive: false)
                .hasMatch(lowerBody)

        ) {
      transactionType = "Credit";
    }
    //print("transactionType");
    //print(transactionType);


    // b. Extract transaction amount.
    String? amount =
        amountRegex.firstMatch(body)?.group(1)?.replaceAll(',', '');
    if (body.contains("USD") || body.contains("EUR")) {
      return null; //TBDO Handle other currencies.
    }
    //print("amount");
    //print(amount);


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
    //print("merchant2");
    //print(merchant);


    // e. Extract available balance.
    String? balance =
        balanceRegex.firstMatch(body)?.group(1)?.replaceAll(',', '');
    //print("balance");
    //print(balance);


    // f. Determine account type.
    String? accountType;
    if (body.toLowerCase().contains("card") &&
        !body.toLowerCase().contains("auto debit") &&
        !body.toLowerCase().contains("towards annual maintenance")) {
      accountType = "CARD";
    } else if (body.toLowerCase().contains("wallet")) {
      accountType = "WALLET";
    } else {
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
      "Ref No": reference ?? "N/A",
      "Merchant": merchant ?? sender,
      "Acc Type": accountType,
      "Acc No": accountNumber ?? "N/A",
      "Avl Bal": balance ?? "N/A",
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

    for (var message in messages) {
      //print("Checking SMS: ${message.body}");
      var transaction = await _parseTransaction(message);

      if (transaction != null) {
        //print("Transaction found: $transaction");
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
      transactionTypeList.add(txn["Transaction type"] ?? "");
      transactionAmountList.add(txn["Transaction amount"] ?? "");
      transactionRefNoList.add(txn["Ref No"] ?? "");
      transactionMerchantList.add(txn["Merchant"] ?? "");
      accountTypeList.add(txn["Acc Type"] ?? "");
      accountNumberList.add(txn["Acc No"] ?? "");
      balanceAvailableList.add(txn["Avl Bal"] ?? "");
    }

    return {
      "datetime": datetimeList,
      "Transaction type": transactionTypeList,
      "Transaction amount": transactionAmountList,
      "Ref No": transactionRefNoList,
      "Merchant": transactionMerchantList,
      "Acc Type": accountTypeList,
      "Acc No": accountNumberList,
      "Avl Bal": balanceAvailableList,
    };
  }

  static Future<String> exportToCSV(
      List<Map<String, String>> transactions) async {
    List<List<String>> rows = [
      [
        "datetime",
        "type",
        "amount",
        "Ref No",
        "Merchant",
        "Acc Type",
        "Acc No",
        "Avl Bal",
      ]
    ];

    for (var txn in transactions) {
      rows.add([
        txn["datetime"] ?? "",
        txn["type"] ?? "",
        txn["amount"] ?? "",
        txn["Ref No"] ?? "",
        txn["Merchant"] ?? "",
        txn["Acc Type"] ?? "",
        txn["Acc No"] ?? "",
        txn["Avl Bal"] ?? "",
      ]);
    }

    //print("Exported CSV Transactions:");
    //print(rows);

    return const ListToCsvConverter().convert(rows);
  }
}
