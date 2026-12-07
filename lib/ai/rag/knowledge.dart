import '../../data/categories.dart';

/// What the assistant knows about spending categories: the words people use
/// for them ("food", "eating out", "cab") and the merchants behind them
/// (Zomato, Swiggy, Uber Eats, Rewe, Netflix…). This is the retrieval
/// knowledge base: it links a question about "food" to transactions at
/// "UBER EATS" or "zomato@hdfcbank" even though the word "food" appears nowhere.
class CategoryInfo {
  final String name;

  /// Words in a question that mean this category.
  final List<String> words;

  /// Merchant names (lower case). Also used to classify transactions.
  final List<String> merchants;
  const CategoryInfo(this.name, {required this.words, required this.merchants});
}

class _Alias {
  final List<String> tokens;
  final String compact;
  final String category;
  final String text;
  final bool merchant;
  _Alias(this.text, this.category, {required this.merchant})
      : tokens = Knowledge.tokens(text),
        compact = Knowledge.compact(text);
  int get length => compact.length;
}

class Knowledge {
  static const categories = <CategoryInfo>[
    CategoryInfo('Food & Dining', words: [
      'food', 'foods', 'eat', 'eating', 'ate', 'eaten', 'eat out', 'eating out', 'dining', 'dine', 'dined', 'restaurant',
      'restaurants', 'takeaway', 'takeout', 'take out', 'food delivery', 'lunch', 'lunches', 'dinner', 'dinners',
      'breakfast', 'brunch', 'snack', 'snacks', 'meal', 'meals', 'cafe', 'cafes', 'coffee', 'coffees', 'tea', 'chai',
      'drinks', 'drinking', 'alcohol', 'beer', 'beers', 'wine', 'pub', 'pubs', 'bar', 'bars', 'pizza', 'burger',
      'burgers', 'biryani', 'dessert', 'desserts', 'sweets', 'bakery', 'ordering in', 'zomato', 'swiggy',
    ], merchants: [
      'zomato', 'swiggy', 'uber eats', 'ubereats', 'eatsure', 'faasos', 'box8', 'behrouz', 'ovenstory', 'freshmenu',
      'eatclub', 'rebel foods', 'magicpin', 'dineout', 'eazydiner', 'zomato hyperpure', 'dominos', "domino's",
      'pizza hut', 'mcdonalds', "mcdonald's", 'kfc', 'burger king', 'subway', 'taco bell', 'popeyes', 'wendys', 'starbucks',
      'costa coffee', 'cafe coffee day', 'ccd', 'blue tokai', 'third wave', 'chaayos', 'chai point', 'barista',
      'haldiram', 'haldirams', 'bikanervala', 'wow momo', 'mtr', 'a2b', 'adyar ananda bhavan', 'saravana bhavan',
      'rameshwaram cafe', 'theobroma', 'baskin robbins', 'naturals ice cream', 'krispy kreme', 'dunkin', 'social',
      'barbeque nation', 'mainland china', 'sodexo', 'pluxee', 'deliveroo', 'doordash', 'grubhub', 'postmates',
      'just eat', 'justeat', 'lieferando', 'wolt', 'foodpanda', 'talabat', 'glovo', 'too good to go', 'vapiano',
      'nordsee', 'chipotle', 'five guys', 'pret a manger', 'nandos', 'tim hortons', 'restaurant', 'cafe', 'bistro',
      'bakery', 'brewery', 'pub', 'kitchen', 'dhaba', 'canteen', 'mess', 'sweets', 'eatery', 'pizzeria', 'trattoria',
      'biryani', 'momos', 'juice', 'bakes',
    ]),
    CategoryInfo('Shopping & Groceries', words: [
      'shopping', 'shopped', 'groceries',
      'grocery', 'supermarket', 'vegetables', 'veggies', 'fruits', 'milk', 'clothes', 'clothing', 'apparel', 'shoes',
      'fashion', 'electronics', 'gadgets', 'online shopping', 'quick commerce', 'household', 'essentials',
    ], merchants: [
      'amazon', 'flipkart', 'myntra', 'ajio', 'meesho', 'nykaa', 'tata cliq', 'snapdeal', 'shoppers stop', 'lifestyle',
      'westside', 'pantaloons', 'zudio', 'max fashion', 'reliance trends', 'reliance digital', 'croma', 'vijay sales',
      'decathlon', 'ikea', 'h&m', 'hm', 'zara', 'uniqlo', 'bata', 'nike', 'adidas', 'puma', 'apple store', 'bigbasket',
      'big basket', 'blinkit', 'grofers', 'zepto', 'swiggy instamart', 'instamart', 'jiomart', 'dmart', 'd mart',
      'avenue supermarts', 'more supermarket', 'spencers', 'star bazaar', 'nature basket', 'licious', 'freshtohome',
      'country delight', 'milkbasket', 'dunzo', 'bb daily', 'rewe', 'edeka', 'aldi', 'lidl', 'kaufland', 'penny',
      'netto', 'rossmann', 'dm drogerie', 'dm-drogerie', 'mueller', 'müller', 'saturn', 'mediamarkt', 'media markt',
      'otto', 'zalando', 'about you', 'tk maxx', 'primark', 'action', 'tesco', 'sainsburys', 'asda', 'waitrose',
      'walmart', 'target', 'costco', 'kroger', 'whole foods', 'trader joes', 'carrefour', 'ebay', 'etsy', 'aliexpress',
      'temu', 'shein', 'mart', 'supermarket', 'hypermarket', 'kirana', 'general store', 'provision', 'traders',
    ]),
    CategoryInfo('Travel', words: [
      'travel', 'travelling', 'traveling', 'trip', 'trips', 'holiday', 'holidays', 'vacation', 'cab', 'cabs', 'taxi',
      'taxis', 'ride', 'rides', 'commute', 'commuting', 'flight', 'flights', 'airfare', 'airline', 'train', 'trains',
      'bus', 'buses', 'metro', 'transport', 'transportation', 'hotel', 'hotels', 'parking', 'toll',
      'tolls', 'rickshaw', 'uber', 'ola',
    ], merchants: [
      'uber', 'ola', 'olacabs', 'rapido', 'blusmart', 'meru', 'namma yatri', 'bolt', 'lyft', 'freenow', 'free now',
      'makemytrip', 'make my trip', 'goibibo', 'cleartrip', 'yatra', 'ixigo', 'easemytrip', 'irctc', 'redbus',
      'abhibus', 'indigo', 'interglobe', 'air india', 'vistara', 'spicejet', 'akasa', 'airasia', 'emirates',
      'lufthansa', 'ryanair', 'easyjet', 'eurowings', 'condor', 'deutsche bahn', 'db bahn', 'db vertrieb', 'bvg', 'mvg',
      'hvv', 'flixbus', 'flixtrain', 'airbnb', 'booking.com', 'booking com', 'agoda', 'oyo', 'treebo', 'fabhotels',
      'marriott', 'hilton', 'taj hotels', 'zoomcar', 'revv', 'fastag', 'bmtc', 'best bus', 'metro rail', 'dmrc', 'bmrcl',
      'hotel', 'resort', 'hostel', 'travels', 'tours', 'airport', 'railway', 'parking',
    ]),
    CategoryInfo('Bills & Utilities', words: [
      'bills', 'bill', 'utilities', 'utility', 'electricity', 'power bill', 'water bill', 'gas bill', 'gas', 'internet',
      'broadband', 'wifi', 'wi-fi', 'mobile bill', 'phone bill', 'recharge', 'recharges', 'postpaid', 'prepaid', 'dth',
      'fuel', 'petrol', 'diesel', 'cng', 'maintenance', 'society', 'emi', 'emis', 'loan', 'loans', 'credit card bill',
    ], merchants: [
      'airtel', 'jio', 'reliance jio', 'vodafone', 'vi', 'vodafone idea', 'bsnl', 'act fibernet', 'act broadband',
      'hathway', 'tata play', 'tata sky', 'dish tv', 'sun direct', 'tata power', 'adani electricity', 'bescom',
      'msedcl', 'mahadiscom', 'tneb', 'tangedco', 'bses', 'cesc', 'torrent power', 'mahanagar gas', 'igl',
      'indraprastha gas', 'indane', 'hp gas', 'bharat gas', 'bwssb', 'water board', 'indian oil', 'iocl', 'bpcl',
      'hpcl', 'hp petrol', 'shell', 'aral', 'esso', 'telekom', 'o2', 'vodafone de', '1&1', 'congstar', 'vattenfall',
      'eon', 'e.on', 'stadtwerke', 'gez', 'rundfunk', 'nobroker', 'mygate', 'urban company', 'urbanclap', 'billdesk',
      'paytm bills', 'electricity', 'broadband', 'recharge', 'fuel', 'petroleum', 'filling station',
    ]),
    CategoryInfo('Leisure & Entertainment', words: [
      'entertainment', 'leisure', 'movie', 'movies', 'cinema', 'film', 'films', 'streaming', 'ott', 'concert',
      'concerts', 'event', 'events', 'games', 'gaming', 'music', 'shows', 'party', 'parties', 'netflix',
      'spotify',
    ], merchants: [
      'netflix', 'prime video', 'primevideo', 'amazon prime', 'hotstar', 'disney', 'jiocinema', 'jiohotstar', 'sonyliv',
      'zee5', 'altbalaji', 'mxplayer', 'spotify', 'gaana', 'jiosaavn', 'wynk', 'youtube premium', 'youtube', 'apple music',
      'apple tv', 'audible', 'kindle', 'bookmyshow', 'book my show', 'district', 'paytm insider', 'insider',
      'pvr', 'inox', 'cinepolis', 'carnival cinemas', 'steam', 'playstation', 'xbox', 'nintendo', 'epic games',
      'google play', 'app store', 'dream11', 'mpl', 'bigtree', 'smaaash', 'timezone', 'wonderla', 'imagicaa',
      'eventim', 'ticketmaster', 'dazn', 'sky', 'cinema', 'multiplex', 'theatre',
    ]),
    CategoryInfo('Medical', words: [
      'medical', 'medicine', 'medicines', 'meds', 'doctor', 'doctors', 'hospital', 'hospitals', 'pharmacy', 'chemist',
      'healthcare', 'clinic', 'dental', 'dentist', 'lab test', 'lab tests', 'diagnostics', 'checkup',
    ], merchants: [
      'apollo', 'apollo pharmacy', 'pharmeasy', '1mg', 'tata 1mg', 'netmeds', 'medplus', 'practo', 'wellness forever',
      'frank ross', 'guardian', 'fortis', 'manipal', 'max healthcare', 'narayana', 'aster', 'cloudnine',
      'thyrocare', 'dr lal', 'lal pathlabs', 'metropolis', 'healthians', 'apotheke', 'doctolib', 'pharmacy', 'pharma',
      'chemist', 'hospital', 'clinic', 'diagnostic', 'dental', 'medical', 'medicals',
    ]),
    CategoryInfo('Personal Care', words: [
      'personal care', 'salon', 'salons', 'haircut', 'haircuts', 'hair', 'spa', 'massage', 'grooming', 'beauty',
      'cosmetics', 'skincare', 'gym', 'fitness', 'yoga', 'workout',
    ], merchants: [
      'cult.fit', 'cultfit', 'cult fit', 'gold gym', "gold's gym", 'anytime fitness', 'fitness first', 'mcfit',
      'urban company salon', 'lakme', 'naturals salon', 'jawed habib', 'looks salon', 'enrich', 'bodycraft', 'vlcc',
      'the body shop', 'bath and body works', 'mamaearth', 'salon', 'saloon', 'spa', 'parlour', 'parlor', 'barber',
      'fitness', 'gym', 'yoga',
    ]),
    CategoryInfo('Investments', words: [
      'investment', 'investments', 'invest', 'invested', 'investing', 'stocks', 'stock', 'shares', 'equity',
      'mutual fund', 'mutual funds', 'sip', 'sips', 'crypto', 'bitcoin', 'gold', 'fd', 'fixed deposit', 'rd', 'ppf',
      'nps',     ], merchants: [
      'zerodha', 'groww', 'upstox', 'angel one', 'angel broking', 'icicidirect', 'icici direct', 'hdfc securities',
      'kotak securities', '5paisa', 'dhan', 'paytm money', 'kuvera', 'coin by zerodha', 'smallcase', 'indmoney',
      'et money', 'scripbox', 'wazirx', 'coindcx', 'coinswitch', 'bse', 'nse', 'nsdl', 'cdsl', 'mutual fund', 'amc',
      'trade republic', 'scalable capital', 'comdirect', 'consorsbank', 'flatex', 'robinhood', 'vanguard', 'fidelity',
      'etoro', 'binance', 'coinbase',
    ]),
    CategoryInfo('Insurance', words: ['insurance', 'premium', 'premiums', 'policy', 'policies', 'term plan'], merchants: [
      'lic', 'life insurance', 'hdfc life', 'icici prudential', 'icici lombard', 'sbi life', 'max life', 'tata aia',
      'bajaj allianz', 'star health', 'niva bupa', 'care health', 'acko', 'digit insurance', 'go digit', 'policybazaar',
      'allianz', 'axa', 'tk techniker', 'aok', 'barmer', 'huk', 'insurance', 'assurance',
    ]),
    CategoryInfo('Education', words: [
      'education', 'school', 'school fees', 'college fees', 'college', 'university', 'tuition', 'course', 'courses', 'classes', 'books',
      'learning', 'exam', 'exams',
    ], merchants: [
      'byjus', "byju's", 'unacademy', 'vedantu', 'upgrad', 'simplilearn', 'coursera', 'udemy', 'edx', 'skillshare',
      'duolingo', 'physics wallah', 'whitehat', 'school', 'college', 'university', 'academy', 'institute', 'tuition',
      'iikigai', 'education',
    ]),
    CategoryInfo('Rent', words: ['rent', 'rents', 'house rent', 'landlord', 'housing', 'lease', 'pg', 'accommodation'],
        merchants: ['rent', 'landlord', 'nobroker rent', 'housing.com', 'nestaway', 'stanza living', 'zolo', 'miete']),
    CategoryInfo('Taxes', words: ['tax', 'taxes', 'income tax', 'gst', 'tds', 'advance tax'],
        merchants: ['income tax', 'incometax', 'cbdt', 'gst', 'tin nsdl', 'finanzamt', 'irs', 'hmrc', 'tax']),
    CategoryInfo('Salary', words: ['salary', 'salaries', 'paycheck', 'payroll', 'wages', 'pay day', 'payday', 'stipend'],
        merchants: ['salary', 'payroll', 'sal cr', 'gehalt', 'lohn']),
    CategoryInfo('Donations', words: ['donation', 'donations', 'donate', 'donated', 'charity', 'temple', 'church'],
        merchants: ['donation', 'charity', 'foundation', 'trust', 'temple', 'giveindia', 'ketto', 'milaap', 'unicef']),
  ];

  static List<_Alias>? _merchantIndex;
  static List<_Alias>? _wordIndex;
  static final Map<String, String?> _classified = {};

  static List<_Alias> get _merchants {
    final cached = _merchantIndex;
    if (cached != null) return cached;
    final out = <_Alias>[];
    for (final c in categories) {
      for (final m in c.merchants) {
        out.add(_Alias(m, c.name, merchant: true));
      }
    }
    // The chart's own patterns too, so both agree as much as possible.
    kCategoryPatterns.forEach((cat, pats) {
      for (final p in pats) {
        if (p.length >= 5) out.add(_Alias(p, cat, merchant: true));
      }
    });
    out.sort((a, b) => b.length.compareTo(a.length));
    return _merchantIndex = out;
  }

  static List<_Alias> get _words {
    final cached = _wordIndex;
    if (cached != null) return cached;
    final out = <_Alias>[
      for (final c in categories)
        for (final w in c.words) _Alias(w, c.name, merchant: false),
    ]..sort((a, b) => b.length.compareTo(a.length));
    return _wordIndex = out;
  }

  /// Lower-case words of [s] (letters/digits only).
  static List<String> tokens(String s) =>
      s.toLowerCase().split(RegExp(r"[^a-z0-9&À-ɏ]+")).where((t) => t.isNotEmpty).toList();

  static String compact(String s) => s.toLowerCase().replaceAll(RegExp(r"[^a-z0-9&À-ɏ]+"), '');

  static bool _containsSeq(List<String> hay, List<String> needle) {
    if (needle.isEmpty || needle.length > hay.length) return false;
    for (var i = 0; i + needle.length <= hay.length; i++) {
      var ok = true;
      for (var j = 0; j < needle.length; j++) {
        if (hay[i + j] != needle[j]) {
          ok = false;
          break;
        }
      }
      if (ok) return true;
    }
    return false;
  }

  /// True when the merchant text names [alias]: as whole words, or (for
  /// longer names) glued together, e.g. "UBEREATS" or "zomato@hdfcbank".
  static bool merchantMatches(List<String> mTokens, String mCompact, String alias) {
    final at = tokens(alias);
    if (_containsSeq(mTokens, at)) return true;
    final ac = compact(alias);
    if (ac.length >= 6 && mCompact.contains(ac)) return true;
    // "zomato@hdfc" → tokens zomato, hdfc; also catch prefixes like "swiggyinstamart".
    if (ac.length >= 5) {
      for (final t in mTokens) {
        if (t.length > ac.length && t.startsWith(ac)) return true;
      }
    }
    return false;
  }

  /// The category of a merchant name from the knowledge base (longest name wins,
  /// so "Uber Eats" is food while "Uber" is travel). Null when unknown.
  static String? classify(String merchant) {
    final key = merchant.trim().toLowerCase();
    if (key.isEmpty || key == 'n/a') return null;
    if (_classified.containsKey(key)) return _classified[key];
    final mt = tokens(key);
    final mc = compact(key);
    String? out;
    for (final a in _merchants) {
      if (merchantMatches(mt, mc, a.text)) {
        out = a.category;
        break;
      }
    }
    if (_classified.length > 20000) _classified.clear();
    _classified[key] = out;
    return out;
  }

  /// The category a known merchant name belongs to.
  static String? categoryOfAlias(String alias) {
    for (final a in _merchants) {
      if (a.text == alias) return a.category;
    }
    return null;
  }

  /// Finds category words and merchant names in a question. Longest phrases
  /// are matched first and removed, so "uber eats" isn't also read as "uber".
  static ({Set<String> categories, List<String> merchants, String rest}) scan(String question) {
    var toks = tokens(question);
    final cats = <String>{};
    final merchants = <String>[];

    bool take(_Alias a) {
      final n = a.tokens;
      if (n.isEmpty || n.length > toks.length) return false;
      for (var i = 0; i + n.length <= toks.length; i++) {
        var ok = true;
        for (var j = 0; j < n.length; j++) {
          if (toks[i + j] != n[j]) {
            ok = false;
            break;
          }
        }
        if (ok) {
          toks = [...toks.sublist(0, i), ...toks.sublist(i + n.length)];
          return true;
        }
      }
      return false;
    }

    // Specific merchants first (the user named a company), but skip generic
    // place words like "restaurant" or "hotel": those are categories.
    for (final a in _merchants) {
      if (a.length < 3) continue;
      if (_generic.contains(a.text)) continue;
      if (take(a)) merchants.add(a.text);
    }
    for (final a in _words) {
      if (take(a)) cats.add(a.category);
    }
    return (categories: cats, merchants: merchants, rest: toks.join(' '));
  }

  static const _generic = {
    'restaurant', 'cafe', 'bistro', 'bakery', 'brewery', 'pub', 'kitchen', 'dhaba', 'canteen', 'mess', 'sweets',
    'eatery', 'pizzeria', 'trattoria', 'biryani', 'momos', 'juice', 'bakes', 'mart', 'supermarket', 'hypermarket',
    'kirana', 'general store', 'provision', 'traders', 'hotel', 'resort', 'hostel', 'travels', 'tours', 'airport',
    'railway', 'parking', 'electricity', 'broadband', 'recharge', 'fuel', 'petroleum', 'filling station', 'cinema',
    'multiplex', 'theatre', 'pharmacy', 'pharma', 'chemist', 'hospital', 'clinic', 'diagnostic', 'dental', 'medical',
    'medicals', 'salon', 'saloon', 'spa', 'parlour', 'parlor', 'barber', 'fitness', 'gym', 'yoga', 'mutual fund',
    'amc', 'insurance', 'assurance', 'school', 'college', 'university', 'academy', 'institute', 'tuition', 'education',
    'rent', 'landlord', 'tax', 'salary', 'payroll', 'donation', 'charity', 'foundation', 'trust', 'temple', 'social',
    'district', 'insider', 'sky', 'action', 'target', 'shell', 'bse', 'nse', 'otto', 'penny', 'netto', 'apple store',
    'youtube', 'sal cr', 'gehalt', 'lohn', 'miete', 'irs', 'gst',
  };
}
