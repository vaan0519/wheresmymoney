import 'dart:convert';

import 'package:get_storage/get_storage.dart';

/// Saves and loads the custom transactions of a chart (keyed by chart name).
class CustomTransactionStorage {
  static final box = GetStorage();

  static List<Map<String, dynamic>> load(String chartName) {
    final stored = box.read(chartName);
    if (stored != null) {
      if (stored is String) {
        try {
          final List<dynamic> list = jsonDecode(stored);
          return list.map((e) => _fix(Map<String, dynamic>.from(e))).toList();
        } catch (_) {
          return [];
        }
      } else if (stored is List) {
        return stored.map((e) => _fix(Map<String, dynamic>.from(e))).toList();
      }
    }
    return [];
  }

  static Map<String, dynamic> _fix(Map<String, dynamic> map) {
    if (map.containsKey('rawDate') && map['rawDate'] is String) {
      map['rawDate'] = DateTime.parse(map['rawDate']);
    }
    return map;
  }

  static Future<void> save(String chartName, List<Map<String, dynamic>> transactions) async {
    final jsonString = jsonEncode(transactions, toEncodable: (object) {
      if (object is DateTime) return object.toIso8601String();
      return object;
    });
    await box.write(chartName, jsonString);
  }
}

/// Saves and loads the user's merchant → category choices.
class CustomMerchantCategoryStorage {
  static final box = GetStorage();

  static Map<String, String> load() {
    final stored = box.read('customMerchantCategories');
    if (stored != null) {
      if (stored is String) {
        try {
          final Map<String, dynamic> map = jsonDecode(stored);
          return map.map((key, value) => MapEntry(key, value.toString()));
        } catch (_) {
          return {};
        }
      } else if (stored is Map) {
        return Map<String, String>.from(stored.map((key, value) => MapEntry(key.toString(), value.toString())));
      }
    }
    return {};
  }

  static Future<void> save(Map<String, String> data) async {
    await box.write('customMerchantCategories', jsonEncode(data));
  }
}

/// Saves and loads the user's own categories.
class CustomCategoryStorage {
  static final box = GetStorage();

  static List<String> load() {
    final stored = box.read('customCategories');
    if (stored != null) {
      if (stored is String) {
        try {
          final List<dynamic> list = jsonDecode(stored);
          return list.map((e) => e.toString()).toList();
        } catch (_) {
          return [];
        }
      } else if (stored is List) {
        return List<String>.from(stored.map((e) => e.toString()));
      }
    }
    return [];
  }

  static Future<void> save(List<String> data) async {
    await box.write('customCategories', jsonEncode(data));
  }
}

/// Merchant → category chosen by AI (kept apart from the user's own choices,
/// which always win, and can be cleared).
class AiMerchantCategoryStorage {
  static final box = GetStorage();

  static Map<String, String> load() {
    final stored = box.read('aiMerchantCategories');
    if (stored is Map) {
      return stored.map((k, v) => MapEntry(k.toString(), v.toString()));
    }
    return {};
  }

  static Future<void> save(Map<String, String> data) => box.write('aiMerchantCategories', data);

  static Future<void> clear() => box.remove('aiMerchantCategories');
}
