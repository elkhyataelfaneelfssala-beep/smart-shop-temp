import 'package:shared_preferences/shared_preferences.dart';
import 'legacy_display_preferences_migration.dart';

/// Returns the device aspect ratio for the configured display direction.
double displaySurfaceAspectRatio(
  double screenWidth,
  double screenHeight,
  String? displayDirection,
) {
  final longerSide = screenWidth > screenHeight ? screenWidth : screenHeight;
  final shorterSide = screenWidth > screenHeight ? screenHeight : screenWidth;
  return displayDirection == 'vertical'
      ? shorterSide / longerSide
      : longerSide / shorterSide;
}

enum ProductInfoBackground {
  none('none'),
  translucent('translucent'),
  red('red'),
  yellow('yellow'),
  green('green'),
  black('black'),
  white('white');

  const ProductInfoBackground(this.storageValue);
  final String storageValue;

  static ProductInfoBackground fromStorage(String? value) =>
      ProductInfoBackground.values.firstWhere(
        (item) => item.storageValue == value,
        orElse: () => ProductInfoBackground.translucent,
      );
}

enum ProductInfoPosition {
  togetherTop('together_top'),
  togetherBottom('together_bottom'),
  nameTopPriceBottom('name_top_price_bottom'),
  priceTopNameBottom('price_top_name_bottom');

  const ProductInfoPosition(this.storageValue);
  final String storageValue;

  static ProductInfoPosition fromStorage(String? value) =>
      ProductInfoPosition.values.firstWhere(
        (item) => item.storageValue == value,
        orElse: () => ProductInfoPosition.togetherBottom,
      );
}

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


enum ProductInfoBarShape {
  rounded('rounded'), softCorners('soft_corners'), square('square'),
  fullWidth('full_width'), discountStar('discount_star');
  const ProductInfoBarShape(this.storageValue);
  final String storageValue;
  static ProductInfoBarShape fromStorage(String? value) =>
      ProductInfoBarShape.values.firstWhere((item) => item.storageValue == value,
        orElse: () => ProductInfoBarShape.rounded);
}

/// Independent, locally persisted settings for one product-information bar.
class ProductInfoBarSettings {
  const ProductInfoBarSettings({
    this.background = ProductInfoBackground.translucent,
    this.shape = ProductInfoBarShape.rounded, this.visible = true,
    this.opacity = 0.65, this.textColor = 'auto', this.showBorder = false,
    this.borderColor = 'white', this.shadowEnabled = true, this.bold = false,
    this.positionX = 0.5, this.positionY = 0.5, this.scale = 1.0,
  });
  final ProductInfoBackground background;
  final ProductInfoBarShape shape;
  final bool visible;
  final double opacity;
  final String textColor;
  final bool showBorder;
  final String borderColor;
  final bool shadowEnabled;
  final bool bold;
  /// Normalized center coordinates, independent of display pixel dimensions.
  final double positionX;
  final double positionY;
  final double scale;

  ProductInfoBarSettings copyWith({
    ProductInfoBackground? background, ProductInfoBarShape? shape,
    bool? visible, double? opacity, String? textColor, bool? showBorder,
    String? borderColor, bool? shadowEnabled, bool? bold,
    double? positionX, double? positionY, double? scale,
  }) => ProductInfoBarSettings(
    background: background ?? this.background, shape: shape ?? this.shape,
    visible: visible ?? this.visible,
    opacity: opacity == null ? this.opacity : opacity.clamp(0.2, 1.0).toDouble(),
    textColor: textColor ?? this.textColor, showBorder: showBorder ?? this.showBorder,
    borderColor: borderColor ?? this.borderColor,
    shadowEnabled: shadowEnabled ?? this.shadowEnabled, bold: bold ?? this.bold,
    positionX: positionX == null ? this.positionX : positionX.clamp(0.0, 1.0).toDouble(),
    positionY: positionY == null ? this.positionY : positionY.clamp(0.0, 1.0).toDouble(),
    scale: scale == null ? this.scale : scale.clamp(0.7, 1.6).toDouble(),
  );

  Map<String, Object?> toJson() => {
    'background': background.storageValue,
    'shape': shape.storageValue,
    'visible': visible,
    'opacity': opacity,
    'textColor': textColor,
    'showBorder': showBorder,
    'borderColor': borderColor,
    'shadowEnabled': shadowEnabled,
    'bold': bold,
    'positionX': positionX,
    'positionY': positionY,
    'scale': scale,
  };

  factory ProductInfoBarSettings.fromJson(Map<String, dynamic> json) {
    final background = json['background'];
    final shape = json['shape'];
    final opacity = json['opacity'];
    final positionX = json['positionX'];
    final positionY = json['positionY'];
    final scale = json['scale'];

    return ProductInfoBarSettings(
      background: ProductInfoBackground.fromStorage(
        background is String ? background : null,
      ),
      shape: ProductInfoBarShape.fromStorage(
        shape is String ? shape : null,
      ),
      visible: json['visible'] is bool ? json['visible'] as bool : true,
      opacity: opacity is num
          ? opacity.toDouble().clamp(0.2, 1.0).toDouble()
          : 0.65,
      textColor: json['textColor'] is String
          ? json['textColor'] as String
          : 'auto',
      showBorder: json['showBorder'] is bool
          ? json['showBorder'] as bool
          : false,
      borderColor: json['borderColor'] is String
          ? json['borderColor'] as String
          : 'white',
      shadowEnabled: json['shadowEnabled'] is bool
          ? json['shadowEnabled'] as bool
          : true,
      bold: json['bold'] is bool ? json['bold'] as bool : false,
      positionX: positionX is num
          ? positionX.toDouble().clamp(0.0, 1.0).toDouble()
          : 0.5,
      positionY: positionY is num
          ? positionY.toDouble().clamp(0.0, 1.0).toDouble()
          : 0.5,
      scale: scale is num
          ? scale.toDouble().clamp(0.7, 1.6).toDouble()
          : 1.0,
    );
  }

  static ProductInfoBarSettings load(SharedPreferences p, String prefix, {
    required ProductInfoBackground defaultBackground,
    required double defaultX, required double defaultY,
  }) => ProductInfoBarSettings(
    background: ProductInfoBackground.fromStorage(LegacyDisplayPreferencesMigration.readString(p, '${prefix}_background') ?? defaultBackground.storageValue),
    shape: ProductInfoBarShape.fromStorage(LegacyDisplayPreferencesMigration.readString(p, '${prefix}_shape')),
    visible: LegacyDisplayPreferencesMigration.readBool(p, '${prefix}_visible', fallback: true),
    opacity: (LegacyDisplayPreferencesMigration.readDouble(p, '${prefix}_opacity') ?? 0.65).clamp(0.2, 1.0).toDouble(),
    textColor: LegacyDisplayPreferencesMigration.readString(p, '${prefix}_text_color') ?? 'auto',
    showBorder: LegacyDisplayPreferencesMigration.readBool(p, '${prefix}_show_border', fallback: false),
    borderColor: LegacyDisplayPreferencesMigration.readString(p, '${prefix}_border_color') ?? 'white',
    shadowEnabled: LegacyDisplayPreferencesMigration.readBool(p, '${prefix}_shadow', fallback: true),
    bold: LegacyDisplayPreferencesMigration.readBool(p, '${prefix}_bold', fallback: false),
    positionX: (LegacyDisplayPreferencesMigration.readDouble(p, '${prefix}_position_x') ?? defaultX).clamp(0.0, 1.0).toDouble(),
    positionY: (LegacyDisplayPreferencesMigration.readDouble(p, '${prefix}_position_y') ?? defaultY).clamp(0.0, 1.0).toDouble(),
    scale: (LegacyDisplayPreferencesMigration.readDouble(p, '${prefix}_scale') ?? 1.0).clamp(0.7, 1.6).toDouble(),
  );

  Future<bool> save(SharedPreferences p, String prefix) async {
    final results = await Future.wait([
      p.setString('${prefix}_background', background.storageValue),
      p.setString('${prefix}_shape', shape.storageValue),
      p.setBool('${prefix}_visible', visible),
      p.setDouble('${prefix}_opacity', opacity.clamp(0.2, 1.0).toDouble()),
      p.setString('${prefix}_text_color', textColor),
      p.setBool('${prefix}_show_border', showBorder),
      p.setString('${prefix}_border_color', borderColor),
      p.setBool('${prefix}_shadow', shadowEnabled),
      p.setBool('${prefix}_bold', bold),
      p.setDouble('${prefix}_position_x', positionX.clamp(0.0, 1.0).toDouble()),
      p.setDouble('${prefix}_position_y', positionY.clamp(0.0, 1.0).toDouble()),
      p.setDouble('${prefix}_scale', scale.clamp(0.7, 1.6).toDouble()),
    ]);
    return results.every((v) => v);
  }
}


/// Optional per-image overrides. Null values inherit the store-wide setting.
class ProductImageDisplaySettings {
  const ProductImageDisplaySettings({
    this.nameBar,
    this.priceBar,
    this.template,
  });

  final ProductInfoBarSettings? nameBar;
  final ProductInfoBarSettings? priceBar;
  final StoreDisplayTemplate? template;

  Map<String, Object?> toJson() => {
    'nameBar': nameBar?.toJson(),
    'priceBar': priceBar?.toJson(),
    'template': template?.storageValue,
  };

  factory ProductImageDisplaySettings.fromJson(Map<String, dynamic> json) {
    final rawNameBar = json['nameBar'];
    final rawPriceBar = json['priceBar'];
    final rawTemplate = json['template'];
    final knownTemplates = StoreDisplayTemplate.values.where(
      (value) => value.storageValue == rawTemplate,
    );

    return ProductImageDisplaySettings(
      nameBar: rawNameBar is Map
          ? ProductInfoBarSettings.fromJson(
              Map<String, dynamic>.from(rawNameBar),
            )
          : null,
      priceBar: rawPriceBar is Map
          ? ProductInfoBarSettings.fromJson(
              Map<String, dynamic>.from(rawPriceBar),
            )
          : null,
      template: knownTemplates.isEmpty ? null : knownTemplates.first,
    );
  }
}

enum StoreTopBarStyle {
  glass('glass'),
  metallicGold('metallic_gold'),
  metallicSilver('metallic_silver'),
  metallicBlack('metallic_black'),
  storeTheme('store_theme');

  const StoreTopBarStyle(this.storageValue);
  final String storageValue;

  static StoreTopBarStyle fromStorage(String? value) =>
      StoreTopBarStyle.values.firstWhere(
        (style) => style.storageValue == value,
        orElse: () => StoreTopBarStyle.glass,
      );
}

/// Local-only store overlay preferences shared by the dashboard and playback.
class StoreDisplaySettings {
  const StoreDisplaySettings({
    this.storeName = '',
    this.showStoreName = true,
    this.showClock = true,
    this.showPrayerTimes = false,
    this.showWeather = true,
    this.showGregorianDate = true,
    this.showHijriDate = true,
    this.topBarStyle = StoreTopBarStyle.glass,
    this.storeLogoPath,
    this.showStoreLogo = true,
    this.storeType,
    this.displayTemplate = StoreDisplayTemplate.fullScreen,
    this.displayTemplateManuallySelected = false,
    this.productInfoBackground = ProductInfoBackground.translucent,
    this.productInfoPosition = ProductInfoPosition.togetherBottom,
    this.productNameBar = const ProductInfoBarSettings(background: ProductInfoBackground.translucent, positionX: 0.5, positionY: 0.88),
    this.productPriceBar = const ProductInfoBarSettings(background: ProductInfoBackground.red, positionX: 0.12, positionY: 0.24),
    this.itemDurationSeconds = 10,
    this.displayDirection = 'horizontal',
    this.transitionEffect = 'fade',
  });

  static const storeNameKey = 'smart_shop_display_store_name_v1';
  static const showStoreNameKey = 'smart_shop_display_show_store_name_v1';
  static const showClockKey = 'smart_shop_display_show_clock_v1';
  static const showPrayerTimesKey = 'smart_shop_display_show_prayer_times_v1';
  static const showWeatherKey = 'smart_shop_display_show_weather_v1';
  static const showGregorianDateKey = 'smart_shop_display_show_gregorian_date_v1';
  static const showHijriDateKey = 'smart_shop_display_show_hijri_date_v1';
  static const topBarStyleKey = 'smart_shop_display_top_bar_style_v1';
  static const storeLogoPathKey = 'smart_shop_display_store_logo_path_v1';
  static const showStoreLogoKey = 'smart_shop_display_show_store_logo_v1';
  static const storeTypeKey = 'smart_shop_display_store_type_v1';
  static const storeTypeSelectionCompletedKey = 'smart_shop_display_store_type_selection_completed_v1';
  static const displayTemplateKey = 'smart_shop_display_template_v1';
  static const displayTemplateManualSelectionKey =
      'smart_shop_display_template_manual_selection_v1';
  static const productInfoBackgroundKey =
      'smart_shop_display_product_info_background_v1';
  static const productInfoPositionKey =
      'smart_shop_display_product_info_position_v1';
  static const productNameBarPrefix = 'smart_shop_display_product_name_bar_v1';
  static const productPriceBarPrefix = 'smart_shop_display_product_price_bar_v1';
  static const itemDurationKey = 'smart_shop_display_item_duration_seconds_v1';
  static const displayDirectionKey = 'smart_shop_display_direction_v1';
  static const transitionEffectKey = 'smart_shop_display_transition_effect_v1';

  final String storeName;
  final bool showStoreName;
  final bool showClock;
  final bool showPrayerTimes;
  final bool showWeather;
  final bool showGregorianDate;
  final bool showHijriDate;
  final StoreTopBarStyle topBarStyle;
  final String? storeLogoPath;
  final bool showStoreLogo;
  final String? storeType;
  final StoreDisplayTemplate displayTemplate;
  final bool displayTemplateManuallySelected;
  final ProductInfoBackground productInfoBackground;
  final ProductInfoPosition productInfoPosition;
  final ProductInfoBarSettings productNameBar;
  final ProductInfoBarSettings productPriceBar;
  final int itemDurationSeconds;
  final String displayDirection;
  final String transitionEffect;

  StoreDisplaySettings copyWith({
    String? storeName,
    bool? showStoreName,
    bool? showClock,
    bool? showPrayerTimes,
    bool? showWeather,
    bool? showGregorianDate,
    bool? showHijriDate,
    StoreTopBarStyle? topBarStyle,
    String? storeLogoPath,
    bool clearStoreLogo = false,
    bool? showStoreLogo,
    String? storeType,
    bool clearStoreType = false,
    StoreDisplayTemplate? displayTemplate,
    bool? displayTemplateManuallySelected,
    ProductInfoBackground? productInfoBackground,
    ProductInfoPosition? productInfoPosition,
    ProductInfoBarSettings? productNameBar,
    ProductInfoBarSettings? productPriceBar,
    int? itemDurationSeconds,
    String? displayDirection,
    String? transitionEffect,
  }) =>
      StoreDisplaySettings(
        storeName: storeName ?? this.storeName,
        showStoreName: showStoreName ?? this.showStoreName,
        showClock: showClock ?? this.showClock,
        showPrayerTimes: showPrayerTimes ?? this.showPrayerTimes,
        showWeather: showWeather ?? this.showWeather,
        showGregorianDate: showGregorianDate ?? this.showGregorianDate,
        showHijriDate: showHijriDate ?? this.showHijriDate,
        topBarStyle: topBarStyle ?? this.topBarStyle,
        storeLogoPath: clearStoreLogo ? null : storeLogoPath ?? this.storeLogoPath,
        showStoreLogo: showStoreLogo ?? this.showStoreLogo,
        storeType: clearStoreType ? null : storeType ?? this.storeType,
        displayTemplate: displayTemplate ?? this.displayTemplate,
        displayTemplateManuallySelected:
            displayTemplateManuallySelected ?? this.displayTemplateManuallySelected,
        productInfoBackground:
            productInfoBackground ?? this.productInfoBackground,
        productInfoPosition: productInfoPosition ?? this.productInfoPosition,
        productNameBar: productNameBar ?? this.productNameBar,
        productPriceBar: productPriceBar ?? this.productPriceBar,
        itemDurationSeconds: itemDurationSeconds ?? this.itemDurationSeconds,
        displayDirection: displayDirection ?? this.displayDirection,
        transitionEffect: transitionEffect ?? this.transitionEffect,
      );

  static Future<StoreDisplaySettings> load(
    SharedPreferences preferences,
  ) async {
    await LegacyDisplayPreferencesMigration.migrate(preferences);
    return StoreDisplaySettings(
      storeName: LegacyDisplayPreferencesMigration.readString(preferences, storeNameKey) ?? '',
      showStoreName: LegacyDisplayPreferencesMigration.readBool(preferences, showStoreNameKey, fallback: true),
      showClock: LegacyDisplayPreferencesMigration.readBool(preferences, showClockKey, fallback: true),
      showPrayerTimes: LegacyDisplayPreferencesMigration.readBool(preferences, showPrayerTimesKey, fallback: false),
      showWeather: LegacyDisplayPreferencesMigration.readBool(preferences, showWeatherKey, fallback: true),
      showGregorianDate: LegacyDisplayPreferencesMigration.readBool(preferences, showGregorianDateKey, fallback: true),
      showHijriDate: LegacyDisplayPreferencesMigration.readBool(preferences, showHijriDateKey, fallback: true),
      topBarStyle: StoreTopBarStyle.fromStorage(LegacyDisplayPreferencesMigration.readString(preferences, topBarStyleKey)),
      storeLogoPath: LegacyDisplayPreferencesMigration.readString(preferences, storeLogoPathKey),
      showStoreLogo: LegacyDisplayPreferencesMigration.readBool(preferences, showStoreLogoKey, fallback: true),
      storeType: _normalizeStoreType(LegacyDisplayPreferencesMigration.readString(preferences, storeTypeKey)),
      displayTemplate: StoreDisplayTemplate.fromStorage(LegacyDisplayPreferencesMigration.readString(preferences, displayTemplateKey)),
      displayTemplateManuallySelected:
          LegacyDisplayPreferencesMigration.readBool(preferences, displayTemplateManualSelectionKey, fallback: false),
      productInfoBackground: ProductInfoBackground.fromStorage(
        LegacyDisplayPreferencesMigration.readString(preferences, productInfoBackgroundKey),
      ),
      productInfoPosition: ProductInfoPosition.fromStorage(
        LegacyDisplayPreferencesMigration.readString(preferences, productInfoPositionKey),
      ),
      productNameBar: ProductInfoBarSettings.load(preferences, productNameBarPrefix, defaultBackground: ProductInfoBackground.translucent, defaultX: 0.5, defaultY: 0.88),
      productPriceBar: ProductInfoBarSettings.load(preferences, productPriceBarPrefix, defaultBackground: ProductInfoBackground.red, defaultX: 0.12, defaultY: 0.24),
      itemDurationSeconds: (LegacyDisplayPreferencesMigration.readInt(preferences, itemDurationKey) ?? 10).clamp(3, 60),
      displayDirection: LegacyDisplayPreferencesMigration.readString(preferences, displayDirectionKey) == 'vertical' ? 'vertical' : 'horizontal',
      transitionEffect: switch (LegacyDisplayPreferencesMigration.readString(preferences, transitionEffectKey)) { 'slide' => 'slide', 'scale' => 'scale', _ => 'fade' },
    );
  }

  static String? _normalizeStoreType(String? value) {
    if (value == null) return null;
    return switch (value) {
      'clothing' => 'mens_clothing',
      'barber_beauty' || 'barber' || 'salon' => 'barber_men',
      'furniture_decor' => 'furniture',
      'beauty' => 'beauty_salon',
      'produce' => 'produce',
      'meat' => 'butcher',
      'bakery' => 'bakery',
      'cafe' => 'cafe',
      'restaurant' => 'restaurant',
      'shoes' => 'shoes_bags',
      'pharmacy' => 'pharmacy',
      'books' => 'books_stationery',
      'auto' => 'car_rental',
      _ => value,
    };
  }

  Future<bool> save(SharedPreferences preferences) async {
    final nameSaved = await preferences.setString(storeNameKey, storeName);
    final nameVisibilitySaved =
        await preferences.setBool(showStoreNameKey, showStoreName);
    final clockVisibilitySaved =
        await preferences.setBool(showClockKey, showClock);
    final prayerVisibilitySaved =
        await preferences.setBool(showPrayerTimesKey, showPrayerTimes);
    final weatherVisibilitySaved =
        await preferences.setBool(showWeatherKey, showWeather);
    final gregorianDateVisibilitySaved =
        await preferences.setBool(showGregorianDateKey, showGregorianDate);
    final hijriDateVisibilitySaved =
        await preferences.setBool(showHijriDateKey, showHijriDate);
    final topBarStyleSaved =
        await preferences.setString(topBarStyleKey, topBarStyle.storageValue);
    final logoPath = storeLogoPath;
    final logoPathSaved = logoPath == null
        ? await preferences.remove(storeLogoPathKey)
        : await preferences.setString(storeLogoPathKey, logoPath);
    final logoVisibilitySaved =
        await preferences.setBool(showStoreLogoKey, showStoreLogo);
    final selectedStoreType = storeType;
    final storeTypeSaved = selectedStoreType == null
        ? await preferences.remove(storeTypeKey)
        : await preferences.setString(storeTypeKey, selectedStoreType);
    final storeTypeCompletionSaved = storeType == null
        ? await preferences.setBool(storeTypeSelectionCompletedKey, false)
        : await preferences.setBool(storeTypeSelectionCompletedKey, true);
    final displayTemplateSaved = await preferences.setString(displayTemplateKey, displayTemplate.storageValue);
    final displayTemplateManualSelectionSaved = await preferences.setBool(
      displayTemplateManualSelectionKey,
      displayTemplateManuallySelected,
    );
    final productInfoBackgroundSaved = await preferences.setString(
      productInfoBackgroundKey,
      productInfoBackground.storageValue,
    );
    final productInfoPositionSaved = await preferences.setString(
      productInfoPositionKey,
      productInfoPosition.storageValue,
    );
    final productNameBarSaved = await productNameBar.save(preferences, productNameBarPrefix);
    final productPriceBarSaved = await productPriceBar.save(preferences, productPriceBarPrefix);
    final itemDurationSaved = await preferences.setInt(itemDurationKey, itemDurationSeconds.clamp(3, 60));
    final directionSaved = await preferences.setString(displayDirectionKey, displayDirection == 'vertical' ? 'vertical' : 'horizontal');
    final transitionSaved = await preferences.setString(transitionEffectKey, ['fade', 'slide', 'scale'].contains(transitionEffect) ? transitionEffect : 'fade');
    return nameSaved &&
        nameVisibilitySaved &&
        clockVisibilitySaved &&
        prayerVisibilitySaved &&
        weatherVisibilitySaved &&
        gregorianDateVisibilitySaved &&
        hijriDateVisibilitySaved &&
        topBarStyleSaved &&
        logoPathSaved &&
        logoVisibilitySaved &&
        storeTypeSaved &&
        storeTypeCompletionSaved &&
        displayTemplateSaved &&
        displayTemplateManualSelectionSaved &&
        productInfoBackgroundSaved &&
        productInfoPositionSaved &&
        productNameBarSaved &&
        productPriceBarSaved && itemDurationSaved && directionSaved && transitionSaved;
  }

  /// Returns the approved automatic display template for a canonical store type.
  static StoreDisplayTemplate? templateForStoreType(String? storeType) =>
      switch (storeType) {
        'grocery' || 'butcher' || 'produce' || 'fishmonger' || 'bakery' ||
        'spices_natural' || 'pharmacy' || 'electrical_plumbing' ||
        'phone_repair' || 'travel_tourism' || 'car_rental' ||
        'real_estate' || 'other' => StoreDisplayTemplate.infoBar,
        'cafe' || 'restaurant' || 'juice_shop' || 'barber_men' ||
        'beauty_salon' || 'tailoring' => StoreDisplayTemplate.fullScreen,
        'mens_clothing' || 'womens_clothing' || 'kids_clothing' ||
        'shoes_bags' || 'perfumes' || 'jewelry_watches' || 'optical' ||
        'phones_electronics' || 'furniture' || 'decor' || 'home_goods' ||
        'books_stationery' || 'toys' || 'sports' =>
          StoreDisplayTemplate.blurredBackground,
        _ => null,
      };

  /// Applies the type default only until the owner explicitly chooses a template.
  static Future<bool> applyTemplateForStoreType(
    SharedPreferences preferences,
    String storeType,
  ) async {
    await LegacyDisplayPreferencesMigration.migrate(preferences);
    if (LegacyDisplayPreferencesMigration.readBool(preferences, displayTemplateManualSelectionKey, fallback: false)) {
      return true;
    }
    final template = templateForStoreType(storeType);
    if (template == null) return true;
    return preferences.setString(displayTemplateKey, template.storageValue);
  }

  static String formatClock(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';
}


/// A single approved store activity type and its localized display key.
class StoreTypeDefinition {
  const StoreTypeDefinition({
    required this.value,
    required this.translationKey,
  });

  final String value;
  final String translationKey;
}

/// The canonical 33 store types, grouped into the four approved categories.
class StoreTypeCatalog {
  const StoreTypeCatalog._();

  static const Map<String, List<StoreTypeDefinition>> categories = {
    'storeCategoryFood': [
      StoreTypeDefinition(value: 'grocery', translationKey: 'storeTypeGroceryNew'),
      StoreTypeDefinition(value: 'butcher', translationKey: 'storeTypeButcher'),
      StoreTypeDefinition(value: 'produce', translationKey: 'storeTypeProduceNew'),
      StoreTypeDefinition(value: 'fishmonger', translationKey: 'storeTypeFishmonger'),
      StoreTypeDefinition(value: 'bakery', translationKey: 'storeTypeBakeryNew'),
      StoreTypeDefinition(value: 'cafe', translationKey: 'storeTypeCafeNew'),
      StoreTypeDefinition(value: 'restaurant', translationKey: 'storeTypeRestaurantNew'),
      StoreTypeDefinition(value: 'juice_shop', translationKey: 'storeTypeJuiceShop'),
      StoreTypeDefinition(value: 'spices_natural', translationKey: 'storeTypeSpicesNatural'),
    ],
    'storeCategoryClothing': [
      StoreTypeDefinition(value: 'mens_clothing', translationKey: 'storeTypeMensClothing'),
      StoreTypeDefinition(value: 'womens_clothing', translationKey: 'storeTypeWomensClothing'),
      StoreTypeDefinition(value: 'kids_clothing', translationKey: 'storeTypeKidsClothing'),
      StoreTypeDefinition(value: 'shoes_bags', translationKey: 'storeTypeShoesBags'),
      StoreTypeDefinition(value: 'perfumes', translationKey: 'storeTypePerfumes'),
      StoreTypeDefinition(value: 'jewelry_watches', translationKey: 'storeTypeJewelryWatches'),
      StoreTypeDefinition(value: 'optical', translationKey: 'storeTypeOptical'),
      StoreTypeDefinition(value: 'barber_men', translationKey: 'storeTypeBarberMen'),
      StoreTypeDefinition(value: 'beauty_salon', translationKey: 'storeTypeBeautySalonWomen'),
      StoreTypeDefinition(value: 'tailoring', translationKey: 'storeTypeTailoring'),
    ],
    'storeCategoryHomeTech': [
      StoreTypeDefinition(value: 'phones_electronics', translationKey: 'storeTypePhonesElectronics'),
      StoreTypeDefinition(value: 'phone_repair', translationKey: 'storeTypePhoneRepair'),
      StoreTypeDefinition(value: 'furniture', translationKey: 'storeTypeFurniture'),
      StoreTypeDefinition(value: 'decor', translationKey: 'storeTypeDecor'),
      StoreTypeDefinition(value: 'home_goods', translationKey: 'storeTypeHomeGoods'),
      StoreTypeDefinition(value: 'electrical_plumbing', translationKey: 'storeTypeElectricalPlumbing'),
      StoreTypeDefinition(value: 'books_stationery', translationKey: 'storeTypeBooksStationery'),
      StoreTypeDefinition(value: 'toys', translationKey: 'storeTypeToys'),
    ],
    'storeCategoryOther': [
      StoreTypeDefinition(value: 'sports', translationKey: 'storeTypeSports'),
      StoreTypeDefinition(value: 'pharmacy', translationKey: 'storeTypePharmacy'),
      StoreTypeDefinition(value: 'travel_tourism', translationKey: 'storeTypeTravelTourism'),
      StoreTypeDefinition(value: 'car_rental', translationKey: 'storeTypeCarRental'),
      StoreTypeDefinition(value: 'real_estate', translationKey: 'storeTypeRealEstate'),
      StoreTypeDefinition(value: 'other', translationKey: 'storeTypeOther'),
    ],
  };

  static List<StoreTypeDefinition> get all =>
      categories.values.expand((types) => types).toList(growable: false);
}
