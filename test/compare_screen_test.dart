import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:lumair/core/app_theme.dart';
import 'package:lumair/data/api/openmeteo_api.dart';
import 'package:lumair/data/services/location_service.dart';
import 'package:lumair/domain/models/air_quality.dart';
import 'package:lumair/domain/providers.dart';
import 'package:lumair/presentation/screens/compare_screen.dart';

String _two(int value) => value.toString().padLeft(2, '0');

String _body({required int aqi, required double pm25}) => jsonEncode({
      'current': {
        'time': '2026-12-05T19:00',
        'us_aqi': aqi,
        'european_aqi': 40,
        'pm2_5': pm25,
        'pm10': pm25 * 1.4,
        'ozone': 20.0,
        'nitrogen_dioxide': 10.0,
        'sulphur_dioxide': 5.0,
        'carbon_monoxide': 300.0,
        'temperature_2m': 28.0,
        'relative_humidity_2m': 70,
      },
    });

/// 48 jam ke depan supaya getHourly24 bisa memotong 24 jam pertama.
String _hourlyBody({required int base, required int step}) {
  final now = DateTime.now();
  final start = DateTime(now.year, now.month, now.day, now.hour);
  final times = <String>[];
  final aqis = <int>[];
  final pms = <double>[];
  for (var i = 0; i < 48; i++) {
    final t = start.add(Duration(hours: i + 1));
    times.add(
      '${t.year}-${_two(t.month)}-${_two(t.day)}T${_two(t.hour)}:00',
    );
    aqis.add(base + (i % 5) * step);
    pms.add(12 + (i % 5) * 2.5 + base / 10);
  }
  return jsonEncode({
    'hourly': {'time': times, 'us_aqi': aqis, 'pm2_5': pms},
  });
}

/// Bandung lebih bersih (AQI 60) daripada Jakarta (AQI 94).
OpenMeteoApi _api() {
  return OpenMeteoApi(
    client: MockClient((request) async {
      final lat = request.url.queryParameters['latitude'];
      final bandung = lat != null && lat.startsWith('-6.91');
      final isHourly = request.url.queryParameters['forecast_days'] == '2';
      final payload = isHourly
          ? (bandung
              ? _hourlyBody(base: 55, step: 3)
              : _hourlyBody(base: 82, step: 5))
          : (bandung ? _body(aqi: 60, pm25: 22.5) : _body(aqi: 94, pm25: 38.0));
      return http.Response(
        payload,
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }),
  );
}

Future<void> _pumpScreen(
  WidgetTester tester, {
  Size size = const Size(360, 800),
}) async {
  SharedPreferences.setMockInitialValues(const {});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        locationProvider.overrideWith(
          (ref) async => const UserLocation(
            lat: -6.9175,
            lon: 107.6191,
            name: 'Bandung',
          ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.dark,
        home: CompareScreen(api: _api()),
      ),
    ),
  );

  // AuroraBackground beranimasi terus, jadi jangan pakai pumpAndSettle.
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

void main() {
  testWidgets('CompareScreen muat di 360dp dan menampilkan verdict',
      (tester) async {
    await _pumpScreen(tester);

    expect(find.text('Bandingkan Kota'), findsOneWidget);
    expect(find.text('Bandung Lebih Bersih'), findsOneWidget);
    expect(find.text('Lebih bersih'), findsOneWidget);
    expect(find.textContaining('lebih bersih dari Jakarta'), findsOneWidget);
    expect(find.text('Bandung'), findsWidgets);
    expect(find.text('Jakarta'), findsWidgets);

    // Kartu A/B harus sejajar: angka AQI besar berada pada baseline yang sama.
    final aqiAY = tester.getTopLeft(find.text('60')).dy;
    final aqiBY = tester.getTopLeft(find.text('94')).dy;
    expect(aqiAY, aqiBY);
  });

  testWidgets('Grafik tren & rincian polutan tampil dan filter berfungsi',
      (tester) async {
    await _pumpScreen(tester);

    await tester.scrollUntilVisible(
      find.text('Perbandingan Rincian Polutan'),
      300,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 30,
    );
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.text('Tren AQI 24 Jam ke Depan'), findsOneWidget);
    expect(find.textContaining('Rata-rata'), findsNWidgets(2));
    expect(find.text('Perbandingan Rincian Polutan'), findsOneWidget);
    expect(find.text('Semua (6)'), findsOneWidget);
    expect(find.text('Debu kasar'), findsOneWidget);
    expect(find.text('Gas buang'), findsOneWidget);

    await tester.ensureVisible(find.text('Partikel (PM)'));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(find.text('Partikel (PM)'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('Gas buang'), findsNothing);
    expect(find.text('Debu kasar'), findsOneWidget);

    await tester.ensureVisible(find.text('Gas (O3/NO2/SO2/CO)'));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(find.text('Gas (O3/NO2/SO2/CO)'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('Gas buang'), findsOneWidget);
    expect(find.text('Debu kasar'), findsNothing);
  });

  testWidgets('CompareScreen aman di layar lebar', (tester) async {
    await _pumpScreen(tester, size: const Size(1200, 900));

    expect(find.text('Bandung Lebih Bersih'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Landscape memakai dua kolom tanpa overflow', (tester) async {
    await _pumpScreen(tester, size: const Size(900, 600));

    await tester.scrollUntilVisible(
      find.text('HASIL PERBANDINGAN'),
      200,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 10,
    );
    await tester.pump(const Duration(milliseconds: 120));

    final leftX = tester.getTopLeft(find.text('HASIL PERBANDINGAN')).dx;
    final rightX = tester.getTopLeft(find.text('Tren AQI 24 Jam ke Depan')).dx;
    expect(rightX, greaterThan(leftX));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pemilih kota menonaktifkan kota lawan', (tester) async {
    await _pumpScreen(tester);

    await tester.tap(find.text('KOTA A').first);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Pilih Kota A'), findsOneWidget);
    // Jakarta sudah dipakai di slot B → tidak boleh dipilih lagi.
    expect(find.text('Sudah dipilih'), findsOneWidget);

    await tester.tap(find.text('Batal'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Pilih Kota A'), findsNothing);
  });

  testWidgets('Pasangan bisa disimpan lalu dihapus dengan Undo',
      (tester) async {
    await _pumpScreen(tester);

    await tester.tap(find.byTooltip('Simpan pasangan ini'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Pasangan Bandung vs Jakarta disimpan.'), findsOneWidget);
    expect(find.text('PASANGAN TERSIMPAN'), findsOneWidget);
    expect(find.text('Bandung vs Jakarta'), findsOneWidget);

    await tester.ensureVisible(find.byTooltip('Hapus pasangan tersimpan'));
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(
      find.byTooltip('Hapus pasangan tersimpan'),
      warnIfMissed: false,
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.text('Bandung vs Jakarta'), findsNothing);
    expect(find.text('Pasangan Bandung vs Jakarta dihapus.'), findsOneWidget);
    expect(find.text('Urungkan'), findsOneWidget);

    await tester.tap(find.text('Urungkan'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.text('Bandung vs Jakarta'), findsOneWidget);
    expect(
        find.text('Pasangan Bandung vs Jakarta dikembalikan.'), findsOneWidget);
  });

  test('CompareVerdict menghitung pemenang, persentase, dan status setara', () {
    const bandung = CompareCityRef(
      name: 'Bandung',
      lat: -6.9175,
      lon: 107.6191,
    );
    const jakarta = CompareCityRef(
      name: 'Jakarta',
      lat: -6.2088,
      lon: 106.8456,
    );

    final verdict = CompareVerdict.from(
      _reading(aqi: 60, name: 'Bandung'),
      _reading(aqi: 94, name: 'Jakarta'),
      bandung,
      jakarta,
    );

    expect(verdict.tied, isFalse);
    expect(verdict.winner.name, 'Bandung');
    expect(verdict.loser.name, 'Jakarta');
    expect(verdict.diff, 34);
    expect(verdict.percent, 36);
    expect(verdict.title, 'Bandung Lebih Bersih');
    expect(verdict.diffText, '36% lebih bersih dari Jakarta');

    final tied = CompareVerdict.from(
      _reading(aqi: 50, name: 'Bandung'),
      _reading(aqi: 52, name: 'Jakarta'),
      bandung,
      jakarta,
    );
    expect(tied.tied, isTrue);
    expect(tied.diff, 2);
    expect(tied.title, 'Kualitas Udara Setara');
  });

  test('Saran menyebut kedua kota saat sama-sama tidak sehat', () {
    const bandung = CompareCityRef(
      name: 'Bandung',
      lat: -6.9175,
      lon: 107.6191,
    );
    const jakarta = CompareCityRef(
      name: 'Jakarta',
      lat: -6.2088,
      lon: 106.8456,
    );

    final verdict = CompareVerdict.from(
      _reading(aqi: 180, name: 'Bandung'),
      _reading(aqi: 210, name: 'Jakarta'),
      bandung,
      jakarta,
    );
    expect(verdict.advice, contains('Kedua kota'));
  });

  test('Pencegahan kota duplikat memakai nama dan koordinat', () {
    const bandung = CompareCityRef(
      name: 'Bandung',
      lat: -6.9175,
      lon: 107.6191,
    );
    const bandungCase = CompareCityRef(
      name: '  bandung ',
      lat: -6.9175,
      lon: 107.6191,
    );
    const jakarta = CompareCityRef(
      name: 'Jakarta',
      lat: -6.2088,
      lon: 106.8456,
    );

    expect(sameCompareCity(bandung, bandungCase), isTrue);
    expect(sameCompareCity(bandung, jakarta), isFalse);
    expect(sameComparePair(bandung, jakarta, jakarta, bandung), isTrue);
    expect(sameComparePair(bandung, jakarta, bandung, bandung), isFalse);
  });
}

AirQualityReading _reading({required int aqi, required String name}) {
  return AirQualityReading(
    lat: 0,
    lon: 0,
    placeName: name,
    time: DateTime(2026, 12, 5, 19),
    usAqi: aqi,
    pm25: 20,
    pm10: 30,
    o3: 20,
    no2: 10,
    so2: 5,
    co: 300,
    dominant: 'pm2_5',
  );
}
