/// Preferensi tampilan Beranda LUMAIR.
///
/// Objek ini sengaja dibuat immutable agar mudah dikirim lewat Navigator
/// (argument route) dan dikembalikan lagi sebagai hasil `Navigator.pop`.
class HomePreferences {
  /// Tampilkan kartu rekomendasi kesehatan di Beranda.
  final bool showHealthAdvice;

  /// Tampilkan kartu prakiraan beberapa jam ke depan.
  final bool showForecast;

  /// Aktifkan banner peringatan saat AQI melewati ambang pribadi.
  final bool personalAlertEnabled;

  /// Ambang AQI yang dianggap masih nyaman (25–300).
  final double comfortThreshold;

  const HomePreferences({
    this.showHealthAdvice = true,
    this.showForecast = true,
    this.personalAlertEnabled = true,
    this.comfortThreshold = 100,
  });

  /// Nilai awal saat pengguna baru pertama kali membuka Beranda.
  static const defaults = HomePreferences();

  HomePreferences copyWith({
    bool? showHealthAdvice,
    bool? showForecast,
    bool? personalAlertEnabled,
    double? comfortThreshold,
  }) {
    return HomePreferences(
      showHealthAdvice: showHealthAdvice ?? this.showHealthAdvice,
      showForecast: showForecast ?? this.showForecast,
      personalAlertEnabled: personalAlertEnabled ?? this.personalAlertEnabled,
      comfortThreshold: comfortThreshold ?? this.comfortThreshold,
    );
  }

  /// Apakah AQI tertentu sudah melewati ambang nyaman pengguna.
  bool shouldWarn(int aqi) => personalAlertEnabled && aqi >= comfortThreshold;

  /// Jumlah kartu opsional yang sedang ditampilkan (dipakai di ringkasan).
  int get visibleCardCount =>
      (showHealthAdvice ? 1 : 0) + (showForecast ? 1 : 0);
}
