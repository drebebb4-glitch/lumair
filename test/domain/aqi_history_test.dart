import 'package:flutter_test/flutter_test.dart';
import 'package:lumair/data/api/history_api.dart';
import 'package:lumair/domain/models/aqi_history.dart';

void main() {
  group('HistoryApi.parseDaily', () {
    final json = {
      'utc_offset_seconds': 0,
      'hourly': {
        'time': [
          '2026-12-18T00:00',
          '2026-12-18T01:00',
          '2026-12-19T00:00',
          '2026-12-19T01:00',
          '2026-12-20T00:00',
          '2026-12-20T23:00',
        ],
        'us_aqi': [40, 60, 100, null, 80, 200],
        'pm2_5': [10.0, 20.0, 30.0, null, 40.0, 50.0],
      },
    };

    test('merata-ratakan per hari, lewati jam kosong dan jam yang belum terjadi',
        () {
      final days =
          HistoryApi.parseDaily(json, nowUtc: DateTime.utc(2026, 12, 20, 12));

      expect(days.length, 3);

      expect(days[0].avg, 50);
      expect(days[0].max, 60);
      expect(days[0].min, 40);
      expect(days[0].hours, 2);
      expect(days[0].avgPm25, 15.0);
      expect(days[0].partial, isFalse);

      // Jam 01:00 tanggal 19 bernilai null -> hanya 1 jam yang dihitung.
      expect(days[1].avg, 100);
      expect(days[1].hours, 1);

      // Jam 23:00 tanggal 20 belum terjadi (sekarang 12:00) -> diabaikan.
      expect(days[2].avg, 80);
      expect(days[2].hours, 1);
      expect(days[2].partial, isTrue);
    });

    test('respons tanpa data per jam menghasilkan daftar kosong', () {
      expect(HistoryApi.parseDaily({}), isEmpty);
    });
  });

  group('AqiHistorySummary.from', () {
    DailyAqi day(int d, int avg) => DailyAqi(
          date: DateTime.utc(2026, 12, d),
          avg: avg,
          max: avg + 10,
          min: avg - 10,
          hours: 24,
        );

    test('kosong -> null', () {
      expect(AqiHistorySummary.from(const []), isNull);
    });

    test('menentukan terbaik, terburuk, rata-rata, dan tren memburuk', () {
      final s = AqiHistorySummary.from([
        day(1, 30),
        day(2, 30),
        day(3, 80),
        day(4, 80),
      ])!;

      expect(s.best.avg, 30);
      expect(s.worst.avg, 80);
      expect(s.avg, 55);
      expect(s.calmDays, 4);
      expect(s.trend, AqiTrend.worsening);
    });

    test('tren membaik dan stabil', () {
      expect(
        AqiHistorySummary.from([day(1, 120), day(2, 120), day(3, 60), day(4, 60)])!
            .trend,
        AqiTrend.improving,
      );
      expect(
        AqiHistorySummary.from([day(1, 60), day(2, 62), day(3, 58), day(4, 61)])!
            .trend,
        AqiTrend.stable,
      );
    });

    test('kurang dari 4 hari -> stabil', () {
      expect(
        AqiHistorySummary.from([day(1, 20), day(2, 200)])!.trend,
        AqiTrend.stable,
      );
    });
  });
}
