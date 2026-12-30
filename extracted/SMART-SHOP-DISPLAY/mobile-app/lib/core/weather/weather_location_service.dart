import 'dart:convert';
import 'dart:io';
import 'weather_models.dart';

class WeatherLocationService {
  WeatherLocationService({HttpClient? client}) : _client = client ?? HttpClient();
  final HttpClient _client;

  Future<MoroccanCity?> detectMoroccanCity() async {
    final request = await _client.getUrl(Uri.https('ipwho.is', '/')).timeout(const Duration(seconds: 10));
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final response = await request.close().timeout(const Duration(seconds: 10));
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      return null;
    }
    final data = jsonDecode(await response.transform(utf8.decoder).join()) as Map<String, dynamic>;
    if (data['success'] != true || data['country_code'] != 'MA') return null;
    final raw = (data['city'] as String? ?? '').trim().toLowerCase();
    const aliases = <String, String>{
      'casablanca':'casablanca','rabat':'rabat','marrakech':'marrakech','marakech':'marrakech',
      'agadir':'agadir','tangier':'tangier','tanger':'tangier','fes':'fes','fez':'fes',
      'meknes':'meknes','oujda':'oujda','kenitra':'kenitra','kénitra':'kenitra',
      'tetouan':'tetouan','tétouan':'tetouan','laayoune':'laayoune','el aaiún':'laayoune',
      'dakhla':'dakhla',
    };
    return MoroccanCity.byId(aliases[raw]);
  }

  void close() => _client.close(force: true);
}
