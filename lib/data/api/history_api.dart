import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/constants.dart';
import '../../domain/models/aqi_history.dart';

/// Riwayat kualitas udara harian dari Open-Meteo (tanpa API key).
///
/// Memakai endpoint yang sama dengan `OpenMeteoApi`, ditambah parameter
/// `past_days`, lalu data per jam dirata-rata menjadi satu angka per hari
/// (data per jam tetap disimpan untuk tampilan detail hari).
class HistoryApi {
  final http.Client _client;
  HistoryApi({http.Client? client}) : _client = client ?? http.Client();

  /// Mengambil [days] hari ke belakang ditambah hari ini.
  Future<List<DailyAqi>> getDaily({
    required double lat,
    required double lon,
    required int days,
  }) async {
    final n = days.clamp(1, 92); // batas past_days Open-Meteo
    final uri = Uri.parse(
      '${AppConstants.openMeteoBase}?latitude=$lat&longitude=$lon'
      '&hourly=us_aqi,pm2_5&timezone=auto&past_days=$n&forecast_days=1',
    );
    final res = await _client.get(uri).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw Exception('Open-Meteo HTTP ${res.statusCode}');
    }
    return parseDaily(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Mengubah respons per jam menjadi daftar harian (urut dari terlama).
  ///
  /// Jam yang belum terjadi (prakiraan) dan jam tanpa nilai AQI dilewati.
  /// [nowUtc] hanya untuk pengujian.
  static List<DailyAqi> parseDaily(
    Map<String, dynamic> json, {
    DateTime? nowUtc,
  }) {
    final hourly = json['hourly'] as Map<String, dynamic>?;
    if (hourly == null) return const [];

    final times = (hourly['time'] as List?)?.cast<String>() ?? const [];
    final aqis = (hourly['us_aqi'] as List?) ?? const [];
    final pms = (hourly['pm2_5'] as List?) ?? const [];
    final offset = (json['utc_offset_seconds'] as num?)?.toInt() ?? 0;

    // Waktu sekarang di lokasi data, dibandingkan sebagai "UTC semu".
    final localNow =
        (nowUtc ?? DateTime.now().toUtc()).add(Duration(seconds: offset));

    final byDay = <String, _DayAcc>{};
    for (var i = 0; i < times.length; i++) {
      final raw = times[i];
      final t = DateTime.tryParse(raw.length == 16 ? '$raw:00Z' : '${raw}Z');
      if (t == null || t.isAfter(localNow)) continue;

      final aqi = i < aqis.length ? aqis[i] : null;
      if (aqi is! num) continue;
      final pm = i < pms.length ? pms[i] : null;

      byDay
          .putIfAbsent(raw.substring(0, 10),
              () => _DayAcc(DateTime.utc(t.year, t.month, t.day)))
          .add(t.hour, aqi.round(), pm is num ? pm.toDouble() : null);
    }

    final today = DateTime.utc(localNow.year, localNow.month, localNow.day);
    final list = [for (final a in byDay.values) a.build(today)]
      ..sort((a, b) => a.date.compareTo(b.date));
    return list;
  }
}

/// Penampung sementara saat merata-rata data per jam.
class _DayAcc {
  final DateTime date;
  int _sum = 0;
  int _max = 0;
  int _min = 1 << 30;
  int _count = 0;
  double _pmSum = 0;
  int _pmCount = 0;
  final List<int?> _hourAqi = List<int?>.filled(24, null);
  final List<double?> _hourPm = List<double?>.filled(24, null);

  _DayAcc(this.date);

  void add(int hour, int aqi, double? pm) {
    _sum += aqi;
    if (aqi > _max) _max = aqi;
    if (aqi < _min) _min = aqi;
    _count++;
    if (pm != null) {
      _pmSum += pm;
      _pmCount++;
    }
    if (hour >= 0 && hour < 24) {
      _hourAqi[hour] = aqi;
      _hourPm[hour] = pm;
    }
  }

  DailyAqi build(DateTime today) => DailyAqi(
        date: date,
        avg: (_sum / _count).round(),
        max: _max,
        min: _min,
        hours: _count,
        avgPm25: _pmCount == 0 ? null : _pmSum / _pmCount,
        partial: date == today,
        hourlyAqi: _hourAqi,
        hourlyPm: _hourPm,
      );
}