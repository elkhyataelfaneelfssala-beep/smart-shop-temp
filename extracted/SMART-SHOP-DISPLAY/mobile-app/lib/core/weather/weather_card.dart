import 'package:flutter/material.dart';
import '../localization/app_translations.dart';
import 'weather_models.dart';

class WeatherCard extends StatelessWidget {
  const WeatherCard({super.key, required this.snapshot, required this.city, required this.enabled, required this.loading, required this.onEnabledChanged, required this.onRefresh, required this.onCityChanged});
  final WeatherSnapshot? snapshot;
  final MoroccanCity city;
  final bool enabled;
  final bool loading;
  final ValueChanged<bool> onEnabledChanged;
  final VoidCallback onRefresh;
  final ValueChanged<MoroccanCity> onCityChanged;

  String _description(AppTranslations t, String code) {
    if (code.contains('thunder')) return t.get('weatherThunder');
    if (code.contains('snow') || code.contains('sleet')) return t.get('weatherSnow');
    if (code.contains('rain') || code.contains('drizzle')) return t.get('weatherRain');
    if (code.contains('fog')) return t.get('weatherFog');
    if (code.contains('cloud')) return t.get('weatherCloudy');
    return t.get('weatherClear');
  }

  IconData _icon(String code) {
    if (code.contains('thunder')) return Icons.thunderstorm;
    if (code.contains('snow')) return Icons.ac_unit;
    if (code.contains('rain') || code.contains('drizzle')) return Icons.water_drop;
    if (code.contains('fog')) return Icons.foggy;
    if (code.contains('cloud')) return Icons.cloud;
    return Icons.wb_sunny;
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTranslations.of(context);
    return Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(t.get('weather'), style: Theme.of(context).textTheme.titleMedium)),
          Switch(value: enabled, onChanged: onEnabledChanged),
        ]),
        if (enabled) ...[
          DropdownButton<MoroccanCity>(
            isExpanded: true, value: city,
            hint: Text(t.get('weatherSelect')),
            items: MoroccanCity.cities.map((c)=>DropdownMenuItem(value:c,child:Text(t.get(c.nameKey)))).toList(),
            onChanged: (value){if(value!=null)onCityChanged(value);},
          ),
          if (snapshot != null) Row(children: [
            Icon(_icon(snapshot!.symbolCode), size: 34),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: '${t.get(city.nameKey)}  •  '),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.baseline,
                    baseline: TextBaseline.alphabetic,
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        '${snapshot!.temperatureC.round()}°C',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                ]),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(_description(t,snapshot!.symbolCode)),
              Text('${t.get('weatherUpdated')}: ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(snapshot!.updatedAt))}'),
            ])),
          ]) else Text(t.get('weatherFailed')),
          Align(alignment: AlignmentDirectional.centerEnd, child: TextButton.icon(
            onPressed: loading ? null : onRefresh,
            icon: loading ? const SizedBox(width:16,height:16,child:CircularProgressIndicator(strokeWidth:2)) : const Icon(Icons.refresh),
            label: Text(t.get('weatherRefresh')),
          )),
          Text(t.get('weatherSource'), style: Theme.of(context).textTheme.bodySmall),
        ],
      ],
    )));
  }
}
