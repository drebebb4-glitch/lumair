import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/aqi_helper.dart';
import '../../domain/models/home_preferences.dart';
import '../widgets/glass.dart';

/// Halaman pengaturan tampilan Beranda.
///
/// Konsep yang dipakai:
/// - `StatefulWidget` + `setState` untuk checkbox, switch, dan slider.
/// - `Navigator.pop(result)` untuk mengembalikan preferensi ke Beranda.
/// - Halaman ini dibuka lewat named route (lihat `core/app_router.dart`).
/// - Semua latar memakai warna solid dari tema agar teks mudah dibaca.
class HomePreferencesScreen extends StatefulWidget {
  final HomePreferences initialPreferences;

  const HomePreferencesScreen({
    super.key,
    this.initialPreferences = HomePreferences.defaults,
  });

  @override
  State<HomePreferencesScreen> createState() => _HomePreferencesScreenState();
}

class _HomePreferencesScreenState extends State<HomePreferencesScreen> {
  static const double _minThreshold = 25;
  static const double _maxThreshold = 300;
  static const int _previewAqi = 78;

  late bool _showHealthAdvice;
  late bool _showForecast;
  late bool _personalAlertEnabled;
  late double _threshold;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialPreferences;
    _showHealthAdvice = initial.showHealthAdvice;
    _showForecast = initial.showForecast;
    _personalAlertEnabled = initial.personalAlertEnabled;
    _threshold =
        initial.comfortThreshold.clamp(_minThreshold, _maxThreshold).toDouble();
  }

  int get _visibleCards =>
      (_showHealthAdvice ? 1 : 0) + (_showForecast ? 1 : 0);

  Color get _thresholdColor => AqiHelper.color(_threshold.round());

  bool get _previewShouldWarn =>
      _personalAlertEnabled && _previewAqi >= _threshold;

  void _resetToDefault() {
    setState(() {
      _showHealthAdvice = HomePreferences.defaults.showHealthAdvice;
      _showForecast = HomePreferences.defaults.showForecast;
      _personalAlertEnabled = HomePreferences.defaults.personalAlertEnabled;
      _threshold = HomePreferences.defaults.comfortThreshold;
    });
  }

  void _save() {
    Navigator.of(context).pop(
      HomePreferences(
        showHealthAdvice: _showHealthAdvice,
        showForecast: _showForecast,
        personalAlertEnabled: _personalAlertEnabled,
        comfortThreshold: _threshold,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.night,
      appBar: AppBar(
        backgroundColor: AppTheme.night,
        title: const Text('Personalisasi Beranda'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          const Text(
            'Atur kartu mana yang tampil dan kapan Beranda mulai mengingatkanmu. '
            'Semua perubahan langsung terlihat di pratinjau di bawah.',
            style: AppTextStyles.hint,
          ),
          const SizedBox(height: AppSpacing.md),
          _buildPreview(),
          const SizedBox(height: AppSpacing.xl),
          const Text('KARTU YANG TAMPIL', style: AppTextStyles.sectionLabel),
          const SizedBox(height: AppSpacing.sm),
          SolidCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Column(
              children: [
                _PreferenceCheckbox(
                  icon: Icons.health_and_safety_outlined,
                  title: 'Rekomendasi kesehatan',
                  subtitle: 'Saran aktivitas berdasarkan kualitas udara.',
                  value: _showHealthAdvice,
                  onChanged: (value) =>
                      setState(() => _showHealthAdvice = value),
                ),
                const Divider(height: 1, color: AppTheme.border),
                _PreferenceCheckbox(
                  icon: Icons.show_chart,
                  title: 'Prakiraan beberapa jam',
                  subtitle: 'Perkiraan AQI untuk beberapa jam ke depan.',
                  value: _showForecast,
                  onChanged: (value) => setState(() => _showForecast = value),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          const Text('AMBANG KENYAMANAN', style: AppTextStyles.sectionLabel),
          const SizedBox(height: AppSpacing.sm),
          SolidCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _PreferenceSwitch(
                  icon: Icons.notifications_active_outlined,
                  title: 'Peringatan ambang pribadi',
                  subtitle:
                      'Tampilkan banner saat AQI melewati ambang pilihanmu.',
                  value: _personalAlertEnabled,
                  onChanged: (value) =>
                      setState(() => _personalAlertEnabled = value),
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Ambang AQI',
                        style: AppTextStyles.sectionTitle,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.solidTint(_thresholdColor),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: _thresholdColor),
                      ),
                      child: Text(
                        '${_threshold.round()} AQI',
                        style: TextStyle(
                          color: _thresholdColor,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'Kategori ${AqiHelper.category(_threshold.round())}. '
                  'Geser slider untuk mengubah batas nyamanmu.',
                  style: AppTextStyles.caption,
                ),
                const SizedBox(height: 4),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: _thresholdColor,
                    thumbColor: _thresholdColor,
                    overlayColor: AppTheme.solidTint(_thresholdColor, 0.28),
                    valueIndicatorColor: _thresholdColor,
                    inactiveTrackColor: AppTheme.surfaceHigh,
                    showValueIndicator: ShowValueIndicator.always,
                  ),
                  child: Slider(
                    value: _threshold,
                    min: _minThreshold,
                    max: _maxThreshold,
                    divisions: 11,
                    label: '${_threshold.round()} AQI',
                    onChanged: (value) => setState(() => _threshold = value),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('${_minThreshold.round()}',
                          style: AppTextStyles.caption),
                      Text('${_maxThreshold.round()}',
                          style: AppTextStyles.caption),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.check_rounded),
              label: const Text('Simpan & kembali ke Beranda'),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Center(
            child: TextButton.icon(
              onPressed: _resetToDefault,
              icon: const Icon(Icons.restart_alt, size: 18),
              label: const Text('Kembalikan ke pengaturan awal'),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          const Text(
            'Catatan: preferensi ini masih tersimpan selama sesi aplikasi. '
            'Penyimpanan permanen bisa ditambahkan pada pengembangan berikutnya.',
            style: AppTextStyles.caption,
          ),
        ],
      ),
    );
  }

  Widget _buildPreview() {
    final thresholdColor = _thresholdColor;
    return SolidCard(
      color: AppTheme.solidTint(thresholdColor, 0.14),
      borderColor: AppTheme.solidBorder(thresholdColor),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('PRATINJAU BERANDA',
                    style: AppTextStyles.sectionLabel),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceHigh,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppTheme.border),
                ),
                child: const Text(
                  'contoh AQI $_previewAqi',
                  style: AppTextStyles.caption,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          SolidCard(
            radius: 14,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            color: AppTheme.surfaceHigh,
            borderColor: AppTheme.border,
            child: Row(
              children: [
                Icon(Icons.tune_rounded, size: 18, color: thresholdColor),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Beranda dipersonalisasi',
                        style: TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        'Ambang ${_threshold.round()} • $_visibleCards kartu tambahan aktif',
                        style: AppTextStyles.caption,
                      ),
                    ],
                  ),
                ),
                Text(
                  'Atur',
                  style: TextStyle(
                    color: thresholdColor,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          if (_previewShouldWarn) ...[
            const SizedBox(height: AppSpacing.sm),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: AppTheme.solidTint(AppTheme.warning, 0.18),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.warning),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      color: AppTheme.warning, size: 17),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'AQI $_previewAqi melewati ambangmu '
                      '(${_threshold.round()}). Saatnya kurangi aktivitas luar.',
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_showHealthAdvice)
                const _PreviewChip(
                  icon: Icons.health_and_safety_outlined,
                  label: 'Rekomendasi kesehatan',
                  color: AppTheme.accent,
                ),
              if (_showForecast)
                const _PreviewChip(
                  icon: Icons.show_chart,
                  label: 'Prakiraan',
                  color: AppTheme.sky,
                ),
              if (_visibleCards == 0)
                const _PreviewChip(
                  icon: Icons.visibility_off_outlined,
                  label: 'Kartu tambahan disembunyikan',
                  color: AppTheme.textMuted,
                ),
              if (!_personalAlertEnabled)
                const _PreviewChip(
                  icon: Icons.notifications_off_outlined,
                  label: 'Peringatan ambang nonaktif',
                  color: AppTheme.textMuted,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PreferenceCheckbox extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _PreferenceCheckbox({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return CheckboxListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      controlAffinity: ListTileControlAffinity.trailing,
      activeColor: AppTheme.accent,
      checkColor: AppTheme.night,
      checkboxShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
      ),
      secondary: Icon(
        icon,
        color: value ? AppTheme.accent : AppTheme.textMuted,
      ),
      title: Text(title, style: AppTextStyles.sectionTitle),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(subtitle, style: AppTextStyles.hint),
      ),
      value: value,
      onChanged: (checked) => onChanged(checked ?? false),
    );
  }
}

class _PreferenceSwitch extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _PreferenceSwitch({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      controlAffinity: ListTileControlAffinity.trailing,
      activeThumbColor: AppTheme.night,
      activeTrackColor: AppTheme.accent,
      inactiveThumbColor: AppTheme.textMuted,
      inactiveTrackColor: AppTheme.surfaceHigh,
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (_) => AppTheme.border,
      ),
      secondary: Icon(
        icon,
        color: value ? AppTheme.accent : AppTheme.textMuted,
      ),
      title: Text(title, style: AppTextStyles.sectionTitle),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(subtitle, style: AppTextStyles.hint),
      ),
      value: value,
      onChanged: onChanged,
    );
  }
}

class _PreviewChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _PreviewChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.solidTint(color, 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppTheme.solidBorder(color)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
