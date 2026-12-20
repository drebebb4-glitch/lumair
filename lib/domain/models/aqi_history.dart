import 'dart:math' as math;

/// Ukuran yang bisa ditampilkan di layar Riwayat.
enum HistoryMetric { aqi, pm25 }

extension HistoryMetricX on HistoryMetric {
  String get label => this == HistoryMetric.aqi ? 'AQI' : 'PM2.5';
  String get unit => this == HistoryMetric.aqi ? 'poin' : 'µg/m³';

  /// Garis batas kategori yang digambar di grafik.
  List<double> get refLines => this == HistoryMetric.aqi
      ? const [50, 100, 150]
      : const [12, 35.4, 55.4];

  /// Batas atas "tenang" (Baik atau Sedang).
  double get calmLimit => this == HistoryMetric.aqi ? 100 : 35.4;

  /// Selisih rata-rata antar paruh periode yang dianggap perubahan nyata.
  double get trendThreshold => this == HistoryMetric.aqi ? 10 : 5;

  /// Mengubah nilai ukuran ini menjadi angka US AQI "wakil" supaya warna dan
  /// nama kategori bisa memakai `AqiHelper`. Untuk PM2.5 ini perkiraan
  /// berdasarkan batas konsentrasi PM2.5 (µg/m³), bukan nilai AQI resmi.
  int level(double v) {
    if (this == HistoryMetric.aqi) return v.round();
    const bands = [
      (12.0, 25),
      (35.4, 75),
      (55.4, 125),
      (150.4, 175),
      (250.4, 250),
    ];
    for (final b in bands) {
      if (v <= b.$1) return b.$2;
    }
    return 350;
  }

  String format(double v) => this == HistoryMetric.aqi
      ? '${v.round()}'
      : v.toStringAsFixed(v < 10 ? 1 : 0);
}

/// Ringkasan kualitas udara satu hari (rata-rata dari data per jam).
class DailyAqi {
  /// Tanggal kalender lokal di lokasi tersebut (disimpan sebagai UTC
  /// tengah malam supaya tidak bergeser oleh zona waktu perangkat).
  final DateTime date;

  /// US AQI rata-rata, tertinggi, dan terendah pada hari itu.
  final int avg;
  final int max;
  final int min;

  /// PM2.5 rata-rata (µg/m³); null bila tidak ada datanya.
  final double? avgPm25;

  /// Jumlah jam yang punya data.
  final int hours;

  /// True untuk hari ini: datanya baru sampai jam sekarang.
  final bool partial;

  /// Data per jam (indeks 0..23 = jam 00 sampai 23); null = tidak ada data.
  /// Kosong bila objek dibuat tanpa data per jam.
  final List<int?> hourlyAqi;
  final List<double?> hourlyPm;

  const DailyAqi({
    required this.date,
    required this.avg,
    required this.max,
    required this.min,
    required this.hours,
    this.avgPm25,
    this.partial = false,
    this.hourlyAqi = const [],
    this.hourlyPm = const [],
  });

  /// Nilai harian untuk [m]; null bila datanya tidak ada.
  double? valueOf(HistoryMetric m) =>
      m == HistoryMetric.aqi ? avg.toDouble() : avgPm25;

  /// Nilai per jam untuk [m] (panjang 24, atau kosong).
  List<double?> hourly(HistoryMetric m) => m == HistoryMetric.aqi
      ? [for (final v in hourlyAqi) v?.toDouble()]
      : hourlyPm;
}

/// Arah perubahan kualitas udara selama periode yang dipilih.
enum AqiTrend { improving, worsening, stable }

/// Angka-angka ringkasan untuk daftar [DailyAqi].
class AqiHistorySummary {
  final HistoryMetric metric;
  final double avg;
  final DailyAqi best;
  final double bestValue;
  final DailyAqi worst;
  final double worstValue;

  /// Jumlah hari dengan rata-rata di bawah batas "tenang" (Baik/Sedang).
  final int calmDays;
  final int totalDays;
  final AqiTrend trend;

  const AqiHistorySummary({
    required this.metric,
    required this.avg,
    required this.best,
    required this.bestValue,
    required this.worst,
    required this.worstValue,
    required this.calmDays,
    required this.totalDays,
    required this.trend,
  });

  /// Null bila tidak ada hari yang punya nilai untuk [metric].
  /// [days] harus urut dari yang terlama.
  static AqiHistorySummary? from(
    List<DailyAqi> days, {
    HistoryMetric metric = HistoryMetric.aqi,
  }) {
    final items = [
      for (final d in days)
        if (d.valueOf(metric) != null) d,
    ];
    if (items.isEmpty) return null;

    var best = items.first;
    var worst = items.first;
    var bestV = best.valueOf(metric)!;
    var worstV = bestV;
    var sum = 0.0;
    var calm = 0;
    for (final d in items) {
      final v = d.valueOf(metric)!;
      if (v < bestV) {
        best = d;
        bestV = v;
      }
      if (v > worstV) {
        worst = d;
        worstV = v;
      }
      sum += v;
      if (v <= metric.calmLimit) calm++;
    }

    var trend = AqiTrend.stable;
    if (items.length >= 4) {
      final half = items.length ~/ 2;
      double mean(Iterable<DailyAqi> xs) =>
          xs.fold<double>(0, (a, d) => a + d.valueOf(metric)!) / xs.length;
      final diff = mean(items.skip(items.length - half)) -
          mean(items.take(half));
      if (diff >= metric.trendThreshold) {
        trend = AqiTrend.worsening;
      } else if (diff <= -metric.trendThreshold) {
        trend = AqiTrend.improving;
      }
    }

    return AqiHistorySummary(
      metric: metric,
      avg: sum / items.length,
      best: best,
      bestValue: bestV,
      worst: worst,
      worstValue: worstV,
      calmDays: calm,
      totalDays: items.length,
      trend: trend,
    );
  }
}

/// Perbandingan rata-rata periode ini dengan periode sebelumnya.
class PeriodComparison {
  final double current;
  final double previous;

  /// Jumlah hari pada periode sebelumnya yang punya data.
  final int previousDays;

  const PeriodComparison({
    required this.current,
    required this.previous,
    required this.previousDays,
  });

  double get delta => current - previous;
  double get percent => previous <= 0 ? 0 : delta / previous * 100;

  /// Selisih di bawah 5% dianggap hampir sama.
  bool get isSimilar => percent.abs() < 5;

  /// Null bila periode sebelumnya terlalu sedikit datanya untuk dibandingkan
  /// (kurang dari setengah panjang periode ini, minimal 2 hari).
  static PeriodComparison? from(
    List<DailyAqi> current,
    List<DailyAqi> previous,
    HistoryMetric metric,
  ) {
    double? mean(List<DailyAqi> xs) {
      final v = [
        for (final d in xs)
          if (d.valueOf(metric) != null) d.valueOf(metric)!,
      ];
      if (v.isEmpty) return null;
      return v.reduce((a, b) => a + b) / v.length;
    }

    final c = mean(current);
    final p = mean(previous);
    if (c == null || p == null) return null;
    if (previous.length < math.max(2, current.length ~/ 2)) return null;
    return PeriodComparison(
        current: c, previous: p, previousDays: previous.length);
  }
}