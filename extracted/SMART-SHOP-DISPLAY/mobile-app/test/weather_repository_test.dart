import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_shop_display/core/weather/weather_api_client.dart';
import 'package:smart_shop_display/core/weather/weather_location_service.dart';
import 'package:smart_shop_display/core/weather/weather_models.dart';
import 'package:smart_shop_display/core/weather/weather_repository.dart';

class _FakeApi extends WeatherApiClient {
  _FakeApi(this.result);
  final WeatherSnapshot result;
  int calls = 0;
  @override
  Future<WeatherSnapshot> fetch(MoroccanCity city) async { calls++; return result; }
  @override
  void close() {}
}
class _FakeLocation extends WeatherLocationService {
  _FakeLocation(this.city);
  final MoroccanCity? city;
  int calls = 0;
  @override
  Future<MoroccanCity?> detectMoroccanCity() async { calls++; return city; }
  @override
  void close() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const forecast = WeatherSnapshot(cityId:'rabat',cityName:'rabat',temperatureC:22,symbolCode:'clear',updatedAt:DateTime(2026,12,28,10));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('detects the city only when no saved city exists and persists it', () async {
    final prefs = await SharedPreferences.getInstance();
    final location = _FakeLocation(MoroccanCity.byId('rabat'));
    final api = _FakeApi(forecast);
    final repository = WeatherRepository(preferences:prefs,api:api,location:location);
    await repository.initialize();
    expect(location.calls, 1);
    expect(prefs.getString(WeatherRepository.cityKey), 'rabat');
    repository.dispose();
  });

  test('does not replace a manually selected city with IP detection', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(WeatherRepository.cityKey,'fes');
    final location = _FakeLocation(MoroccanCity.byId('rabat'));
    final api = _FakeApi(forecast);
    final repository = WeatherRepository(preferences:prefs,api:api,location:location);
    await repository.initialize();
    expect(location.calls, 0);
    expect(repository.selectedCity.id, 'fes');
    repository.dispose();
  });

  test('persists the last successful response and independent visibility', () async {
    final prefs = await SharedPreferences.getInstance();
    final api = _FakeApi(forecast);
    final repository = WeatherRepository(preferences:prefs,api:api,location:_FakeLocation(null));
    await repository.selectCity(MoroccanCity.byId('rabat')!);
    await repository.setEnabled(false);
    await repository.refresh();
    expect(repository.isEnabled, isFalse);
    expect(repository.cached!.temperatureC, 22);
    expect(prefs.getString(WeatherRepository.cacheKey), isNotNull);
    repository.dispose();
  });
}
