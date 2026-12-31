import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/core/display/playback_plan.dart';
import '../lib/core/localization/app_translations.dart';
import '../lib/core/display/playback_screen.dart';
import '../lib/main.dart';

Widget _app() => const SmartShopDisplayApp();

Future<void> _scrollUntilVisible(
  WidgetTester tester,
  Finder finder, {
  double scrollDelta = 300,
}) async {
  final isProduct = finder.toString().contains('Produit test') ||
      finder.toString().contains('منتج') ||
      finder.toString().contains('Classic shirt');
  if (isProduct) {
    await tester.tap(find.byType(NavigationDestination).first);
    await tester.pumpAndSettle();
    final productsCard = find.byKey(const ValueKey('home-card-content'));
    final homeList = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      productsCard,
      scrollDelta,
      scrollable: homeList,
    );
    await tester.pumpAndSettle();
    await tester.tap(productsCard);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Produits'));
    await tester.pumpAndSettle();
  }
  final productsSection = find.byKey(
    PageStorageKey<String>(
      isProduct ? 'products-library-section' : 'display-section',
    ),
  );
  final dashboardList = find.descendant(
    of: productsSection,
    matching: find.byType(Scrollable),
  ).first;
  expect(productsSection, findsOneWidget);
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
    SharedPreferences.setMockInitialValues({
      'smart_shop_display_products_v1': '[{"name":"Produit test","price":180,"currency":"MAD","promoPrice":149}]',
      'smart_shop_display_store_type_v1': 'other',
      'smart_shop_display_store_type_selection_completed_v1': true,
    });
  });

  testWidgets('defaults to Arabic and applies RTL to the dashboard',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();
    expect(find.text('لغة التطبيق'), findsOneWidget);

    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('محتوى العرض'));
    expect(find.text('محتوى العرض'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('محتوى العرض'))),
        TextDirection.rtl);
    await _scrollUntilVisible(tester, find.text('Produit test'));
    expect(find.text('Produit test'), findsOneWidget);
    expect(find.text('149 درهم'), findsOneWidget);
    expect(find.text('180 درهم'), findsOneWidget);
  });

  testWidgets('switches French and English immediately with LTR direction',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Français'));
    await tester.pumpAndSettle();
    expect(find.text('Langue de l’application'), findsOneWidget);

    await tester.tap(find.text('Affichage'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('Contenu de l’affichage'));
    expect(find.text('Contenu de l’affichage'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('Contenu de l’affichage'))),
        TextDirection.ltr);
    expect(find.text('149 DH'), findsOneWidget);
    expect(find.text('180 DH'), findsOneWidget);

    await tester.tap(find.text('Paramètres'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('App language'), findsOneWidget);

    await tester.tap(find.text('Display'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('Display content'));
    expect(find.text('Display content'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('Display content'))),
        TextDirection.ltr);
    expect(find.text('149 DH'), findsOneWidget);
    expect(find.text('180 DH'), findsOneWidget);
  });

  testWidgets('returns to Arabic and restores RTL direction',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Français'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العربية'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('العرض'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('محتوى العرض'));
    expect(find.text('محتوى العرض'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('محتوى العرض'))),
        TextDirection.rtl);
  });

  testWidgets('restores the saved French language after app recreation',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Français'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Paramètres'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Affichage'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('Contenu de l’affichage'));
    expect(find.text('Contenu de l’affichage'), findsOneWidget);
    expect(Directionality.of(tester.element(find.text('Contenu de l’affichage'))),
        TextDirection.ltr);
  });

  testWidgets('product edit dialog follows the selected language direction',
      (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Français'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Affichage'));
    await tester.pumpAndSettle();
    await _scrollUntilVisible(tester, find.text('Produit test'));
    await tester.tap(find.text('Produit test'));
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

  test('every UI get() key has a real Arabic French and English translation',
      () {
    final usedKeys = <String>{};
    final literalGet = RegExp(r"\.get\s*\(\s*'([^']+)'\s*\)");
    final switchGet = RegExp(
      r"\.get\s*\(\s*switch\s*\([^)]*\)\s*\{([\s\S]*?)\}\s*\)",
    );
    final anyGet = RegExp(r"\.get\s*\(");
    final switchArmKey = RegExp(r"=>\s*'([^']+)'");
    final nonTranslationGet = RegExp(r"\b(?:p|_transport)\.get\s*\(");
    final dynamicSources = <String, RegExp>{
      '_productBadgeKey': RegExp(r"\.get\s*\(\s*_productBadgeKey\s*\("),
      'category.key': RegExp(r"\.get\s*\(\s*category\.key\b"),
      'type.translationKey': RegExp(r"\.get\s*\(\s*type\.translationKey\b"),
      'item.translationKey': RegExp(r"\.get\s*\(\s*item\.translationKey\b"),
      'weekdays[index]': RegExp(r"\.get\s*\(\s*weekdays\s*\["),
      'city.nameKey': RegExp(r"\.get\s*\(\s*city\.nameKey\b"),
      'c.nameKey': RegExp(r"\.get\s*\(\s*c\.nameKey\b"),
      'prayerKey(...)': RegExp(r"\.get\s*\(\s*prayerKey\s*\("),
      'switch (template)': RegExp(r"\.get\s*\(\s*switch\s*\(\s*template\s*\)"),
      'MoroccanCity.byId(...).nameKey': RegExp(r"\.get\s*\(\s*MoroccanCity\.byId\s*\("),
      '_prayerTranslationKey(...)': RegExp(r"\.get\s*\(\s*_prayerTranslationKey\s*\("),
    };
    final expectedSourceCounts = <String, int>{
      '_productBadgeKey': 4, 'category.key': 1, 'type.translationKey': 1,
      'item.translationKey': 1, 'weekdays[index]': 1, 'city.nameKey': 3,
      'c.nameKey': 1, 'prayerKey(...)': 1, 'switch (template)': 1,
      'MoroccanCity.byId(...).nameKey': 1, '_prayerTranslationKey(...)': 1,
    };
    final actualSourceCounts = <String, int>{
      for (final source in dynamicSources.keys) source: 0,
    };
    final dynamicKeys = <String>{
      'badgeOffer', 'badgeNew', 'badgeSold', 'badgeNone',
      'storeCategoryFood', 'storeCategoryClothing', 'storeCategoryHomeTech', 'storeCategoryOther',
      'storeTypeGroceryNew', 'storeTypeButcher', 'storeTypeProduceNew', 'storeTypeFishmonger',
      'storeTypeBakeryNew', 'storeTypeCafeNew', 'storeTypeRestaurantNew', 'storeTypeJuiceShop',
      'storeTypeSpicesNatural', 'storeTypeMensClothing', 'storeTypeWomensClothing',
      'storeTypeKidsClothing', 'storeTypeShoesBags', 'storeTypePerfumes', 'storeTypeJewelryWatches',
      'storeTypeOptical', 'storeTypeBarberMen', 'storeTypeBeautySalonWomen', 'storeTypeTailoring',
      'storeTypePhonesElectronics', 'storeTypePhoneRepair', 'storeTypeFurniture', 'storeTypeDecor',
      'storeTypeHomeGoods', 'storeTypeElectricalPlumbing', 'storeTypeBooksStationery',
      'storeTypeToys', 'storeTypeSports', 'storeTypePharmacy', 'storeTypeTravelTourism',
      'storeTypeCarRental', 'storeTypeRealEstate', 'storeTypeOther',
      'weekdayMonday', 'weekdayTuesday', 'weekdayWednesday', 'weekdayThursday',
      'weekdayFriday', 'weekdaySaturday', 'weekdaySunday',
      'weatherCityCasablanca', 'weatherCityRabat', 'weatherCityMarrakech', 'weatherCityAgadir',
      'weatherCityTangier', 'weatherCityFes', 'weatherCityMeknes', 'weatherCityOujda',
      'weatherCityKenitra', 'weatherCityTetouan', 'weatherCityLaayoune', 'weatherCityDakhla',
      'prayerFajr', 'prayerSunrise', 'prayerDhuhr', 'prayerAsr', 'prayerMaghrib', 'prayerIsha',
      'templateFullScreen', 'templateBlurredBackground', 'templateInfoBar',
    };
    var recognizedCalls = 0;
    var dynamicCallCount = 0;
    for (final entity in Directory('lib')
        .listSync(recursive: true, followLinks: false)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))) {
      final source = entity.readAsStringSync();
      final literalMatches = literalGet.allMatches(source).toList();
      final switchMatches = switchGet.allMatches(source).toList();
      final nonTranslationMatches = nonTranslationGet.allMatches(source).toList();
      recognizedCalls += literalMatches.length + switchMatches.length;
      usedKeys.addAll(literalMatches.map((match) => match.group(1)!));
      for (final match in switchMatches) {
        usedKeys.addAll(switchArmKey.allMatches(match.group(1)!).map((key) => key.group(1)!));
      }
      var fileDynamicCount = 0;
      for (final entry in dynamicSources.entries) {
        final count = entry.value.allMatches(source).length;
        actualSourceCounts[entry.key] = actualSourceCounts[entry.key]! + count;
        fileDynamicCount += count;
      }
      dynamicCallCount += fileDynamicCount;
      expect(
        anyGet.allMatches(source).length,
        literalMatches.length + switchMatches.length + nonTranslationMatches.length + fileDynamicCount,
        reason: 'Unclassified .get() call in ' + entity.path,
      );
    }
    for (final entry in expectedSourceCounts.entries) {
      expect(actualSourceCounts[entry.key], entry.value,
          reason: 'Unexpected dynamic call count for ' + entry.key);
    }
    expect(dynamicCallCount, 16, reason: 'Expected 16 known dynamic translation calls');
    usedKeys.addAll(dynamicKeys);
    expect(dynamicKeys.length, 69, reason: 'Expected 69 unique expanded dynamic keys');
    expect(usedKeys, isNotEmpty);
    expect(recognizedCalls, greaterThanOrEqualTo(usedKeys.length));
    for (final language in const ['ar', 'fr', 'en']) {
      final translations = AppTranslations(Locale(language));
      final missing = usedKeys.where((key) => !translations.hasTranslation(key)).toList()..sort();
      expect(missing, isEmpty,
          reason: 'Missing real ' + language + ' translations: ' + missing.join(', '));
      final fallback = switch (language) {
        'ar' => 'ترجمة غير متاحة',
        'fr' => 'Traduction indisponible',
        _ => 'Translation unavailable',
      };
      expect(usedKeys.where((key) => translations.get(key) == fallback), isEmpty,
          reason: 'Fallback text must never be visible in ' + language);
    }
  });

}
