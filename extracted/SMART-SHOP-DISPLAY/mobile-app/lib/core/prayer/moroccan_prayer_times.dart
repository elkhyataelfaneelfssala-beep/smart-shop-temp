import 'package:adhan_dart/adhan_dart.dart' as adhan;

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

  /// The current legal Moroccan clock is UTC+00:00 (Africa/Casablanca).
  /// Prayer calculations and display therefore use UTC instants without
  /// relying on the device's configured timezone or a network service.
  static const timezoneId = 'Africa/Casablanca';
  static const utcOffsetMinutes = 0;

  /// Adhan's Morocco preset: Fajr 19°, Isha 17°, sunrise -3 min,
  /// Dhuhr +5 min, Maghrib +5 min; standard (Maliki-compatible) Asr shadow.
  static const fajrAngleDegrees = 19.0;
  static const ishaAngleDegrees = 17.0;
  static const sunriseAdjustmentMinutes = -3;
  static const dhuhrAdjustmentMinutes = 5;
  static const maghribAdjustmentMinutes = 5;
  static const asrShadowFactor = 1;

  static MoroccanPrayerSchedule schedule(
    MoroccanCity city,
    DateTime date,
  ) {
    final moroccoDate = DateTime.utc(date.year, date.month, date.day);
    final parameters = adhan.CalculationMethodParameters.morocco()
      ..madhab = adhan.Madhab.shafi;
    final calculated = adhan.PrayerTimes(
      coordinates: adhan.Coordinates(city.latitude, city.longitude),
      date: moroccoDate,
      calculationParameters: parameters,
    );

    return MoroccanPrayerSchedule(
      cityId: city.id,
      date: moroccoDate,
      entries: [
        PrayerTimeEntry(prayer: MoroccanPrayer.fajr, time: calculated.fajr),
        PrayerTimeEntry(
          prayer: MoroccanPrayer.sunrise,
          time: calculated.sunrise,
        ),
        PrayerTimeEntry(prayer: MoroccanPrayer.dhuhr, time: calculated.dhuhr),
        PrayerTimeEntry(prayer: MoroccanPrayer.asr, time: calculated.asr),
        PrayerTimeEntry(
          prayer: MoroccanPrayer.maghrib,
          time: calculated.maghrib,
        ),
        PrayerTimeEntry(prayer: MoroccanPrayer.isha, time: calculated.isha),
      ],
    );
  }

  static PrayerTimeEntry nextPrayer(
    MoroccanCity city,
    DateTime now,
  ) {
    final moroccoNow = now.toUtc();
    final today = schedule(city, moroccoNow);
    for (final entry in [
      today.fajr,
      today.dhuhr,
      today.asr,
      today.maghrib,
      today.isha,
    ]) {
      if (entry.time.isAfter(moroccoNow)) return entry;
    }

    final tomorrow = schedule(
      city,
      DateTime.utc(moroccoNow.year, moroccoNow.month, moroccoNow.day + 1),
    );
    return tomorrow.fajr;
  }
}
