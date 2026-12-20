import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/api/history_api.dart';
import 'models/aqi_history.dart';
import 'providers.dart';

/// Pilihan rentang riwayat yang tersedia (hari).
const historyRanges = [7, 14, 30];

/// Rentang yang sedang dipilih pengguna.
final historyDaysProvider = StateProvider<int>((ref) => historyRanges.first);

/// Riwayat harian untuk lokasi beranda saat ini. Berbeda dengan provider
/// AQI lain, kegagalan di sini TIDAK diganti data contoh: angka riwayat
/// palsu menyesatkan, jadi layar menampilkan pesan gagal + tombol coba lagi.
final aqiHistoryProvider = FutureProvider<List<DailyAqi>>((ref) async {
  final loc = await ref.watch(locationProvider.future);
  final days = ref.watch(historyDaysProvider);
  return HistoryApi().getDaily(lat: loc.lat, lon: loc.lon, days: days);
});
