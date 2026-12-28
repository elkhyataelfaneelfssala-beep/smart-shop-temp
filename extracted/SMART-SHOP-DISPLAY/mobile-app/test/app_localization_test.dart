import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/core/display/playback_plan.dart';
import '../lib/core/display/playback_screen.dart';
import '../lib/main.dart';

Widget _app() => const SmartShopDisplayApp();

Future<void> _scrollUntilVisible(
  WidgetTester tester,
  Finder finder, {
  double scrollDelta = 300,
}) async {
  final dashboardList = find.descendant(
    of: find.byType(ListView),
    matching: find.byType(Scrollable),
  ).first;
  expect(dashboardList, findsOneWidget);
  await tester.scrollUntilVisible(
    finder,
    scrollDelta,
    scrollable: dashboardList,
  );
  await tester.pumpAndSettle();
}


void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('defaults to Arabic and applies RTL to the dashboard',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('المنتجات'));
    await tester.pumpAndSettle();
    expect(find.text('لغة التطبيق'), findsOneWidget);
    await _scrollUntilVisible(tester, find.text('كتالوج المنتجات'));
    expect(find.text('كتالوج المنتجات'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('كتالوج المنتجات'))),
        TextDirection.rtl);
    await _scrollUntilVisible(tester, find.text('قميص رجالي'));
    expect(find.text('قميص رجالي'), findsOneWidget);
    expect(find.textContaining('149.00 MAD'), findsOneWidget);
    expect(find.textContaining('قبل التخفيض 180.00'), findsOneWidget);
  });

  testWidgets('switches French and English immediately with LTR direction',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.tap(find.text('الإعدادات'));
    await tester.tap(find.text('المنتجات'));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Français'));
    await tester.pumpAndSettle();
    expect(find.text('Langue de l’application'), findsOneWidget);
    await _scrollUntilVisible(tester, find.text('Catalogue des produits'));
    expect(find.text('Catalogue des produits'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('Catalogue des produits'))),
        TextDirection.ltr);
    expect(find.textContaining('149.00 MAD'), findsOneWidget);
    expect(find.textContaining('Avant remise 180.00'), findsOneWidget);

    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(
      tester,
      find.text('English'),
      scrollDelta: -300,
    );
    await tester.tap(find.text('المنتجات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('App language'), findsOneWidget);
    await _scrollUntilVisible(tester, find.text('Product catalog'));
    expect(find.text('Product catalog'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('Product catalog'))),
        TextDirection.ltr);
    expect(find.textContaining('149.00 MAD'), findsOneWidget);
    expect(find.textContaining('Before discount 180.00'), findsOneWidget);
  });

  testWidgets('returns to Arabic and restores RTL direction',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.tap(find.text('الإعدادات'));
    await tester.tap(find.text('المنتجات'));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Français'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العربية'));
    await tester.pumpAndSettle();

    await _scrollUntilVisible(tester, find.text('كتالوج المنتجات'));
    expect(find.text('كتالوج المنتجات'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('كتالوج المنتجات'))),
        TextDirection.rtl);
  });

  testWidgets('restores the saved French language after app recreation',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.tap(find.text('الإعدادات'));
    await tester.tap(find.text('المنتجات'));
    await tester.tap(find.text('الإعدادات'));
    await tester.tap(find.text('المنتجات'));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Français'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('Catalogue des produits'));
    expect(find.text('Catalogue des produits'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await _scrollUntilVisible(tester, find.text('Catalogue des produits'));
    expect(find.text('Catalogue des produits'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('Catalogue des produits'))),
        TextDirection.ltr);
  });

  testWidgets('product edit dialog follows the selected language direction',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.tap(find.text('الإعدادات'));
    await tester.tap(find.text('المنتجات'));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Français'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('قميص رجالي'));
    await tester.tap(find.text('قميص رجالي'));
    await tester.pumpAndSettle();

    expect(find.text('Modifier le produit'), findsOneWidget);
    expect(Directionality.of(tester.element(find.byType(TextField).first)),
        TextDirection.ltr);
    expect(find.text('Nom du produit'), findsOneWidget);
    expect(find.text('Prix avant remise'), findsOneWidget);
  });

  testWidgets('playback screen inherits LTR and translates exit and empty state',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('fr'),
      supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        body: Builder(builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => PlaybackScreen(
              items: const [
                PlaybackPlanItem(
                  assetId: 'asset-test',
                  position: 0,
                  mediaType: PlaybackMediaType.image,
                  filePath: 'unused.jpg',
                  durationMs: null,
                ),
              ],
              baseDirectory: '/unused',
              itemBuilder: (item, onFinished) => const Center(child: Text('media')),
            ),
          )),
          child: const Text('open'),
        )),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(Directionality.of(tester.element(find.text('media'))), TextDirection.ltr);
    await tester.tap(find.text('media'));
    await tester.pump();
    expect(find.text('Quitter'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('Quitter'))), TextDirection.ltr);

    await tester.tap(find.text('Quitter'));
    await tester.pumpAndSettle();
    expect(find.text('media'), findsNothing);

    await tester.pumpWidget(MaterialApp(
      key: const ValueKey('empty-playback-app'),
      locale: const Locale('fr'),
      supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const PlaybackScreen(items: [], baseDirectory: '/unused'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Aucune liste de lecture active'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('Aucune liste de lecture active'))),
        TextDirection.ltr);
  });

  testWidgets('playback empty state is translated in Arabic and English',
      (tester) async {
    for (final entry in const [
      (Locale('ar'), 'لا توجد قائمة عرض نشطة', TextDirection.rtl),
      (Locale('en'), 'There is no active playlist', TextDirection.ltr),
    ]) {
      await tester.pumpWidget(MaterialApp(
        locale: entry.$1,
        supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const PlaybackScreen(items: [], baseDirectory: '/unused'),
      ));
      await tester.pumpAndSettle();
      expect(find.text(entry.$2), findsOneWidget);
      expect(Directionality.of(tester.element(find.text(entry.$2))), entry.$3);
    }
  });
}
