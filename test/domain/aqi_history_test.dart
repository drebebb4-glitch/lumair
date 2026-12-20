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

    test('menyimpan data per jam pada indeks jam yang benar', () {
      final days =
          HistoryApi.parseDaily(json, nowUtc: DateTime.utc(2026, 12, 20, 12));

      expect(days[0].hourlyAqi.length, 24);
      expect(days[0].hourlyAqi[0], 40);
      expect(days[0].hourlyAqi[1], 60);
      expect(days[0].hourlyAqi[2], isNull);
      expect(days[0].hourlyPm[1], 20.0);
      expect(days[0].hourly(HistoryMetric.aqi)[1], 60.0);
    });

    test('respons tanpa data per jam menghasilkan daftar kosong', () {
      expect(HistoryApi.parseDaily({}), isEmpty);
    });
  });

  DailyAqi day(int d, int avg, {double? pm}) => DailyAqi(
        date: DateTime.utc(2026, 12, d),
        avg: avg,
        max: avg + 10,
        min: avg - 10,
        hours: 24,
        avgPm25: pm,
      );

  group('AqiHistorySummary.from', () {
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

      expect(s.bestValue, 30);
      expect(s.worstValue, 80);
      expect(s.avg, 55);
      expect(s.calmDays, 4);
      expect(s.trend, AqiTrend.worsening);
    });

    test('tren membaik dan stabil', () {
      expect(
        AqiHistorySummary.from(
                [day(1, 120), day(2, 120), day(3, 60), day(4, 60)])!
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

    test('ukuran PM2.5 memakai nilai PM2.5 dan batas tenangnya sendiri', () {
      final s = AqiHistorySummary.from(
        [
          day(1, 50, pm: 10),
          day(2, 50, pm: 10),
          day(3, 50, pm: 40),
          day(4, 50, pm: 40),
        ],
        metric: HistoryMetric.pm25,
      )!;

      expect(s.bestValue, 10);
      expect(s.worstValue, 40);
      expect(s.avg, 25);
      expect(s.calmDays, 2); // 40 > 35,4 bukan tenang
      expect(s.trend, AqiTrend.worsening);
    });

    test('PM2.5 tanpa data sama sekali -> null', () {
      expect(
        AqiHistorySummary.from([day(1, 50), day(2, 60)],
            metric: HistoryMetric.pm25),
        isNull,
      );
    });
  });

  group('PeriodComparison.from', () {
    test('periode ini lebih bersih dari sebelumnya', () {
      final cmp = PeriodComparison.from(
        [day(5, 50), day(6, 50), day(7, 50), day(8, 50)],
        [day(1, 100), day(2, 100), day(3, 100), day(4, 100)],
        HistoryMetric.aqi,
      )!;

      expect(cmp.current, 50);
      expect(cmp.previous, 100);
      expect(cmp.delta, -50);
      expect(cmp.percent, -50);
      expect(cmp.isSimilar, isFalse);
    });

    test('selisih kecil dianggap hampir sama', () {
      final cmp = PeriodComparison.from(
        [day(3, 100), day(4, 102)],
        [day(1, 100), day(2, 100)],
        HistoryMetric.aqi,
      )!;

      expect(cmp.isSimilar, isTrue);
    });

    test('periode sebelumnya terlalu sedikit -> null', () {
      expect(
        PeriodComparison.from(
          [day(5, 50), day(6, 50), day(7, 50), day(8, 50)],
          [day(4, 100)],
          HistoryMetric.aqi,
        ),
        isNull,
      );
    });
  });

  group('HistoryMetric', () {
    test('level PM2.5 memetakan konsentrasi ke kategori', () {
      expect(HistoryMetric.pm25.level(12.0), 25);
      expect(HistoryMetric.pm25.level(12.1), 75);
      expect(HistoryMetric.pm25.level(35.4), 75);
      expect(HistoryMetric.pm25.level(36), 125);
      expect(HistoryMetric.pm25.level(300), 350);
      expect(HistoryMetric.aqi.level(80.4), 80);
    });

    test('format angka', () {
      expect(HistoryMetric.aqi.format(79.6), '80');
      expect(HistoryMetric.pm25.format(8.04), '8.0');
      expect(HistoryMetric.pm25.format(35.4), '35');
    });
  });
}