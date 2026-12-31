import 'package:shared_preferences/shared_preferences.dart';
import '../display/legacy_display_preferences_migration.dart';
import 'weather_api_client.dart';
import 'weather_location_service.dart';
import 'weather_models.dart';

class WeatherRepository {
  WeatherRepository({required this.preferences, WeatherApiClient? api, WeatherLocationService? location})
      : _api = api ?? WeatherApiClient(), _location = location ?? WeatherLocationService();

  static const enabledKey = 'smart_shop_display_weather_enabled_v1';
  static const cityKey = 'smart_shop_display_weather_city_v1';
  static const cacheKey = 'smart_shop_display_weather_cache_v1';
  final SharedPreferences preferences;
  final WeatherApiClient _api;
  final WeatherLocationService _location;

  bool get isEnabled => LegacyDisplayPreferencesMigration.readBool(preferences, enabledKey, fallback: true);
  String? get selectedCityId => LegacyDisplayPreferencesMigration.readString(preferences, cityKey);
  MoroccanCity get selectedCity => MoroccanCity.byId(selectedCityId) ?? MoroccanCity.cities.first;
  WeatherSnapshot? get cached {
    final raw = LegacyDisplayPreferencesMigration.readString(preferences, cacheKey);
    if (raw == null) return null;
    try { return WeatherSnapshot.decode(raw); } catch (_) { return null; }
  }

  Future<void> setEnabled(bool value) async { await preferences.setBool(enabledKey, value); }

  Future<void> selectCity(MoroccanCity city) async {
    await preferences.setString(cityKey, city.id);
  }

  Future<WeatherSnapshot?> initialize() async {
    var city = MoroccanCity.byId(selectedCityId);
    if (city == null) {
      try { city = await _location.detectMoroccanCity(); } catch (_) {}
      city ??= MoroccanCity.cities.first;
      await preferences.setString(cityKey, city.id);
    }
    final snapshot = cached;
    if (snapshot == null || snapshot.cityId != city.id ||
        DateTime.now().difference(snapshot.updatedAt) >= const Duration(hours: 4)) {
      try { return await refresh(city); } catch (_) { return snapshot; }
    }
    return snapshot;
  }

  Future<WeatherSnapshot> refresh([MoroccanCity? city]) async {
    final selected = city ?? selectedCity;
    final result = await _api.fetch(selected);
    await preferences.setString(cacheKey, result.encode());
    return result;
  }

  void dispose() { _api.close(); _location.close(); }
}
