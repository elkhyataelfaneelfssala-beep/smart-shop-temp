import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_shop_display/core/localization/app_translations.dart';
import 'package:smart_shop_display/core/weather/weather_card.dart';
import 'package:smart_shop_display/core/weather/weather_models.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('weather card translates city and exposes independent toggle and refresh', (tester) async {
    var enabled = true;
    var refreshes = 0;
    MoroccanCity? selected;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('fr'),
      supportedLocales: AppTranslations.supportedLocales,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: WeatherCard(
        snapshot: WeatherSnapshot(cityId:'rabat',cityName:'rabat',temperatureC:18,symbolCode:'cloudy',updatedAt:DateTime(2026,12,28,10)),
        city: MoroccanCity.byId('rabat')!, enabled:true, loading:false,
        onEnabledChanged:(value)=>enabled=value,
        onRefresh:()=>refreshes++,
        onCityChanged:(value)=>selected=value,
      )),
    ));
    expect(find.text('Météo'), findsOneWidget);
    expect(find.textContaining('Rabat', findRichText: true), findsNWidgets(2));
    expect(find.textContaining('18°C', findRichText: true), findsOneWidget);
    expect(find.textContaining('MET Norway'), findsNothing);
    await tester.tap(find.text('Actualiser la météo'));
    expect(refreshes, 1);
    await tester.tap(find.byType(Switch));
    expect(enabled, isFalse);
    expect(selected, isNull);
  });
}
