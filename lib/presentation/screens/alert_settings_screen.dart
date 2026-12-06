import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/app_theme.dart';
import '../../core/aqi_helper.dart';
import '../../data/services/alert_store.dart';
import '../../data/services/alert_worker.dart';
import '../../data/services/notification_service.dart';
import '../../domain/alert_engine.dart';
import '../../domain/alert_provider.dart';
import '../../domain/models/alert_settings.dart';
import '../widgets/glass.dart';

/// Pengaturan notifikasi peringatan dini kualitas udara.
///
/// Pola yang dipakai sama dengan halaman notifikasi aplikasi pada umumnya:
/// saklar utama di atas, pengaturan terperinci di bawahnya (tampil mati dan
/// terkunci selama saklar utama mati), lalu pratinjau, uji, dan riwayat.
class AlertSettingsScreen extends ConsumerStatefulWidget {
  const AlertSettingsScreen({super.key});

  @override
  ConsumerState<AlertSettingsScreen> createState() => _AlertSettingsScreenState();
}

class _AlertSettingsScreenState extends ConsumerState<AlertSettingsScreen>
    with WidgetsBindingObserver {
  bool _checking = false;
  bool _toggling = false; // cegah ketukan ganda saat dialog izin sedang terbuka
  bool _sendingTest = false;
  bool _askedAndDenied = false;

  NotifPermission _perm = NotifPermission.granted;
  DateTime? _snoozeUntil;
  List<AlertLogEntry> _log = const [];

  final AlertStore _store = AlertStore();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Pengguna mungkin baru saja mengubah izin di pengaturan sistem.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    try {
      final perm = await NotificationService.instance.permissionState();
      final snooze = await _store.loadSnoozeUntil();
      final log = await _store.loadLog();
      if (!mounted) return;
      setState(() {
        _perm = perm;
        _snoozeUntil =
            (snooze != null && snooze.isAfter(DateTime.now())) ? snooze : null;
        _log = log;
        if (perm == NotifPermission.granted) _askedAndDenied = false;
      });
    } catch (e) {
      debugPrint('AlertSettings refresh error: $e');
    }
  }

  void _toast(String msg, {Duration duration = const Duration(seconds: 4)}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: duration));
  }

  // ------------------------------------------------------------------
  // Aksi
  // ------------------------------------------------------------------

  Future<void> _toggle(bool value) async {
    if (_toggling) return;
    _toggling = true;
    try {
      final ok = await ref.read(alertSettingsProvider.notifier).setEnabled(value);
      if (!mounted) return;
      if (!ok) {
        setState(() => _askedAndDenied = true);
        _toast(
          'Izin notifikasi ditolak. Aktifkan lewat Pengaturan HP → Aplikasi → LUMAIR.',
          duration: const Duration(seconds: 6),
        );
      } else {
        _toast(value ? 'Peringatan dini diaktifkan.' : 'Peringatan dini dimatikan.');
      }
    } catch (e) {
      debugPrint('AlertSettings toggle error: $e');
      _toast('Gagal mengubah pengaturan. Coba lagi.');
    } finally {
      _toggling = false;
      await _refresh();
    }
  }

  Future<void> _retryPermission() async {
    final granted = await NotificationService.instance.requestPermission();
    if (!mounted) return;
    if (!granted) {
      _toast(
        'Izin masih ditolak. Buka Pengaturan HP → Aplikasi → LUMAIR → Notifikasi.',
        duration: const Duration(seconds: 6),
      );
    }
    await _refresh();
  }

  Future<void> _snooze() async {
    await _store.snoozeFor(NotificationService.snoozeDuration);
    _toast('Peringatan ditunda 3 jam. Kondisi darurat tetap diberitahukan.');
    await _refresh();
  }

  Future<void> _cancelSnooze() async {
    await _store.clearSnooze();
    await _refresh();
  }

  Future<void> _checkNow() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      // Di web izin browser harus diminta dari aksi pengguna (ketukan tombol ini).
      final granted = await NotificationService.instance.requestPermission();
      final r = await AlertChecker().run(force: true);
      if (!mounted) return;
      if (r.noPlaces) {
        _toast('Belum ada lokasi tersimpan. Tunggu lokasi muncul di Beranda, lalu coba lagi.');
      } else if (r.allFetchesFailed) {
        _toast('Gagal mengambil data udara. Cek koneksi internet.');
      } else if (r.alerts.isEmpty) {
        _toast('Aman: udara di semua lokasi masih di bawah ambang peringatan '
            '(ambang saat ini: AQI ≥ ${AlertSettings.thresholdFor(ref.read(alertSettingsProvider).minSeverity)}).');
      } else if (r.sent > 0) {
        _toast('${r.sent} peringatan dikirim. Cek notifikasi.');
      } else {
        _toast(
          granted
              ? 'Ada peringatan, tapi notifikasi gagal ditampilkan di perangkat ini.'
              : 'Ada peringatan, tapi izin notifikasi belum diberikan. Izinkan notifikasi lalu coba lagi.',
          duration: const Duration(seconds: 6),
        );
      }
    } catch (e, st) {
      debugPrint('AlertSettings check error: $e\n$st');
      _toast('Gagal memeriksa. Coba lagi.');
    } finally {
      if (mounted) setState(() => _checking = false);
      await _refresh();
    }
  }

  /// Notifikasi contoh: bisa dipakai kapan saja, termasuk saat udara bersih.
  Future<void> _sendTest() async {
    if (_sendingTest) return;
    setState(() => _sendingTest = true);
    try {
      final granted = await NotificationService.instance.requestPermission();
      if (!granted) {
        if (mounted) setState(() => _askedAndDenied = true);
        _toast(
          'Izin notifikasi belum diberikan. Izinkan notifikasi lalu coba lagi.',
          duration: const Duration(seconds: 6),
        );
        return;
      }
      await NotificationService.instance.showTest();
      _toast('Notifikasi uji dikirim. Cek bilah notifikasi.');
    } catch (e) {
      debugPrint('AlertSettings test error: $e');
      _toast('Notifikasi uji gagal ditampilkan di perangkat ini.');
    } finally {
      if (mounted) setState(() => _sendingTest = false);
      await _refresh();
    }
  }

  Future<void> _clearLog() async {
    await _store.clearLog();
    await _refresh();
  }

  Future<int?> _selectHour(String title, int current) {
    return showModalBottomSheet<int>(
      context: context,
      backgroundColor: AppTheme.nightSurface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AppTextStyles.sectionTitle),
              const SizedBox(height: 4),
              const Text('Pilih jam. Menit tidak dipakai.', style: AppTextStyles.hint),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var h = 0; h < 24; h++)
                    ChoiceChip(
                      label: Text(_hh(h)),
                      selected: h == current,
                      onSelected: (_) => Navigator.of(ctx).pop(h),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickHour({required bool start}) async {
    final current = ref.read(alertSettingsProvider);
    final picked = await _selectHour(
      start ? 'Jam tenang mulai' : 'Jam tenang selesai',
      start ? current.quietStartHour : current.quietEndHour,
    );
    if (picked == null || !mounted) return;

    // Jam mulai dan selesai yang sama membuat jam tenang tidak bermakna.
    final other = start ? current.quietEndHour : current.quietStartHour;
    if (picked == other) {
      _toast('Jam mulai dan selesai tidak boleh sama.');
      return;
    }

    ref.read(alertSettingsProvider.notifier).update((x) => start
        ? x.copyWith(quietStartHour: picked)
        : x.copyWith(quietEndHour: picked));
  }

  // ------------------------------------------------------------------
  // Format
  // ------------------------------------------------------------------

  String _hh(int h) => '${h.toString().padLeft(2, '0')}.00';

  String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}.${t.minute.toString().padLeft(2, '0')}';

  String _when(DateTime t) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(t.year, t.month, t.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Hari ini ${_clock(t)}';
    if (diff == 1) return 'Kemarin ${_clock(t)}';
    return '${t.day}/${t.month} ${_clock(t)}';
  }

  // ------------------------------------------------------------------
  // Tampilan
  // ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(alertSettingsProvider);
    final notifier = ref.read(alertSettingsProvider.notifier);
    final active = s.enabled;

    final showBlockedBanner = _perm == NotifPermission.denied && (active || _askedAndDenied);
    final showUnsupportedBanner = _perm == NotifPermission.unsupported;

    return Scaffold(
      backgroundColor: AppTheme.night,
      appBar: AppBar(title: const Text('Peringatan Dini')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (showBlockedBanner) ...[
            _Banner(
              icon: Icons.notifications_off_outlined,
              color: AppTheme.danger,
              title: 'Notifikasi diblokir',
              message: 'Izin notifikasi untuk LUMAIR dimatikan, jadi peringatan tidak '
                  'akan muncul. Aktifkan lewat Pengaturan HP → Aplikasi → LUMAIR → Notifikasi.',
              actionLabel: 'Minta izin lagi',
              onAction: _retryPermission,
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (showUnsupportedBanner) ...[
            const _Banner(
              icon: Icons.info_outline,
              color: AppTheme.warning,
              title: 'Browser tidak mendukung notifikasi',
              message: 'Gunakan aplikasi Android atau browser lain untuk menerima peringatan.',
            ),
            const SizedBox(height: AppSpacing.md),
          ],

          // ---- Saklar utama ----
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: AppTheme.emerald,
                  secondary: Icon(
                    active ? Icons.notifications_active : Icons.notifications_none,
                    color: active ? AppTheme.emerald : AppTheme.textMuted,
                  ),
                  title: const Text('Aktifkan peringatan dini', style: AppTextStyles.sectionTitle),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      active
                          ? 'Aktif. LUMAIR memeriksa udara di lokasimu secara berkala dan '
                              'mengirim notifikasi sebelum udara jadi tidak sehat — walau '
                              'aplikasi sedang ditutup.'
                          : 'Nonaktif. Nyalakan agar LUMAIR memberi tahu kamu saat udara '
                              'di lokasimu memburuk.',
                      style: AppTextStyles.hint,
                    ),
                  ),
                  value: active,
                  onChanged: _toggle,
                ),
                if (!AlertScheduler.supported)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      kIsWeb
                          ? 'Mode web (demo): notifikasi hanya muncul lewat tombol di bawah '
                              'dan saat tab LUMAIR masih terbuka. Pemeriksaan otomatis '
                              'di latar belakang hanya ada di Android.'
                          : 'Pemeriksaan di latar belakang saat ini hanya tersedia di Android.',
                      style: AppTextStyles.caption,
                    ),
                  ),
                if (active) ...[
                  const Divider(height: 24, color: Color(0x1FFFFFFF)),
                  if (_snoozeUntil != null)
                    Row(
                      children: [
                        const Icon(Icons.snooze, size: 18, color: AppTheme.warning),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Ditunda sampai ${_clock(_snoozeUntil!)}. Kondisi darurat tetap diberitahukan.',
                            style: AppTextStyles.hint,
                          ),
                        ),
                        TextButton(onPressed: _cancelSnooze, child: const Text('Batalkan')),
                      ],
                    )
                  else
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _snooze,
                        icon: const Icon(Icons.snooze, size: 18),
                        label: const Text('Tunda 3 jam'),
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // ---- Pengaturan terperinci ----
          // Saat nonaktif: semua saklar tampil MATI, terkunci, redup, dan
          // disembunyikan dari pembaca layar. Nilai pilihan tetap tersimpan
          // dan kembali saat saklar utama dinyalakan.
          ExcludeSemantics(
            excluding: !active,
            child: Opacity(
              opacity: active ? 1 : 0.45,
              child: IgnorePointer(
                ignoring: !active,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _SectionHeader('KAPAN DIPERINGATKAN'),
                    GlassCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final sev in const [2, 3, 4]) _severityTile(s, sev, notifier),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    const _SectionHeader('PRAKIRAAN & LOKASI'),
                    GlassCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            activeThumbColor: AppTheme.emerald,
                            title: const Text('Peringatan dini dari prakiraan',
                                style: AppTextStyles.sectionTitle),
                            subtitle: const Text(
                              'Beri tahu beberapa jam sebelum udara memburuk, bukan setelahnya.',
                              style: AppTextStyles.hint,
                            ),
                            value: active && s.earlyWarning,
                            onChanged: active
                                ? (v) => notifier.update((x) => x.copyWith(earlyWarning: v))
                                : null,
                          ),
                          if (active && s.earlyWarning) ...[
                            const SizedBox(height: 4),
                            const Text('Periksa prakiraan hingga', style: AppTextStyles.hint),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final h in const [3, 6, 12])
                                  ChoiceChip(
                                    label: Text('$h jam ke depan'),
                                    selected: s.leadHours == h,
                                    onSelected: (_) =>
                                        notifier.update((x) => x.copyWith(leadHours: h)),
                                  ),
                              ],
                            ),
                          ],
                          const Divider(height: 24, color: Color(0x1FFFFFFF)),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            activeThumbColor: AppTheme.emerald,
                            title: const Text('Pantau tempat favorit',
                                style: AppTextStyles.sectionTitle),
                            subtitle: const Text(
                              'Termasuk semua tempat di tab Favorit, bukan hanya lokasimu.',
                              style: AppTextStyles.hint,
                            ),
                            value: active && s.includeFavorites,
                            onChanged: active
                                ? (v) => notifier.update((x) => x.copyWith(includeFavorites: v))
                                : null,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    const _SectionHeader('JAM TENANG'),
                    GlassCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            activeThumbColor: AppTheme.emerald,
                            title: const Text('Jam tenang', style: AppTextStyles.sectionTitle),
                            subtitle: Text(
                              active && s.quietEnabled
                                  ? 'Tidak ada notifikasi ${_hh(s.quietStartHour)}–${_hh(s.quietEndHour)}, '
                                      'kecuali udara Sangat Tidak Sehat atau lebih buruk.'
                                  : 'Tahan notifikasi pada jam tertentu, misalnya saat tidur. '
                                      'Udara Sangat Tidak Sehat atau lebih buruk tetap masuk.',
                              style: AppTextStyles.hint,
                            ),
                            value: active && s.quietEnabled,
                            onChanged: active
                                ? (v) => notifier.update((x) => x.copyWith(quietEnabled: v))
                                : null,
                          ),
                          if (active && s.quietEnabled) ...[
                            const Divider(height: 16, color: Color(0x1FFFFFFF)),
                            _timeRow(
                              icon: Icons.bedtime_outlined,
                              label: 'Mulai',
                              value: _hh(s.quietStartHour),
                              onTap: () => _pickHour(start: true),
                            ),
                            _timeRow(
                              icon: Icons.wb_sunny_outlined,
                              label: 'Selesai',
                              value: _hh(s.quietEndHour),
                              onTap: () => _pickHour(start: false),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    const _SectionHeader('PRATINJAU NOTIFIKASI'),
                    _previews(s, active),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // ---- Uji (selalu bisa dipakai, juga saat peringatan nonaktif) ----
          const _SectionHeader('UJI NOTIFIKASI'),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Pastikan notifikasi benar-benar muncul di perangkat ini.',
                  style: AppTextStyles.hint,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _sendingTest ? null : _sendTest,
                    icon: _sendingTest
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.notifications_outlined),
                    label: const Text('Kirim notifikasi uji'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _checking ? null : _checkNow,
                    icon: _checking
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.notifications_active_outlined),
                    label: Text(_checking ? 'Memeriksa…' : 'Periksa udara sekarang'),
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  '“Periksa udara sekarang” mengabaikan jam tenang dan jeda antar-notifikasi, '
                  'dan hanya mengirim bila udara memang melewati ambang.',
                  style: AppTextStyles.caption,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // ---- Riwayat ----
          Row(
            children: [
              const Expanded(child: _SectionHeader('RIWAYAT PERINGATAN')),
              if (_log.isNotEmpty)
                TextButton(onPressed: _clearLog, child: const Text('Hapus')),
            ],
          ),
          GlassCard(
            child: _log.isEmpty
                ? const Row(
                    children: [
                      Icon(Icons.history, size: 18, color: AppTheme.textMuted),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Belum ada peringatan yang terkirim.',
                          style: AppTextStyles.hint,
                        ),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      for (var i = 0; i < _log.length; i++) ...[
                        if (i > 0) const Divider(height: 20, color: Color(0x1FFFFFFF)),
                        _logRow(_log[i]),
                      ],
                    ],
                  ),
          ),

          // Keterangan jadwal Android hanya relevan di platform yang mendukungnya.
          if (AlertScheduler.supported) ...[
            const SizedBox(height: AppSpacing.md),
            const Text(
              'Android mengatur waktu pemeriksaan latar belakang (sekitar tiap 1 jam) '
              'demi hemat baterai, jadi notifikasi bisa terlambat beberapa menit. '
              'Suara dan getar tiap jenis peringatan bisa diatur di Pengaturan HP → '
              'Aplikasi → LUMAIR → Notifikasi.',
              style: AppTextStyles.caption,
            ),
          ],
        ],
      ),
    );
  }

  Widget _timeRow({
    required IconData icon,
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      label: '$label jam tenang, $value',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: AppTheme.textMuted),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: AppTextStyles.body)),
              Text(value, style: AppTextStyles.sectionTitle.copyWith(color: AppTheme.accent)),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right, size: 18, color: AppTheme.textFaint),
            ],
          ),
        ),
      ),
    );
  }

  Widget _logRow(AlertLogEntry e) {
    final color = AqiHelper.color(e.aqi);
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${e.placeName} • AQI ${e.aqi}', style: AppTextStyles.body),
              Text(
                '${_when(e.time)} • ${e.kind == AlertKind.forecast ? 'Peringatan dini' : AqiHelper.category(e.aqi)}',
                style: AppTextStyles.hint,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Contoh notifikasi dari pengaturan yang sedang dipilih, agar pengguna
  /// tahu persis seperti apa pesan yang akan datang.
  Widget _previews(AlertSettings s, bool active) {
    final now = DateTime.now();
    final aqi = AlertSettings.thresholdFor(s.minSeverity) + 10;
    final current = AqiAlert(
      placeKey: 'preview',
      placeName: 'Jakarta',
      kind: AlertKind.current,
      aqi: aqi,
      severity: AqiHelper.severity(aqi),
    );
    final forecast = AqiAlert(
      placeKey: 'preview',
      placeName: 'Jakarta',
      kind: AlertKind.forecast,
      aqi: aqi,
      severity: AqiHelper.severity(aqi),
      firstTime: now.add(const Duration(hours: 2)),
      peakTime: now.add(const Duration(hours: 3)),
    );
    return Column(
      children: [
        _NotifPreview(alert: current),
        if (active && s.earlyWarning) ...[
          const SizedBox(height: AppSpacing.sm),
          _NotifPreview(alert: forecast),
        ],
      ],
    );
  }

  Widget _severityTile(AlertSettings s, int sev, AlertSettingsNotifier notifier) {
    final aqi = AlertSettings.thresholdFor(sev);
    final color = AqiHelper.color(aqi);
    final selected = s.minSeverity == sev;
    final hint = sev == 2 ? ' • paling waspada' : (sev == 4 ? ' • hanya kondisi buruk' : '');
    void select() => notifier.update((x) => x.copyWith(minSeverity: sev));

    return Semantics(
      container: true,
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      label: 'Mulai ${AqiHelper.category(aqi)}, AQI minimal $aqi$hint',
      onTap: select,
      // Material transparan agar efek ripple InkWell tidak tertutup dekorasi GlassCard.
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          excludeFromSemantics: true,
          borderRadius: BorderRadius.circular(14),
          onTap: select,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Mulai ${AqiHelper.category(aqi)}', style: AppTextStyles.body),
                      Text('AQI ≥ $aqi$hint', style: AppTextStyles.hint),
                    ],
                  ),
                ),
                Icon(
                  selected ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: selected ? AppTheme.emerald : AppTheme.textFaint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Label bagian di atas kartu (gaya "judul grup" pada halaman pengaturan).
class _SectionHeader extends StatelessWidget {
  final String label;
  const _SectionHeader(this.label);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Text(label, style: AppTextStyles.sectionLabel),
    );
  }
}

/// Kotak peringatan status (izin ditolak, browser tidak didukung).
class _Banner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _Banner({
    required this.icon,
    required this.color,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppTextStyles.sectionTitle),
                  const SizedBox(height: 4),
                  Text(message, style: AppTextStyles.hint),
                  if (actionLabel != null && onAction != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: TextButton(
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(0, 36),
                          alignment: Alignment.centerLeft,
                        ),
                        onPressed: onAction,
                        child: Text(actionLabel!),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tiruan tampilan notifikasi Android: ikon kecil, nama aplikasi, judul, isi.
class _NotifPreview extends StatelessWidget {
  final AqiAlert alert;
  const _NotifPreview({required this.alert});

  @override
  Widget build(BuildContext context) {
    final color = AqiHelper.color(alert.aqi);
    return Semantics(
      container: true,
      label: 'Contoh notifikasi. ${alert.title}. ${alert.body}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF1B2230),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0x1FFFFFFF)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              child: const Icon(Icons.cloud, size: 16, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('LUMAIR • ${alert.placeName} • sekarang', style: AppTextStyles.caption),
                  const SizedBox(height: 4),
                  Text(
                    alert.title,
                    style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    alert.body,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.hint,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}