import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/aqi_helper.dart';
import '../../core/app_theme.dart';
import '../../core/cities.dart';
import '../../data/api/openmeteo_api.dart';
import '../../data/services/location_service.dart';
import '../../domain/models/air_quality.dart';
import '../../domain/providers.dart';
import '../widgets/aurora_background.dart';
import '../widgets/glass.dart';

/// Bandingkan Kota — dua kota berdampingan, verdict instan, dan detail
/// metrik yang sejajar. Semua warna, jarak, dan tipografi mengikuti token
/// LUMAIR agar konsisten dengan layar lain (Golden Rule 1).
class CompareScreen extends ConsumerStatefulWidget {
  const CompareScreen({super.key, this.api});

  /// Opsional agar layar bisa diuji tanpa jaringan.
  final OpenMeteoApi? api;

  @override
  ConsumerState<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends ConsumerState<CompareScreen> {
  late final OpenMeteoApi _api = widget.api ?? OpenMeteoApi();

  CompareCityRef? _cityA;
  CompareCityRef? _cityB;
  CompareCityRef? _myLocation;
  CompareCityRef? _defaultA;
  CompareCityRef? _defaultB;

  AirQualityReading? _readingA;
  AirQualityReading? _readingB;

  List<ForecastPoint>? _hourlyA;
  List<ForecastPoint>? _hourlyB;

  List<_SavedPair> _savedPairs = const [];

  static const _savedPairsKey = 'lumair_compare_pairs_v1';

  bool _initializing = true;
  bool _loading = false;
  bool _hourlyLoading = false;
  String? _error;

  // Mencegah respons lama menimpa pilihan kota terbaru.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSavedPairs());
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    CompareCityRef a;
    CompareCityRef b;
    CompareCityRef? myLocation;

    try {
      final loc = await ref.read(locationProvider.future);
      if (!mounted) return;
      a = CompareCityRef.fromLocation(loc);
      b = _defaultOpponent(a);
      myLocation = a;
    } catch (_) {
      // Lokasi tidak boleh memblokir fitur; pakai pasangan contoh yang jelas.
      a = CompareCityRef.fromCity(idCities.first);
      b = CompareCityRef.fromCity(idCities[2]);
    }

    if (!mounted) return;
    setState(() {
      // Null saat lokasi gagal dibaca → chip "Lokasi Saya" tidak ditampilkan
      // agar tidak mengklaim kota yang sebenarnya bukan lokasi pengguna.
      _myLocation = myLocation;
      _cityA = a;
      _cityB = b;
      _defaultA = a;
      _defaultB = b;
      _initializing = false;
      _error = null;
    });
    await _load();
  }

  CompareCityRef _defaultOpponent(CompareCityRef from) {
    final jakarta = _cityByName('Jakarta');
    final bandung = _cityByName('Bandung');
    return _isJakarta(from) ? bandung : jakarta;
  }

  Future<void> _load() async {
    final a = _cityA;
    final b = _cityB;
    if (a == null || b == null) return;

    final gen = ++_generation;
    setState(() {
      _loading = true;
      _hourlyLoading = true;
      _error = null;
    });

    // Tren 24 jam diambil paralel dan langsung "dikonsumsi" lewat catchError
    // agar kegagalan grafik tidak pernah menjadi unhandled async error.
    final hourlyFuture = Future.wait([
      _api.getHourly24(lat: a.lat, lon: a.lon),
      _api.getHourly24(lat: b.lat, lon: b.lon),
    ]).catchError((Object _) => <List<ForecastPoint>>[]);

    try {
      final results = await Future.wait([
        _api.getCurrent(lat: a.lat, lon: a.lon, placeName: a.name),
        _api.getCurrent(lat: b.lat, lon: b.lon, placeName: b.name),
      ]);
      if (!mounted || gen != _generation) return;
      setState(() {
        _readingA = results[0];
        _readingB = results[1];
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _loading = false;
        _error =
            'Data salah satu kota belum bisa diambil. Periksa koneksi internet, lalu coba lagi.';
      });
      await hourlyFuture;
      if (!mounted || gen != _generation) return;
      setState(() {
        _hourlyA = null;
        _hourlyB = null;
        _hourlyLoading = false;
      });
      return;
    }

    final hourly = await hourlyFuture;
    if (!mounted || gen != _generation) return;
    setState(() {
      if (hourly.length == 2) {
        _hourlyA = hourly[0];
        _hourlyB = hourly[1];
      } else {
        _hourlyA = null;
        _hourlyB = null;
      }
      _hourlyLoading = false;
    });
  }

  void _selectPair(CompareCityRef a, CompareCityRef b) {
    if (sameCompareCity(a, b)) {
      _notify('Kota A dan Kota B tidak boleh sama.');
      return;
    }
    setState(() {
      _cityA = a;
      _cityB = b;
      _readingA = null;
      _readingB = null;
      _hourlyA = null;
      _hourlyB = null;
      _error = null;
    });
    _load();
  }

  void _selectCity(bool isA, CompareCityRef city) {
    final opponent = isA ? _cityB : _cityA;
    final current = isA ? _cityA : _cityB;
    if (opponent != null && sameCompareCity(city, opponent)) return;
    if (current != null && sameCompareCity(city, current)) return;

    setState(() {
      if (isA) {
        _cityA = city;
      } else {
        _cityB = city;
      }
      _readingA = null;
      _readingB = null;
      _hourlyA = null;
      _hourlyB = null;
      _error = null;
    });
    _load();
  }

  void _swap() {
    final first = _cityA;
    final second = _cityB;
    if (first == null || second == null) return;
    setState(() {
      _cityA = second;
      _cityB = first;
      final reading = _readingA;
      _readingA = _readingB;
      _readingB = reading;
      final hourly = _hourlyA;
      _hourlyA = _hourlyB;
      _hourlyB = hourly;
    });
    // Tetap ambil data terbaru; bacaan lama sudah ditukar agar tidak
    // menampilkan angka kota yang salah selama proses refresh.
    _load();
    _notify('Posisi ${first.name} dan ${second.name} ditukar.');
  }

  bool get _currentPairSaved {
    final a = _cityA;
    final b = _cityB;
    if (a == null || b == null) return false;
    return _savedPairs.any(
      (pair) => sameComparePair(a, b, pair.a, pair.b),
    );
  }

  bool get _isDefaultPair {
    final a = _cityA;
    final b = _cityB;
    final defaultA = _defaultA;
    final defaultB = _defaultB;
    if (a == null || b == null || defaultA == null || defaultB == null) {
      return true;
    }
    return sameCompareCity(a, defaultA) && sameCompareCity(b, defaultB);
  }

  Future<void> _loadSavedPairs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_savedPairsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;

      final pairs = <_SavedPair>[];
      for (final item in decoded) {
        final pair = _SavedPair.tryParse(item);
        if (pair == null) continue;
        final duplicate = pairs.any(
          (other) => sameComparePair(pair.a, pair.b, other.a, other.b),
        );
        if (duplicate) continue;
        pairs.add(pair);
        if (pairs.length >= 6) break;
      }
      if (!mounted) return;
      setState(() => _savedPairs = pairs);
    } catch (_) {
      // Penyimpanan lokal tidak boleh memblokir fitur perbandingan.
    }
  }

  Future<void> _persistSavedPairs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _savedPairsKey,
        jsonEncode([for (final pair in _savedPairs) pair.toJson()]),
      );
    } catch (_) {
      // Abaikan kegagalan tulis; daftar tetap hidup di sesi ini.
    }
  }

  void _saveCurrentPair() {
    final a = _cityA;
    final b = _cityB;
    if (a == null || b == null) return;

    if (_currentPairSaved) {
      _notify('Pasangan ${a.name} vs ${b.name} sudah tersimpan.');
      return;
    }
    if (_savedPairs.length >= 6) {
      _notify('Maksimal 6 pasangan tersimpan. Hapus salah satu dulu.');
      return;
    }

    final pair = _SavedPair(a, b);
    setState(() => _savedPairs = [..._savedPairs, pair]);
    unawaited(_persistSavedPairs());
    _notify('Pasangan ${pair.label} disimpan.');
  }

  void _deleteSavedPair(int index) {
    if (index < 0 || index >= _savedPairs.length) return;
    final pair = _savedPairs[index];
    setState(() {
      final next = [..._savedPairs]..removeAt(index);
      _savedPairs = next;
    });
    unawaited(_persistSavedPairs());

    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Pasangan ${pair.label} dihapus.'),
          action: SnackBarAction(
            label: 'Urungkan',
            onPressed: () => _restoreSavedPair(pair, index),
          ),
        ),
      );
  }

  void _restoreSavedPair(_SavedPair pair, int index) {
    if (!mounted) return;
    if (_savedPairs.any(
      (other) => sameComparePair(pair.a, pair.b, other.a, other.b),
    )) {
      return;
    }
    if (_savedPairs.length >= 6) {
      _notify('Tidak bisa mengurungkan: daftar pasangan sudah penuh.');
      return;
    }
    setState(() {
      final next = [..._savedPairs];
      next.insert(index.clamp(0, next.length), pair);
      _savedPairs = next;
    });
    unawaited(_persistSavedPairs());
    _notify('Pasangan ${pair.label} dikembalikan.');
  }

  void _resetToDefault() {
    final a = _defaultA;
    final b = _defaultB;
    if (a == null || b == null) return;
    _selectPair(a, b);
    _notify('Kembali ke perbandingan awal.');
  }

  Future<void> _openPicker(bool isA) async {
    final current = isA ? _cityA : _cityB;
    final opponent = isA ? _cityB : _cityA;
    if (current == null || opponent == null) return;

    final picked = await _showCompareCityPicker(
      context,
      slotLabel: isA ? 'Kota A' : 'Kota B',
      current: current,
      opponent: opponent,
      myLocation: _myLocation,
    );
    if (!mounted || picked == null) return;
    _selectCity(isA, picked);
  }

  void _notify(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final a = _readingA;
    final b = _readingB;
    final hasData = a != null && b != null;
    final lowerAqi = hasData ? (a.usAqi <= b.usAqi ? a.usAqi : b.usAqi) : null;

    return Scaffold(
      backgroundColor: AppTheme.night,
      // AppBar solid: konten tidak pernah menggulir di belakang judul/tombol.
      extendBodyBehindAppBar: false,
      appBar: AppBar(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: AppTheme.night,
        surfaceTintColor: Colors.transparent,
        foregroundColor: AppTheme.textPrimary,
        // Batas tipis agar AppBar tetap terpisah dari konten saat digulir.
        shape: const Border(
          bottom: BorderSide(color: Color(0x1FFFFFFF), width: 1),
        ),
        title: const _CompareTitle(),
        actions: [
          if (!_isDefaultPair)
            IconButton(
              onPressed: _resetToDefault,
              icon: const Icon(Icons.restart_alt_rounded),
              tooltip: 'Kembalikan ke perbandingan awal',
            ),
          IconButton(
            onPressed:
                _cityA == null || _cityB == null ? null : _saveCurrentPair,
            icon: Icon(
              _currentPairSaved
                  ? Icons.bookmark_rounded
                  : Icons.bookmark_border_rounded,
              color: _currentPairSaved ? AppTheme.accent : null,
            ),
            tooltip: _currentPairSaved
                ? 'Pasangan tersimpan'
                : 'Simpan pasangan ini',
          ),
          _RefreshAction(
            loading: _initializing || _loading,
            onPressed: _load,
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          AuroraBackground(
            // Warna AQI tetap terasa, tetapi dicampur emerald agar tint
            // kuning/kecokelatan di area atas tidak mendominasi tema gelap.
            accent: lowerAqi == null
                ? AppTheme.accent
                : Color.lerp(
                    AppTheme.accent,
                    AqiHelper.color(lowerAqi),
                    0.32,
                  )!,
            severity: hasData
                ? math.max(
                    AqiHelper.severity(a.usAqi),
                    AqiHelper.severity(b.usAqi),
                  )
                : 0,
          ),
          // Scrim gelap bertahap di bagian atas: menjaga kontras teks
          // sekunder tanpa menghilangkan identitas aurora LUMAIR.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 160,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      AppTheme.night.withValues(alpha: 0.94),
                      AppTheme.night.withValues(alpha: 0.62),
                      AppTheme.night.withValues(alpha: 0.0),
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            // Golden Rule aksesibilitas: konten terakhir tidak menempel
            // ke tepi bawah / gesture bar.
            minimum: const EdgeInsets.only(bottom: AppSpacing.xxl),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 760;
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.lg,
                    AppSpacing.lg,
                    AppSpacing.xl,
                  ),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: wide ? 1180 : 980,
                        ),
                        child: _buildContent(context, wide: wide),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _headerSection(CompareCityRef a, CompareCityRef b) {
    return [
      const Text(
        'Pilih dua kota untuk melihat mana yang lebih bersih hari ini.',
        style: TextStyle(
          // Kontras >0.80 agar tetap terbaca di atas aurora bertint.
          color: Color(0xD9FFFFFF),
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          height: 1.45,
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      const Text('PILIH DUA KOTA', style: AppTextStyles.sectionLabel),
      const SizedBox(height: AppSpacing.sm),
      _CitySelector(
        cityA: a,
        cityB: b,
        onPickA: () => _openPicker(true),
        onPickB: () => _openPicker(false),
        onSwap: _swap,
      ),
      if (_savedPairs.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.md),
        const Text('PASANGAN TERSIMPAN', style: AppTextStyles.sectionLabel),
        const SizedBox(height: AppSpacing.sm),
        _SavedPairChips(
          pairs: _savedPairs,
          currentA: a,
          currentB: b,
          onPick: (pair) => _selectPair(pair.a, pair.b),
          onDelete: _deleteSavedPair,
        ),
      ],
      const SizedBox(height: AppSpacing.md),
      const Text('PINTASAN CEPAT', style: AppTextStyles.sectionLabel),
      const SizedBox(height: AppSpacing.sm),
      _ShortcutChips(
        myLocation: _myLocation,
        cityA: a,
        cityB: b,
        onPickPair: _selectPair,
        onBlocked: _notify,
      ),
    ];
  }

  Widget _column(List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _buildContent(BuildContext context, {required bool wide}) {
    if (_initializing) {
      return const _PreparingView();
    }

    final a = _cityA;
    final b = _cityB;
    if (a == null || b == null) {
      return _ErrorPanel(
        cities: 'kota yang dipilih',
        onRetry: () => _bootstrap(),
      );
    }

    final header = _headerSection(a, b);
    final hasData = _readingA != null && _readingB != null;

    if (!hasData) {
      final panel = (_error != null && !_loading)
          ? _ErrorPanel(
              cities: '${a.name} dan ${b.name}',
              onRetry: _load,
            )
          : _LoadingComparison(a: a, b: b);
      if (wide) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _column([...header]),
            ),
            const SizedBox(width: AppSpacing.lg),
            Expanded(child: panel),
          ],
        );
      }
      return _column([
        ...header,
        const SizedBox(height: AppSpacing.lg),
        panel,
      ]);
    }

    final readingA = _readingA!;
    final readingB = _readingB!;
    final verdict = CompareVerdict.from(readingA, readingB, a, b);
    final pairKey = '${a.name}|${b.name}|${readingA.usAqi}|${readingB.usAqi}';

    final left = <Widget>[
      ...header,
      const SizedBox(height: AppSpacing.lg),
      if (_loading) ...[
        const _UpdatingRow(),
        const SizedBox(height: AppSpacing.md),
      ],
      if (_error != null) ...[
        _StaleBanner(onRetry: _load),
        const SizedBox(height: AppSpacing.md),
      ],
      _CompareSwitch(
        motionKey: 'verdict-$pairKey',
        child: _VerdictCard(verdict: verdict),
      ),
      const SizedBox(height: AppSpacing.lg),
      const Text('SKOR KOTA BERDAMPINGAN', style: AppTextStyles.sectionLabel),
      const SizedBox(height: AppSpacing.sm),
      _CompareSwitch(
        motionKey: 'score-$pairKey',
        child: _ScoreCards(
          cityA: a,
          cityB: b,
          readingA: readingA,
          readingB: readingB,
          tied: verdict.tied,
        ),
      ),
    ];

    final right = <Widget>[
      _CompareSwitch(
        motionKey: 'trend-${a.name}-${b.name}',
        child: _CompareTrendCard(
          cityA: a,
          cityB: b,
          pointsA: _hourlyA,
          pointsB: _hourlyB,
          loading: _hourlyLoading,
        ),
      ),
      const SizedBox(height: AppSpacing.lg),
      _CompareSwitch(
        motionKey: 'pollutant-${a.name}-${b.name}',
        child: _PollutantCard(
          cityA: a,
          cityB: b,
          readingA: readingA,
          readingB: readingB,
        ),
      ),
    ];

    if (wide) {
      return _column([
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _column(left)),
            const SizedBox(width: AppSpacing.lg),
            Expanded(child: _column(right)),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        const _InfoNote(),
      ]);
    }

    return _column([
      ...left,
      const SizedBox(height: AppSpacing.lg),
      ...right,
      const SizedBox(height: AppSpacing.lg),
      const _InfoNote(),
    ]);
  }
}

/// Representasi kota yang ringan untuk perbandingan.
class CompareCityRef {
  final String name;
  final String? subtitle;
  final double lat;
  final double lon;

  const CompareCityRef({
    required this.name,
    required this.lat,
    required this.lon,
    this.subtitle,
  });

  factory CompareCityRef.fromCity(IdCity city) => CompareCityRef(
        name: city.name,
        lat: city.lat,
        lon: city.lon,
      );

  factory CompareCityRef.fromLocation(UserLocation location) => CompareCityRef(
        name: _shortName(location.name),
        lat: location.lat,
        lon: location.lon,
      );

  factory CompareCityRef.fromPlace(FavoritePlace place) => CompareCityRef(
        name: _shortName(place.name),
        subtitle: place.name,
        lat: place.lat,
        lon: place.lon,
      );
}

String _shortName(String raw) {
  final first = raw.split(',').first.trim();
  return first.isEmpty ? raw : first;
}

CompareCityRef _cityByName(String name) {
  final city = idCities.firstWhere((item) => item.name == name);
  return CompareCityRef.fromCity(city);
}

bool _isJakarta(CompareCityRef city) {
  final jakarta = idCities.first;
  final closeEnough = (city.lat - jakarta.lat).abs() < 0.08 &&
      (city.lon - jakarta.lon).abs() < 0.08;
  return closeEnough || city.name.toLowerCase().contains('jakarta');
}

bool sameCompareCity(CompareCityRef a, CompareCityRef b) {
  final sameName = a.name.trim().toLowerCase() == b.name.trim().toLowerCase();
  final closeEnough =
      (a.lat - b.lat).abs() < 0.05 && (a.lon - b.lon).abs() < 0.05;
  return sameName || closeEnough;
}

bool sameComparePair(
  CompareCityRef a,
  CompareCityRef b,
  CompareCityRef first,
  CompareCityRef second,
) {
  return (sameCompareCity(a, first) && sameCompareCity(b, second)) ||
      (sameCompareCity(a, second) && sameCompareCity(b, first));
}

/// Pasangan kota favorit yang disimpan di perangkat pengguna.
class _SavedPair {
  final CompareCityRef a;
  final CompareCityRef b;

  const _SavedPair(this.a, this.b);

  String get label => '${a.name} vs ${b.name}';

  Map<String, Object?> toJson() => {
        'a': _cityToJson(a),
        'b': _cityToJson(b),
      };

  static _SavedPair? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final a = _cityFromJson(raw['a']);
    final b = _cityFromJson(raw['b']);
    if (a == null || b == null || sameCompareCity(a, b)) return null;
    return _SavedPair(a, b);
  }
}

Map<String, Object?> _cityToJson(CompareCityRef city) => {
      'name': city.name,
      'lat': city.lat,
      'lon': city.lon,
      if (city.subtitle != null) 'subtitle': city.subtitle,
    };

CompareCityRef? _cityFromJson(Object? raw) {
  if (raw is! Map) return null;
  final name = raw['name'];
  final lat = raw['lat'];
  final lon = raw['lon'];
  if (name is! String || lat is! num || lon is! num) return null;
  final subtitle = raw['subtitle'];
  return CompareCityRef(
    name: name,
    lat: lat.toDouble(),
    lon: lon.toDouble(),
    subtitle: subtitle is String ? subtitle : null,
  );
}

String _clock(DateTime time) {
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

String _tzLabel(double lon) {
  if (lon < 95 || lon > 141) return '';
  if (lon < 112.5) return 'WIB';
  if (lon < 127.5) return 'WITA';
  return 'WIT';
}

/// Dua kartu kota + tombol tukar di tengah.
class _CitySelector extends StatelessWidget {
  final CompareCityRef cityA;
  final CompareCityRef cityB;
  final VoidCallback onPickA;
  final VoidCallback onPickB;
  final VoidCallback onSwap;

  const _CitySelector({
    required this.cityA,
    required this.cityB,
    required this.onPickA,
    required this.onPickB,
    required this.onSwap,
  });

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _CitySlot(
              label: 'KOTA A',
              city: cityA,
              accent: AppTheme.accent,
              onTap: onPickA,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Center(child: _SwapButton(onTap: onSwap)),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: _CitySlot(
              label: 'KOTA B',
              city: cityB,
              accent: AppTheme.sky,
              onTap: onPickB,
            ),
          ),
        ],
      ),
    );
  }
}

class _CitySlot extends StatelessWidget {
  final String label;
  final CompareCityRef city;
  final Color accent;
  final VoidCallback onTap;

  const _CitySlot({
    required this.label,
    required this.city,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: accent.withValues(alpha: 0.07),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: accent.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                children: [
                  Icon(Icons.location_city_rounded, size: 14, color: accent),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    label,
                    style: TextStyle(
                      color: accent,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Tooltip(
                message: city.name,
                child: Text(
                  city.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Ketuk untuk ganti',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.80),
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.expand_more_rounded,
                    size: 14,
                    color: AppTheme.textMuted,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SwapButton extends StatelessWidget {
  final VoidCallback onTap;

  const _SwapButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Tukar posisi kota',
      child: Semantics(
        button: true,
        label: 'Tukar posisi kota',
        child: Material(
          color: AppTheme.accent.withValues(alpha: 0.16),
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: const SizedBox(
              width: 48,
              height: 48,
              child: Icon(
                Icons.swap_horiz_rounded,
                color: AppTheme.accent,
                size: 24,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Transisi halus saat pasangan kota atau datanya berubah.
///
/// Menghormati preferensi aksesibilitas "reduce motion": bila animasi
/// dinonaktifkan, konten langsung ditukar tanpa transisi.
class _CompareSwitch extends StatelessWidget {
  final String motionKey;
  final Widget child;

  const _CompareSwitch({required this.motionKey, required this.child});

  @override
  Widget build(BuildContext context) {
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return AnimatedSwitcher(
      duration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 240),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.02),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: KeyedSubtree(
        key: ValueKey(motionKey),
        child: child,
      ),
    );
  }
}

/// Deretan chip pasangan kota favorit + tombol hapus per item.
class _SavedPairChips extends StatelessWidget {
  final List<_SavedPair> pairs;
  final CompareCityRef currentA;
  final CompareCityRef currentB;
  final ValueChanged<_SavedPair> onPick;
  final ValueChanged<int> onDelete;

  const _SavedPairChips({
    required this.pairs,
    required this.currentA,
    required this.currentB,
    required this.onPick,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: pairs.length,
        separatorBuilder: (_, __) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (context, index) {
          final pair = pairs[index];
          final active = sameComparePair(
            currentA,
            currentB,
            pair.a,
            pair.b,
          );
          return Material(
            color: active
                ? AppTheme.accent.withValues(alpha: 0.16)
                : Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(999),
            child: InkWell(
              onTap: () => onPick(pair),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.only(left: AppSpacing.md, right: 2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: active
                        ? AppTheme.accent.withValues(alpha: 0.6)
                        : Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 148),
                      child: Text(
                        pair.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: active ? AppTheme.accent : AppTheme.textSoft,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Tooltip(
                      message: 'Hapus pasangan tersimpan',
                      child: IconButton(
                        onPressed: () => onDelete(index),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        iconSize: 16,
                        visualDensity: VisualDensity.compact,
                        color: AppTheme.textMuted,
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Pintasan pasangan populer — geser horizontal (Universal Usability).
class _ShortcutChips extends StatelessWidget {
  final CompareCityRef? myLocation;
  final CompareCityRef cityA;
  final CompareCityRef cityB;
  final void Function(CompareCityRef a, CompareCityRef b) onPickPair;
  final void Function(String message) onBlocked;

  const _ShortcutChips({
    required this.myLocation,
    required this.cityA,
    required this.cityB,
    required this.onPickPair,
    required this.onBlocked,
  });

  @override
  Widget build(BuildContext context) {
    final chips = <Widget>[];
    final location = myLocation;

    if (location != null) {
      final jakarta = _cityByName('Jakarta');
      final blocked = sameCompareCity(location, jakarta);
      chips.add(
        _ShortcutChip(
          label: 'Lokasi Saya vs Jakarta',
          icon:
              blocked ? Icons.lock_outline_rounded : Icons.my_location_rounded,
          active: !blocked && sameComparePair(cityA, cityB, location, jakarta),
          muted: blocked,
          onTap: blocked
              ? () => onBlocked(
                    'Lokasi kamu sudah Jakarta. Pilih kota pembanding lain lewat slot kota.',
                  )
              : () => onPickPair(location, jakarta),
        ),
      );
    }

    const pairs = [
      ('Medan', 'Bandung'),
      ('Jakarta', 'Surabaya'),
      ('Jakarta', 'Denpasar'),
    ];
    for (final pair in pairs) {
      final first = _cityByName(pair.$1);
      final second = _cityByName(pair.$2);
      chips.add(
        _ShortcutChip(
          label: '${pair.$1} vs ${pair.$2}',
          icon: Icons.compare_arrows_rounded,
          active: sameComparePair(cityA, cityB, first, second),
          onTap: () => onPickPair(first, second),
        ),
      );
    }

    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.zero,
        itemCount: chips.length,
        separatorBuilder: (_, __) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (_, index) => chips[index],
      ),
    );
  }
}

class _ShortcutChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool active;
  final bool muted;
  final VoidCallback onTap;

  const _ShortcutChip({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
    this.muted = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = active
        ? AppTheme.accent
        : (muted ? AppTheme.textMuted : AppTheme.textSoft);

    return Material(
      color: active
          ? AppTheme.accent.withValues(alpha: 0.16)
          : Colors.white.withValues(alpha: muted ? 0.03 : 0.06),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active
                  ? AppTheme.accent.withValues(alpha: 0.7)
                  : Colors.white.withValues(alpha: muted ? 0.08 : 0.14),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: AppSpacing.xs),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (active) ...[
                const SizedBox(width: AppSpacing.xs),
                const Icon(
                  Icons.check_circle_rounded,
                  size: 14,
                  color: AppTheme.accent,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Hasil perbandingan yang sudah dihitung sekali per pasangan bacaan.
class CompareVerdict {
  final bool tied;
  final String title;
  final int diff;
  final int percent;
  final CompareCityRef winner;
  final CompareCityRef loser;
  final Color color;
  final String advice;

  const CompareVerdict({
    required this.tied,
    required this.title,
    required this.diff,
    required this.percent,
    required this.winner,
    required this.loser,
    required this.color,
    required this.advice,
  });

  factory CompareVerdict.from(
    AirQualityReading readingA,
    AirQualityReading readingB,
    CompareCityRef cityA,
    CompareCityRef cityB,
  ) {
    final aqiA = readingA.usAqi;
    final aqiB = readingB.usAqi;
    final diff = (aqiA - aqiB).abs();
    final tied = diff <= 3;
    final aWins = aqiA <= aqiB;
    final winner = aWins ? cityA : cityB;
    final loser = aWins ? cityB : cityA;
    final winnerAqi = aWins ? aqiA : aqiB;
    final loserAqi = aWins ? aqiB : aqiA;
    final percent = loserAqi <= 0 ? 0 : ((diff / loserAqi) * 100).round();

    return CompareVerdict(
      tied: tied,
      title: tied ? 'Kualitas Udara Setara' : '${winner.name} Lebih Bersih',
      diff: diff,
      percent: percent,
      winner: winner,
      loser: loser,
      color: AqiHelper.color(tied ? math.min(aqiA, aqiB) : winnerAqi),
      advice: _adviceFor(
        tied: tied,
        winner: winner,
        loser: loser,
        winnerAqi: winnerAqi,
        loserAqi: loserAqi,
      ),
    );
  }

  String get numberText => tied ? '$diff' : '-$diff';

  String get unitText => tied ? 'poin US AQI' : 'US AQI';

  String get diffText => tied
      ? 'Selisih $diff poin — praktis sama'
      : '$percent% lebih bersih dari ${loser.name}';
}

String _adviceFor({
  required bool tied,
  required CompareCityRef winner,
  required CompareCityRef loser,
  required int winnerAqi,
  required int loserAqi,
}) {
  // Bila keduanya sama-sama tidak sehat, saran harus menyebut keduanya —
  // bukan hanya kota yang kalah — agar pengguna tidak salah menyimpulkan.
  if (winnerAqi > 150) {
    return 'Kedua kota berada di kategori Tidak Sehat — tunda aktivitas luar '
        'ruangan bila memungkinkan dan pakai masker jika harus keluar.';
  }
  if (tied) {
    if (winnerAqi > 100) {
      return 'Dua kota hampir sama dan sama-sama kurang sehat — kurangi '
          'aktivitas luar yang lama dan pantau kategori AQI.';
    }
    return 'Dua kota hampir sama — pilih yang paling dekat dan tetap cek '
        'kategori AQI sebelum keluar.';
  }
  if (loserAqi > 150) {
    return 'Di ${loser.name} udaranya belum sehat; batasi aktivitas luar dan '
        'pakai masker.';
  }
  if (winnerAqi <= 50) {
    return 'Untuk agenda luar ruangan, ${winner.name} pilihan paling nyaman '
        'hari ini.';
  }
  if (winnerAqi <= 100) {
    return '${winner.name} lebih nyaman; kelompok sensitif tetap waspada saat '
        'lama di luar.';
  }
  return '${winner.name} lebih rendah, tetapi tetap batasi aktivitas luar yang '
      'lama.';
}

class _VerdictCard extends StatelessWidget {
  final CompareVerdict verdict;

  const _VerdictCard({required this.verdict});

  @override
  Widget build(BuildContext context) {
    final v = verdict;
    return GlassCard(
      radius: 24,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          v.color.withValues(alpha: 0.20),
          Colors.white.withValues(alpha: 0.04),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                v.tied ? Icons.balance_rounded : Icons.verified_rounded,
                size: 18,
                color: v.color,
              ),
              const SizedBox(width: AppSpacing.sm),
              const Expanded(
                child: Text(
                  'HASIL PERBANDINGAN',
                  style: AppTextStyles.sectionLabel,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: v.color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: v.color.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: [
                Icon(
                  v.tied ? Icons.balance_rounded : Icons.check_circle_rounded,
                  size: 22,
                  color: v.color,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    v.title,
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      v.numberText,
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        height: 1,
                        letterSpacing: -1,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        v.unitText,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.86),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  v.diffText,
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.tips_and_updates_outlined,
                size: 16,
                color: AppTheme.textSoft,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(v.advice, style: AppTextStyles.body),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ScoreCards extends StatelessWidget {
  final CompareCityRef cityA;
  final CompareCityRef cityB;
  final AirQualityReading readingA;
  final AirQualityReading readingB;
  final bool tied;

  const _ScoreCards({
    required this.cityA,
    required this.cityB,
    required this.readingA,
    required this.readingB,
    required this.tied,
  });

  @override
  Widget build(BuildContext context) {
    final aIsCleaner = !tied && readingA.usAqi < readingB.usAqi;
    final bIsCleaner = !tied && readingB.usAqi < readingA.usAqi;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _ScoreCard(
              slotLabel: 'KOTA A',
              slotColor: AppTheme.accent,
              city: cityA,
              reading: readingA,
              isCleaner: aIsCleaner,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: _ScoreCard(
              slotLabel: 'KOTA B',
              slotColor: AppTheme.sky,
              city: cityB,
              reading: readingB,
              isCleaner: bIsCleaner,
            ),
          ),
        ],
      ),
    );
  }
}

class _ScoreCard extends StatelessWidget {
  final String slotLabel;
  final Color slotColor;
  final CompareCityRef city;
  final AirQualityReading reading;
  final bool isCleaner;

  const _ScoreCard({
    required this.slotLabel,
    required this.slotColor,
    required this.city,
    required this.reading,
    required this.isCleaner,
  });

  @override
  Widget build(BuildContext context) {
    final aqiColor = AqiHelper.color(reading.usAqi);
    final tz = _tzLabel(reading.lon);
    final time = 'Diukur ${_clock(reading.time)}${tz.isEmpty ? '' : ' $tz'}';

    return GlassCard(
      radius: 20,
      padding: const EdgeInsets.all(AppSpacing.md),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          aqiColor.withValues(alpha: 0.12),
          Colors.white.withValues(alpha: 0.04),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: slotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                slotLabel,
                style: TextStyle(
                  color: slotColor,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                ),
              ),
              const Spacer(),
              const Icon(
                Icons.location_city_rounded,
                size: 14,
                color: AppTheme.textMuted,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            height: 20,
            child: Tooltip(
              message: city.name,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  city.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          // Tinggi badge dikunci di kedua kartu → angka & metrik selalu lurus.
          SizedBox(
            height: 24,
            child: isCleaner
                ? const Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: _CleanerBadge(),
                    ),
                  )
                : null,
          ),
          const SizedBox(height: AppSpacing.xs),
          SizedBox(
            height: 46,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Text(
                '${reading.usAqi}',
                style: TextStyle(
                  color: aqiColor,
                  fontSize: 42,
                  fontWeight: FontWeight.w800,
                  height: 1,
                  letterSpacing: -1.5,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            height: 26,
            child: _CategoryBadge(aqi: reading.usAqi, color: aqiColor),
          ),
          const SizedBox(height: AppSpacing.md),
          const Divider(height: 1, color: Colors.white24),
          const SizedBox(height: AppSpacing.sm),
          _MetricRow(
            icon: Icons.blur_on,
            label: 'Dominan',
            value: AqiHelper.dominantLabel(reading.dominant),
          ),
          _MetricRow(
            icon: Icons.grain,
            label: 'PM2.5',
            value: '${reading.pm25.toStringAsFixed(1)} µg/m³',
          ),
          _MetricRow(
            icon: Icons.thermostat_outlined,
            label: 'Suhu',
            value: reading.temp == null
                ? '—'
                : '${reading.temp!.toStringAsFixed(1)} °C',
          ),
          _MetricRow(
            icon: Icons.water_drop_outlined,
            label: 'Kelembapan',
            value: reading.humidity == null
                ? '—'
                : '${reading.humidity!.toStringAsFixed(0)}%',
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              const Icon(
                Icons.schedule_rounded,
                size: 13,
                color: AppTheme.textMuted,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  time,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CleanerBadge extends StatelessWidget {
  const _CleanerBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppTheme.accent.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppTheme.accent.withValues(alpha: 0.5)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle_rounded, size: 12, color: AppTheme.accent),
          SizedBox(width: 3),
          Text(
            'Lebih bersih',
            style: TextStyle(
              color: AppTheme.accent,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryBadge extends StatelessWidget {
  final int aqi;
  final Color color;

  const _CategoryBadge({required this.aqi, required this.color});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: color.withValues(alpha: 0.5)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                AqiHelper.category(aqi),
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _MetricRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    // Tinggi baris dikunci agar metrik kiri & kanan sejajar horizontal,
    // termasuk saat nama kota/polutan berbeda panjang.
    return SizedBox(
      height: 20,
      child: Row(
        children: [
          Icon(icon, size: 12, color: AppTheme.textMuted),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                label,
                maxLines: 1,
                style: const TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 60),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
                maxLines: 1,
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoNote extends StatelessWidget {
  const _InfoNote();

  @override
  Widget build(BuildContext context) {
    return const Text(
      'US AQI 0–500 — makin rendah makin bersih. Persentase dihitung dari '
      'selisih AQI kota yang lebih kotor. Sumber: Open-Meteo.',
      textAlign: TextAlign.center,
      style: AppTextStyles.caption,
    );
  }
}

/// Grafik dua garis 24 jam + legenda rata-rata + insight jam terbaik.
class _CompareTrendCard extends StatelessWidget {
  final CompareCityRef cityA;
  final CompareCityRef cityB;
  final List<ForecastPoint>? pointsA;
  final List<ForecastPoint>? pointsB;
  final bool loading;

  const _CompareTrendCard({
    required this.cityA,
    required this.cityB,
    required this.pointsA,
    required this.pointsB,
    required this.loading,
  });

  @override
  Widget build(BuildContext context) {
    final a = pointsA;
    final b = pointsB;
    final hasData = a != null && b != null && a.isNotEmpty && b.isNotEmpty;

    return GlassCard(
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.show_chart_rounded,
                size: 18,
                color: AppTheme.textMuted,
              ),
              SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Tren AQI 24 Jam ke Depan',
                  style: AppTextStyles.sectionTitle,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          const Text(
            'Dua kota dalam satu grafik. Garis putus-putus menandai ambang '
            'kategori 50, 100, dan 150.',
            style: AppTextStyles.hint,
          ),
          const SizedBox(height: AppSpacing.md),
          if (loading && !hasData)
            const _TrendLoading()
          else if (!hasData)
            const _TrendUnavailable()
          else
            _TrendChart(cityA: cityA, cityB: cityB, pointsA: a, pointsB: b),
        ],
      ),
    );
  }
}

class _TrendLoading extends StatelessWidget {
  const _TrendLoading();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 150,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            SizedBox(height: AppSpacing.md),
            Text('Mengambil prakiraan 24 jam dua kota…',
                style: AppTextStyles.hint),
          ],
        ),
      ),
    );
  }
}

class _TrendUnavailable extends StatelessWidget {
  const _TrendUnavailable();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: const Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 18, color: AppTheme.textMuted),
          SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Data tren 24 jam belum tersedia. Ketuk muat ulang di kanan atas.',
              style: AppTextStyles.hint,
            ),
          ),
        ],
      ),
    );
  }
}

class _TrendChart extends StatelessWidget {
  final CompareCityRef cityA;
  final CompareCityRef cityB;
  final List<ForecastPoint> pointsA;
  final List<ForecastPoint> pointsB;

  const _TrendChart({
    required this.cityA,
    required this.cityB,
    required this.pointsA,
    required this.pointsB,
  });

  static String _hour(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:00';

  @override
  Widget build(BuildContext context) {
    final count = math.min(pointsA.length, pointsB.length);
    if (count == 0) return const _TrendUnavailable();

    final a = pointsA.take(count).toList();
    final b = pointsB.take(count).toList();

    var maxA = 0;
    var maxB = 0;
    var sumA = 0;
    var sumB = 0;
    for (var i = 0; i < count; i++) {
      maxA = math.max(maxA, a[i].aqi);
      maxB = math.max(maxB, b[i].aqi);
      sumA += a[i].aqi;
      sumB += b[i].aqi;
    }
    final avgA = (sumA / count).round();
    final avgB = (sumB / count).round();

    final dataMax = math.max(maxA, maxB);
    // Skala minimal 160 agar ambang 50/100/150 selalu terlihat.
    final target = math.max(160.0, dataMax * 1.12);
    final yStep = target <= 200 ? 25.0 : 50.0;
    final maxY = (target / yStep).ceil() * yStep;

    final bestA = a.reduce((x, y) => x.aqi <= y.aqi ? x : y);
    final bestB = b.reduce((x, y) => x.aqi <= y.aqi ? x : y);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _TrendLegendPill(
                color: AppTheme.accent,
                city: cityA.name,
                average: avgA,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _TrendLegendPill(
                color: AppTheme.sky,
                city: cityB.name,
                average: avgB,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        SizedBox(
          height: 224,
          child: LineChart(
            LineChartData(
              minX: 0,
              maxX: (count - 1).toDouble(),
              minY: 0,
              maxY: maxY,
              clipData: const FlClipData.all(),
              lineBarsData: [
                _line(
                  points: a,
                  color: AppTheme.accent,
                ),
                _line(
                  points: b,
                  color: AppTheme.sky,
                ),
              ],
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: yStep,
                getDrawingHorizontalLine: (value) => FlLine(
                  color: Colors.white.withValues(alpha: 0.07),
                  strokeWidth: 1,
                ),
              ),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                // Ruang kosong di kanan memberi margin agar label ambang
                // tidak menempel ke tepi kartu/garis tren.
                rightTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 46,
                    getTitlesWidget: (_, __) => const SizedBox.shrink(),
                  ),
                ),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 34,
                    interval: yStep,
                    getTitlesWidget: (value, meta) => Text(
                      value.toInt().toString(),
                      style: const TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 28,
                    interval: 6,
                    getTitlesWidget: (value, meta) {
                      final index = value.round();
                      if (index < 0 || index >= count) {
                        return const SizedBox.shrink();
                      }
                      if ((value - index).abs() > 0.01) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: Text(
                          _hour(a[index].time),
                          style: const TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              borderData: FlBorderData(show: false),
              extraLinesData: ExtraLinesData(
                horizontalLines: [
                  for (final threshold in const [
                    (50, 'Baik'),
                    (100, 'Sedang'),
                    (150, 'Sensitif'),
                  ])
                    if (maxY > threshold.$1)
                      HorizontalLine(
                        y: threshold.$1.toDouble(),
                        color: AqiHelper.color(threshold.$1)
                            .withValues(alpha: 0.42),
                        strokeWidth: 1,
                        dashArray: const [5, 4],
                        label: HorizontalLineLabel(
                          show: true,
                          alignment: Alignment.topRight,
                          padding: const EdgeInsets.only(right: 10, bottom: 4),
                          style: TextStyle(
                            color: AqiHelper.color(threshold.$1),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            backgroundColor:
                                AppTheme.night.withValues(alpha: 0.82),
                          ),
                          labelResolver: (_) =>
                              '${threshold.$1} ${threshold.$2}',
                        ),
                      ),
                ],
              ),
              lineTouchData: LineTouchData(
                handleBuiltInTouches: true,
                getTouchedSpotIndicator: (barData, indexes) => indexes
                    .map(
                      (index) => TouchedSpotIndicatorData(
                        FlLine(
                          color: Colors.white.withValues(alpha: 0.28),
                          strokeWidth: 1,
                        ),
                        FlDotData(
                          show: true,
                          getDotPainter: (spot, percent, bar, i) =>
                              FlDotCirclePainter(
                            radius: 4,
                            color: bar.color ?? AppTheme.accent,
                            strokeWidth: 1.5,
                            strokeColor: AppTheme.night,
                          ),
                        ),
                      ),
                    )
                    .toList(),
                touchTooltipData: LineTouchTooltipData(
                  getTooltipColor: (_) => const Color(0xF20B1220),
                  tooltipBorder: const BorderSide(color: Color(0x33FFFFFF)),
                  tooltipRoundedRadius: 12,
                  tooltipPadding: const EdgeInsets.all(AppSpacing.md),
                  tooltipMargin: 10,
                  maxContentWidth: 260,
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  getTooltipItems: (spots) {
                    if (spots.isEmpty) return const [];
                    final index = spots.first.x.round();
                    if (index < 0 || index >= count) {
                      return List<LineTooltipItem?>.filled(spots.length, null);
                    }
                    final pointA = a[index];
                    final pointB = b[index];
                    final diff = (pointA.aqi - pointB.aqi).abs();
                    final item = LineTooltipItem(
                      '${_hour(pointA.time)}\n',
                      const TextStyle(
                        color: Color(0xFFF8FAFC),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        height: 1.5,
                      ),
                      children: [
                        TextSpan(
                          text: '${cityA.name}  ',
                          style: const TextStyle(
                            color: AppTheme.accent,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        TextSpan(
                          text:
                              '${pointA.aqi} (${AqiHelper.category(pointA.aqi)})\n',
                        ),
                        TextSpan(
                          text: '${cityB.name}  ',
                          style: const TextStyle(
                            color: AppTheme.sky,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        TextSpan(
                          text:
                              '${pointB.aqi} (${AqiHelper.category(pointB.aqi)})\n',
                        ),
                        const TextSpan(
                          text: 'Selisih  ',
                          style: TextStyle(color: AppTheme.textSoft),
                        ),
                        TextSpan(
                          text: '$diff poin',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    );
                    return [
                      for (var i = 0; i < spots.length; i++)
                        i == 0 ? item : null,
                    ];
                  },
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.lightbulb_outline_rounded,
              size: 15,
              color: AppTheme.textSoft,
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                'Jam terbaik di ${cityA.name}: ${_hour(bestA.time)} '
                '(AQI ${bestA.aqi}) • di ${cityB.name}: ${_hour(bestB.time)} '
                '(AQI ${bestB.aqi})',
                style: const TextStyle(
                  color: AppTheme.textSoft,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  LineChartBarData _line({
    required List<ForecastPoint> points,
    required Color color,
  }) {
    return LineChartBarData(
      spots: [
        for (var i = 0; i < points.length; i++)
          FlSpot(i.toDouble(), points[i].aqi.toDouble()),
      ],
      color: color,
      barWidth: 2.5,
      isCurved: true,
      curveSmoothness: 0.3,
      preventCurveOverShooting: true,
      dotData: const FlDotData(show: false),
      belowBarData: BarAreaData(show: false),
    );
  }
}

class _TrendLegendPill extends StatelessWidget {
  final Color color;
  final String city;
  final int average;

  const _TrendLegendPill({
    required this.color,
    required this.city,
    required this.average,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  city,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'Rata-rata $average US AQI',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppTheme.textSoft,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Enam polutan dengan bar berhadapan — sisi yang lebih rendah disorot.
enum _PollutantFilter { semua, partikel, gas }

class _PollutantSpec {
  final String name;
  final String note;
  final double a;
  final double b;
  final bool particle;
  final bool dominantA;
  final bool dominantB;

  const _PollutantSpec({
    required this.name,
    required this.note,
    required this.a,
    required this.b,
    required this.particle,
    required this.dominantA,
    required this.dominantB,
  });
}

class _PollutantCard extends StatefulWidget {
  final CompareCityRef cityA;
  final CompareCityRef cityB;
  final AirQualityReading readingA;
  final AirQualityReading readingB;

  const _PollutantCard({
    required this.cityA,
    required this.cityB,
    required this.readingA,
    required this.readingB,
  });

  @override
  State<_PollutantCard> createState() => _PollutantCardState();
}

class _PollutantCardState extends State<_PollutantCard> {
  _PollutantFilter _filter = _PollutantFilter.semua;

  List<_PollutantSpec> get _specs {
    final a = widget.readingA;
    final b = widget.readingB;
    return [
      _PollutantSpec(
        name: 'PM2.5',
        note: 'Partikel halus',
        a: a.pm25,
        b: b.pm25,
        particle: true,
        dominantA: a.dominant == 'pm2_5',
        dominantB: b.dominant == 'pm2_5',
      ),
      _PollutantSpec(
        name: 'PM10',
        note: 'Debu kasar',
        a: a.pm10,
        b: b.pm10,
        particle: true,
        dominantA: a.dominant == 'pm10',
        dominantB: b.dominant == 'pm10',
      ),
      _PollutantSpec(
        name: 'Ozon (O3)',
        note: 'Iritasi saluran napas',
        a: a.o3,
        b: b.o3,
        particle: false,
        dominantA: a.dominant == 'o3',
        dominantB: b.dominant == 'o3',
      ),
      _PollutantSpec(
        name: 'NO2',
        note: 'Emisi kendaraan',
        a: a.no2,
        b: b.no2,
        particle: false,
        dominantA: a.dominant == 'no2',
        dominantB: b.dominant == 'no2',
      ),
      _PollutantSpec(
        name: 'SO2',
        note: 'Asap industri',
        a: a.so2,
        b: b.so2,
        particle: false,
        dominantA: a.dominant == 'so2',
        dominantB: b.dominant == 'so2',
      ),
      _PollutantSpec(
        name: 'CO',
        note: 'Gas buang',
        a: a.co,
        b: b.co,
        particle: false,
        dominantA: a.dominant == 'co',
        dominantB: b.dominant == 'co',
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final all = _specs;
    final visible = switch (_filter) {
      _PollutantFilter.semua => all,
      _PollutantFilter.partikel => all.where((item) => item.particle).toList(),
      _PollutantFilter.gas => all.where((item) => !item.particle).toList(),
    };

    return GlassCard(
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.tune_rounded,
                size: 18,
                color: AppTheme.textMuted,
              ),
              SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Perbandingan Rincian Polutan',
                  style: AppTextStyles.sectionTitle,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          const Text(
            'Semua nilai µg/m³. Bar lebih pendek dan bertanda centang '
            'menandakan sisi yang lebih bersih.',
            style: AppTextStyles.hint,
          ),
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            height: 48,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _filterPill(
                    _PollutantFilter.semua,
                    'Semua (6)',
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _filterPill(
                    _PollutantFilter.partikel,
                    'Partikel (PM)',
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _filterPill(
                    _PollutantFilter.gas,
                    'Gas (O3/NO2/SO2/CO)',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          // Mini legenda tepat di atas bar: mengurangi beban ingatan jangka
          // pendek saat pengguna sudah menggulir jauh dari pemilih kota.
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              _ColorLegend(
                color: AppTheme.accent,
                label: 'A = ${widget.cityA.name}',
              ),
              _ColorLegend(
                color: AppTheme.sky,
                label: 'B = ${widget.cityB.name}',
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final spec in visible)
            _PollutantBarRow(
              spec: spec,
              colorA: AppTheme.accent,
              colorB: AppTheme.sky,
            ),
        ],
      ),
    );
  }

  Widget _filterPill(_PollutantFilter filter, String label) {
    final active = _filter == filter;
    return Material(
      color: active
          ? AppTheme.accent.withValues(alpha: 0.16)
          : Colors.white.withValues(alpha: 0.05),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: () => setState(() => _filter = filter),
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active
                  ? AppTheme.accent.withValues(alpha: 0.65)
                  : Colors.white.withValues(alpha: 0.12),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? AppTheme.accent : AppTheme.textSoft,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _PollutantBarRow extends StatelessWidget {
  final _PollutantSpec spec;
  final Color colorA;
  final Color colorB;

  const _PollutantBarRow({
    required this.spec,
    required this.colorA,
    required this.colorB,
  });

  @override
  Widget build(BuildContext context) {
    final maxValue = math.max(spec.a, spec.b);
    final aCleaner = spec.a < spec.b;
    final bCleaner = spec.b < spec.a;
    final dominant = spec.dominantA || spec.dominantB;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (dominant) ...[
                const Tooltip(
                  message: 'Polutan dominan di salah satu kota',
                  child: Icon(
                    Icons.star_rounded,
                    size: 13,
                    color: AppTheme.warning,
                  ),
                ),
                const SizedBox(width: 3),
              ],
              Text(
                spec.name,
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  spec.note,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _PollutantBar(
            slot: 'A',
            color: colorA,
            value: spec.a,
            maxValue: maxValue,
            cleaner: aCleaner,
          ),
          const SizedBox(height: AppSpacing.xs),
          _PollutantBar(
            slot: 'B',
            color: colorB,
            value: spec.b,
            maxValue: maxValue,
            cleaner: bCleaner,
          ),
        ],
      ),
    );
  }
}

class _PollutantBar extends StatelessWidget {
  final String slot;
  final Color color;
  final double value;
  final double maxValue;
  final bool cleaner;

  const _PollutantBar({
    required this.slot,
    required this.color,
    required this.value,
    required this.maxValue,
    required this.cleaner,
  });

  @override
  Widget build(BuildContext context) {
    final fraction =
        maxValue <= 0 ? 0.0 : (value / maxValue).clamp(0.03, 1.0).toDouble();
    final barColor = cleaner ? color : color.withValues(alpha: 0.55);

    return Row(
      children: [
        SizedBox(
          width: 14,
          child: Text(
            slot,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 7,
              backgroundColor: Colors.white.withValues(alpha: 0.06),
              valueColor: AlwaysStoppedAnimation(barColor),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        SizedBox(
          width: 68,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (cleaner) ...[
                Icon(
                  Icons.check_circle_rounded,
                  size: 11,
                  color: color,
                ),
                const SizedBox(width: 2),
              ],
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    value.toStringAsFixed(1),
                    maxLines: 1,
                    style: TextStyle(
                      color: cleaner ? AppTheme.textPrimary : AppTheme.textSoft,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ColorLegend extends StatelessWidget {
  final Color color;
  final String label;

  const _ColorLegend({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppTheme.textSoft,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UpdatingRow extends StatelessWidget {
  const _UpdatingRow();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: AppSpacing.sm),
          Text('Memperbarui data dua kota…', style: AppTextStyles.caption),
        ],
      ),
    );
  }
}

class _StaleBanner extends StatelessWidget {
  final VoidCallback onRetry;

  const _StaleBanner({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: AppTheme.warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.wifi_off_rounded,
            size: 16,
            color: AppTheme.warning,
          ),
          const SizedBox(width: AppSpacing.sm),
          const Expanded(
            child: Text(
              'Gagal memperbarui — menampilkan data terakhir.',
              style: TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            child: const Text(
              'Coba Lagi',
              style: TextStyle(
                color: AppTheme.warning,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LoadingComparison extends StatelessWidget {
  final CompareCityRef a;
  final CompareCityRef b;

  const _LoadingComparison({required this.a, required this.b});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Memuat perbandingan',
      child: Column(
        children: [
          GlassCard(
            radius: 24,
            child: Row(
              children: [
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    'Membandingkan ${a.name} & ${b.name}…',
                    style: AppTextStyles.body,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          const IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _SkeletonScoreCard()),
                SizedBox(width: AppSpacing.md),
                Expanded(child: _SkeletonScoreCard()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SkeletonScoreCard extends StatelessWidget {
  const _SkeletonScoreCard();

  @override
  Widget build(BuildContext context) {
    return const GlassCard(
      radius: 20,
      padding: EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SkeletonBar(height: 10, width: 44),
          SizedBox(height: AppSpacing.md),
          _SkeletonBar(height: 14, width: 90),
          SizedBox(height: AppSpacing.sm),
          _SkeletonBar(height: 12, width: 72),
          SizedBox(height: AppSpacing.md),
          _SkeletonBar(height: 38, width: 64),
          SizedBox(height: AppSpacing.sm),
          _SkeletonBar(height: 18, width: 82),
          SizedBox(height: AppSpacing.lg),
          _SkeletonBar(height: 10),
          SizedBox(height: AppSpacing.sm),
          _SkeletonBar(height: 10),
          SizedBox(height: AppSpacing.sm),
          _SkeletonBar(height: 10),
          SizedBox(height: AppSpacing.sm),
          _SkeletonBar(height: 10),
        ],
      ),
    );
  }
}

class _SkeletonBar extends StatelessWidget {
  final double height;
  final double? width;

  const _SkeletonBar({required this.height, this.width});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: width,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(999),
      ),
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  final String cities;
  final VoidCallback onRetry;

  const _ErrorPanel({required this.cities, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      radius: 24,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            color: AppTheme.dangerSoft,
            size: 38,
          ),
          const SizedBox(height: AppSpacing.md),
          const Text(
            'Gagal membandingkan kota',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppTheme.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Data $cities belum bisa diambil. Periksa koneksi internet, lalu coba lagi.',
            textAlign: TextAlign.center,
            style: AppTextStyles.hint,
          ),
          const SizedBox(height: AppSpacing.lg),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Coba Lagi'),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreparingView extends StatelessWidget {
  const _PreparingView();

  @override
  Widget build(BuildContext context) {
    return const GlassCard(
      radius: 24,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
              SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  'Menyiapkan lokasi kamu…',
                  style: AppTextStyles.sectionTitle,
                ),
              ),
            ],
          ),
          SizedBox(height: AppSpacing.sm),
          Text(
            'Setelah lokasi terbaca, dua kota akan dibandingkan otomatis.',
            style: AppTextStyles.hint,
          ),
        ],
      ),
    );
  }
}

class _CompareTitle extends StatelessWidget {
  const _CompareTitle();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Bandingkan Kota',
          style: TextStyle(
            color: AppTheme.textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 17,
          ),
        ),
        Text('Mana yang lebih bersih?', style: AppTextStyles.hint),
      ],
    );
  }
}

class _RefreshAction extends StatelessWidget {
  final bool loading;
  final VoidCallback onPressed;

  const _RefreshAction({required this.loading, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Muat ulang perbandingan',
      child: IconButton(
        onPressed: loading ? null : onPressed,
        icon: loading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.refresh_rounded),
      ),
    );
  }
}

Future<CompareCityRef?> _showCompareCityPicker(
  BuildContext context, {
  required String slotLabel,
  required CompareCityRef current,
  required CompareCityRef opponent,
  required CompareCityRef? myLocation,
}) {
  return showModalBottomSheet<CompareCityRef>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.nightSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _CityPickerSheet(
      slotLabel: slotLabel,
      current: current,
      opponent: opponent,
      myLocation: myLocation,
    ),
  );
}

class _CityPickerSheet extends ConsumerStatefulWidget {
  final String slotLabel;
  final CompareCityRef current;
  final CompareCityRef opponent;
  final CompareCityRef? myLocation;

  const _CityPickerSheet({
    required this.slotLabel,
    required this.current,
    required this.opponent,
    required this.myLocation,
  });

  @override
  ConsumerState<_CityPickerSheet> createState() => _CityPickerSheetState();
}

class _CityPickerSheetState extends ConsumerState<_CityPickerSheet> {
  final _queryCtrl = TextEditingController();
  Timer? _debounce;

  List<FavoritePlace> _remote = const [];
  bool _remoteLoading = false;
  String? _remoteError;
  String _query = '';
  int _requestId = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _queryCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    setState(() {
      _query = value.trim();
      _remoteError = null;
    });

    if (value.trim().length < 2) {
      _requestId++;
      setState(() {
        _remote = const [];
        _remoteLoading = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), _searchRemote);
  }

  Future<void> _searchRemote() async {
    final query = _query;
    if (query.length < 2) return;
    final id = ++_requestId;
    setState(() {
      _remoteLoading = true;
      _remoteError = null;
    });

    try {
      final results = await ref.read(geocodingApiProvider).search(query);
      if (!mounted || id != _requestId) return;
      setState(() {
        _remote = results;
        _remoteLoading = false;
      });
    } catch (_) {
      if (!mounted || id != _requestId) return;
      setState(() {
        _remote = const [];
        _remoteLoading = false;
        _remoteError = 'Pencarian global gagal. Coba lagi sebentar.';
      });
    }
  }

  void _searchNow() {
    _debounce?.cancel();
    _searchRemote();
  }

  void _clearQuery() {
    _debounce?.cancel();
    _queryCtrl.clear();
    _requestId++;
    setState(() {
      _query = '';
      _remote = const [];
      _remoteLoading = false;
      _remoteError = null;
    });
  }

  void _pick(CompareCityRef city) {
    if (sameCompareCity(city, widget.opponent)) return;
    Navigator.of(context).pop(city);
  }

  CompareCityRef? get _pinned {
    final location = widget.myLocation;
    if (location == null) return null;
    if (_query.isEmpty) return location;
    return location.name.toLowerCase().contains(_query.toLowerCase())
        ? location
        : null;
  }

  List<CompareCityRef> _localMatches(CompareCityRef? pinned) {
    final query = _query.toLowerCase();
    return idCities
        .where(
            (city) => query.isEmpty || city.name.toLowerCase().contains(query))
        .map(CompareCityRef.fromCity)
        .where((city) => pinned == null || !sameCompareCity(city, pinned))
        .toList();
  }

  List<CompareCityRef> _remoteMatches(
    CompareCityRef? pinned,
    List<CompareCityRef> local,
  ) {
    final out = <CompareCityRef>[];
    for (final place in _remote) {
      final city = CompareCityRef.fromPlace(place);
      if (pinned != null && sameCompareCity(city, pinned)) continue;
      if (local.any((item) => sameCompareCity(item, city))) continue;
      if (out.any((item) => sameCompareCity(item, city))) continue;
      out.add(city);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final available =
        math.max(280.0, media.size.height - media.viewInsets.bottom);
    // Pastikan batas bawah tidak pernah melebihi batas atas agar aman di
    // layar pendek/landscape maupun saat keyboard muncul.
    final upper = math.max(300.0, media.size.height * 0.92);
    final height = math.min(math.max(300.0, available * 0.84), upper);

    return AnimatedPadding(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.sm,
              AppSpacing.xl,
              AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Pilih ${widget.slotLabel}',
                        style: const TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Tutup',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppTheme.textMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                const Text(
                  'Kota yang dipakai di slot lawan otomatis dinonaktifkan.',
                  style: AppTextStyles.hint,
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _queryCtrl,
                  textInputAction: TextInputAction.search,
                  onChanged: _onQueryChanged,
                  onSubmitted: (_) => _searchNow(),
                  decoration: InputDecoration(
                    hintText: 'Cari kota atau daerah…',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Hapus pencarian',
                            onPressed: _clearQuery,
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                if (_remoteLoading) const LinearProgressIndicator(minHeight: 2),
                Expanded(child: _results()),
                const SizedBox(height: AppSpacing.sm),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Batal'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _results() {
    final pinned = _pinned;
    final locals = _localMatches(pinned);
    final remotes = _remoteMatches(pinned, locals);
    final hasAny = pinned != null || locals.isNotEmpty || remotes.isNotEmpty;

    if (!hasAny) {
      if (_remoteLoading) {
        return const Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      }
      return Center(
        child: Text(
          _query.isEmpty
              ? 'Belum ada kota yang bisa dipilih.'
              : 'Tidak ada kota yang cocok dengan "$_query".',
          textAlign: TextAlign.center,
          style: AppTextStyles.hint,
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      children: [
        if (pinned != null) ...[
          const Text('LOKASI SAYA', style: AppTextStyles.sectionLabel),
          const SizedBox(height: AppSpacing.xs),
          _cityRow(pinned, icon: Icons.my_location_rounded),
          const SizedBox(height: AppSpacing.md),
        ],
        if (locals.isNotEmpty) ...[
          Text(
            _query.isEmpty ? 'KOTA BESAR INDONESIA' : 'HASIL LOKAL',
            style: AppTextStyles.sectionLabel,
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final city in locals)
            _cityRow(city, icon: Icons.location_city_rounded),
        ],
        if (remotes.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          const Text('HASIL PENCARIAN', style: AppTextStyles.sectionLabel),
          const SizedBox(height: AppSpacing.xs),
          for (final city in remotes)
            _cityRow(city, icon: Icons.place_outlined),
        ],
        if (_remoteLoading) ...[
          const SizedBox(height: AppSpacing.md),
          const Row(
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: AppSpacing.sm),
              Text('Mencari di seluruh dunia…', style: AppTextStyles.caption),
            ],
          ),
        ],
        if (_remoteError != null) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            _remoteError!,
            style: const TextStyle(
              color: AppTheme.warning,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
      ],
    );
  }

  Widget _cityRow(CompareCityRef city, {required IconData icon}) {
    final isOpponent = sameCompareCity(city, widget.opponent);
    final isCurrent = sameCompareCity(city, widget.current);
    final enabled = !isOpponent;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Material(
        color: enabled
            ? Colors.white.withValues(alpha: 0.04)
            : Colors.white.withValues(alpha: 0.02),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: enabled ? () => _pick(city) : null,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Colors.white.withValues(
                  alpha: enabled ? 0.10 : 0.06,
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: enabled ? AppTheme.textSoft : AppTheme.textFaint,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        city.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: enabled
                              ? AppTheme.textPrimary
                              : AppTheme.textMuted,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (city.subtitle != null &&
                          city.subtitle != city.name) ...[
                        const SizedBox(height: 2),
                        Text(
                          city.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                if (isOpponent)
                  const _DisabledBadge()
                else if (isCurrent)
                  const Icon(
                    Icons.check_circle_rounded,
                    color: AppTheme.accent,
                    size: 20,
                  )
                else
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppTheme.textMuted,
                    size: 20,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DisabledBadge extends StatelessWidget {
  const _DisabledBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.warning.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppTheme.warning.withValues(alpha: 0.4)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_outline_rounded, size: 12, color: AppTheme.warning),
          SizedBox(width: 3),
          Text(
            'Sudah dipilih',
            style: TextStyle(
              color: AppTheme.warning,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
