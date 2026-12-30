import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/weather/weather_location_service.dart';
import 'package:smart_shop_display/core/weather/weather_models.dart';

void main() {
  test('provides a fixed in-app Moroccan city list for manual selection', () {
    expect(MoroccanCity.cities.length, greaterThanOrEqualTo(12));
    expect(MoroccanCity.byId('casablanca')!.nameKey, 'weatherCityCasablanca');
    expect(MoroccanCity.byId('dakhla')!.nameKey, 'weatherCityDakhla');
  });

  test('location service can be constructed without device location APIs', () {
    final service = WeatherLocationService();
    service.close();
    expect(MoroccanCity.byId('rabat'), isNotNull);
  });
}
