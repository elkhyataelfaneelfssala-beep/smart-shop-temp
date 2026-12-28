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
    expect(find.text('المنتجات'), findsOneWidget);
    expect(find.text('الإعدادات'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('navigation-display')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('استيراد صور للعرض'),
      300,
      scrollable: find.descendant(
        of: find.byKey(const PageStorageKey('display-section')),
        matching: find.byType(Scrollable),
      ).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('استيراد صور للعرض'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('navigation-products')));
    await tester.pumpAndSettle();
    expect(find.text('كتالوج المنتجات'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('navigation-settings')));
    await tester.pumpAndSettle();
    expect(find.text('شعار المحل'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('navigation-home')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('تشغيل قائمة العرض النشطة'),
      300,
      scrollable: find.descendant(
        of: find.byKey(const PageStorageKey('home-section')),
        matching: find.byType(Scrollable),
      ).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('تشغيل قائمة العرض النشطة'), findsOneWidget);
  });

  testWidgets('add product action is only available in products section',
      (tester) async {
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();

    expect(find.byType(FloatingActionButton), findsNothing);
    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsNothing);

    await tester.tap(find.text('المنتجات'));
    await tester.pumpAndSettle();
    expect(find.text('إضافة منتج'), findsOneWidget);
  });

  testWidgets('store name field keeps its entered value when changing sections',
      (tester) async {
    await tester.pumpWidget(buildDashboard());
    await tester.pumpAndSettle();

    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();
    final field = find.byType(TextField).first;
    await tester.enterText(field, 'متجر الاختبار');

    await tester.tap(find.text('الرئيسية'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'متجر الاختبار');
  });
}
