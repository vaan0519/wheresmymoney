/// Spending categories and the merchant patterns used to auto-detect them.
/// Shared by the chart (Category column) and Ask AI.
library;

/// Built-in categories, in the order the category picker shows them.
final List<String> allCategories = [
  "N/A",
  "Miscellaneous",
  "Food & Dining",
  "Travel",
  "Bills & Utilities",
  "Shopping & Groceries",
  "Leisure & Entertainment",
  "Medical",
  "Personal Care",
  "Investments",
  "Insurance",
  "Education",
  "Rent",
  "Taxes",
  "Salary",
  "Sales",
  "Coupons",
  "Donations"
];

/// Merchant name patterns per category (the chart's auto-detection).
const Map<String, List<String>> kCategoryPatterns = {
  'Insurance': ['policy'],
  'Education': ['iikigai', 'education'],
  'Investments': ['zerodha', 'icicidirect', 'groww'],
  'Personal Care': ['salon', 'saloon', 'mens', 'womens', 'spa', 'hair', 'body', 'yoga', 'meditation'],
  'Medical': ['apollo', 'ramdev', 'medical', 'pharm', 'hospital', 'clinic', 'columbia phoen', 'care', 'dalvkot'],
  'Food & Dining': ['adyar ananda', 'anand sweets', 'art of delight', 'bake', 'bar', 'beverage', 'bier', 'bistro', 'bundl', 'cafe', 'cake', 'cassoi', 'chaat', 'kapers', 'chaayo', 'chai', 'chocolate', 'chulha', 'coffee', 'cookie', 'coquet', 'corner house', 'corridor seven', 'costa', 'desserts', 'dilli', 'district', 'dining', 'dine', 'dominos', 'eat', 'empire', 'fast food', 'fastfood', 'feast', 'food', 'theobrama', 'halidrams', 'hard rock', 'hoysala village', 'hunger', 'ice cream', 'apsara', 'icecream', 'ideals', 'kaapi', 'katta', 'kfc', 'laddoo', 'liquor', 'mitti', 'momo', 'mooch marod', 'mtr', 'nagarjuna', 'naived', 'paper and pie', 'pitcher', 'popeyes', 'rameshwaram', 'ras kunj', 'restaurant', 'sling', 'smokey', 'smoor', 'sodexo', 'spirit', 'subway', 'sweets', 'swiggy', 'taco bell', 'tea', 'toscano', 'treat', 'truffles', 'udupi', 'wine', 'woodys', 'zomato', 'muffin', 'pastry', 'pizza', 'burger', 'mcdonalds', 'dosa'],
  'Leisure & Entertainment': ['bigtree', 'bookmyshow', 'sonyliv', 'netflix', 'primevideo', 'hotstar'],
  'Shopping & Groceries': ['basket', 'bazar', 'bazaar', 'designs', 'myntra', 'dream baby', 'enterprise', 'fancy', 'flipkart', 'fresh', 'mart', 'garment', 'geddit', 'grofers', 'hamelys', 'licious', 'life style', 'lifestyle', 'loyal world', 'market', 'nexus', 'pantaloons', 'retail', 'westside', 'zepto', 'zudio', 'aditya birla fa', 'blinkit', 'bata', 'amazon'],
  'Bills & Utilities': ['act broadband', 'broadband', 'internet', 'fuel', 'urban company', 'urbanclap', 'billdesktez', 'bpcl', 'google', 'payu', 'rzpx', 'india clearing', 'indiaclearing', 'infibeam', 'amazon pay', 'blue dart', 'bluedart', 'razorpay'],
  'Travel': ['travel', 'airbnb', 'metro', 'bangalore inter', 'tours', 'beach', 'hotel', 'bus', 'magic bus', 'make my trip', 'trip', 'makemytrip', 'mmt', 'ola', 'uber', 'parking zoomcar', 'bmtc', 'resort', 'villa', 'hostel', 'stay', 'booking'],
};

/// The chart's auto-detection: the category whose pattern shares the longest
/// prefix with the merchant name (at least 4 characters). Null if none.
String? autoDetectCategory(String merchant) {
  final m = merchant.toLowerCase();
  String bestCat = '';
  int bestLen = 0;
  kCategoryPatterns.forEach((cat, patterns) {
    for (final pat in patterns) {
      final p = pat.toLowerCase();
      var len = 0;
      while (len < m.length && len < p.length && m[len] == p[len]) {
        len++;
      }
      if (len > bestLen) {
        bestLen = len;
        bestCat = cat;
      }
    }
  });
  return bestLen >= 4 ? bestCat : null;
}
