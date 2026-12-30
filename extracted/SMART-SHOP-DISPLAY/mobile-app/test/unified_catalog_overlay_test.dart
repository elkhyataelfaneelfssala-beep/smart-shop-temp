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
  }) =>
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: PlaybackScreen(
          items: const <PlaybackPlanItem>[],
          baseDirectory: '/unused',
          catalogItems: const [product],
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
