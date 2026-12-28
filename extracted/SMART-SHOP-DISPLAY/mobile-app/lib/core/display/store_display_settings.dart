import 'package:shared_preferences/shared_preferences.dart';

/// Local-only store overlay preferences shared by the dashboard and playback.
class StoreDisplaySettings {
  const StoreDisplaySettings({
    this.storeName = '',
    this.showStoreName = true,
    this.showClock = true,
  });

  static const storeNameKey = 'smart_shop_display_store_name_v1';
  static const showStoreNameKey = 'smart_shop_display_show_store_name_v1';
  static const showClockKey = 'smart_shop_display_show_clock_v1';

  final String storeName;
  final bool showStoreName;
  final bool showClock;

  StoreDisplaySettings copyWith({
    String? storeName,
    bool? showStoreName,
    bool? showClock,
  }) =>
      StoreDisplaySettings(
        storeName: storeName ?? this.storeName,
        showStoreName: showStoreName ?? this.showStoreName,
        showClock: showClock ?? this.showClock,
      );

  static Future<StoreDisplaySettings> load(
    SharedPreferences preferences,
  ) async {
    return StoreDisplaySettings(
      storeName: preferences.getString(storeNameKey) ?? '',
      showStoreName: preferences.getBool(showStoreNameKey) ?? true,
      showClock: preferences.getBool(showClockKey) ?? true,
    );
  }

  Future<bool> save(SharedPreferences preferences) async {
    final nameSaved = await preferences.setString(storeNameKey, storeName);
    final nameVisibilitySaved =
        await preferences.setBool(showStoreNameKey, showStoreName);
    final clockVisibilitySaved =
        await preferences.setBool(showClockKey, showClock);
    return nameSaved && nameVisibilitySaved && clockVisibilitySaved;
  }

  static String formatClock(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';
}
