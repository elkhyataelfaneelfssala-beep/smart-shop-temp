import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/display/playback_plan.dart';
import 'package:smart_shop_display/core/display/playback_screen.dart';
import 'package:smart_shop_display/core/display/store_display_settings.dart';
import 'package:smart_shop_display/core/weather/weather_models.dart';

void main() {
  const product = CatalogDisplayItem(
    name: 'منتج الاختبار',
    priceText: '120.00 MAD',
    imagePath: null,
  );
  final now = DateTime(2026, 12, 29, 10, 30);
  final weather = WeatherSnapshot(
    cityId: 'casablanca',
    cityName: 'Casablanca',
    temperatureC: 19,
    symbolCode: 'cloudy',
    updatedAt: DateTime(2026, 12, 29, 10),
  );

  Widget screen({
    StoreDisplaySettings settings = const StoreDisplaySettings(),
    bool showWeather = true,
    CatalogDisplayItem displayProduct = product,
  }) =>
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: PlaybackScreen(
          items: const <PlaybackPlanItem>[],
          baseDirectory: '/unused',
          catalogItems: [displayProduct],
          storeSettings: settings,
          weatherSnapshot: weather,
          showWeather: showWeather,
          prayerCity: MoroccanCity.byId('casablanca'),
          now: () => now,
        ),
      );

  testWidgets('catalog product content remains visible with all overlays enabled',
      (tester) async {
    await tester.pumpWidget(screen(
      settings: const StoreDisplaySettings(
        storeName: 'متجر الاختبار',
        showStoreName: true,
        showClock: true,
        showPrayerTimes: true,
      ),
    ));

    expect(find.text('منتج الاختبار'), findsOneWidget);
    expect(find.text('120.00 MAD'), findsOneWidget);
    expect(find.text('متجر الاختبار'), findsOneWidget);
    expect(find.text('10:30'), findsOneWidget);
    expect(find.text('19°C'), findsOneWidget);
    expect(find.textContaining('الصلاة القادمة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('catalog overlay displays the badge and struck-through original price',
      (tester) async {
    await tester.pumpWidget(screen(
      displayProduct: const CatalogDisplayItem(
        name: 'قميص قطني',
        priceText: '100 MAD',
        originalPriceText: '150 MAD',
        badgeText: 'تخفيض 33%',
        imagePath: null,
      ),
    ));

    expect(find.text('تخفيض 33%'), findsOneWidget);
    expect(find.text('100 MAD'), findsOneWidget);
    final originalPrice = tester.widget<Text>(find.text('150 MAD'));
    expect(originalPrice.style?.decoration, TextDecoration.lineThrough);
    expect(tester.takeException(), isNull);
  });

  testWidgets('product name font size is identical for infoBar and fullScreen templates',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const commonSettings = StoreDisplaySettings(
      productNameBar: ProductInfoBarSettings(visible: true),
      productPriceBar: ProductInfoBarSettings(visible: false),
    );

    await tester.pumpWidget(screen(
      settings: commonSettings.copyWith(
        displayTemplate: StoreDisplayTemplate.infoBar,
      ),
    ));
    await tester.pump();
    final infoBarFontSize = tester.widget<Text>(
      find.text('منتج الاختبار'),
    ).style!.fontSize;

    await tester.pumpWidget(screen(
      settings: commonSettings.copyWith(
        displayTemplate: StoreDisplayTemplate.fullScreen,
      ),
    ));
    await tester.pump();
    final fullScreenFontSize = tester.widget<Text>(
      find.text('منتج الاختبار'),
    ).style!.fontSize;

    expect(infoBarFontSize, isNotNull);
    expect(fullScreenFontSize, infoBarFontSize);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long Moroccan city name remains complete without weather provider branding on phone and TV', (tester) async {
    for (final size in [const Size(320, 800), const Size(1920, 1080)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(screen(
        settings: const StoreDisplaySettings(
          showStoreName: false,
          showClock: true,
          showPrayerTimes: true,
        ),
      ));
      expect(find.text('الدار البيضاء'), findsOneWidget);
      expect(find.textContaining('الصلاة القادمة'), findsOneWidget);
      expect(find.textContaining('MET Norway'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('store name switch hides and shows the overlay on product slides',
      (tester) async {
    await tester.pumpWidget(screen(
      settings: const StoreDisplaySettings(
        storeName: 'متجر الاختبار',
        showStoreName: true,
        showClock: false,
        showPrayerTimes: false,
      ),
      showWeather: false,
    ));
    expect(find.text('متجر الاختبار'), findsOneWidget);
    expect(find.text('منتج الاختبار'), findsOneWidget);

    await tester.pumpWidget(screen(
      settings: const StoreDisplaySettings(
        storeName: 'متجر الاختبار',
        showStoreName: false,
        showClock: false,
        showPrayerTimes: false,
      ),
      showWeather: false,
    ));
    expect(find.text('متجر الاختبار'), findsNothing);
    expect(find.text('منتج الاختبار'), findsOneWidget);
  });

  testWidgets('clock switch hides and shows the overlay on product slides',
      (tester) async {
    await tester.pumpWidget(screen(
      settings: const StoreDisplaySettings(
        showStoreName: false,
        showClock: true,
        showPrayerTimes: false,
      ),
      showWeather: false,
    ));
    expect(find.text('10:30'), findsOneWidget);
    expect(find.text('منتج الاختبار'), findsOneWidget);

    await tester.pumpWidget(screen(
      settings: const StoreDisplaySettings(
        showStoreName: false,
        showClock: false,
        showPrayerTimes: false,
      ),
      showWeather: false,
    ));
    expect(find.text('10:30'), findsNothing);
    expect(find.text('منتج الاختبار'), findsOneWidget);
  });

  testWidgets('weather switch hides and shows the overlay on product slides',
      (tester) async {
    await tester.pumpWidget(screen(
      settings: const StoreDisplaySettings(
        showStoreName: false,
        showClock: false,
        showPrayerTimes: false,
      ),
      showWeather: true,
    ));
    expect(find.text('19°C'), findsOneWidget);
    expect(find.text('منتج الاختبار'), findsOneWidget);

    await tester.pumpWidget(screen(
      settings: const StoreDisplaySettings(
        showStoreName: false,
        showClock: false,
        showPrayerTimes: false,
      ),
      showWeather: false,
    ));
    expect(find.text('19°C'), findsNothing);
    expect(find.text('منتج الاختبار'), findsOneWidget);
  });

  testWidgets('next prayer switch hides and shows the overlay on product slides',
      (tester) async {
    await tester.pumpWidget(screen(
      settings: const StoreDisplaySettings(
        showStoreName: false,
        showClock: false,
        showPrayerTimes: true,
      ),
      showWeather: false,
    ));
    expect(find.textContaining('الصلاة القادمة'), findsOneWidget);
    expect(find.text('منتج الاختبار'), findsOneWidget);

    await tester.pumpWidget(screen(
      settings: const StoreDisplaySettings(
        showStoreName: false,
        showClock: false,
        showPrayerTimes: false,
      ),
      showWeather: false,
    ));
    expect(find.textContaining('الصلاة القادمة'), findsNothing);
    expect(find.text('منتج الاختبار'), findsOneWidget);
  });
}
