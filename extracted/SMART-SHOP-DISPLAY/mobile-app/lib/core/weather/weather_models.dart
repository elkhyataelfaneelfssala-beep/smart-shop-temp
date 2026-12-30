import 'dart:convert';

class MoroccanCity {
  const MoroccanCity({required this.id, required this.nameKey, required this.latitude, required this.longitude});
  final String id;
  final String nameKey;
  final double latitude;
  final double longitude;

  static const cities = <MoroccanCity>[
    MoroccanCity(id:'casablanca',nameKey:'weatherCityCasablanca',latitude:33.5731,longitude:-7.5898),
    MoroccanCity(id:'rabat',nameKey:'weatherCityRabat',latitude:34.0209,longitude:-6.8416),
    MoroccanCity(id:'marrakech',nameKey:'weatherCityMarrakech',latitude:31.6295,longitude:-7.9811),
    MoroccanCity(id:'agadir',nameKey:'weatherCityAgadir',latitude:30.4278,longitude:-9.5981),
    MoroccanCity(id:'tangier',nameKey:'weatherCityTangier',latitude:35.7595,longitude:-5.8340),
    MoroccanCity(id:'fes',nameKey:'weatherCityFes',latitude:34.0331,longitude:-5.0003),
    MoroccanCity(id:'meknes',nameKey:'weatherCityMeknes',latitude:33.8935,longitude:-5.5473),
    MoroccanCity(id:'oujda',nameKey:'weatherCityOujda',latitude:34.6814,longitude:-1.9086),
    MoroccanCity(id:'kenitra',nameKey:'weatherCityKenitra',latitude:34.2610,longitude:-6.5802),
    MoroccanCity(id:'tetouan',nameKey:'weatherCityTetouan',latitude:35.5889,longitude:-5.3626),
    MoroccanCity(id:'laayoune',nameKey:'weatherCityLaayoune',latitude:27.1536,longitude:-13.2033),
    MoroccanCity(id:'dakhla',nameKey:'weatherCityDakhla',latitude:23.6848,longitude:-15.9570),
  ];

  static MoroccanCity? byId(String? id) {
    for (final city in cities) { if (city.id == id) return city; }
    return null;
  }
}

class WeatherSnapshot {
  const WeatherSnapshot({required this.cityId, required this.cityName, required this.temperatureC, required this.symbolCode, required this.updatedAt});
  final String cityId;
  final String cityName;
  final double temperatureC;
  final String symbolCode;
  final DateTime updatedAt;

  Map<String,Object?> toJson()=>{'cityId':cityId,'cityName':cityName,'temperatureC':temperatureC,'symbolCode':symbolCode,'updatedAt':updatedAt.toUtc().toIso8601String()};
  String encode()=>jsonEncode(toJson());
  factory WeatherSnapshot.fromJson(Map<String,dynamic> json) {
    if(json['cityId'] is! String || json['cityName'] is! String || json['temperatureC'] is! num || json['symbolCode'] is! String || json['updatedAt'] is! String) throw const FormatException('Invalid weather cache');
    return WeatherSnapshot(cityId:json['cityId'] as String,cityName:json['cityName'] as String,temperatureC:(json['temperatureC'] as num).toDouble(),symbolCode:json['symbolCode'] as String,updatedAt:DateTime.parse(json['updatedAt'] as String).toLocal());
  }
  factory WeatherSnapshot.decode(String value)=>WeatherSnapshot.fromJson(jsonDecode(value) as Map<String,dynamic>);
}
