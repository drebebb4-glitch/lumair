import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumair/core/app_router.dart';
import 'package:lumair/domain/models/home_preferences.dart';
import 'package:lumair/presentation/screens/home_preferences_screen.dart';

void main() {
  testWidgets('checkbox, switch, dan slider memperbarui pratinjau lewat setState',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const MaterialApp(home: HomePreferencesScreen()),
    );

    // Chip pratinjau + judul switch = 2 teks sebelum dimatikan.
    expect(find.text('Rekomendasi kesehatan'), findsNWidgets(2));

    // Hanya Peringatan ambang pribadi yang memakai Switch.
    expect(find.byType(CheckboxListTile), findsNWidgets(2));
    expect(find.byType(SwitchListTile), findsOneWidget);
    expect(
      find.widgetWithText(SwitchListTile, 'Peringatan ambang pribadi'),
      findsOneWidget,
    );

    // Switch peringatan ambang pribadi dapat dimatikan dan dinyalakan lagi.
    final alertSwitch = find.widgetWithText(
      SwitchListTile,
      'Peringatan ambang pribadi',
    );
    await tester.tap(alertSwitch);
    await tester.pump();
    expect(find.text('Peringatan ambang nonaktif'), findsOneWidget);
    await tester.tap(alertSwitch);
    await tester.pump();
    expect(find.text('Peringatan ambang nonaktif'), findsNothing);

    await tester.tap(
      find.widgetWithText(CheckboxListTile, 'Rekomendasi kesehatan'),
    );
    await tester.pump();

    expect(find.text('Rekomendasi kesehatan'), findsOneWidget);
    expect(find.textContaining('melewati ambangmu'), findsNothing);

    // Geser slider ke kiri sampai ambang di bawah contoh AQI 78.
    await tester.drag(find.byType(Slider), const Offset(-500, 0));
    await tester.pump();

    expect(find.textContaining('melewati ambangmu'), findsOneWidget);
  });

  testWidgets('tombol simpan mengembalikan preferensi ke halaman pemanggil',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    HomePreferences? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await Navigator.of(context).push<HomePreferences>(
                MaterialPageRoute(
                  builder: (_) => const HomePreferencesScreen(),
                ),
              );
            },
            child: const Text('Buka preferensi'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka preferensi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan & kembali ke Beranda'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.comfortThreshold, 100);
    expect(result!.showHealthAdvice, isTrue);
  });

  testWidgets('named route membawa argumen dan mengembalikan preferensi',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    HomePreferences? result;
    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: onGenerateAppRoute,
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await Navigator.of(context).pushNamed<HomePreferences>(
                AppRoutes.homePreferences,
                arguments: const HomePreferences(comfortThreshold: 150),
              );
            },
            child: const Text('Buka named route'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Buka named route'));
    await tester.pumpAndSettle();
    expect(find.text('Personalisasi Beranda'), findsOneWidget);

    await tester.tap(find.text('Simpan & kembali ke Beranda'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.comfortThreshold, 150);
  });
}
