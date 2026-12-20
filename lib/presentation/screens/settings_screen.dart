import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_theme.dart';
import '../../core/aqi_helper.dart';
import '../../core/constants.dart';
import '../../data/services/alert_store.dart';
import '../../data/services/supabase_service.dart';
import '../../domain/alert_provider.dart';
import '../../domain/auth_provider.dart';
import '../../domain/models/air_quality.dart' show FavoritePlace;
import '../../domain/models/alert_settings.dart';
import '../../domain/providers.dart';
import '../widgets/glass.dart';
import '../widgets/scale_strip.dart';
import '../widgets/settings_widgets.dart';
import 'alert_settings_screen.dart';
import 'auth_screen.dart';
import 'home_screen.dart' show showLocationPickerSheet;
import 'history_screen.dart';

/// Versi aplikasi yang ditampilkan di bagian "Tentang"
/// (samakan dengan `version` di pubspec.yaml).
const _appVersion = '0.1.0';

/// Satu baris pengaturan beserta kata kunci pencariannya.
class _Item {
  final String keys;
  final Widget child;
  const _Item(this.keys, this.child);
}

/// Satu kelompok pengaturan (label + baris-barisnya).
class _Group {
  final String label;
  final List<_Item> items;
  final String? footer;
  const _Group(this.label, this.items, {this.footer});
}

/// Halaman Pengaturan — pusat kendali aplikasi.
///
/// Pengaturan yang sering diubah (peringatan dini, level, jam tenang, lokasi)
/// bisa langsung diubah di sini lewat saklar dan pilihan, tanpa harus membuka
/// halaman lain. Ada kolom pencarian, ringkasan status, akun, pengelolaan data,
/// bantuan, dan pengaturan ulang. Semua aksi memakai provider yang sudah ada,
/// jadi halaman lain tidak perlu diubah.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  bool _toggling = false; // cegah ketukan ganda saat dialog izin terbuka

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------
  // Build
  // ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final alerts = ref.watch(alertSettingsProvider);
    final override = ref.watch(homeLocationProvider);
    final loc = ref.watch(locationProvider);
    final favs = ref.watch(favoritesProvider);
    final user = ref.watch(authUserProvider);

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

    final groups = _filter([
      _accountGroup(user),
      _notificationGroup(alerts),
      _locationGroup(override, locationSub),
      _dataGroup(favs),
      _helpGroup(),
      _aboutGroup(),
      _resetGroup(),
    ]);

    final searching = _query.isNotEmpty;

    return Scaffold(
      backgroundColor: AppTheme.night,
      appBar: AppBar(title: const Text('Pengaturan')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              _buildSearchField(),
              if (!searching) ...[
                const SizedBox(height: AppSpacing.lg),
                _buildSummary(alerts, override, favs.length),
              ],
              if (groups.isEmpty)
                _buildEmptySearch()
              else
                for (final g in groups)
                  SettingsSection(
                    label: g.label,
                    footer: g.footer,
                    children: [for (final i in g.items) i.child],
                  ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------
  // Pencarian & ringkasan
  // ------------------------------------------------------------------

  /// Sisakan baris yang cocok dengan kata kunci pencarian.
  List<_Group> _filter(List<_Group> all) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return all;
    final result = <_Group>[];
    for (final g in all) {
      final labelHit = g.label.toLowerCase().contains(q);
      final items = [
        for (final i in g.items)
          if (labelHit || i.keys.toLowerCase().contains(q)) i,
      ];
      if (items.isNotEmpty) result.add(_Group(g.label, items));
    }
    return result;
  }

  Widget _buildSearchField() {
    return TextField(
      controller: _searchCtrl,
      textInputAction: TextInputAction.search,
      onChanged: (v) => setState(() => _query = v.trim()),
      decoration: InputDecoration(
        hintText: 'Cari pengaturan, mis. lokasi',
        prefixIcon: const Icon(Icons.search, color: AppTheme.textMuted),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                tooltip: 'Hapus pencarian',
                icon: const Icon(Icons.close, color: AppTheme.textMuted),
                onPressed: () {
                  _searchCtrl.clear();
                  setState(() => _query = '');
                },
              ),
      ),
    );
  }

  Widget _buildEmptySearch() {
    return Padding(
      padding: const EdgeInsets.only(top: 56),
      child: Column(
        children: [
          const Icon(Icons.search_off, size: 44, color: AppTheme.textFaint),
          const SizedBox(height: AppSpacing.md),
          Text('Tidak ada pengaturan untuk "$_query"',
              textAlign: TextAlign.center,
              style: AppTextStyles.sectionTitle),
          const SizedBox(height: AppSpacing.xs),
          const Text('Coba kata lain, mis. "lokasi", "jam tenang", atau "akun".',
              textAlign: TextAlign.center, style: AppTextStyles.hint),
          const SizedBox(height: AppSpacing.md),
          TextButton(
            onPressed: () {
              _searchCtrl.clear();
              setState(() => _query = '');
            },
            child: const Text('Tampilkan semua pengaturan'),
          ),
        ],
      ),
    );
  }

  Widget _buildSummary(
      AlertSettings alerts, HomeOverride? override, int favCount) {
    return IntrinsicHeight(
      child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SettingsSummaryChip(
            icon: alerts.enabled
                ? Icons.notifications_active_outlined
                : Icons.notifications_off_outlined,
            label: 'Peringatan dini',
            value: alerts.enabled ? 'Aktif' : 'Mati',
            color: alerts.enabled ? AppTheme.accent : AppTheme.textFaint,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: SettingsSummaryChip(
            icon: override == null ? Icons.my_location : Icons.place_outlined,
            label: 'Lokasi beranda',
            value: override == null ? 'GPS' : 'Manual',
            color: AppTheme.sky,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: SettingsSummaryChip(
            icon: Icons.favorite_border,
            label: 'Favorit',
            value: '$favCount/${AppConstants.maxFavorites}',
            color: AppTheme.warning,
          ),
        ),
      ],
    ));
  }

  // ------------------------------------------------------------------
  // Kelompok pengaturan
  // ------------------------------------------------------------------

  _Group _accountGroup(AuthUser? user) {
    final Widget tile;
    if (user != null) {
      tile = SettingsTile(
        icon: Icons.account_circle_outlined,
        color: AppTheme.sky,
        title: user.displayName,
        subtitle: user.email,
        trailing: TextButton(
          onPressed: _signOut,
          child: const Text('Keluar'),
        ),
      );
    } else if (!SupabaseService.isConfigured) {
      tile = const SettingsTile(
        icon: Icons.cloud_off_outlined,
        color: AppTheme.textMuted,
        title: 'Akun belum tersedia',
        subtitle: 'Aplikasi ini belum terhubung ke server akun, jadi laporan '
            'komunitas belum bisa dipakai.',
      );
    } else {
      tile = SettingsTile(
        icon: Icons.login,
        color: AppTheme.sky,
        title: 'Masuk atau daftar',
        subtitle: 'Perlu akun untuk mengirim laporan dan komentar.',
        onTap: () => _open(const AuthScreen()),
      );
    }
    return _Group('AKUN', [
      _Item('akun profil email masuk keluar login logout daftar laporan', tile),
    ]);
  }

  _Group _notificationGroup(AlertSettings a) {
    final on = a.enabled;
    final threshold = AlertSettings.thresholdFor(a.minSeverity);
    String hh(int h) => '${h.toString().padLeft(2, '0')}.00';

    return _Group(
      'NOTIFIKASI',
      [
        _Item(
          'peringatan dini notifikasi aktif mati saklar',
          SettingsSwitchTile(
            icon: on
                ? Icons.notifications_active_outlined
                : Icons.notifications_none,
            color: AppTheme.warning,
            title: 'Peringatan dini',
            subtitle: on
                ? 'Aktif — kamu diberi tahu saat udara memburuk.'
                : 'Mati — nyalakan untuk mendapat notifikasi udara buruk.',
            value: on,
            onChanged: _toggleAlerts,
          ),
        ),
        _Item(
          'level peringatan ambang sensitif tidak sehat sangat tidak sehat aqi',
          _SeverityPicker(
            selected: a.minSeverity,
            enabled: on,
            description: on
                ? 'Notifikasi muncul saat AQI mencapai $threshold atau lebih.'
                : 'Nyalakan peringatan dini untuk mengubah level.',
            onChanged: (v) => _updateAlerts((s) => s.copyWith(minSeverity: v)),
          ),
        ),
        _Item(
          'prakiraan peringatan lebih awal sebelum memburuk',
          SettingsSwitchTile(
            icon: Icons.update,
            color: AppTheme.sky,
            title: 'Peringatan lebih awal',
            subtitle: 'Beri tahu sebelum udara memburuk, berdasarkan '
                'prakiraan ${a.leadHours} jam ke depan.',
            value: a.earlyWarning,
            onChanged: on
                ? (v) => _updateAlerts((s) => s.copyWith(earlyWarning: v))
                : null,
          ),
        ),
        _Item(
          'favorit pantau tempat',
          SettingsSwitchTile(
            icon: Icons.favorite_border,
            color: AppTheme.dangerSoft,
            title: 'Pantau tempat favorit',
            subtitle: 'Ikut memantau tempat yang kamu simpan, '
                'bukan hanya lokasi beranda.',
            value: a.includeFavorites,
            onChanged: on
                ? (v) => _updateAlerts((s) => s.copyWith(includeFavorites: v))
                : null,
          ),
        ),
        _Item(
          'jam tenang malam tidur senyap diam',
          SettingsSwitchTile(
            icon: Icons.bedtime_outlined,
            color: AppTheme.accent,
            title: 'Jam tenang',
            subtitle: a.quietEnabled
                ? '${hh(a.quietStartHour)} – ${hh(a.quietEndHour)} tanpa '
                    'notifikasi, kecuali kondisi darurat.'
                : 'Tidak ada notifikasi pada jam tertentu, mis. saat tidur.',
            value: a.quietEnabled,
            onChanged: on
                ? (v) => _updateAlerts((s) => s.copyWith(quietEnabled: v))
                : null,
          ),
        ),
        _Item(
          'pengaturan lanjutan notifikasi lengkap uji tunda riwayat',
          SettingsTile(
            icon: Icons.tune,
            color: AppTheme.textSoft,
            title: 'Pengaturan notifikasi lengkap',
            subtitle: 'Atur jam tenang, jarak prakiraan, uji notifikasi, '
                'dan tunda.',
            onTap: () => _open(const AlertSettingsScreen()),
          ),
        ),
      ],
    );
  }

  _Group _locationGroup(HomeOverride? override, String locationSub) {
    return _Group(
      'LOKASI',
      [
        _Item(
          'lokasi beranda kota gps pilih manual cari',
          SettingsTile(
            icon: override == null ? Icons.my_location : Icons.place_outlined,
            color: AppTheme.sky,
            title: 'Lokasi beranda',
            subtitle: locationSub,
            onTap: () => showLocationPickerSheet(context),
          ),
        ),
        if (override != null)
          _Item(
            'gps otomatis kembali lepas lokasi manual',
            SettingsTile(
              icon: Icons.gps_fixed,
              color: AppTheme.accent,
              title: 'Kembali ke lokasi GPS',
              trailing: const SizedBox.shrink(),
              subtitle: 'Lepas lokasi manual dan ikuti posisimu saat ini.',
              onTap: () {
                ref.read(homeLocationProvider.notifier).clear();
                _snack('Beranda kembali memakai lokasi GPS.');
              },
            ),
          )
        else
          _Item(
            'perbarui segarkan lokasi gps',
            SettingsTile(
              icon: Icons.refresh,
              color: AppTheme.accent,
              title: 'Perbarui lokasi GPS',
              trailing: const SizedBox.shrink(),
              subtitle: 'Cari ulang posisimu, mis. setelah pindah tempat '
                  'atau mengaktifkan izin lokasi.',
              onTap: () {
                ref.invalidate(gpsLocationProvider);
                _snack('Mencari lokasi GPS…');
              },
            ),
          ),
      ],
      footer: 'Lokasimu hanya dipakai untuk mengambil data udara.',
    );
  }

  _Group _dataGroup(List<FavoritePlace> favs) {
    return _Group('DATA', [
      _Item(
        'riwayat kualitas udara tren grafik hari 7 14 30 sebelumnya',
        SettingsTile(
          icon: Icons.insights_outlined,
          color: AppTheme.sky,
          title: 'Riwayat kualitas udara',
          subtitle: 'Lihat tren AQI 7, 14, atau 30 hari terakhir di lokasimu.',
          onTap: () => _open(const HistoryScreen()),
        ),
      ),
      _Item(
        'segarkan data udara perbarui refresh',
        SettingsTile(
          icon: Icons.sync,
          color: AppTheme.sky,
          title: 'Segarkan data udara',
              trailing: const SizedBox.shrink(),
          subtitle: 'Ambil ulang AQI, prakiraan, dan daftar kota.',
          onTap: _refreshData,
        ),
      ),
      _Item(
        'favorit tempat tersimpan hapus semua',
        SettingsTile(
          icon: Icons.favorite_border,
          color: AppTheme.dangerSoft,
          title: 'Tempat favorit',
          subtitle: '${favs.length} dari ${AppConstants.maxFavorites} '
              'tempat tersimpan.',
          trailing: TextButton(
            onPressed: favs.isEmpty ? null : _clearFavorites,
            child: const Text('Hapus semua'),
          ),
        ),
      ),
      _Item(
        'riwayat notifikasi hapus catatan log',
        SettingsTile(
          icon: Icons.history,
          color: AppTheme.warning,
          title: 'Riwayat notifikasi',
          subtitle: 'Catatan peringatan yang pernah terkirim.',
          trailing: TextButton(
            onPressed: _clearAlertLog,
            child: const Text('Hapus'),
          ),
        ),
      ),
    ]);
  }

  _Group _helpGroup() {
    return _Group('BANTUAN', [
      _Item(
        'aqi apa itu skala kualitas udara penjelasan',
        SettingsTile(
          icon: Icons.help_outline,
          color: AppTheme.accent,
          title: 'Apa itu AQI?',
          subtitle: 'Penjelasan singkat skala kualitas udara.',
          onTap: () => _showAqiInfo(context),
        ),
      ),
      _Item(
        'faq pertanyaan umum masalah tidak muncul bantuan',
        SettingsTile(
          icon: Icons.quiz_outlined,
          color: AppTheme.accent,
          title: 'Pertanyaan umum',
          subtitle: 'Data tidak muncul, lokasi salah, notifikasi tidak masuk.',
          onTap: () => _showFaq(context),
        ),
      ),
      _Item(
        'pengenalan sambutan onboarding tampilkan lagi',
        SettingsTile(
          icon: Icons.slideshow_outlined,
          color: AppTheme.accent,
          title: 'Tampilkan pengenalan lagi',
          subtitle: 'Layar sambutan muncul saat aplikasi dibuka ulang.',
          onTap: _resetOnboarding,
        ),
      ),
    ]);
  }

  _Group _aboutGroup() {
    return _Group('TENTANG', [
      const _Item(
        'versi lumair sdg aplikasi tentang',
        SettingsTile(
          icon: Icons.info_outline,
          color: AppTheme.textMuted,
          title: 'LUMAIR — Clarity in Every Breath',
          subtitle: 'Versi $_appVersion • mendukung SDG 11.6 '
              '(kualitas udara kota).',
        ),
      ),
      const _Item(
        'sumber data open-meteo api',
        SettingsTile(
          icon: Icons.cloud_outlined,
          color: AppTheme.textMuted,
          title: 'Sumber data',
          subtitle: 'Open-Meteo Air Quality & Weather API.',
        ),
      ),
      const _Item(
        'privasi lokasi data pribadi',
        SettingsTile(
          icon: Icons.lock_outline,
          color: AppTheme.textMuted,
          title: 'Privasi lokasi',
          subtitle: 'Lokasimu hanya dipakai untuk mengambil data '
              'udara dan tidak dibagikan ke pengguna lain.',
        ),
      ),
      _Item(
        'lisensi open source pustaka',
        SettingsTile(
          icon: Icons.description_outlined,
          color: AppTheme.textMuted,
          title: 'Lisensi sumber terbuka',
          subtitle: 'Pustaka pihak ketiga yang dipakai aplikasi ini.',
          onTap: () => showLicensePage(
            context: context,
            applicationName: 'LUMAIR',
            applicationVersion: _appVersion,
          ),
        ),
      ),
    ]);
  }

  _Group _resetGroup() {
    return _Group(
      'LANJUTAN',
      [
        _Item(
          'reset kembalikan pengaturan awal default',
          SettingsTile(
            icon: Icons.restart_alt,
            color: AppTheme.danger,
            title: 'Kembalikan pengaturan awal',
            subtitle: 'Peringatan dini dan lokasi beranda kembali ke awal.',
            onTap: _resetAll,
          ),
        ),
      ],
      footer: 'Tempat favorit dan akunmu tidak ikut terhapus.',
    );
  }

  // ------------------------------------------------------------------
  // Aksi
  // ------------------------------------------------------------------

  void _open(Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  void _snack(String message, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        action: action,
        duration: Duration(seconds: action == null ? 4 : 6),
      ));
  }

  /// Dialog konfirmasi. Mengembalikan true bila pengguna menekan tombol aksi.
  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
    bool destructive = false,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.nightSurface,
        title: Text(title, style: AppTextStyles.h1.copyWith(fontSize: 18)),
        content: Text(message, style: AppTextStyles.body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: destructive
                ? TextButton.styleFrom(foregroundColor: AppTheme.dangerSoft)
                : null,
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _toggleAlerts(bool value) async {
    if (_toggling) return;
    _toggling = true;
    try {
      final ok =
          await ref.read(alertSettingsProvider.notifier).setEnabled(value);
      if (!mounted) return;
      if (!ok) {
        _snack('Izin notifikasi ditolak. Aktifkan lewat '
            'Pengaturan HP → Aplikasi → LUMAIR.');
      } else {
        _snack(
            value ? 'Peringatan dini diaktifkan.' : 'Peringatan dini dimatikan.');
      }
    } catch (_) {
      _snack('Gagal mengubah pengaturan. Coba lagi.');
    } finally {
      _toggling = false;
    }
  }

  Future<void> _updateAlerts(AlertSettings Function(AlertSettings s) change) {
    return ref.read(alertSettingsProvider.notifier).update(change);
  }

  Future<void> _signOut() async {
    final ok = await _confirm(
      title: 'Keluar dari akun?',
      message: 'Kamu perlu masuk lagi untuk mengirim laporan dan komentar.',
      confirmLabel: 'Keluar',
      destructive: true,
    );
    if (!ok) return;
    await AuthController().signOut();
    _snack('Kamu sudah keluar dari akun.');
  }

  void _refreshData() {
    ref.invalidate(aqiProvider);
    ref.invalidate(forecastProvider);
    ref.invalidate(dailyForecastProvider);
    ref.invalidate(allCitiesProvider);
    _snack('Data udara sedang diperbarui.');
  }

  Future<void> _clearFavorites() async {
    final notifier = ref.read(favoritesProvider.notifier);
    final saved = [...ref.read(favoritesProvider)];
    if (saved.isEmpty) return;
    final ok = await _confirm(
      title: 'Hapus semua favorit?',
      message: '${saved.length} tempat favorit akan dihapus dari daftarmu.',
      confirmLabel: 'Hapus semua',
      destructive: true,
    );
    if (!ok) return;
    for (final p in saved) {
      await notifier.remove(p.id);
    }
    _snack(
      'Semua favorit dihapus.',
      action: SnackBarAction(
        label: 'Urungkan',
        onPressed: () async {
          for (var i = 0; i < saved.length; i++) {
            await notifier.restore(saved[i], i);
          }
        },
      ),
    );
  }

  Future<void> _clearAlertLog() async {
    final store = AlertStore();
    final saved = await store.loadLog();
    if (saved.isEmpty) {
      _snack('Belum ada riwayat notifikasi.');
      return;
    }
    final ok = await _confirm(
      title: 'Hapus riwayat notifikasi?',
      message: '${saved.length} catatan peringatan yang pernah terkirim '
          'akan dihapus.',
      confirmLabel: 'Hapus',
      destructive: true,
    );
    if (!ok) return;
    await store.clearLog();
    _snack(
      'Riwayat notifikasi dihapus.',
      action: SnackBarAction(
        label: 'Urungkan',
        // saved berurutan terbaru -> terlama; appendLog menaruh entri
        // pertama paling belakang, jadi dibalik agar urutan asli kembali.
        onPressed: () => store.appendLog(saved.reversed.toList()),
      ),
    );
  }

  Future<void> _resetOnboarding() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(AppConstants.onboardedKey, false);
      _snack('Pengenalan akan tampil saat aplikasi dibuka ulang.');
    } catch (_) {
      _snack('Gagal mengatur ulang. Coba lagi.');
    }
  }

  Future<void> _resetAll() async {
    final ok = await _confirm(
      title: 'Kembalikan pengaturan awal?',
      message: 'Peringatan dini dimatikan dan semua opsinya kembali ke awal. '
          'Lokasi beranda kembali memakai GPS. Tempat favorit tidak berubah.',
      confirmLabel: 'Kembalikan',
      destructive: true,
    );
    if (!ok) return;

    final alerts = ref.read(alertSettingsProvider.notifier);
    final home = ref.read(homeLocationProvider.notifier);
    // Simpan kondisi sebelumnya supaya bisa diurungkan.
    final prevAlerts = ref.read(alertSettingsProvider);
    final prevHome = ref.read(homeLocationProvider);

    try {
      await alerts.setEnabled(false);
      await alerts.update((_) => AlertSettings.defaults);
      await home.clear();
      _snack(
        'Pengaturan dikembalikan ke awal.',
        action: SnackBarAction(
          label: 'Urungkan',
          onPressed: () async {
            // Mengaktifkan lagi bisa meminta izin notifikasi; bila ditolak,
            // opsi lain tetap dipulihkan tetapi peringatan dibiarkan mati.
            final granted =
                prevAlerts.enabled ? await alerts.setEnabled(true) : true;
            await alerts.update(
                (_) => prevAlerts.copyWith(enabled: prevAlerts.enabled && granted));
            if (prevHome != null) await home.set(prevHome);
          },
        ),
      );
    } catch (_) {
      _snack('Gagal mengembalikan pengaturan. Coba lagi.');
    }
  }
}

/// Pilihan level peringatan (Sensitif / Tidak Sehat / Sangat Tidak Sehat).
class _SeverityPicker extends StatelessWidget {
  final int selected;
  final bool enabled;
  final String description;
  final ValueChanged<int> onChanged;

  const _SeverityPicker({
    required this.selected,
    required this.enabled,
    required this.description,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Level peringatan', style: AppTextStyles.sectionTitle),
            const SizedBox(height: 2),
            Text(description, style: AppTextStyles.hint),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  textStyle: WidgetStatePropertyAll(
                      TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  padding: WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 4, vertical: 8)),
                ),
                segments: const [
                  ButtonSegment<int>(
                    value: 2,
                    label: Text('Sensitif', textAlign: TextAlign.center),
                  ),
                  ButtonSegment<int>(
                    value: 3,
                    label: Text('Tidak sehat', textAlign: TextAlign.center),
                  ),
                  ButtonSegment<int>(
                    value: 4,
                    label:
                        Text('Sangat tidak sehat', textAlign: TextAlign.center),
                  ),
                ],
                selected: {selected},
                onSelectionChanged:
                    enabled ? (s) => onChanged(s.first) : null,
              ),
            ),
          ],
        ),
      ),
    );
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

/// Lembar "Pertanyaan umum" — jawaban singkat untuk masalah yang paling
/// sering ditemui. Tiap pertanyaan bisa dibuka/ditutup.
void _showFaq(BuildContext context) {
  const faqs = [
    (
      'Kenapa data udara tidak muncul?',
      'Periksa koneksi internet. Bila koneksi bermasalah, LUMAIR menampilkan '
          'data contoh dan Beranda memberi tanda offline. Setelah internet '
          'kembali, buka Pengaturan → Data → Segarkan data udara.'
    ),
    (
      'Kenapa lokasiku tertulis Jakarta?',
      'Itu lokasi cadangan saat izin lokasi ditolak atau GPS mati. Aktifkan '
          'izin lokasi lalu pilih Perbarui lokasi GPS, atau pilih kotamu '
          'sendiri di Lokasi beranda.'
    ),
    (
      'Kenapa notifikasi tidak masuk?',
      'Pastikan Peringatan dini aktif dan izin notifikasi diberikan. '
          'Notifikasi juga tidak dikirim saat jam tenang atau saat sedang '
          'ditunda. Penghemat baterai di sebagian HP dapat menunda '
          'pemeriksaan di latar belakang.'
    ),
    (
      'Apa bedanya level peringatan?',
      'Sensitif: AQI 101 ke atas, cocok bila kamu punya asma atau alergi. '
          'Tidak sehat: AQI 151 ke atas. Sangat tidak sehat: AQI 201 ke atas. '
          'Level sangat tidak sehat tetap diberitahukan walau jam tenang aktif.'
    ),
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
      child: Theme(
        data: Theme.of(ctx).copyWith(dividerColor: Colors.transparent),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Pertanyaan umum', style: AppTextStyles.h1),
            const SizedBox(height: AppSpacing.md),
            for (final f in faqs)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: GlassCard(
                  padding: EdgeInsets.zero,
                  radius: 16,
                  child: ExpansionTile(
                    tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                    childrenPadding:
                        const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    iconColor: AppTheme.textMuted,
                    collapsedIconColor: AppTheme.textMuted,
                    title: Text(f.$1, style: AppTextStyles.sectionTitle),
                    children: [Text(f.$2, style: AppTextStyles.body)],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}