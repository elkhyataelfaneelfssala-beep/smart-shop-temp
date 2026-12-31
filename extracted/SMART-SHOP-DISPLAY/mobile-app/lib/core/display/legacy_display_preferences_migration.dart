import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Non-destructive, versioned normalization of legacy display preferences.
class LegacyDisplayPreferencesMigration {
  const LegacyDisplayPreferencesMigration._();
  static const int currentVersion = 1;
  static const String versionKey = 'smart_shop_display_preferences_schema_version';
  static const String backupPrefix = 'smart_shop_display_legacy_backup_v0_';
  static const List<String> booleanKeys = <String>[
    'smart_shop_display_show_store_name_v1',
    'smart_shop_display_show_clock_v1',
    'smart_shop_display_show_prayer_times_v1',
    'smart_shop_display_show_weather_v1',
    'smart_shop_display_show_gregorian_date_v1',
    'smart_shop_display_show_hijri_date_v1',
    'smart_shop_display_show_store_logo_v1',
    'smart_shop_display_weather_enabled_v1',
    'smart_shop_display_store_type_selection_completed_v1',
    'smart_shop_display_template_manual_selection_v1',
    'smart_shop_display_product_name_bar_v1_visible',
    'smart_shop_display_product_name_bar_v1_show_border',
    'smart_shop_display_product_name_bar_v1_shadow',
    'smart_shop_display_product_name_bar_v1_bold',
    'smart_shop_display_product_price_bar_v1_visible',
    'smart_shop_display_product_price_bar_v1_show_border',
    'smart_shop_display_product_price_bar_v1_shadow',
    'smart_shop_display_product_price_bar_v1_bold',
  ];

  static bool boolValue(Object? value, {required bool fallback}) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      switch (value.trim().toLowerCase()) {
        case 'true':
        case '1':
        case 'yes':
          return true;
        case 'false':
        case '0':
        case 'no':
          return false;
      }
    }
    return fallback;
  }

  static bool readBool(SharedPreferences p, String key, {required bool fallback}) =>
      boolValue(p.get(key), fallback: fallback);

  static double? readDouble(SharedPreferences p, String key) {
    final value = p.get(key);
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }

  static int? readInt(SharedPreferences p, String key) {
    final value = p.get(key);
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static String? readString(SharedPreferences p, String key) {
    final value = p.get(key);
    if (value is String) return value;
    if (value is num || value is bool) return value.toString();
    return null;
  }

  static List<String> readStringList(SharedPreferences p, String key) {
    final value = p.get(key);
    if (value is List) return value.whereType<String>().toList(growable: false);
    return const <String>[];
  }

  static Future<void> migrate(SharedPreferences p) async {
    final version = readInt(p, versionKey) ?? 0;
    if (version >= currentVersion) return;
    for (final key in booleanKeys) {
      final value = p.get(key);
      if (value == null || value is bool) continue;
      final backupKey = '$backupPrefix$key';
      if (p.get(backupKey) == null) {
        await p.setString(backupKey, jsonEncode(value));
      }
      await p.setBool(key, boolValue(value, fallback: false));
    }
    await p.setInt(versionKey, currentVersion);
  }
}
