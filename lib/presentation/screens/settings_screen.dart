import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_theme.dart';
import '../../core/aqi_helper.dart';
import '../../core/constants.dart';
import '../../domain/alert_provider.dart';
import '../../domain/auth_provider.dart';
import '../../domain/providers.dart';
import '../widgets/glass.dart';
import '../widgets/scale_strip.dart';
import 'alert_settings_screen.dart';
import 'auth_screen.dart';

/// Versi aplikasi yang ditampilkan di bagian "Tentang"
/// (samakan dengan `version` di pubspec.yaml).
const _appVersion = '0.1.0';

/// Halaman Pengaturan — satu pintu untuk akun, notifikasi, lokasi, data,
/// bantuan, dan informasi aplikasi. Tidak mengubah halaman lain: semua aksi
/// memakai provider yang sudah ada.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authUserProvider);
    final alertsOn = ref.watch(alertSettingsProvider.select((s) => s.enabled));
    final override = ref.watch(homeLocationProvider);
    final loc = ref.watch(locationProvider);
    final favCount = ref.watch(favoritesProvider.select((f) => f.length));

    final locName =
        loc.maybeWhen(data: (l) => l.name, orElse: () => 'memuat lokasi…');
    final gpsFallback =
        loc.maybeWhen(data: (l) => l.isFallback, orElse: () => false);

    final String locationSub;
    if (override != null) {
      locationSub = 'Dipilih manual • ${override.name}';
    } else if (gpsFallback) {
      locationSub = 'GPS tidak tersedia, memakai $locName';
    } else {
      locationSub = 'Otomatis lewat GPS • $locName';
    }

    return Scaffold(
      backgroundColor: AppTheme.night,
      appBar: AppBar(title: const Text('Pengaturan')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              _Section(
                label: 'AKUN',
                children: [
                  _Tile(
                    icon: user == null
                        ? Icons.person_outline
                        : Icons.account_circle_outlined,
                    color: AppTheme.accent,
                    title: user == null ? 'Masuk / daftar' : user.displayName,
                    subtitle: user == null
                        ? 'Akun hanya diperlukan untuk membuat laporan '
                            'komunitas. Fitur lain bebas dipakai tanpa akun.'
                        : user.email,
                    onTap: () => _open(context, const AuthScreen()),
                  ),
                ],
              ),
              _Section(
                label: 'NOTIFIKASI',
                children: [
                  _Tile(
                    icon: alertsOn
                        ? Icons.notifications_active_outlined
                        : Icons.notifications_none,
                    color: AppTheme.warning,
                    title: 'Peringatan Dini',
                    subtitle:
                        'Ambang AQI, prakiraan, favorit, dan jam tenang.',
                    trailing: _StatusPill(on: alertsOn),
                    onTap: () => _open(context, const AlertSettingsScreen()),
                  ),
                ],
              ),
              _Section(
                label: 'LOKASI',
                children: [
                  _Tile(
                    icon: override == null
                        ? Icons.my_location
                        : Icons.place_outlined,
                    color: AppTheme.sky,
                    title: 'Lokasi Beranda',
                    subtitle: locationSub,
                    trailing: override == null
                        ? null
                        : TextButton(
                            onPressed: () {
                              ref.read(homeLocationProvider.notifier).clear();
                              _snack(context,
                                  'Beranda kembali memakai lokasi GPS.');
                            },
                            child: const Text('Pakai GPS'),
                          ),
                  ),
                ],
              ),
              _Section(
                label: 'DATA',
                children: [
                  _Tile(
                    icon: Icons.refresh,
                    color: AppTheme.sky,
                    title: 'Muat ulang data udara',
                    subtitle: 'Ambil ulang AQI dan prakiraan terbaru.',
                    onTap: () {
                      ref.invalidate(aqiProvider);
                      ref.invalidate(forecastProvider);
                      ref.invalidate(dailyForecastProvider);
                      ref.invalidate(allCitiesProvider);
                      ref.invalidate(placeAqiProvider);
                      _snack(context, 'Memuat ulang data udara…');
                    },
                  ),
                  _Tile(
                    icon: Icons.favorite_border,
                    color: AppTheme.dangerSoft,
                    title: 'Hapus semua favorit',
                    subtitle: favCount == 0
                        ? 'Belum ada kota favorit.'
                        : '$favCount kota tersimpan.',
                    onTap: () => _clearFavorites(context, ref),
                  ),
                ],
              ),
              _Section(
                label: 'BANTUAN',
                children: [
                  _Tile(
                    icon: Icons.help_outline,
                    color: AppTheme.accent,
                    title: 'Apa itu AQI?',
                    subtitle: 'Penjelasan singkat skala kualitas udara.',
                    onTap: () => _showAqiInfo(context),
                  ),
                  _Tile(
                    icon: Icons.slideshow_outlined,
                    color: AppTheme.accent,
                    title: 'Tampilkan pengenalan lagi',
                    subtitle: 'Layar sambutan muncul saat aplikasi dibuka ulang.',
                    onTap: () => _resetOnboarding(context),
                  ),
                ],
              ),
              const _Section(
                label: 'TENTANG',
                children: [
                  _Tile(
                    icon: Icons.info_outline,
                    color: AppTheme.textMuted,
                    title: 'LUMAIR — Clarity in Every Breath',
                    subtitle: 'Versi $_appVersion • mendukung SDG 11.6 '
                        '(kualitas udara kota).',
                  ),
                  _Tile(
                    icon: Icons.cloud_outlined,
                    color: AppTheme.textMuted,
                    title: 'Sumber data',
                    subtitle: 'Open-Meteo Air Quality & Weather API.',
                  ),
                  _Tile(
                    icon: Icons.lock_outline,
                    color: AppTheme.textMuted,
                    title: 'Privasi lokasi',
                    subtitle: 'Lokasimu hanya dipakai untuk mengambil data '
                        'udara dan tidak dibagikan ke pengguna lain.',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _confirm(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.nightSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
        title: Text(title,
            style: const TextStyle(
                color: AppTheme.textPrimary, fontWeight: FontWeight.w700)),
        content: Text(message, style: AppTextStyles.body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _clearFavorites(BuildContext context, WidgetRef ref) async {
    final favs = [...ref.read(favoritesProvider)];
    if (favs.isEmpty) {
      _snack(context, 'Belum ada kota favorit.');
      return;
    }
    final notifier = ref.read(favoritesProvider.notifier);
    final ok = await _confirm(
      context,
      title: 'Hapus semua favorit?',
      message: '${favs.length} kota favorit akan dihapus dari daftar.',
      confirmLabel: 'Hapus',
    );
    if (!ok) return;
    for (final f in favs) {
      await notifier.remove(f.id);
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${favs.length} favorit dihapus.'),
          action: SnackBarAction(
            label: 'Urungkan',
            onPressed: () async {
              for (var i = 0; i < favs.length; i++) {
                await notifier.restore(favs[i], i);
              }
            },
          ),
        ),
      );
  }

  Future<void> _resetOnboarding(BuildContext context) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(AppConstants.onboardedKey, false);
      if (!context.mounted) return;
      _snack(context, 'Pengenalan akan tampil saat aplikasi dibuka ulang.');
    } catch (_) {
      if (!context.mounted) return;
      _snack(context, 'Gagal mengatur ulang. Coba lagi.');
    }
  }
}

/// Lembar penjelasan AQI versi Pengaturan. Isinya sama dengan lembar di
/// Beranda, tetapi bisa digulir dan memakai tinggi layar penuh sehingga tidak
/// overflow pada layar pendek atau orientasi landscape.
void _showAqiInfo(BuildContext context) {
  const rows = [
    (25, 'Aman buat semua orang'),
    (75, 'Masih oke, sensitif mulai waspada'),
    (125, 'Anak, lansia & asma mulai kena'),
    (175, 'Semua orang mulai kerasa efek'),
    (250, 'Serius — batasi aktivitas keluar'),
    (400, 'Darurat — tetap di dalam ruangan'),
  ];
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.nightSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Apa itu AQI?',
              style: TextStyle(
                  color: AppTheme.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 18)),
          const SizedBox(height: 8),
          const Text(
            'AQI = angka 0–500 yang nunjukin seberapa kotor udara yang lu hirup. '
            'Makin TINGGI angkanya = makin KOTOR udaranya.',
            style: AppTextStyles.body,
          ),
          const SizedBox(height: 14),
          const AqiScaleStrip(aqi: 0),
          const SizedBox(height: 14),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AqiHelper.color(r.$1).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: AqiHelper.color(r.$1).withValues(alpha: 0.5)),
                    ),
                    child: Text('${r.$1}',
                        style: TextStyle(
                            color: AqiHelper.color(r.$1),
                            fontWeight: FontWeight.w800,
                            fontSize: 13)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(r.$2,
                        style: const TextStyle(
                            color: AppTheme.textPrimary, fontSize: 13)),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

/// Satu kelompok pengaturan: label + kartu kaca berisi baris-baris.
class _Section extends StatelessWidget {
  final String label;
  final List<Widget> children;
  const _Section({required this.label, required this.children});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: AppSpacing.sm),
            child: Text(label, style: AppTextStyles.sectionLabel),
          ),
          GlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            radius: 20,
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  children[i],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Satu baris pengaturan. Tinggi minimum 56 agar mudah disentuh.
class _Tile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _Tile({
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final end = trailing ??
        (onTap != null
            ? const Icon(Icons.chevron_right, color: AppTheme.textFaint)
            : null);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTextStyles.sectionTitle),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(subtitle!, style: AppTextStyles.hint),
                    ],
                  ],
                ),
              ),
              if (end != null) ...[const SizedBox(width: 8), end],
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final bool on;
  const _StatusPill({required this.on});

  @override
  Widget build(BuildContext context) {
    final color = on ? AppTheme.accent : AppTheme.textFaint;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        on ? 'Aktif' : 'Mati',
        style:
            TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w800),
      ),
    );
  }
}