import 'package:shared_preferences/shared_preferences.dart';

/// Local-only store overlay preferences shared by the dashboard and playback.
class StoreDisplaySettings {
  const StoreDisplaySettings({
    this.storeName = '',
    this.showStoreName = true,
    this.showClock = true,
    this.showPrayerTimes = false,
    this.storeLogoPath,
    this.showStoreLogo = true,
    this.storeType = 'other',
  });

  static const storeNameKey = 'smart_shop_display_store_name_v1';
  static const showStoreNameKey = 'smart_shop_display_show_store_name_v1';
  static const showClockKey = 'smart_shop_display_show_clock_v1';
  static const showPrayerTimesKey = 'smart_shop_display_show_prayer_times_v1';
  static const storeLogoPathKey = 'smart_shop_display_store_logo_path_v1';
  static const showStoreLogoKey = 'smart_shop_display_show_store_logo_v1';
  static const storeTypeKey = 'smart_shop_display_store_type_v1';

  final String storeName;
  final bool showStoreName;
  final bool showClock;
  final bool showPrayerTimes;
  final String? storeLogoPath;
  final bool showStoreLogo;
  final String storeType;

  StoreDisplaySettings copyWith({
    String? storeName,
    bool? showStoreName,
    bool? showClock,
    bool? showPrayerTimes,
    String? storeLogoPath,
    bool clearStoreLogo = false,
    bool? showStoreLogo,
    String? storeType,
  }) =>
      StoreDisplaySettings(
        storeName: storeName ?? this.storeName,
        showStoreName: showStoreName ?? this.showStoreName,
        showClock: showClock ?? this.showClock,
        showPrayerTimes: showPrayerTimes ?? this.showPrayerTimes,
        storeLogoPath: clearStoreLogo ? null : storeLogoPath ?? this.storeLogoPath,
        showStoreLogo: showStoreLogo ?? this.showStoreLogo,
        storeType: storeType ?? this.storeType,
      );

  static Future<StoreDisplaySettings> load(
    SharedPreferences preferences,
  ) async {
    return StoreDisplaySettings(
      storeName: preferences.getString(storeNameKey) ?? '',
      showStoreName: preferences.getBool(showStoreNameKey) ?? true,
      showClock: preferences.getBool(showClockKey) ?? true,
      showPrayerTimes: preferences.getBool(showPrayerTimesKey) ?? false,
      storeLogoPath: preferences.getString(storeLogoPathKey),
      showStoreLogo: preferences.getBool(showStoreLogoKey) ?? true,
      storeType: preferences.getString(storeTypeKey) ?? 'other',
    );
  }

  Future<bool> save(SharedPreferences preferences) async {
    final nameSaved = await preferences.setString(storeNameKey, storeName);
    final nameVisibilitySaved =
        await preferences.setBool(showStoreNameKey, showStoreName);
    final clockVisibilitySaved =
        await preferences.setBool(showClockKey, showClock);
    final prayerVisibilitySaved =
        await preferences.setBool(showPrayerTimesKey, showPrayerTimes);
    final logoPathSaved = storeLogoPath == null
        ? await preferences.remove(storeLogoPathKey)
        : await preferences.setString(storeLogoPathKey, storeLogoPath!);
    final logoVisibilitySaved =
        await preferences.setBool(showStoreLogoKey, showStoreLogo);
    final storeTypeSaved = await preferences.setString(storeTypeKey, storeType);
    return nameSaved &&
        nameVisibilitySaved &&
        clockVisibilitySaved &&
        prayerVisibilitySaved &&
        logoPathSaved &&
        logoVisibilitySaved &&
        storeTypeSaved;
  }

  static String formatClock(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';
}
