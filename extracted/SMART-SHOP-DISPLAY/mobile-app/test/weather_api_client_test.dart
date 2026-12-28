import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/weather/weather_api_client.dart';
import 'package:smart_shop_display/core/weather/weather_models.dart';

void main() {
  test('constructs a client with an identifiable application user agent', () {
    final client = WeatherApiClient();
    expect(client.userAgent, contains('SMART-SHOP-DISPLAY/0.1.0'));
    expect(client.userAgent, contains('contact:'));
    client.close();
  });

  test('city coordinates are valid for the forecast request', () {
    for (final city in MoroccanCity.cities) {
      expect(city.latitude, inInclusiveRange(-90, 90));
      expect(city.longitude, inInclusiveRange(-180, 180));
    }
  });
}
