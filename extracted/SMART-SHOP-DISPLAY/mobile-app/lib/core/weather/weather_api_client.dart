import 'dart:convert';
import 'dart:io';
import 'weather_models.dart';

class WeatherApiClient {
  WeatherApiClient({HttpClient? client, this.userAgent = 'SMART-SHOP-DISPLAY/0.1.0 (contact: support@smartshopdisplay.app)'}) : _client = client ?? HttpClient();
  final HttpClient _client;
  final String userAgent;

  Future<WeatherSnapshot> fetch(MoroccanCity city) async {
    final uri = Uri.https('api.met.no', '/weatherapi/locationforecast/2.0/compact', {
      'lat': city.latitude.toString(), 'lon': city.longitude.toString(),
    });
    final request = await _client.getUrl(uri).timeout(const Duration(seconds: 12));
    request.headers.set(HttpHeaders.userAgentHeader, userAgent);
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final response = await request.close().timeout(const Duration(seconds: 15));
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw const HttpException('Weather unavailable');
    }
    final root = jsonDecode(await response.transform(utf8.decoder).join()) as Map<String, dynamic>;
    final properties = root['properties'] as Map<String, dynamic>;
    final series = properties['timeseries'] as List<dynamic>;
    if (series.isEmpty) throw const FormatException('Empty forecast');
    final first = series.first as Map<String, dynamic>;
    final data = first['data'] as Map<String, dynamic>;
    final instant = data['instant'] as Map<String, dynamic>;
    final details = instant['details'] as Map<String, dynamic>;
    final next = (data['next_1_hours'] ?? data['next_6_hours'] ?? data['next_12_hours']) as Map<String, dynamic>?;
    final summary = next?['summary'] as Map<String, dynamic>?;
    final temperature = details['air_temperature'];
    final symbol = summary?['symbol_code'];
    if (temperature is! num || symbol is! String) throw const FormatException('Invalid forecast');
    return WeatherSnapshot(
      cityId: city.id, cityName: city.id, temperatureC: temperature.toDouble(),
      symbolCode: symbol.split('_').first, updatedAt: DateTime.now(),
    );
  }

  void close() => _client.close(force: true);
}
