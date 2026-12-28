import 'package:adhan_dart/adhan_dart.dart' as adhan;
import 'package:timezone/data/latest_all.dart' as timezone_data;
import 'package:timezone/timezone.dart' as timezone;

import '../weather/weather_models.dart';

enum MoroccanPrayer {
  fajr,
  sunrise,
  dhuhr,
  asr,
  maghrib,
  isha,
}

class PrayerTimeEntry {
  const PrayerTimeEntry({required this.prayer, required this.time});

  final MoroccanPrayer prayer;
  final DateTime time;

  String get formattedTime =>
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';
}

class MoroccanPrayerSchedule {
  const MoroccanPrayerSchedule({
    required this.cityId,
    required this.date,
    required this.entries,
  });

  final String cityId;
  final DateTime date;
  final List<PrayerTimeEntry> entries;

  PrayerTimeEntry get fajr => _entry(MoroccanPrayer.fajr);
  PrayerTimeEntry get sunrise => _entry(MoroccanPrayer.sunrise);
  PrayerTimeEntry get dhuhr => _entry(MoroccanPrayer.dhuhr);
  PrayerTimeEntry get asr => _entry(MoroccanPrayer.asr);
  PrayerTimeEntry get maghrib => _entry(MoroccanPrayer.maghrib);
  PrayerTimeEntry get isha => _entry(MoroccanPrayer.isha);

  PrayerTimeEntry _entry(MoroccanPrayer prayer) =>
      entries.firstWhere((entry) => entry.prayer == prayer);
}

class MoroccanPrayerTimes {
  MoroccanPrayerTimes._();

  static const timezoneId = 'Africa/Casablanca';
  static const fajrAngleDegrees = 19.0;
  static const ishaAngleDegrees = 17.0;
  static const sunriseAdjustmentMinutes = -3;
  static const dhuhrAdjustmentMinutes = 5;
  static const maghribAdjustmentMinutes = 5;
  static const asrShadowFactor = 1;

  static bool _initialized = false;
  static timezone.Location? _location;

  /// Morocco's legal change effective 20 September 2026 removed the seasonal
  /// UTC+01:00 period. The bundled timezone package currently ships IANA
  /// 2025c, whose future rules predate that change. Preserve historical IANA
  /// transitions, then replace all later predictions with the currently
  /// enacted GMT+00:00 rule. When the bundled IANA database is refreshed to a
  /// release containing this change, this compatibility transition can be
  /// removed and the unmodified IANA location used again.
  static timezone.Location _withCurrentMoroccoLaw(
    timezone.Location databaseLocation,
  ) {
    final effectiveAt =
        DateTime.utc(2026, 9, 20).millisecondsSinceEpoch ~/ 1000;
    final zones = [...databaseLocation.zones];
    final utcZoneIndex = zones.length;
    zones.add(const timezone.TimeZone(
      Duration.zero,
      isDst: false,
      abbreviation: 'GMT',
    ));

    final transitions = <int>[];
    final transitionZones = <int>[];
    for (var i = 0; i < databaseLocation.transitionAt.length; i++) {
      final instant = databaseLocation.transitionAt[i];
      if (instant >= effectiveAt) break;
      transitions.add(instant);
      transitionZones.add(databaseLocation.transitionZone[i]);
    }
    transitions.add(effectiveAt);
    transitionZones.add(utcZoneIndex);

    return timezone.Location(
      timezoneId,
      transitions,
      transitionZones,
      zones,
    );
  }

  static timezone.Location get _casablanca {
    if (!_initialized) {
      timezone_data.initializeTimeZones();
      _location = _withCurrentMoroccoLaw(timezone.getLocation(timezoneId));
      _initialized = true;
    }
    return _location!;
  }

  /// Convert an instant using the bundled IANA rules for Africa/Casablanca.
  /// The timezone database is bundled with the app; no network is required.
  static timezone.TZDateTime localDateTime(DateTime instant) =>
      timezone.TZDateTime.from(instant, _casablanca);

  static Duration utcOffsetAt(DateTime instant) =>
      localDateTime(instant).timeZoneOffset;

  static MoroccanPrayerSchedule schedule(
    MoroccanCity city,
    DateTime localDate,
  ) {
    final location = _casablanca;
    final civilDate = timezone.TZDateTime(
      location,
      localDate.year,
      localDate.month,
      localDate.day,
    );
    final parameters = adhan.CalculationMethodParameters.morocco()
      ..fajrAngle = fajrAngleDegrees
      ..ishaAngle = ishaAngleDegrees
      ..madhab = adhan.Madhab.shafi
      ..adjustments[adhan.Prayer.sunrise] = sunriseAdjustmentMinutes
      ..adjustments[adhan.Prayer.dhuhr] = dhuhrAdjustmentMinutes
      ..adjustments[adhan.Prayer.maghrib] = maghribAdjustmentMinutes;
    final calculated = adhan.PrayerTimes(
      coordinates: adhan.Coordinates(city.latitude, city.longitude),
      date: civilDate,
      calculationParameters: parameters,
      precision: true,
    );

    timezone.TZDateTime localize(DateTime utc) =>
        timezone.TZDateTime.from(utc, location);

    return MoroccanPrayerSchedule(
      cityId: city.id,
      date: DateTime(localDate.year, localDate.month, localDate.day),
      entries: [
        PrayerTimeEntry(
          prayer: MoroccanPrayer.fajr,
          time: localize(calculated.fajr),
        ),
        PrayerTimeEntry(
          prayer: MoroccanPrayer.sunrise,
          time: localize(calculated.sunrise),
        ),
        PrayerTimeEntry(
          prayer: MoroccanPrayer.dhuhr,
          time: localize(calculated.dhuhr),
        ),
        PrayerTimeEntry(
          prayer: MoroccanPrayer.asr,
          time: localize(calculated.asr),
        ),
        PrayerTimeEntry(
          prayer: MoroccanPrayer.maghrib,
          time: localize(calculated.maghrib),
        ),
        PrayerTimeEntry(
          prayer: MoroccanPrayer.isha,
          time: localize(calculated.isha),
        ),
      ],
    );
  }

  static PrayerTimeEntry nextPrayer(
    MoroccanCity city,
    DateTime instant,
  ) {
    final localNow = localDateTime(instant);
    final today = schedule(city, localNow);
    for (final entry in [
      today.fajr,
      today.dhuhr,
      today.asr,
      today.maghrib,
      today.isha,
    ]) {
      if (entry.time.isAfter(localNow)) return entry;
    }

    final tomorrowDate = DateTime(
      localNow.year,
      localNow.month,
      localNow.day + 1,
    );
    return schedule(city, tomorrowDate).fajr;
  }
}
