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

  const DailyAqi({
    required this.date,
    required this.avg,
    required this.max,
    required this.min,
    required this.hours,
    this.avgPm25,
    this.partial = false,
  });
}

/// Arah perubahan kualitas udara selama periode yang dipilih.
enum AqiTrend { improving, worsening, stable }

/// Angka-angka ringkasan untuk daftar [DailyAqi].
class AqiHistorySummary {
  final int avg;
  final DailyAqi best;
  final DailyAqi worst;

  /// Jumlah hari dengan rata-rata AQI <= 100 (Baik atau Sedang).
  final int calmDays;
  final int totalDays;
  final AqiTrend trend;

  const AqiHistorySummary({
    required this.avg,
    required this.best,
    required this.worst,
    required this.calmDays,
    required this.totalDays,
    required this.trend,
  });

  /// Selisih rata-rata (paruh akhir dikurangi paruh awal) yang dianggap
  /// sebagai perubahan nyata, bukan sekadar naik-turun biasa.
  static const trendThreshold = 10;

  /// Null bila [days] kosong. [days] harus urut dari yang terlama.
  static AqiHistorySummary? from(List<DailyAqi> days) {
    if (days.isEmpty) return null;

    var best = days.first;
    var worst = days.first;
    var sum = 0;
    var calm = 0;
    for (final d in days) {
      if (d.avg < best.avg) best = d;
      if (d.avg > worst.avg) worst = d;
      sum += d.avg;
      if (d.avg <= 100) calm++;
    }

    var trend = AqiTrend.stable;
    if (days.length >= 4) {
      final half = days.length ~/ 2;
      double mean(Iterable<DailyAqi> xs) =>
          xs.fold<int>(0, (a, d) => a + d.avg) / xs.length;
      final diff = mean(days.skip(days.length - half)) -
          mean(days.take(half));
      if (diff >= trendThreshold) {
        trend = AqiTrend.worsening;
      } else if (diff <= -trendThreshold) {
        trend = AqiTrend.improving;
      }
    }

    return AqiHistorySummary(
      avg: (sum / days.length).round(),
      best: best,
      worst: worst,
      calmDays: calm,
      totalDays: days.length,
      trend: trend,
    );
  }
}
