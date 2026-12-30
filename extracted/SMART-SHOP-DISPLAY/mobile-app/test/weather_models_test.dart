import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/weather/weather_models.dart';

void main() {
  test('includes the required Moroccan cities with stable coordinates', () {
    expect(MoroccanCity.cities.map((city) => city.id), containsAll([
      'casablanca','rabat','marrakech','agadir','tangier','fes','meknes',
      'oujda','kenitra','tetouan','laayoune','dakhla',
    ]));
    expect(MoroccanCity.byId('rabat')!.latitude, closeTo(34.0209, 0.0001));
  });

  test('round-trips the last successful weather snapshot as JSON', () {
    final value = WeatherSnapshot(cityId:'rabat',cityName:'rabat',temperatureC:19.5,symbolCode:'cloudy',updatedAt:DateTime.utc(2026,12,28,10));
    final restored = WeatherSnapshot.decode(value.encode());
    expect(restored.cityId, 'rabat');
    expect(restored.temperatureC, 19.5);
    expect(restored.symbolCode, 'cloudy');
    expect(restored.updatedAt.toUtc(), DateTime.utc(2026,12,28,10));
  });

  test('rejects malformed cached weather JSON', () {
    expect(() => WeatherSnapshot.decode('{"cityId":4}'), throwsFormatException);
  });
}
