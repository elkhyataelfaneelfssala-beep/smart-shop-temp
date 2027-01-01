import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../lib/core/display/store_display_settings.dart';

import '../lib/core/display/active_playlist_playback_loader.dart';
import '../lib/core/localization/app_translations.dart';
import '../lib/main.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget buildDashboard() => MaterialApp(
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
            items: const [],
          ),
        ),
      );

  Future<void> openProductBarEditor(WidgetTester tester) async {
    final styleCard = find.byKey(const ValueKey('home-card-style'));
    final homeSection = find.byKey(
      const PageStorageKey<String>('home-section'),
    );
    final homeList = find.descendant(
      of: homeSection,
      matching: find.byType(Scrollable),
    ).first;

    await tester.scrollUntilVisible(
      styleCard,
      300,
      scrollable: homeList,
    );
    await tester.pumpAndSettle();
    await tester.tap(styleCard);
    await tester.pumpAndSettle();
  }

  testWidgets('shows four named navigation sections and switches between them',
      (tester) async {
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();

    expect(find.text('الرئيسية'), findsOneWidget);
    expect(find.text('العرض'), findsOneWidget);
    expect(find.text('متجري'), findsOneWidget);
    expect(find.text('الإعدادات'), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.byKey(const ValueKey('home-card-products')), findsOneWidget);

    await tester.tap(find.byType(NavigationDestination).at(1));
    await tester.pumpAndSettle();
    expect(find.text('محتوى العرض'), findsOneWidget);
    expect(find.byKey(const ValueKey('display-open-products')), findsNothing);
    expect(find.byKey(const ValueKey('display-open-media')), findsNothing);

    await tester.tap(find.byType(NavigationDestination).at(2));
    await tester.pumpAndSettle();
    expect(find.text('متجري'), findsWidgets);

    await tester.tap(find.byType(NavigationDestination).at(3));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('store-type-settings-entry')), findsNothing);
    final settingsScroll = find.descendant(
      of: find.byKey(const PageStorageKey('settings-section')),
      matching: find.byType(Scrollable),
    ).first;
    final topBarSelector = find.byKey(const ValueKey('top-bar-style-selector'));
    await tester.scrollUntilVisible(topBarSelector, 300, scrollable: settingsScroll);
    await tester.pumpAndSettle();
    expect(topBarSelector, findsOneWidget);

    await tester.tap(find.byType(NavigationDestination).at(1));
    await tester.pumpAndSettle();
    expect(find.text('تشغيل العرض'), findsOneWidget);
  });

  testWidgets('home exposes exactly four actions including marquee and routes content into three tabs', (tester) async {
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home-card-products')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-card-content')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-card-style')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-card-marquee')), findsOneWidget);
    expect(find.text('نص يتحرك أسفل شاشة العرض'), findsOneWidget);
    expect(find.text('تشغيل العرض'), findsNothing);

    final manageContentCard = find.byKey(const ValueKey('home-card-content'));
    await tester.ensureVisible(manageContentCard);
    await tester.pumpAndSettle();
    await tester.tap(manageContentCard);
    await tester.pumpAndSettle();
    expect(find.text('المنتجات'), findsOneWidget);
    expect(find.text('الفيديوهات والوسائط'), findsOneWidget);
    expect(find.text('قوائم العرض'), findsOneWidget);
  });


  testWidgets('display section contains no duplicate product or media management entry points',
      (tester) async {
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();

    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    expect(find.text('محتوى العرض'), findsOneWidget);
    expect(find.byKey(const ValueKey('display-open-products')), findsNothing);
    expect(find.byKey(const ValueKey('display-open-media')), findsNothing);
    expect(find.byKey(const ValueKey('home-card-products')), findsNothing);
    expect(find.byKey(const ValueKey('home-card-media')), findsNothing);
  });

  testWidgets('store name field keeps its entered value when changing sections',
      (tester) async {
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();

    await tester.tap(find.byType(NavigationDestination).at(2));
    await tester.pumpAndSettle();
    final field = find.byType(TextField).first;
    await tester.enterText(field, 'متجر الاختبار');

    await tester.tap(find.byType(NavigationDestination).at(0));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NavigationDestination).at(2));
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'متجر الاختبار');
  });
  testWidgets('home removes Firebase and paired-screen cards and shows preview',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_store_name_v1': 'متجر الاختبار',
      'smart_shop_display_products_v1':
          '[{"name":"منتج حقيقي","price":70,"currency":"MAD","imagePaths":[]}]',
    });
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();

    expect(find.text('Firebase'), findsNothing);
    expect(find.text('الشاشات'), findsNothing);
    expect(find.text('لا توجد شاشة مقترنة بعد'), findsNothing);
    expect(find.byKey(const ValueKey('home-display-preview-tap-target')), findsOneWidget);
    expect(find.text('متجر الاختبار'), findsWidgets);
    expect(find.text('منتج حقيقي'), findsOneWidget);
    expect(find.text('70 درهم'), findsOneWidget);
  });

  testWidgets('changing display template updates the home preview immediately',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_template_v1': 'full_screen',
      'smart_shop_display_products_v1':
          '[{"name":"Preview item","price":75,"currency":"MAD","imagePaths":["/unused/preview.jpg"]}]',
    });
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();

    final image = find.byKey(const ValueKey('home-preview-image'));
    expect(image, findsOneWidget);
    expect(tester.widget<Image>(image).fit, BoxFit.cover);

    await tester.tap(find.byType(NavigationDestination).at(1));
    await tester.pumpAndSettle();
    final settingsScroll = find.descendant(
      of: find.byKey(const PageStorageKey('display-section')),
      matching: find.byType(Scrollable),
    ).first;
    final selector = find.byKey(const ValueKey('display-template-selector'));
    await tester.scrollUntilVisible(selector, 300, scrollable: settingsScroll);
    await tester.pumpAndSettle();
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('خلفية ضبابية').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('الرئيسية'));
    await tester.pumpAndSettle();
    expect(tester.widget<Image>(image).fit, BoxFit.contain);
    expect(find.byType(ImageFiltered), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('My Store owns store identity and settings contain no template or identity controls', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();

    await tester.tap(find.byType(NavigationDestination).at(2));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('اختيار الشعار من المعرض'), findsOneWidget);
    expect(find.text('نوع النشاط'), findsOneWidget);

    await tester.tap(find.byType(NavigationDestination).at(3));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('display-template-selector')), findsNothing);
    expect(find.byKey(const ValueKey('store-type-settings-entry')), findsNothing);
    final settingsScroll = find.descendant(
      of: find.byKey(const PageStorageKey('settings-section')),
      matching: find.byType(Scrollable),
    ).first;
    final marqueeField = find.byKey(const ValueKey('marquee-text-field'));
    await tester.scrollUntilVisible(marqueeField, 300, scrollable: settingsScroll);
    await tester.pumpAndSettle();
    expect(marqueeField, findsOneWidget);
    final topBarSelector = find.byKey(const ValueKey('top-bar-style-selector'));
    await tester.scrollUntilVisible(topBarSelector, 300, scrollable: settingsScroll);
    await tester.pumpAndSettle();
    expect(topBarSelector, findsOneWidget);
    expect(find.byKey(const ValueKey('home-card-marquee')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('display settings persist duration, orientation and top bar styles', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();
    await tester.tap(find.byType(NavigationDestination).at(3));
    await tester.pumpAndSettle();

    final settingsScroll = find.descendant(
      of: find.byKey(const PageStorageKey('settings-section')),
      matching: find.byType(Scrollable),
    ).first;
    final topBarSelector = find.byKey(const ValueKey('top-bar-style-selector'));
    await tester.scrollUntilVisible(topBarSelector, 300, scrollable: settingsScroll);
    await tester.pumpAndSettle();
    expect(topBarSelector, findsOneWidget);
    await tester.tap(topBarSelector);
    await tester.pumpAndSettle();
    expect(find.text('شفاف زجاجي'), findsWidgets);
    expect(find.text('ذهبي'), findsWidgets);
    expect(find.text('فضي'), findsWidgets);
    expect(find.text('أسود'), findsWidgets);
    expect(find.text('لون السمة'), findsWidgets);
    await tester.tap(find.text('ذهبي').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('home preview with no products shows store identity only',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_store_name_v1': 'متجر بلا منتجات',
      'smart_shop_display_products_v1': '[]',
    });
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();

    expect(find.text('معاينة شاشة العرض'), findsOneWidget);
    expect(find.text('متجر بلا منتجات'), findsWidgets);
    expect(find.text('قميص رجالي'), findsNothing);
    expect(find.text('سروال كلاسيكي'), findsNothing);
    expect(find.text('درهم'), findsNothing);
  });

  testWidgets('display is the only section that starts playback', (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1':
          '[{"name":"عنصر العرض","price":149,"currency":"MAD","imagePaths":[]}]',
    });
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();

    expect(find.text('تشغيل العرض'), findsNothing);
    await tester.tap(find.byType(NavigationDestination).at(1));
    await tester.pumpAndSettle();
    expect(find.text('تشغيل العرض'), findsOneWidget);
    expect(find.text('عنصر العرض'), findsOneWidget);
  });

  testWidgets('dashboard and product bar editor fit narrow, regular and wide phones',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1':
          '[{"name":"منتج الاختبار","price":70,"currency":"MAD","imagePaths":["/tmp/editor-test.jpg"]}]',
    });
    for (final size in [
      const Size(320, 640),
      const Size(390, 844),
      const Size(480, 960),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(buildDashboard());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Dashboard overflow at $size');

      await openProductBarEditor(tester);
      expect(find.text('تحرير موضع وحجم الشريطين'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'Editor overflow at $size');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('home preview editor controls do not overflow on narrow phones',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1':
          '[{"name":"منتج تجريبي","price":70,"currency":"MAD","imagePaths":["/tmp/editor-test.jpg"]}]',
    });
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();
    await tester.tap(find.text('الرئيسية'));
    await tester.pumpAndSettle();
    await openProductBarEditor(tester);
    expect(find.text('تحرير موضع وحجم الشريطين'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('product bar editor uses the device aspect ratio',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1':
          '[{"name":"منتج الاختبار","price":70,"currency":"MAD","imagePaths":["/tmp/editor-test.jpg"]}]',
    });
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();
    await openProductBarEditor(tester);

    final surface = find.byKey(const ValueKey('editor-display-surface'));
    expect(surface, findsOneWidget);
    expect(tester.getSize(surface).aspectRatio, closeTo(844 / 390, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('product bar editor shows active forbidden zones', (tester) async {
    const products = '[{"name":"منتج الاختبار","price":70,"currency":"MAD","imagePaths":["/tmp/editor-test.jpg"]}]';
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1': products,
    });
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();
    await openProductBarEditor(tester);

    expect(find.byKey(const ValueKey('editor-top-forbidden-zone')), findsOneWidget);
    expect(find.byKey(const ValueKey('editor-footer-forbidden-zone')), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1': products,
      'smart_shop_display_marquee_enabled_v1': true,
      'smart_shop_display_marquee_text_v1': 'عرض خاص اليوم',
    });
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();
    await openProductBarEditor(tester);

    expect(find.byKey(const ValueKey('editor-top-forbidden-zone')), findsOneWidget);
    expect(find.byKey(const ValueKey('editor-footer-forbidden-zone')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home preview follows device ratio and caps vertical height',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final direction in ['horizontal', 'vertical']) {
      SharedPreferences.setMockInitialValues({
        StoreDisplaySettings.displayDirectionKey: direction,
      });
      await tester.pumpWidget(buildDashboard());
      await tester.pumpAndSettle();

      final preview = find.byKey(
        const ValueKey('home-display-preview-tap-target'),
      );
      expect(preview, findsOneWidget);
      final previewSize = tester.getSize(preview);
      if (direction == 'horizontal') {
        expect(previewSize.aspectRatio, closeTo(844 / 390, 0.01));
      } else {
        expect(previewSize.height, lessThanOrEqualTo(190));
        expect(previewSize.aspectRatio, closeTo(390 / 844, 0.01));
      }
      expect(tester.takeException(), isNull);
      if (direction == 'horizontal') {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    }
  });
}
