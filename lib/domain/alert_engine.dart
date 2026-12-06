import 'dart:convert';

import '../core/aqi_helper.dart';
import 'models/air_quality.dart';
import 'models/alert_settings.dart';

enum AlertKind { current, forecast }

/// Satu peringatan untuk satu lokasi.
class AqiAlert {
  final String placeKey;
  final String placeName;
  final AlertKind kind;

  /// AQI saat ini (kind=current) atau AQI puncak prakiraan (kind=forecast).
  final int aqi;
  final int severity;

  /// Hanya untuk kind=forecast: jam pertama ambang terlewati & jam puncak.
  final DateTime? firstTime;
  final DateTime? peakTime;

  const AqiAlert({
    required this.placeKey,
    required this.placeName,
    required this.kind,
    required this.aqi,
    required this.severity,
    this.firstTime,
    this.peakTime,
  });

  String get category => AqiHelper.category(aqi);

  /// Frasa pendek untuk judul notifikasi. Kategori "Sensitif" sengaja tidak
  /// dipakai mentah-mentah karena ambigu bagi orang awam.
  String get levelPhrase {
    switch (severity) {
      case 2:
        return 'kurang sehat';
      case 3:
        return 'tidak sehat';
      case 4:
        return 'sangat tidak sehat';
      case 5:
        return 'berbahaya';
      default:
        return 'sedang';
    }
  }

  /// Saran tindakan singkat sesuai tingkat bahaya (dipakai di notifikasi
  /// dan halaman detail peringatan).
  String get recommendation {
    if (severity >= 4) {
      return 'Sebaiknya tetap di dalam ruangan dan hindari olahraga di luar.';
    }
    if (severity == 3) {
      return 'Pakai masker saat keluar dan kurangi aktivitas di luar ruangan. '
          'Anak dan penderita asma sebaiknya di dalam ruangan.';
    }
    return 'Pakai masker bila lama di luar. Anak, lansia, dan penderita asma '
        'batasi aktivitas di luar ruangan.';
  }

  String get title => kind == AlertKind.current
      ? 'Udara $levelPhrase di $placeName'
      : 'Peringatan dini: udara di $placeName akan memburuk';

  String get body {
    if (kind == AlertKind.current) {
      return 'AQI $aqi, kategori $category. $recommendation';
    }
    final first = _hhmm(firstTime!);
    final peak = _hhmm(peakTime ?? firstTime!);
    final when = first == peak ? 'sekitar pukul $first' : 'mulai pukul $first, puncak $peak';
    return 'Diprediksi $levelPhrase (AQI $aqi) $when. $recommendation';
  }

  static String _hhmm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  /// Isi yang dibawa notifikasi supaya saat diketuk aplikasi bisa membuka
  /// halaman detail tanpa mengambil ulang data.
  String toPayload() => jsonEncode({
        'placeKey': placeKey,
        'placeName': placeName,
        'kind': kind.name,
        'aqi': aqi,
        'severity': severity,
        'firstTime': firstTime?.toIso8601String(),
        'peakTime': peakTime?.toIso8601String(),
      });

  static AqiAlert? fromPayload(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      DateTime? t(Object? v) => v == null ? null : DateTime.parse(v as String);
      return AqiAlert(
        placeKey: m['placeKey'] as String,
        placeName: m['placeName'] as String,
        kind: AlertKind.values.firstWhere((k) => k.name == m['kind']),
        aqi: (m['aqi'] as num).toInt(),
        severity: (m['severity'] as num).toInt(),
        firstTime: t(m['firstTime']),
        peakTime: t(m['peakTime']),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Satu baris riwayat notifikasi yang benar-benar terkirim (untuk layar
/// pengaturan). Beda dengan [AlertHistoryEntry] yang hanya untuk anti-spam.
class AlertLogEntry {
  final String placeName;
  final int aqi;
  final int severity;
  final AlertKind kind;
  final DateTime time;
  const AlertLogEntry({
    required this.placeName,
    required this.aqi,
    required this.severity,
    required this.kind,
    required this.time,
  });

  Map<String, dynamic> toJson() => {
        'placeName': placeName,
        'aqi': aqi,
        'severity': severity,
        'kind': kind.name,
        'time': time.toIso8601String(),
      };

  static AlertLogEntry? fromJson(Object? raw) {
    try {
      final m = raw as Map<String, dynamic>;
      return AlertLogEntry(
        placeName: m['placeName'] as String,
        aqi: (m['aqi'] as num).toInt(),
        severity: (m['severity'] as num).toInt(),
        kind: AlertKind.values.firstWhere((k) => k.name == m['kind']),
        time: DateTime.parse(m['time'] as String),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Catatan peringatan terakhir yang sudah dikirim per lokasi (anti-spam).
class AlertHistoryEntry {
  final int severity;
  final AlertKind kind;
  final DateTime notifiedAt;
  const AlertHistoryEntry({
    required this.severity,
    required this.kind,
    required this.notifiedAt,
  });

  Map<String, dynamic> toJson() => {
        'severity': severity,
        'kind': kind.name,
        'notifiedAt': notifiedAt.toIso8601String(),
      };

  static AlertHistoryEntry? fromJson(Object? raw) {
    try {
      final m = raw as Map<String, dynamic>;
      return AlertHistoryEntry(
        severity: (m['severity'] as num).toInt(),
        kind: AlertKind.values.firstWhere((k) => k.name == m['kind']),
        notifiedAt: DateTime.parse(m['notifiedAt'] as String),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Logika murni (tanpa I/O) — mudah di-unit-test.
class AlertEngine {
  /// Jeda minimum sebelum peringatan yang sama diulang untuk lokasi yang sama.
  static const cooldown = Duration(hours: 6);

  /// Kembalikan peringatan bila AQI sekarang / prakiraan melewati ambang.
  /// Null = udara aman (dan history lokasi ini sebaiknya dibersihkan).
  static AqiAlert? evaluate({
    required String placeKey,
    required String placeName,
    required int currentAqi,
    required List<ForecastPoint> forecast,
    required AlertSettings settings,
    required DateTime now,
  }) {
    final min = settings.minSeverity;

    // 1) Sudah melewati ambang sekarang.
    final curSev = AqiHelper.severity(currentAqi);
    if (curSev >= min) {
      return AqiAlert(
        placeKey: placeKey,
        placeName: placeName,
        kind: AlertKind.current,
        aqi: currentAqi,
        severity: curSev,
      );
    }

    // 2) Peringatan dini dari prakiraan beberapa jam ke depan.
    if (!settings.earlyWarning) return null;
    final horizon = now.add(Duration(hours: settings.leadHours));
    final over = forecast
        .where((p) =>
            p.time.isAfter(now.subtract(const Duration(minutes: 30))) &&
            !p.time.isAfter(horizon) &&
            AqiHelper.severity(p.aqi) >= min)
        .toList()
      ..sort((a, b) => a.time.compareTo(b.time));
    if (over.isEmpty) return null;

    final peak = over.reduce((a, b) => b.aqi > a.aqi ? b : a);
    return AqiAlert(
      placeKey: placeKey,
      placeName: placeName,
      kind: AlertKind.forecast,
      aqi: peak.aqi,
      severity: AqiHelper.severity(peak.aqi),
      firstTime: over.first.time,
      peakTime: peak.time,
    );
  }

  /// Apakah peringatan ini perlu dikirim, mengingat history sebelumnya?
  /// Kirim bila: belum pernah, level naik, forecast berubah jadi kenyataan,
  /// atau cooldown sudah lewat.
  static bool shouldNotify({
    required AqiAlert alert,
    required AlertHistoryEntry? previous,
    required DateTime now,
  }) {
    if (previous == null) return true;
    if (alert.severity > previous.severity) return true;
    if (previous.kind == AlertKind.forecast && alert.kind == AlertKind.current) {
      return true;
    }
    return now.difference(previous.notifiedAt) >= cooldown;
  }

  /// Jam tenang menahan notifikasi, kecuali darurat.
  static bool blockedByQuietHours({
    required AqiAlert alert,
    required AlertSettings settings,
    required DateTime now,
  }) {
    return settings.isQuietAt(now) &&
        alert.severity < AlertSettings.emergencySeverity;
  }

  /// "Tunda" menahan notifikasi sampai waktu tertentu, kecuali darurat.
  static bool blockedBySnooze({
    required AqiAlert alert,
    required DateTime? snoozeUntil,
    required DateTime now,
  }) {
    return snoozeUntil != null &&
        now.isBefore(snoozeUntil) &&
        alert.severity < AlertSettings.emergencySeverity;
  }
}