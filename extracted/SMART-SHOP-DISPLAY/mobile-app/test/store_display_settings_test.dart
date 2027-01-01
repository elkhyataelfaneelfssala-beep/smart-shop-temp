import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/core/display/active_playlist_playback_loader.dart';
import '../lib/core/display/playback_plan.dart';
import '../lib/core/display/playback_screen.dart';
import '../lib/core/display/store_display_settings.dart';
import '../lib/core/display/legacy_display_preferences_migration.dart';
import '../lib/core/localization/app_translations.dart';
import '../lib/main.dart';

Widget _dashboard() => MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: AppTranslations.supportedLocales,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: DashboardScreen(
        loadPlayback: (_) async => ActivePlaylistPlaybackResult(
          status: ActivePlaylistPlaybackStatus.noActivePlaylist,
          items: [],
        ),
      ),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('defaults to full screen and persists/restores selected display template', () async {
    final preferences = await SharedPreferences.getInstance();

    expect(
      (await StoreDisplaySettings.load(preferences)).displayTemplate,
      StoreDisplayTemplate.fullScreen,
    );

    const defaults = StoreDisplaySettings();
    final selected = defaults.copyWith(
      displayTemplate: StoreDisplayTemplate.blurredBackground,
    );
    expect(await selected.save(preferences), isTrue);

    final restored = await StoreDisplaySettings.load(preferences);
    expect(restored.displayTemplate, StoreDisplayTemplate.blurredBackground);
    expect(
      preferences.getString(StoreDisplaySettings.displayTemplateKey),
      'blurred_background',
    );
  });

  test('persists and restores every product information background choice', () async {
    final preferences = await SharedPreferences.getInstance();
    for (final background in ProductInfoBackground.values) {
      final saved = StoreDisplaySettings().copyWith(
        productInfoBackground: background,
      );
      expect(await saved.save(preferences), isTrue);
      final restored = await StoreDisplaySettings.load(preferences);
      expect(restored.productInfoBackground, background);
      expect(
        preferences.getString(StoreDisplaySettings.productInfoBackgroundKey),
        background.storageValue,
      );
    }
  });

  test('persists and restores every product information position choice', () async {
    final preferences = await SharedPreferences.getInstance();
    for (final position in ProductInfoPosition.values) {
      final saved = StoreDisplaySettings().copyWith(
        productInfoPosition: position,
      );
      expect(await saved.save(preferences), isTrue);
      final restored = await StoreDisplaySettings.load(preferences);
      expect(restored.productInfoPosition, position);
      expect(
        preferences.getString(StoreDisplaySettings.productInfoPositionKey),
        position.storageValue,
      );
    }
  });

  test('legacy display preferences retain defaults for new product info choices', () async {
    SharedPreferences.setMockInitialValues({
      StoreDisplaySettings.displayTemplateKey:
          StoreDisplayTemplate.blurredBackground.storageValue,
      StoreDisplaySettings.storeNameKey: 'متجر قديم',
      'smart_shop_display_products_v1':
          '[{"name":"منتج محفوظ","price":70,"currency":"MAD","imagePaths":["old.jpg"]}]',
    });
    final preferences = await SharedPreferences.getInstance();
    final restored = await StoreDisplaySettings.load(preferences);

    expect(restored.displayTemplate, StoreDisplayTemplate.blurredBackground);
    expect(restored.storeName, 'متجر قديم');
    expect(restored.productInfoBackground, ProductInfoBackground.translucent);
    expect(restored.productInfoPosition, ProductInfoPosition.togetherBottom);
    expect(preferences.getString('smart_shop_display_products_v1'),
        '[{"name":"منتج محفوظ","price":70,"currency":"MAD","imagePaths":["old.jpg"]}]');
  });

  test('automatic template mapping selects the approved template for each group', () {
    expect(
      StoreDisplaySettings.templateForStoreType('grocery'),
      StoreDisplayTemplate.infoBar,
    );
    expect(
      StoreDisplaySettings.templateForStoreType('cafe'),
      StoreDisplayTemplate.fullScreen,
    );
    expect(
      StoreDisplaySettings.templateForStoreType('mens_clothing'),
      StoreDisplayTemplate.blurredBackground,
    );
  });

  test('changing store type updates the template before a manual choice', () async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      StoreDisplaySettings.displayTemplateKey,
      StoreDisplayTemplate.fullScreen.storageValue,
    );

    expect(
      await StoreDisplaySettings.applyTemplateForStoreType(preferences, 'grocery'),
      isTrue,
    );
    expect(
      preferences.getString(StoreDisplaySettings.displayTemplateKey),
      StoreDisplayTemplate.infoBar.storageValue,
    );

    expect(
      await StoreDisplaySettings.applyTemplateForStoreType(preferences, 'cafe'),
      isTrue,
    );
    expect(
      preferences.getString(StoreDisplaySettings.displayTemplateKey),
      StoreDisplayTemplate.fullScreen.storageValue,
    );
  });

  test('manual template choice prevents later store type changes from replacing it', () async {
    final preferences = await SharedPreferences.getInstance();
    const manuallySelected = StoreDisplaySettings(
      displayTemplate: StoreDisplayTemplate.blurredBackground,
      displayTemplateManuallySelected: true,
    );
    expect(await manuallySelected.save(preferences), isTrue);

    expect(
      await StoreDisplaySettings.applyTemplateForStoreType(preferences, 'grocery'),
      isTrue,
    );
    expect(
      preferences.getString(StoreDisplaySettings.displayTemplateKey),
      StoreDisplayTemplate.blurredBackground.storageValue,
    );
    expect(
      preferences.getBool(StoreDisplaySettings.displayTemplateManualSelectionKey),
      isTrue,
    );
  });

  testWidgets('opening the app preserves an existing saved template without a type change',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      StoreDisplaySettings.storeTypeKey: 'grocery',
      StoreDisplaySettings.storeTypeSelectionCompletedKey: true,
      StoreDisplaySettings.displayTemplateKey:
          StoreDisplayTemplate.blurredBackground.storageValue,
    });

    await tester.pumpWidget(const SmartShopDisplayApp());
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences.getString(StoreDisplaySettings.displayTemplateKey),
      StoreDisplayTemplate.blurredBackground.storageValue,
    );
    expect(
      (await StoreDisplaySettings.load(preferences)).displayTemplate,
      StoreDisplayTemplate.blurredBackground,
    );
  });

  test('persists and restores store name and independent visibility settings',
      () async {
    final preferences = await SharedPreferences.getInstance();
    const saved = StoreDisplaySettings(
      storeName: 'متجر النور',
      showStoreName: false,
      showClock: true,
      showPrayerTimes: false,
    );

    expect(await saved.save(preferences), isTrue);
    final restored = await StoreDisplaySettings.load(preferences);

    expect(restored.storeName, 'متجر النور');
    expect(restored.showStoreName, isFalse);
    expect(restored.showClock, isTrue);
    expect(restored.showPrayerTimes, isFalse);
  });

  test('persists and restores logo path and independent visibility', () async {
    final preferences = await SharedPreferences.getInstance();
    const saved = StoreDisplaySettings(
      storeName: 'متجر النور',
      storeLogoPath: '/private/store_logo/logo.image',
      showStoreLogo: false,
    );

    expect(await saved.save(preferences), isTrue);
    final restored = await StoreDisplaySettings.load(preferences);

    expect(restored.storeLogoPath, '/private/store_logo/logo.image');
    expect(restored.showStoreLogo, isFalse);
    expect(restored.storeName, 'متجر النور');
  });

  test('clearing logo removes its persisted path without changing visibility', () async {
    final preferences = await SharedPreferences.getInstance();
    const original = StoreDisplaySettings(
      storeLogoPath: '/private/store_logo/logo.image',
      showStoreLogo: false,
    );
    expect(await original.save(preferences), isTrue);

    final cleared = original.copyWith(clearStoreLogo: true);
    expect(await cleared.save(preferences), isTrue);
    final restored = await StoreDisplaySettings.load(preferences);

    expect(restored.storeLogoPath, isNull);
    expect(restored.showStoreLogo, isFalse);
  });

  test('persists and restores editable store type without touching product data', () async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('smart_shop_display_products_v1', '[{"name":"قديم","price":70,"currency":"MAD","imagePaths":[]}]');
    const saved = StoreDisplaySettings(storeType: 'mens_clothing');
    expect(await saved.save(preferences), isTrue);
    final restored = await StoreDisplaySettings.load(preferences);
    expect(restored.storeType, 'mens_clothing');
    expect(restored.copyWith(storeType: 'cafe').storeType, 'cafe');
    expect(preferences.getString('smart_shop_display_products_v1'), '[{"name":"قديم","price":70,"currency":"MAD","imagePaths":[]}]');
    expect(StoreDisplaySettings().storeType, isNull);
  });

  testWidgets(
    'first launch with legacy products and no completed store type shows selection once',
    (tester) async {
      const savedProducts =
          '[{"name":"منتج قديم","price":70,"currency":"MAD","imagePaths":[]} ]';
      SharedPreferences.setMockInitialValues({
        'smart_shop_display_products_v1': savedProducts,
        StoreDisplaySettings.storeTypeKey: 'other',
      });

      await tester.pumpWidget(const SmartShopDisplayApp());
      await tester.pumpAndSettle();

      expect(find.text('ما نوع محلك؟'), findsOneWidget);
      expect(find.byType(DashboardScreen), findsNothing);

      await tester.scrollUntilVisible(
        find.text('ملابس رجالية'),
        160,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('ملابس رجالية').last);
      await tester.pumpAndSettle();

      final preferences = await SharedPreferences.getInstance();
      expect(
        preferences.getString(StoreDisplaySettings.storeTypeKey),
        'mens_clothing',
      );
      expect(
        preferences.getBool(
          StoreDisplaySettings.storeTypeSelectionCompletedKey,
        ),
        isTrue,
      );
      expect(
        preferences.getString('smart_shop_display_products_v1'),
        savedProducts,
      );
      expect(find.byType(DashboardScreen), findsOneWidget);
      expect(find.text('ما نوع محلك؟'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(const SmartShopDisplayApp());
      await tester.pumpAndSettle();

      expect(find.byType(DashboardScreen), findsOneWidget);
      expect(find.text('ما نوع محلك؟'), findsNothing);
      expect(
        preferences.getString('smart_shop_display_products_v1'),
        savedProducts,
      );
    },
  );

  testWidgets(
    'changing store type in settings preserves saved products',
    (tester) async {
      const productsJson =
          '[{"name":"منتج محفوظ","price":70,"currency":"MAD","imagePaths":[]} ]';
      SharedPreferences.setMockInitialValues({
        StoreDisplaySettings.storeTypeKey: 'mens_clothing',
        StoreDisplaySettings.storeTypeSelectionCompletedKey: true,
        'smart_shop_display_products_v1': productsJson,
      });

      await tester.pumpWidget(_dashboard());
      await tester.pumpAndSettle();
      await tester.tap(find.text('متجري'));
      await tester.pumpAndSettle();

      final settingsScroll = find.descendant(
        of: find.byKey(const PageStorageKey('my-store-section')),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('store-type-settings-entry')),
        250,
        scrollable: settingsScroll,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('store-type-settings-entry')));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('رياضة'),
        180,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('رياضة'));
      await tester.pumpAndSettle();

      final preferences = await SharedPreferences.getInstance();
      expect(
        preferences.getString(StoreDisplaySettings.storeTypeKey),
        'sports',
      );
      expect(
        preferences.getString('smart_shop_display_products_v1'),
        productsJson,
      );
      expect(find.text('رياضة'), findsOneWidget);
    },
  );

  testWidgets('first run shows all four store type category headings',
      (tester) async {
    await tester.pumpWidget(const SmartShopDisplayApp());
    await tester.pumpAndSettle();

    final translations = AppTranslations(const Locale('ar'));
    for (final key in StoreTypeCatalog.categories.keys) {
      expect(
        find.text(translations.get(key)),
        findsOneWidget,
        reason: 'Missing first-run category heading: $key',
      );
    }
  });

  test('defines all 33 store types in the four approved categories', () {
    const categories = <String, List<String>>{
      'storeCategoryFood': [
        'grocery', 'butcher', 'produce', 'fishmonger', 'bakery',
        'cafe', 'restaurant', 'juice_shop', 'spices_natural',
      ],
      'storeCategoryClothing': [
        'mens_clothing', 'womens_clothing', 'kids_clothing', 'shoes_bags',
        'perfumes', 'jewelry_watches', 'optical', 'barber_men',
        'beauty_salon', 'tailoring',
      ],
      'storeCategoryHomeTech': [
        'phones_electronics', 'phone_repair', 'furniture', 'decor',
        'home_goods', 'electrical_plumbing', 'books_stationery', 'toys',
      ],
      'storeCategoryOther': [
        'sports', 'pharmacy', 'travel_tourism', 'car_rental',
        'real_estate', 'other',
      ],
    };
    expect(categories.length, 4);
    expect(categories.values.map((items) => items.length).toList(), [9, 10, 8, 6]);
    expect(categories.values.expand((items) => items).length, 33);
    expect(categories.values.expand((items) => items).toSet().length, 33);
  });

  test('normalizes legacy store type values while preserving matching values',
      () async {
    final preferences = await SharedPreferences.getInstance();
    const legacyValues = <String, String>{
      'clothing': 'mens_clothing',
      'barber_beauty': 'barber_men',
      'grocery': 'grocery',
      'furniture_decor': 'furniture',
      'perfumes': 'perfumes',
    };
    for (final entry in legacyValues.entries) {
      await preferences.setString(StoreDisplaySettings.storeTypeKey, entry.key);
      final restored = await StoreDisplaySettings.load(preferences);
      expect(restored.storeType, entry.value, reason: 'Legacy value: ${entry.key}');
    }
  });

  test('all category and store type translation keys are non-empty in Arabic, French and English', () {
    const keys = <String>[
      'storeCategoryFood', 'storeCategoryClothing',
      'storeCategoryHomeTech', 'storeCategoryOther',
      'storeTypeGroceryNew', 'storeTypeButcher', 'storeTypeProduceNew',
      'storeTypeFishmonger', 'storeTypeBakeryNew', 'storeTypeCafeNew',
      'storeTypeRestaurantNew', 'storeTypeJuiceShop', 'storeTypeSpicesNatural',
      'storeTypeMensClothing', 'storeTypeWomensClothing',
      'storeTypeKidsClothing', 'storeTypeShoesBags', 'storeTypePerfumes',
      'storeTypeJewelryWatches', 'storeTypeOptical', 'storeTypeBarberMen',
      'storeTypeBeautySalonWomen', 'storeTypeTailoring',
      'storeTypePhonesElectronics', 'storeTypePhoneRepair',
      'storeTypeFurniture', 'storeTypeDecor', 'storeTypeHomeGoods',
      'storeTypeElectricalPlumbing', 'storeTypeBooksStationery',
      'storeTypeToys', 'storeTypeSports', 'storeTypePharmacy',
      'storeTypeTravelTourism', 'storeTypeCarRental', 'storeTypeRealEstate',
      'storeTypeOther',
    ];
    expect(keys.length, 37);
    for (final language in const ['ar', 'fr', 'en']) {
      final translations = AppTranslations(Locale(language));
      for (final key in keys) {
        final value = translations.get(key);
        expect(value, isNotEmpty, reason: '$language: $key');
        expect(value, isNot(key), reason: '$language: $key is missing');
      }
    }
  });

  test('formats local device time as 24-hour HH:mm', () {
    expect(
      StoreDisplaySettings.formatClock(DateTime(2026, 12, 28, 7, 5)),
      '07:05',
    );
    expect(
      StoreDisplaySettings.formatClock(DateTime(2026, 12, 28, 23, 59)),
      '23:59',
    );
  });

  testWidgets('dashboard saves and restores store name after recreation',
      (tester) async {
    await tester.pumpWidget(_dashboard());
    await tester.pumpAndSettle();
    await tester.tap(find.text('متجري'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('إعدادات عرض المحل'),
      300,
      scrollable: find.descendant(
        of: find.byKey(const PageStorageKey('my-store-section')),
        matching: find.byType(Scrollable),
      ).first,
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'متجر النور');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString(StoreDisplaySettings.storeNameKey), 'متجر النور');
    expect(find.text('متجر النور'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(_dashboard());
    await tester.pumpAndSettle();
    await tester.tap(find.text('متجري'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('إعدادات عرض المحل'),
      300,
      scrollable: find.descendant(
        of: find.byKey(const PageStorageKey('my-store-section')),
        matching: find.byType(Scrollable),
      ).first,
    );
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(find.byType(TextField).first)
        .controller!.text, 'متجر النور');
  });

  testWidgets('dashboard persists independent hide switches',
      (tester) async {
    await tester.pumpWidget(_dashboard());
    await tester.pumpAndSettle();
    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();

    final displayScrollable = find.descendant(
      of: find.byKey(const PageStorageKey('settings-section')),
      matching: find.byType(Scrollable),
    ).first;
    final nameSwitch = find.ancestor(
      of: find.text('إظهار اسم المحل'),
      matching: find.byType(SwitchListTile),
    );
    await tester.scrollUntilVisible(
      find.text('إظهار اسم المحل'),
      300,
      scrollable: displayScrollable,
    );
    await tester.pumpAndSettle();
    await tester.tap(nameSwitch);
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getBool(StoreDisplaySettings.showStoreNameKey), isFalse);
    expect(preferences.getBool(StoreDisplaySettings.showClockKey), isTrue);

    final clockSwitch = find.ancestor(
      of: find.text('إظهار الساعة والتاريخ الميلادي'),
      matching: find.byType(SwitchListTile),
    );
    await tester.scrollUntilVisible(
      find.text('إظهار الساعة والتاريخ الميلادي'),
      300,
      scrollable: displayScrollable,
    );
    await tester.pumpAndSettle();
    await tester.tap(clockSwitch);
    await tester.pumpAndSettle();
    expect(preferences.getBool(StoreDisplaySettings.showClockKey), isFalse);

    final weatherSwitch = find.ancestor(
      of: find.text('إظهار الطقس'),
      matching: find.byType(SwitchListTile),
    );
    await tester.scrollUntilVisible(
      find.text('إظهار الطقس'),
      300,
      scrollable: displayScrollable,
    );
    await tester.pumpAndSettle();
    await tester.tap(weatherSwitch);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(weatherSwitch).value, isFalse);

    final prayerSwitch = find.ancestor(
      of: find.text('إظهار الصلاة والتاريخ الهجري'),
      matching: find.byType(SwitchListTile),
    );
    await tester.scrollUntilVisible(
      find.text('إظهار الصلاة والتاريخ الهجري'),
      300,
      scrollable: displayScrollable,
    );
    await tester.pumpAndSettle();
    await tester.tap(prayerSwitch);
    await tester.pumpAndSettle();
    expect(
      preferences.getBool(StoreDisplaySettings.showPrayerTimesKey),
      isTrue,
    );
  });

  testWidgets('empty store name creates no name text even when enabled',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: AppTranslations.supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const PlaybackScreen(
        items: [
          PlaybackPlanItem(
            assetId: 'empty-name',
            position: 0,
            mediaType: PlaybackMediaType.image,
            filePath: 'unused.jpg',
            durationMs: null,
          ),
        ],
        baseDirectory: '/unused',
        storeSettings: StoreDisplaySettings(
          storeName: '   ',
          showStoreName: true,
          showClock: false,
        ),
        itemBuilder: _fakeMedia,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('   '), findsNothing);
    expect(find.text('خروج'), findsNothing);
  });

  testWidgets('playback overlay does not block touch-to-show-exit',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: AppTranslations.supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const PlaybackScreen(
        items: [
          PlaybackPlanItem(
            assetId: 'named-store',
            position: 0,
            mediaType: PlaybackMediaType.image,
            filePath: 'unused.jpg',
            durationMs: null,
          ),
        ],
        baseDirectory: '/unused',
        storeSettings: StoreDisplaySettings(
          storeName: 'متجر النور',
          showStoreName: true,
          showClock: true,
        ),
        itemBuilder: _fakeMedia,
      ),
    ));
    await tester.pump();

    expect(find.text('متجر النور'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^\d{2}:\d{2}')), findsOneWidget);
    await tester.tapAt(const Offset(20, 120));
    await tester.pump();
    expect(find.text('خروج'), findsOneWidget);
  });

  test('persists independent product name and price bar settings', () async {
    final preferences = await SharedPreferences.getInstance();
    const name = ProductInfoBarSettings(
      background: ProductInfoBackground.translucent,
      shape: ProductInfoBarShape.softCorners,
      visible: false,
      opacity: 0.8,
      textColor: 'yellow',
      showBorder: true,
      borderColor: 'green',
      shadowEnabled: false,
      bold: true,
      positionX: 0.37,
      positionY: 0.81,
      scale: 1.4,
    );
    const price = ProductInfoBarSettings(
      background: ProductInfoBackground.red,
      shape: ProductInfoBarShape.discountStar,
      visible: true,
      opacity: 0.55,
      textColor: 'white',
      showBorder: true,
      borderColor: 'black',
      shadowEnabled: true,
      bold: false,
      positionX: 0.14,
      positionY: 0.16,
      scale: 0.8,
    );
    final saved = StoreDisplaySettings(
      productNameBar: name,
      productPriceBar: price,
    );
    expect(await saved.save(preferences), isTrue);
    final restored = await StoreDisplaySettings.load(preferences);
    expect(restored.productNameBar.background, name.background);
    expect(restored.productNameBar.shape, name.shape);
    expect(restored.productNameBar.visible, name.visible);
    expect(restored.productNameBar.opacity, name.opacity);
    expect(restored.productNameBar.textColor, name.textColor);
    expect(restored.productNameBar.showBorder, name.showBorder);
    expect(restored.productNameBar.borderColor, name.borderColor);
    expect(restored.productNameBar.shadowEnabled, name.shadowEnabled);
    expect(restored.productNameBar.bold, name.bold);
    expect(restored.productNameBar.positionX, name.positionX);
    expect(restored.productNameBar.positionY, name.positionY);
    expect(restored.productNameBar.scale, name.scale);
    expect(restored.productPriceBar.background, price.background);
    expect(restored.productPriceBar.shape, price.shape);
    expect(restored.productPriceBar.visible, price.visible);
    expect(restored.productPriceBar.opacity, price.opacity);
    expect(restored.productPriceBar.textColor, price.textColor);
    expect(restored.productPriceBar.showBorder, price.showBorder);
    expect(restored.productPriceBar.borderColor, price.borderColor);
    expect(restored.productPriceBar.shadowEnabled, price.shadowEnabled);
    expect(restored.productPriceBar.bold, price.bold);
    expect(restored.productPriceBar.positionX, price.positionX);
    expect(restored.productPriceBar.positionY, price.positionY);
    expect(restored.productPriceBar.scale, price.scale);
  });

  test('clamps independent product bar positions, opacity and scale to supported bounds', () {
    const original = ProductInfoBarSettings();
    final clamped = original.copyWith(
      positionX: -4,
      positionY: 9,
      opacity: 0.01,
      scale: 4,
    );
    expect(clamped.positionX, 0.0);
    expect(clamped.positionY, 1.0);
    expect(clamped.opacity, 0.2);
    expect(clamped.scale, 1.6);
    final lower = original.copyWith(scale: 0.1, opacity: 2);
    expect(lower.scale, 0.7);
    expect(lower.opacity, 1.0);
  });

  test('legacy settings load professional independent product bar defaults', () async {
    SharedPreferences.setMockInitialValues({
      StoreDisplaySettings.storeNameKey: 'متجر قديم',
      'smart_shop_display_products_v1':
          '[{"name":"منتج محفوظ","price":70,"currency":"MAD","imagePaths":["old.jpg"]}]',
    });
    final preferences = await SharedPreferences.getInstance();
    final restored = await StoreDisplaySettings.load(preferences);
    expect(restored.productNameBar.visible, isTrue);
    expect(restored.productNameBar.background, ProductInfoBackground.translucent);
    expect(restored.productNameBar.positionX, 0.5);
    expect(restored.productNameBar.positionY, 0.88);
    expect(restored.productNameBar.scale, 1.0);
    expect(restored.productPriceBar.visible, isTrue);
    expect(restored.productPriceBar.background, ProductInfoBackground.red);
    expect(restored.productPriceBar.positionX, 0.12);
    expect(restored.productPriceBar.positionY, 0.24);
    expect(restored.productPriceBar.scale, 1.0);
    expect(restored.storeName, 'متجر قديم');
    expect(preferences.getString('smart_shop_display_products_v1'),
      '[{"name":"منتج محفوظ","price":70,"currency":"MAD","imagePaths":["old.jpg"]}]');
  });



  test('migrates decimal legacy booleans without deleting saved display data', () async {
    const savedProducts = '[{"name":"منتج محفوظ","price":73,"currency":"MAD","imagePaths":[]} ]';
    SharedPreferences.setMockInitialValues({
      StoreDisplaySettings.storeTypeKey: 'other',
      StoreDisplaySettings.storeTypeSelectionCompletedKey: 0.75,
      StoreDisplaySettings.showClockKey: 0.0,
      StoreDisplaySettings.showPrayerTimesKey: 1.0,
      '${StoreDisplaySettings.productNameBarPrefix}_visible': 0.65,
      'smart_shop_display_products_v1': savedProducts,
    });
    final preferences = await SharedPreferences.getInstance();
    final restored = await StoreDisplaySettings.load(preferences);

    expect(restored.showClock, isFalse);
    expect(restored.showPrayerTimes, isTrue);
    expect(restored.productNameBar.visible, isTrue);
    expect(preferences.getBool(StoreDisplaySettings.storeTypeSelectionCompletedKey), isTrue);
    expect(preferences.getInt(LegacyDisplayPreferencesMigration.versionKey), 1);
    expect(
      preferences.getString('${LegacyDisplayPreferencesMigration.backupPrefix}${StoreDisplaySettings.storeTypeSelectionCompletedKey}'),
      '0.75',
    );
    expect(preferences.getString('smart_shop_display_products_v1'), savedProducts);
    expect(LegacyDisplayPreferencesMigration.readBool(preferences, StoreDisplaySettings.storeTypeSelectionCompletedKey, fallback: false), isTrue);
  });

  testWidgets('opens dashboard with legacy decimal boolean preferences without exception', (tester) async {
    SharedPreferences.setMockInitialValues({
      StoreDisplaySettings.storeTypeKey: 'other',
      StoreDisplaySettings.storeTypeSelectionCompletedKey: 0.75,
      StoreDisplaySettings.showClockKey: 1.0,
      'smart_shop_display_products_v1': '[{"name":"منتج قديم","price":73,"currency":"MAD","imagePaths":[]} ]',
    });
    await tester.pumpWidget(const SmartShopDisplayApp());
    await tester.pumpAndSettle();
    expect(find.byType(DashboardScreen), findsOneWidget);
    expect(find.text('منتج قديم'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('display surface aspect ratio follows the device dimensions', () {
    expect(
      displaySurfaceAspectRatio(390, 844, 'horizontal'),
      closeTo(844 / 390, 0.000001),
    );
    expect(
      displaySurfaceAspectRatio(390, 844, 'vertical'),
      closeTo(390 / 844, 0.000001),
    );
  });

  test('persists item duration and horizontal or vertical display direction', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    const settings = StoreDisplaySettings(itemDurationSeconds: 18, displayDirection: 'vertical');
    expect(await settings.save(preferences), isTrue);
    final restored = await StoreDisplaySettings.load(preferences);
    expect(restored.itemDurationSeconds, 18);
    expect(restored.displayDirection, 'vertical');

    const bounded = StoreDisplaySettings(itemDurationSeconds: 99, displayDirection: 'diagonal');
    expect(await bounded.save(preferences), isTrue);
    final boundedRestored = await StoreDisplaySettings.load(preferences);
    expect(boundedRestored.itemDurationSeconds, 60);
    expect(boundedRestored.displayDirection, 'horizontal');
  });

  test('persists every top bar style and independent visibility preference', () async {
    final preferences = await SharedPreferences.getInstance();
    for (final style in StoreTopBarStyle.values) {
      final saved = StoreDisplaySettings(
        topBarStyle: style,
        showWeather: false,
        showGregorianDate: false,
        showHijriDate: true,
        showPrayerTimes: true,
      );
      expect(await saved.save(preferences), isTrue);
      final restored = await StoreDisplaySettings.load(preferences);
      expect(restored.topBarStyle, style);
      expect(restored.showWeather, isFalse);
      expect(restored.showGregorianDate, isFalse);
      expect(restored.showHijriDate, isTrue);
      expect(restored.showPrayerTimes, isTrue);
      expect(preferences.getString(StoreDisplaySettings.topBarStyleKey), style.storageValue);
      expect(preferences.getBool(StoreDisplaySettings.showWeatherKey), isFalse);
      expect(preferences.getBool(StoreDisplaySettings.showGregorianDateKey), isFalse);
      expect(preferences.getBool(StoreDisplaySettings.showHijriDateKey), isTrue);
    }
  });

  test('legacy top bar preferences safely use glass and visible date/weather defaults', () async {
    SharedPreferences.setMockInitialValues({
      StoreDisplaySettings.storeNameKey: 'متجر قديم',
      'smart_shop_display_products_v1':
          '[{"name":"منتج محفوظ","price":70,"currency":"MAD","imagePaths":["old.jpg"]}]',
    });
    final preferences = await SharedPreferences.getInstance();
    final restored = await StoreDisplaySettings.load(preferences);
    expect(restored.topBarStyle, StoreTopBarStyle.glass);
    expect(restored.showWeather, isTrue);
    expect(restored.showGregorianDate, isTrue);
    expect(restored.showHijriDate, isTrue);
    expect(restored.showPrayerTimes, isFalse);
    expect(restored.storeName, 'متجر قديم');
    expect(preferences.getString('smart_shop_display_products_v1'),
      '[{"name":"منتج محفوظ","price":70,"currency":"MAD","imagePaths":["old.jpg"]}]');
  });

}

Widget _fakeMedia(PlaybackPlanItem item, VoidCallback onFinished) =>
    const ColoredBox(color: Colors.black);
