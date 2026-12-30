import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  testWidgets('shows four named navigation sections and switches between them',
      (tester) async {
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();

    expect(find.text('الرئيسية'), findsOneWidget);
    expect(find.text('العرض'), findsOneWidget);
    expect(find.text('متجري'), findsOneWidget);
    expect(find.text('الإعدادات'), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.text('المنتجات'), findsOneWidget);

    await tester.tap(find.byType(NavigationDestination).at(1));
    await tester.pumpAndSettle();
    expect(find.text('محتوى العرض'), findsOneWidget);
    expect(find.text('استيراد صور'), findsOneWidget);
    expect(find.text('إدارة المنتجات'), findsOneWidget);

    await tester.tap(find.byType(NavigationDestination).at(2));
    await tester.pumpAndSettle();
    expect(find.text('متجري'), findsWidgets);

    await tester.tap(find.byType(NavigationDestination).at(3));
    await tester.pumpAndSettle();
    expect(find.text('شعار المحل'), findsOneWidget);

    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    expect(find.text('تشغيل العرض'), findsOneWidget);
  });

  testWidgets('all four dashboard cards open their own independent sections', (tester) async {
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();

    final home_card_products = find.byKey(const ValueKey('home-card-products'));
    await tester.ensureVisible(home_card_products);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: home_card_products, matching: find.byType(InkWell)));
    await tester.pumpAndSettle();
    expect(find.text('لا توجد منتجات بعد. أضف أول منتج للبدء.'), findsOneWidget);
    expect(find.text('محتوى العرض'), findsNothing);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    final home_card_templates = find.byKey(const ValueKey('home-card-templates'));
    await tester.ensureVisible(home_card_templates);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: home_card_templates, matching: find.byType(InkWell)));
    await tester.pumpAndSettle();
    expect(find.text('قوالب العرض'), findsWidgets);
    expect(find.text('تغيير القالب من الإعدادات'), findsOneWidget);
    expect(find.text('محتوى العرض'), findsNothing);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    final home_card_media = find.byKey(const ValueKey('home-card-media'));
    await tester.ensureVisible(home_card_media);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: home_card_media, matching: find.byType(InkWell)));
    await tester.pumpAndSettle();
    expect(find.text('الفيديوهات والوسائط'), findsWidgets);
    expect(find.text('لا توجد وسائط بعد. أضف الصور من المعرض للبدء.'), findsOneWidget);
    expect(find.text('محتوى العرض'), findsNothing);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    final home_card_playlists = find.byKey(const ValueKey('home-card-playlists'));
    await tester.ensureVisible(home_card_playlists);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: home_card_playlists, matching: find.byType(InkWell)));
    await tester.pumpAndSettle();
    expect(find.text('قوائم العرض'), findsWidgets);
    expect(find.text('لا توجد قوائم بعد. أنشئ قائمة جديدة للبدء.'), findsOneWidget);
    expect(find.text('محتوى العرض'), findsNothing);
  });

  testWidgets('display section links to the single product and media management sections',
      (tester) async {
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();

    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    expect(find.text('محتوى العرض'), findsOneWidget);
    expect(find.text('إدارة المنتجات'), findsOneWidget);
    expect(find.text('الفيديوهات والوسائط'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('display-open-products')));
    await tester.pumpAndSettle();
    expect(find.text('لا توجد منتجات بعد. أضف أول منتج للبدء.'), findsOneWidget);
    expect(find.text('محتوى العرض'), findsNothing);
  });

  testWidgets('store name field keeps its entered value when changing sections',
      (tester) async {
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();

    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();
    final field = find.byType(TextField).first;
    await tester.enterText(field, 'متجر الاختبار');

    await tester.tap(find.byType(NavigationDestination).at(0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الإعدادات'));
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
    expect(find.text('معاينة شاشة العرض'), findsOneWidget);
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

    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();
    final settingsScroll = find.descendant(
      of: find.byKey(const PageStorageKey('settings-section')),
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

  testWidgets('home still exposes active display and display-content actions',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1':
          '[{"name":"عنصر العرض","price":149,"currency":"MAD","imagePaths":[]}]',
    });
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();

    expect(find.text('تشغيل العرض'), findsOneWidget);
    expect(find.text('قوائم العرض'), findsOneWidget);

    await tester.tap(find.text('تشغيل العرض'));
    await tester.pumpAndSettle();
    expect(find.text('عنصر العرض'), findsOneWidget);
  });

  testWidgets('dashboard and product bar editor fit narrow, regular and wide phones',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1':
          '[{"name":"منتج الاختبار","price":70,"currency":"MAD","imagePaths":[]}]',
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

      await tester.tap(find.byKey(const ValueKey('home-display-preview-tap-target')));
      await tester.pumpAndSettle();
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
          '[{"name":"منتج تجريبي","price":70,"currency":"MAD","imagePaths":[]}]',
    });
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();
    await tester.tap(find.text('الرئيسية'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-display-preview-tap-target')));
    await tester.pumpAndSettle();
    expect(find.text('تحرير موضع وحجم الشريطين'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

}
