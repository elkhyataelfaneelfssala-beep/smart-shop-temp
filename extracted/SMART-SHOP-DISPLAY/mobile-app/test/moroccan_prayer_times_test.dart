import 'package:flutter_test/flutter_test.dart';
import 'package:smart_shop_display/core/prayer/moroccan_prayer_times.dart';
import 'package:smart_shop_display/core/weather/weather_models.dart';

void main() {
  final casablanca = MoroccanCity.byId('casablanca')!;
  final rabat = MoroccanCity.byId('rabat')!;

  group('Africa/Casablanca timezone rules', () {
    test('current date uses UTC+00:00 with no one-hour shift', () {
      final instant = DateTime.utc(2026, 12, 28, 12);
      expect(MoroccanPrayerTimes.utcOffsetAt(instant), Duration.zero);

      final local = MoroccanPrayerTimes.localDateTime(instant);
      expect(local.year, 2026);
      expect(local.month, 12);
      expect(local.day, 28);
      expect(local.hour, 12);
    });

    test('a date in Ramadan 2027 also uses UTC+00:00', () {
      // 10 February 2027 is within the expected Ramadan period.
      final instant = DateTime.utc(2027, 2, 10, 12);
      expect(MoroccanPrayerTimes.utcOffsetAt(instant), Duration.zero);

      final local = MoroccanPrayerTimes.localDateTime(instant);
      expect(local.hour, 12);
      expect(local.timeZoneOffset, Duration.zero);
    });

    test('calculated prayer instants have no one-hour shift in both dates',
        () {
      final current = MoroccanPrayerTimes.schedule(
        casablanca,
        DateTime(2026, 12, 28),
      );
      final ramadan = MoroccanPrayerTimes.schedule(
        casablanca,
        DateTime(2027, 2, 10),
      );

      for (final entry in [...current.entries, ...ramadan.entries]) {
        expect(entry.time.timeZoneOffset, Duration.zero);
        expect(entry.formattedTime, matches(RegExp(r'^\\d{2}:\\d{2}

    test('midnight boundary selects local date and next Fajr correctly', () {
      final beforeMidnight = DateTime.utc(2026, 12, 28, 23, 59);
      final afterMidnight = DateTime.utc(2026, 12, 29, 0, 1);

      expect(MoroccanPrayerTimes.localDateTime(beforeMidnight).day, 28);
      expect(MoroccanPrayerTimes.localDateTime(afterMidnight).day, 29);

      final nextBeforeMidnight =
          MoroccanPrayerTimes.nextPrayer(casablanca, beforeMidnight);
      expect(nextBeforeMidnight.prayer, MoroccanPrayer.fajr);
      expect(nextBeforeMidnight.time.day, 29);

      final nextAfterMidnight =
          MoroccanPrayerTimes.nextPrayer(casablanca, afterMidnight);
      expect(nextAfterMidnight.prayer, MoroccanPrayer.fajr);
      expect(nextAfterMidnight.time.day, 29);
    });
  });

  group('Moroccan prayer schedule', () {
    test('uses the Moroccan method parameters', () {
      expect(MoroccanPrayerTimes.fajrAngleDegrees, 19);
      expect(MoroccanPrayerTimes.ishaAngleDegrees, 17);
      expect(MoroccanPrayerTimes.sunriseAdjustmentMinutes, -3);
      expect(MoroccanPrayerTimes.dhuhrAdjustmentMinutes, 5);
      expect(MoroccanPrayerTimes.maghribAdjustmentMinutes, 5);
      expect(MoroccanPrayerTimes.asrShadowFactor, 1);
    });

    test('schedule follows the selected city coordinates', () {
      final date = DateTime(2026, 12, 28);
      final casablancaTimes = MoroccanPrayerTimes.schedule(casablanca, date);
      final rabatTimes = MoroccanPrayerTimes.schedule(rabat, date);

      expect(casablancaTimes.cityId, 'casablanca');
      expect(rabatTimes.cityId, 'rabat');
      expect(
        casablancaTimes.fajr.time,
        isNot(rabatTimes.fajr.time),
      );
      expect(
        casablancaTimes.entries.map((entry) => entry.prayer).toList(),
        [
          MoroccanPrayer.fajr,
          MoroccanPrayer.sunrise,
          MoroccanPrayer.dhuhr,
          MoroccanPrayer.asr,
          MoroccanPrayer.maghrib,
          MoroccanPrayer.isha,
        ],
      );
    });

    test('next prayer advances before Fajr, between prayers and after Isha',
        () {
      final date = DateTime(2026, 12, 28);
      final schedule = MoroccanPrayerTimes.schedule(casablanca, date);

      final beforeFajr = MoroccanPrayerTimes.nextPrayer(
        casablanca,
        schedule.fajr.time.subtract(const Duration(minutes: 5)),
      );
      expect(beforeFajr.prayer, MoroccanPrayer.fajr);

      final betweenDhuhrAndAsr = MoroccanPrayerTimes.nextPrayer(
        casablanca,
        schedule.dhuhr.time.add(const Duration(minutes: 1)),
      );
      expect(betweenDhuhrAndAsr.prayer, MoroccanPrayer.asr);

      final afterIsha = MoroccanPrayerTimes.nextPrayer(
        casablanca,
        schedule.isha.time.add(const Duration(minutes: 1)),
      );
      expect(afterIsha.prayer, MoroccanPrayer.fajr);
      expect(afterIsha.time.day, 29);
    });
  });
}
)));
      }
      expect(current.fajr.time.hour, isNot(ramadan.fajr.time.hour));
    });

    test('midnight boundary selects local date and next Fajr correctly', () {
      final beforeMidnight = DateTime.utc(2026, 12, 28, 23, 59);
      final afterMidnight = DateTime.utc(2026, 12, 29, 0, 1);

      expect(MoroccanPrayerTimes.localDateTime(beforeMidnight).day, 28);
      expect(MoroccanPrayerTimes.localDateTime(afterMidnight).day, 29);

      final nextBeforeMidnight =
          MoroccanPrayerTimes.nextPrayer(casablanca, beforeMidnight);
      expect(nextBeforeMidnight.prayer, MoroccanPrayer.fajr);
      expect(nextBeforeMidnight.time.day, 29);

      final nextAfterMidnight =
          MoroccanPrayerTimes.nextPrayer(casablanca, afterMidnight);
      expect(nextAfterMidnight.prayer, MoroccanPrayer.fajr);
      expect(nextAfterMidnight.time.day, 29);
    });
  });

  group('Moroccan prayer schedule', () {
    test('uses the Moroccan method parameters', () {
      expect(MoroccanPrayerTimes.fajrAngleDegrees, 19);
      expect(MoroccanPrayerTimes.ishaAngleDegrees, 17);
      expect(MoroccanPrayerTimes.sunriseAdjustmentMinutes, -3);
      expect(MoroccanPrayerTimes.dhuhrAdjustmentMinutes, 5);
      expect(MoroccanPrayerTimes.maghribAdjustmentMinutes, 5);
      expect(MoroccanPrayerTimes.asrShadowFactor, 1);
    });

    test('schedule follows the selected city coordinates', () {
      final date = DateTime(2026, 12, 28);
      final casablancaTimes = MoroccanPrayerTimes.schedule(casablanca, date);
      final rabatTimes = MoroccanPrayerTimes.schedule(rabat, date);

      expect(casablancaTimes.cityId, 'casablanca');
      expect(rabatTimes.cityId, 'rabat');
      expect(
        casablancaTimes.fajr.time,
        isNot(rabatTimes.fajr.time),
      );
      expect(
        casablancaTimes.entries.map((entry) => entry.prayer).toList(),
        [
          MoroccanPrayer.fajr,
          MoroccanPrayer.sunrise,
          MoroccanPrayer.dhuhr,
          MoroccanPrayer.asr,
          MoroccanPrayer.maghrib,
          MoroccanPrayer.isha,
        ],
      );
    });

    test('next prayer advances before Fajr, between prayers and after Isha',
        () {
      final date = DateTime(2026, 12, 28);
      final schedule = MoroccanPrayerTimes.schedule(casablanca, date);

      final beforeFajr = MoroccanPrayerTimes.nextPrayer(
        casablanca,
        schedule.fajr.time.subtract(const Duration(minutes: 5)),
      );
      expect(beforeFajr.prayer, MoroccanPrayer.fajr);

      final betweenDhuhrAndAsr = MoroccanPrayerTimes.nextPrayer(
        casablanca,
        schedule.dhuhr.time.add(const Duration(minutes: 1)),
      );
      expect(betweenDhuhrAndAsr.prayer, MoroccanPrayer.asr);

      final afterIsha = MoroccanPrayerTimes.nextPrayer(
        casablanca,
        schedule.isha.time.add(const Duration(minutes: 1)),
      );
      expect(afterIsha.prayer, MoroccanPrayer.fajr);
      expect(afterIsha.time.day, 29);
    });
  });
}
