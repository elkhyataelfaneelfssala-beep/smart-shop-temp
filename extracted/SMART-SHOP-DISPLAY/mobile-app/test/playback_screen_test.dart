import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/display/playback_plan.dart';
import 'package:smart_shop_display/core/display/playback_screen.dart';
import 'package:smart_shop_display/core/display/store_display_settings.dart';
import 'package:smart_shop_display/core/prayer/moroccan_prayer_times.dart';
import 'package:smart_shop_display/core/weather/weather_models.dart';

PlaybackPlanItem _item(
  String assetId, {
  int? durationMs = 1000,
}) {
  return PlaybackPlanItem(
    assetId: assetId,
    position: 0,
    mediaType: PlaybackMediaType.image,
    filePath: '$assetId.jpg',
    durationMs: durationMs,
  );
}

Widget _screen(
  List<PlaybackPlanItem> items, {
  Map<String, VoidCallback>? finishCallbacks,
}) {
  return MaterialApp(
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: PlaybackScreen(
      items: items,
      baseDirectory: '/unused/injected/base',
      itemBuilder: (item, onFinished) {
        finishCallbacks?[item.assetId] = onFinished;
        return ColoredBox(
          color: Colors.black,
          child: Center(child: Text(item.assetId)),
        );
      },
    ),
  );
}

void main() {
  group('PlaybackScreen', () {
    testWidgets('shows an Arabic empty-playlist message', (tester) async {
      await tester.pumpWidget(_screen(const <PlaybackPlanItem>[]));

      expect(find.text('لا توجد قائمة عرض نشطة'), findsOneWidget);
    });

    testWidgets('shows the first item initially', (tester) async {
      await tester.pumpWidget(
        _screen([_item('first'), _item('second')]),
      );

      expect(find.text('first'), findsOneWidget);
      expect(find.text('second'), findsNothing);
    });

    testWidgets('advances when the item duration expires', (tester) async {
      await tester.pumpWidget(
        _screen([
          _item('first', durationMs: 500),
          _item('second', durationMs: 2000),
        ]),
      );

      expect(find.text('first'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 499));
      expect(find.text('first'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('second'), findsOneWidget);
      expect(find.text('first'), findsNothing);
    });

    testWidgets('wraps from the last item back to the first', (tester) async {
      await tester.pumpWidget(
        _screen([
          _item('first', durationMs: 1000),
          _item('last', durationMs: 1000),
        ]),
      );

      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('last'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 550));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('first'), findsOneWidget);
    });

    testWidgets('waits for onFinished when duration is null', (tester) async {
      final callbacks = <String, VoidCallback>{};
      await tester.pumpWidget(
        _screen([
          _item('untimed', durationMs: null),
          _item('next', durationMs: 1000),
        ], finishCallbacks: callbacks),
      );

      await tester.pump(const Duration(seconds: 5));
      expect(find.text('untimed'), findsOneWidget);
      expect(find.text('next'), findsNothing);

      callbacks['untimed']!();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('next'), findsOneWidget);
    });

    testWidgets('onFinished advances before the duration expires',
        (tester) async {
      final callbacks = <String, VoidCallback>{};
      await tester.pumpWidget(
        _screen([
          _item('first', durationMs: 5000),
          _item('second', durationMs: 5000),
        ], finishCallbacks: callbacks),
      );

      callbacks['first']!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('second'), findsOneWidget);
      expect(find.text('first'), findsNothing);
    });

    testWidgets('renders image content with BoxFit.contain', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PlaybackScreen(
            items: [_item('fit-image', durationMs: null)],
            baseDirectory: '/unused/injected/base',
            storeSettings: const StoreDisplaySettings(
              displayTemplate: StoreDisplayTemplate.blurredBackground,
            ),
          ),
        ),
      );

      const imagePath = '/unused/injected/base/fit-image.jpg';
      final image = tester.widget<Image>(find.byKey(const ValueKey(imagePath)));
      expect(image.fit, BoxFit.contain);
    });

    testWidgets('catalog product builds with each display template', (tester) async {
      for (final template in StoreDisplayTemplate.values) {
        await tester.pumpWidget(MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: PlaybackScreen(
            items: const <PlaybackPlanItem>[],
            baseDirectory: '/unused',
            catalogItems: const [
              CatalogDisplayItem(
                name: 'Test product',
                priceText: '90 MAD',
                originalPriceText: '120 MAD',
                badgeText: 'Offer',
                imagePath: '/unused/product.jpg',
              ),
            ],
            storeSettings: StoreDisplaySettings(displayTemplate: template),
          ),
        ));
        await tester.pump();
        expect(find.text('Test product'), findsOneWidget);
        expect(find.text('90 MAD'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('catalog duration uses saved item duration', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: PlaybackScreen(
          items: const <PlaybackPlanItem>[],
          baseDirectory: '/unused',
          catalogItems: const [
            CatalogDisplayItem(name: 'First', priceText: '10 MAD', imagePath: null),
            CatalogDisplayItem(name: 'Second', priceText: '20 MAD', imagePath: null),
          ],
          storeSettings: const StoreDisplaySettings(itemDurationSeconds: 3),
        ),
      ));
      expect(find.text('First'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 2999));
      expect(find.text('First'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Second'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('transition effect and direction are reflected in playback', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: PlaybackScreen(
          items: const <PlaybackPlanItem>[],
          baseDirectory: '/unused',
          catalogItems: const [
            CatalogDisplayItem(name: 'First', priceText: '10 MAD', imagePath: null),
            CatalogDisplayItem(name: 'Second', priceText: '20 MAD', imagePath: null),
          ],
          storeSettings: const StoreDisplaySettings(
            itemDurationSeconds: 3,
            transitionEffect: 'slide',
            displayDirection: 'vertical',
          ),
        ),
      ));
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(find.byType(SlideTransition), findsWidgets);
      final slide = tester.widget<SlideTransition>(find.byType(SlideTransition).first);
      expect(slide.position.value.dy, lessThan(0.1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('configured marquee is visible in customer playback only when enabled', (tester) async {
      Future<void> show(bool enabled) async {
        await tester.pumpWidget(MaterialApp(
          home: PlaybackScreen(
            items: [_item('marquee-item', durationMs: null)],
            baseDirectory: '/unused',
            marqueeEnabled: enabled,
            marqueeText: 'Special offers today',
            itemBuilder: (item, onFinished) => const ColoredBox(color: Colors.black),
          ),
        ));
        await tester.pump();
      }
      await show(true);
      expect(find.byKey(const ValueKey('playback-marquee')), findsOneWidget);
      expect(find.text('Special offers today'), findsOneWidget);
      await show(false);
      expect(find.byKey(const ValueKey('playback-marquee')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('advertising image builds with each display template', (tester) async {
      for (final template in StoreDisplayTemplate.values) {
        await tester.pumpWidget(MaterialApp(
          home: StoreDisplayImage(
            imagePath: '/unused/ad.jpg',
            template: template,
            imageKey: const ValueKey('ad-foreground-image'),
          ),
        ));
        await tester.pump();
        expect(find.byKey(const ValueKey('ad-foreground-image')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
      'image templates apply their intended foreground fit and blur treatment',
      (tester) async {
        final templateCases = <
            ({
              StoreDisplayTemplate template,
              BoxFit foregroundFit,
              bool hasBlurredBackground,
            })>[
          (
            template: StoreDisplayTemplate.fullScreen,
            foregroundFit: BoxFit.cover,
            hasBlurredBackground: false,
          ),
          (
            template: StoreDisplayTemplate.blurredBackground,
            foregroundFit: BoxFit.contain,
            hasBlurredBackground: true,
          ),
          (
            template: StoreDisplayTemplate.infoBar,
            foregroundFit: BoxFit.contain,
            hasBlurredBackground: false,
          ),
        ];

        for (final testCase in templateCases) {
          await tester.pumpWidget(
            MaterialApp(
              home: StoreDisplayImage(
                imagePath: '/unused/template.jpg',
                template: testCase.template,
                imageKey: const ValueKey('template-foreground'),
              ),
            ),
          );
          await tester.pump();

          expect(
            find.byKey(const ValueKey('template-foreground')),
            findsOneWidget,
            reason: 'The foreground image must exist for ${testCase.template}.',
          );

          expect(
            tester.widget<Image>(
              find.byKey(const ValueKey('template-foreground')),
            ).fit,
            testCase.foregroundFit,
            reason: 'Unexpected foreground BoxFit for ${testCase.template}.',
          );

          if (testCase.hasBlurredBackground) {
            expect(
              find.byType(ImageFiltered),
              findsWidgets,
              reason: 'Blurred background must use ImageFiltered.',
            );
          } else {
            expect(
              find.byType(ImageFiltered),
              findsNothing,
              reason: 'This template must not use ImageFiltered.',
            );
          }

          expect(
            tester.takeException(),
            isNull,
            reason: 'Unexpected exception for ${testCase.template}.',
          );
        }
      },
    );

    testWidgets('info bar shows product price only once', (tester) async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: PlaybackScreen(
          items: const <PlaybackPlanItem>[],
          baseDirectory: '/unused',
          catalogItems: const [
            CatalogDisplayItem(
              name: 'Info product',
              priceText: '75 MAD',
              originalPriceText: '100 MAD',
              badgeText: 'Offer',
              imagePath: '/unused/info.jpg',
            ),
          ],
          storeSettings: const StoreDisplaySettings(
            displayTemplate: StoreDisplayTemplate.infoBar,
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('75 MAD'), findsOneWidget);
      expect(find.text('100 MAD'), findsOneWidget);
      expect(find.text('Offer'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows weather overlay without hiding exit control', (tester) async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: PlaybackScreen(
          items: [_item('weather', durationMs: null)],
          baseDirectory: '/unused',
          weatherSnapshot: WeatherSnapshot(
            cityId: 'rabat', cityName: 'rabat', temperatureC: 21,
            symbolCode: 'cloudy', updatedAt: DateTime(2026, 12, 28, 10),
          ),
          itemBuilder: (item, onFinished) => const ColoredBox(color: Colors.black),
        ),
      ));
      await tester.pump();
      expect(find.textContaining('21°C'), findsOneWidget);
      expect(find.textContaining('MET Norway'), findsNothing);
      await tester.tap(find.byType(GestureDetector).last);
      await tester.pump();
      expect(find.text('خروج'), findsOneWidget);
    });

    testWidgets('places store name at the top and keeps temperature LTR',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: PlaybackScreen(
          items: [_item('top-name', durationMs: null)],
          baseDirectory: '/unused',
          storeSettings: const StoreDisplaySettings(
            storeName: 'متجر النور',
            showStoreName: true,
            showClock: false,
          ),
          prayerCity: MoroccanCity.byId('casablanca'),
          weatherSnapshot: WeatherSnapshot(
            cityId: 'rabat',
            cityName: 'rabat',
            temperatureC: 15,
            symbolCode: 'cloudy',
            updatedAt: DateTime(2026, 12, 28, 10),
          ),
          itemBuilder: (item, onFinished) =>
              const ColoredBox(color: Colors.black),
        ),
      ));
      await tester.pump();

      final name = find.text('متجر النور');
      final temperature = find.text('15°C');
      expect(name, findsOneWidget);
      expect(temperature, findsOneWidget);
      expect(tester.getTopLeft(name).dy, lessThan(100));
      expect(
        tester.getCenter(name).dx,
        lessThan(tester.view.physicalSize.width /
            tester.view.devicePixelRatio / 2),
      );
      expect(
        tester.widget<Text>(temperature).textDirection,
        TextDirection.ltr,
      );

      await tester.tapAt(const Offset(20, 120));
      await tester.pump();
      expect(find.text('خروج'), findsOneWidget);
    });

    testWidgets('shows next prayer with Hijri date in the top bar when enabled',
        (tester) async {
      final city = MoroccanCity.byId('casablanca')!;
      final now = DateTime(2026, 12, 28, 0, 0);
      final next = MoroccanPrayerTimes.nextPrayer(city, now);
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: PlaybackScreen(
          items: [_item('prayer-display', durationMs: null)],
          baseDirectory: '/unused',
          storeSettings: const StoreDisplaySettings(
            showStoreName: false,
            showClock: true,
            showPrayerTimes: true,
          ),
          prayerCity: city,
          weatherSnapshot: WeatherSnapshot(
            cityId: 'rabat',
            cityName: 'rabat',
            temperatureC: 12,
            symbolCode: 'cloudy',
            updatedAt: DateTime(2026, 12, 28, 10),
          ),
          now: () => now,
          itemBuilder: (item, onFinished) =>
              const ColoredBox(color: Colors.black),
        ),
      ));
      await tester.pump();

      final prayerHeading = find.textContaining('الصلاة القادمة');
      final nextPrayerOverlay = find.textContaining(next.formattedTime);
      expect(prayerHeading, findsOneWidget);
      expect(nextPrayerOverlay, findsOneWidget);

      final prayerPanel = find.ancestor(
        of: nextPrayerOverlay,
        matching: find.byType(Column),
      ).first;
      final hijriDate = find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            RegExp(
              r'^\d{1,2} (محرم|صفر|ربيع الأول|ربيع الثاني|جمادى الأولى|جمادى الآخرة|رجب|شعبان|رمضان|شوال|ذو القعدة|ذو الحجة) \d{4}$',
            ).hasMatch(widget.data ?? ''),
      );
      expect(
        find.descendant(of: prayerPanel, matching: hijriDate),
        findsOneWidget,
        reason: 'The Hijri date must be grouped with the next prayer.',
      );
      expect(
        tester.getTopLeft(prayerHeading).dy,
        lessThan(100),
        reason: 'The next prayer heading belongs in the top bar.',
      );
      expect(
        tester.getTopLeft(nextPrayerOverlay).dy,
        lessThan(100),
        reason: 'The next prayer belongs in the top bar, not the bottom area.',
      );
    });

    testWidgets('Gregorian and Hijri dates keep day-month-year order in Arabic',
        (tester) async {
      final now = DateTime(2026, 12, 31, 12);
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: PlaybackScreen(
          items: [_item('date-order', durationMs: null)],
          baseDirectory: '/unused',
          storeSettings: const StoreDisplaySettings(
            showStoreName: false,
            showClock: true,
            showPrayerTimes: true,
            showGregorianDate: true,
            showHijriDate: true,
          ),
          prayerCity: MoroccanCity.byId('casablanca'),
          now: () => now,
          itemBuilder: (item, onFinished) =>
              const ColoredBox(color: Colors.black),
        ),
      ));
      await tester.pump();

      expect(find.text('الخميس'), findsOneWidget);
      expect(find.text('31 دجنبر 2026'), findsOneWidget);
      expect(find.text('21 رجب 1448'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'groups clock with Gregorian date and weather with city in the top bar, respecting visibility settings',
        (tester) async {
      final weather = WeatherSnapshot(
        cityId: 'rabat',
        cityName: 'rabat',
        temperatureC: 13,
        symbolCode: 'cloudy',
        updatedAt: DateTime(2026, 12, 28, 10),
      );
      final now = DateTime(2026, 12, 28, 10, 30);

      Future<void> pumpDisplay({
        required bool showClock,
        required bool showWeather,
        bool showGregorianDate = true,
      }) async {
        await tester.pumpWidget(MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: PlaybackScreen(
            items: [_item('clock-weather', durationMs: null)],
            baseDirectory: '/unused',
            storeSettings: StoreDisplaySettings(
              showStoreName: false,
              showClock: showClock,
              showPrayerTimes: false,
              showGregorianDate: showGregorianDate,
            ),
            weatherSnapshot: weather,
            showWeather: showWeather,
            now: () => now,
            itemBuilder: (item, onFinished) =>
                const ColoredBox(color: Colors.black),
          ),
        ));
        await tester.pump();
      }

      await pumpDisplay(showClock: true, showWeather: true);
      final city = find.text('الرباط');
      final temperature = find.text('13°C');
      final clock = find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            RegExp(r'^\d{2}:\d{2}$').hasMatch(widget.data ?? ''),
      );
      final weekday = find.text('الاثنين');
      final gregorianDate = find.text('28 دجنبر 2026');

      expect(city, findsOneWidget);
      expect(temperature, findsOneWidget);
      expect(clock, findsOneWidget);
      expect(weekday, findsOneWidget);
      expect(gregorianDate, findsOneWidget);

      final weatherPanel = find.ancestor(
        of: city,
        matching: find.byType(Column),
      ).first;
      final clockPanel = find.ancestor(
        of: clock,
        matching: find.byType(Column),
      ).first;
      expect(
        find.descendant(of: weatherPanel, matching: temperature),
        findsOneWidget,
      );
      expect(find.descendant(of: clockPanel, matching: weekday), findsOneWidget);
      expect(
        find.descendant(of: clockPanel, matching: gregorianDate),
        findsOneWidget,
      );
      expect(find.descendant(of: weatherPanel, matching: clock), findsNothing);
      expect(find.descendant(of: clockPanel, matching: city), findsNothing);
      expect(find.textContaining('MET Norway'), findsNothing);
      for (final overlay in [city, temperature, clock, weekday, gregorianDate]) {
        expect(
          tester.getTopLeft(overlay).dy,
          lessThan(100),
          reason: 'All store information must remain in the top bar.',
        );
      }

      await pumpDisplay(showClock: false, showWeather: true);
      expect(find.text('الرباط'), findsOneWidget);
      expect(find.text('13°C'), findsOneWidget);
      expect(clock, findsNothing);
      expect(weekday, findsNothing);
      expect(gregorianDate, findsNothing);

      await pumpDisplay(showClock: true, showWeather: false);
      expect(clock, findsOneWidget);
      expect(weekday, findsOneWidget);
      expect(gregorianDate, findsOneWidget);
      expect(find.text('الرباط'), findsNothing);
      expect(find.text('13°C'), findsNothing);
      expect(find.textContaining('MET Norway'), findsNothing);

      await pumpDisplay(
        showClock: true,
        showWeather: false,
        showGregorianDate: false,
      );
      expect(clock, findsOneWidget);
      expect(weekday, findsNothing);
      expect(gregorianDate, findsNothing);
    });

    testWidgets('exit button starts hidden, appears on tap, and pops playback',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PlaybackScreen(
                          items: [_item('exit-image', durationMs: null)],
                          baseDirectory: '/unused/injected/base',
                          itemBuilder: (item, onFinished) => Center(
                            child: Text(item.assetId),
                          ),
                        ),
                      ),
                    );
                  },
                  child: const Text('Open playback'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open playback'));
      await tester.pumpAndSettle();

      expect(find.text('خروج'), findsNothing);

      await tester.tap(find.text('exit-image'));
      await tester.pump();

      expect(find.text('خروج'), findsOneWidget);

      await tester.tap(find.text('خروج'));
      await tester.pumpAndSettle();

      expect(find.text('Open playback'), findsOneWidget);
      expect(find.text('exit-image'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'scales playback product name font to the horizontal surface',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(MaterialApp(
          home: PlaybackScreen(
            items: const <PlaybackPlanItem>[],
            baseDirectory: '/unused',
            catalogItems: const [
              CatalogDisplayItem(
                name: 'Scaled product',
                priceText: '90 MAD',
                imagePath: null,
              ),
            ],
            storeSettings: const StoreDisplaySettings(
              displayDirection: 'horizontal',
              productNameBar: ProductInfoBarSettings(scale: 1.6),
            ),
          ),
        ));
        await tester.pump();

        final productName = find.text('Scaled product');
        expect(productName, findsOneWidget);
        final paragraph = tester.renderObject<RenderParagraph>(productName);
        expect(paragraph.text.style?.fontSize, closeTo(22.8, 0.01));
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets('catalog playback surface fills the complete screen',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(MaterialApp(
        home: PlaybackScreen(
          items: const <PlaybackPlanItem>[],
          baseDirectory: '/unused',
          catalogItems: const [
            CatalogDisplayItem(
              name: 'Surface product',
              priceText: '90 MAD',
              imagePath: null,
            ),
          ],
          storeSettings: const StoreDisplaySettings(
            displayDirection: 'horizontal',
          ),
        ),
      ));
      await tester.pump();

      final surface = find.byKey(const ValueKey('playback-display-surface'));
      expect(surface, findsOneWidget);
      expect(tester.getSize(surface), const Size(390, 844));
      expect(tester.takeException(), isNull);
    });

    testWidgets('playback requests configured orientations and restores defaults',
        (tester) async {
      final orientationCalls = <List<DeviceOrientation>>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          orientationCalls.add(
            (call.arguments as List)
                .map((value) => DeviceOrientation.values.firstWhere(
                      (orientation) => orientation.toString() == value,
                    ))
                .toList(),
          );
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      Future<void> verifyDirection(
        String direction,
        List<DeviceOrientation> expectedOrientations,
      ) async {
        orientationCalls.clear();
        await tester.pumpWidget(MaterialApp(
          home: PlaybackScreen(
            items: const <PlaybackPlanItem>[],
            baseDirectory: '/unused',
            catalogItems: const [
              CatalogDisplayItem(
                name: 'Orientation product',
                priceText: '90 MAD',
                imagePath: null,
              ),
            ],
            storeSettings: StoreDisplaySettings(displayDirection: direction),
          ),
        ));
        await tester.pump();

        expect(orientationCalls, [expectedOrientations]);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(orientationCalls, [expectedOrientations, <DeviceOrientation>[]]);
      }

      await verifyDirection(
        'horizontal',
        const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ],
      );
      await verifyDirection(
        'vertical',
        const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
        ],
      );
    });
  });
}
