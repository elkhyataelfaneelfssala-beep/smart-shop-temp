import 'package:shared_preferences/shared_preferences.dart';

/// The selected layout for the store display.
enum StoreDisplayTemplate {
  fullScreen('full_screen'),
  blurredBackground('blurred_background'),
  infoBar('info_bar');

  const StoreDisplayTemplate(this.storageValue);
  final String storageValue;

  static StoreDisplayTemplate fromStorage(String? value) =>
      StoreDisplayTemplate.values.firstWhere(
        (template) => template.storageValue == value,
        orElse: () => StoreDisplayTemplate.fullScreen,
      );
}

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
    this.displayTemplate = StoreDisplayTemplate.fullScreen,
  });

  static const storeNameKey = 'smart_shop_display_store_name_v1';
  static const showStoreNameKey = 'smart_shop_display_show_store_name_v1';
  static const showClockKey = 'smart_shop_display_show_clock_v1';
  static const showPrayerTimesKey = 'smart_shop_display_show_prayer_times_v1';
  static const storeLogoPathKey = 'smart_shop_display_store_logo_path_v1';
  static const showStoreLogoKey = 'smart_shop_display_show_store_logo_v1';
  static const storeTypeKey = 'smart_shop_display_store_type_v1';
  static const displayTemplateKey = 'smart_shop_display_template_v1';

  final String storeName;
  final bool showStoreName;
  final bool showClock;
  final bool showPrayerTimes;
  final String? storeLogoPath;
  final bool showStoreLogo;
  final String storeType;
  final StoreDisplayTemplate displayTemplate;

  StoreDisplaySettings copyWith({
    String? storeName,
    bool? showStoreName,
    bool? showClock,
    bool? showPrayerTimes,
    String? storeLogoPath,
    bool clearStoreLogo = false,
    bool? showStoreLogo,
    String? storeType,
    StoreDisplayTemplate? displayTemplate,
  }) =>
      StoreDisplaySettings(
        storeName: storeName ?? this.storeName,
        showStoreName: showStoreName ?? this.showStoreName,
        showClock: showClock ?? this.showClock,
        showPrayerTimes: showPrayerTimes ?? this.showPrayerTimes,
        storeLogoPath: clearStoreLogo ? null : storeLogoPath ?? this.storeLogoPath,
        showStoreLogo: showStoreLogo ?? this.showStoreLogo,
        storeType: storeType ?? this.storeType,
        displayTemplate: displayTemplate ?? this.displayTemplate,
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
      displayTemplate: StoreDisplayTemplate.fromStorage(
        preferences.getString(displayTemplateKey),
      ),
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
    final displayTemplateSaved = await preferences.setString(
      displayTemplateKey,
      displayTemplate.storageValue,
    );
    return nameSaved &&
        nameVisibilitySaved &&
        clockVisibilitySaved &&
        prayerVisibilitySaved &&
        logoPathSaved &&
        logoVisibilitySaved &&
        storeTypeSaved &&
        displayTemplateSaved;
  }

  static String formatClock(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';
}
