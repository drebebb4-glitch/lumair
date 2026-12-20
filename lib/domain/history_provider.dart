import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/api/history_api.dart';
import 'models/aqi_history.dart';
import 'providers.dart';

/// Pilihan rentang riwayat yang tersedia (hari).
const historyRanges = [7, 14, 30];

/// Pilihan pengguna di layar Riwayat. Disimpan agar diingat saat aplikasi
/// dibuka lagi.
class HistoryPrefs {
  final int days;
  final HistoryMetric metric;

  /// id tempat favorit yang dipilih; null = lokasi beranda.
  final String? placeId;

  const HistoryPrefs({
    this.days = 7,
    this.metric = HistoryMetric.aqi,
    this.placeId,
  });

  HistoryPrefs copyWith({
    int? days,
    HistoryMetric? metric,
    String? placeId,
    bool useHome = false,
  }) {
    return HistoryPrefs(
      days: days ?? this.days,
      metric: metric ?? this.metric,
      placeId: useHome ? null : (placeId ?? this.placeId),
    );
  }
}

class HistoryPrefsNotifier extends StateNotifier<HistoryPrefs> {
  static const _daysKey = 'lumair_history_days';
  static const _metricKey = 'lumair_history_metric';
  static const _placeKey = 'lumair_history_place';

  HistoryPrefsNotifier() : super(const HistoryPrefs()) {
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final days = p.getInt(_daysKey);
      final metric = p.getString(_metricKey);
      state = HistoryPrefs(
        days: historyRanges.contains(days) ? days! : state.days,
        metric: metric == 'pm25' ? HistoryMetric.pm25 : HistoryMetric.aqi,
        placeId: p.getString(_placeKey),
      );
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt(_daysKey, state.days);
      await p.setString(
          _metricKey, state.metric == HistoryMetric.pm25 ? 'pm25' : 'aqi');
      final id = state.placeId;
      if (id == null) {
        await p.remove(_placeKey);
      } else {
        await p.setString(_placeKey, id);
      }
    } catch (_) {}
  }

  Future<void> setDays(int days) async {
    state = state.copyWith(days: days);
    await _save();
  }

  Future<void> setMetric(HistoryMetric metric) async {
    state = state.copyWith(metric: metric);
    await _save();
  }

  /// [placeId] null = kembali ke lokasi beranda.
  Future<void> setPlace(String? placeId) async {
    state = placeId == null
        ? state.copyWith(useHome: true)
        : state.copyWith(placeId: placeId);
    await _save();
  }
}

final historyPrefsProvider =
    StateNotifierProvider<HistoryPrefsNotifier, HistoryPrefs>(
        (ref) => HistoryPrefsNotifier());

/// Tempat yang sedang ditampilkan riwayatnya.
class HistoryPlace {
  /// id favorit; null = lokasi beranda.
  final String? id;
  final String name;
  final double lat;
  final double lon;
  const HistoryPlace({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
  });
}

/// Favorit terpilih bila masih ada, selain itu lokasi beranda.
final historyPlaceProvider = FutureProvider<HistoryPlace>((ref) async {
  final id = ref.watch(historyPrefsProvider.select((p) => p.placeId));
  if (id != null) {
    for (final f in ref.watch(favoritesProvider)) {
      if (f.id == id) {
        return HistoryPlace(id: f.id, name: f.name, lat: f.lat, lon: f.lon);
      }
    }
  }
  final loc = await ref.watch(locationProvider.future);
  return HistoryPlace(id: null, name: loc.name, lat: loc.lat, lon: loc.lon);
});

/// Riwayat periode ini dan periode sebelumnya (untuk perbandingan).
class HistoryData {
  final List<DailyAqi> current;
  final List<DailyAqi> previous;
  const HistoryData({required this.current, required this.previous});
}

/// Berbeda dengan provider AQI lain, kegagalan di sini TIDAK diganti data
/// contoh: angka riwayat palsu menyesatkan, jadi layar menampilkan pesan
/// gagal + tombol coba lagi.
final aqiHistoryProvider = FutureProvider<HistoryData>((ref) async {
  final place = await ref.watch(historyPlaceProvider.future);
  final days = ref.watch(historyPrefsProvider.select((p) => p.days));

  // Ambil dua kali panjang periode: separuh akhir = periode ini, separuh
  // awal = periode sebelumnya.
  final all = await HistoryApi()
      .getDaily(lat: place.lat, lon: place.lon, days: days * 2);
  final cut = math.max(0, all.length - days);
  final prevStart = math.max(0, cut - days);
  return HistoryData(
    current: all.sublist(cut),
    previous: all.sublist(prevStart, cut),
  );
});