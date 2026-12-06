import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/aqi_helper.dart';
import '../../domain/alert_engine.dart';
import '../widgets/glass.dart';
import 'alert_settings_screen.dart';

/// Halaman yang terbuka saat pengguna mengetuk notifikasi peringatan.
/// Seluruh isinya dibaca dari payload notifikasi, jadi tidak perlu jaringan.
class AlertDetailScreen extends StatelessWidget {
  final AqiAlert alert;
  const AlertDetailScreen({super.key, required this.alert});

  /// Membuka detail dari payload notifikasi. Payload rusak diabaikan.
  static void openFromPayload(GlobalKey<NavigatorState> key, String payload) {
    final alert = AqiAlert.fromPayload(payload);
    final nav = key.currentState;
    if (alert == null || nav == null) return;
    nav.push(MaterialPageRoute<void>(builder: (_) => AlertDetailScreen(alert: alert)));
  }

  List<String> get _steps {
    if (alert.severity >= 4) {
      return const [
        'Tetap di dalam ruangan dan tutup pintu serta jendela.',
        'Hindari olahraga dan aktivitas fisik di luar ruangan.',
        'Pakai masker N95/KN95 bila terpaksa keluar.',
        'Segera cari bantuan medis bila sesak napas atau dada terasa tidak nyaman.',
      ];
    }
    if (alert.severity == 3) {
      return const [
        'Pakai masker saat keluar rumah.',
        'Kurangi aktivitas berat di luar ruangan.',
        'Anak-anak, lansia, dan penderita asma sebaiknya di dalam ruangan.',
      ];
    }
    return const [
      'Pakai masker bila berada lama di luar.',
      'Kelompok sensitif (anak, lansia, penderita asma) batasi aktivitas di luar.',
      'Pantau perkembangan udara dalam beberapa jam ke depan.',
    ];
  }

  String _hhmm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}.${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final color = AqiHelper.color(alert.aqi);
    final isForecast = alert.kind == AlertKind.forecast;

    return Scaffold(
      backgroundColor: AppTheme.night,
      appBar: AppBar(title: const Text('Peringatan Udara')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color.withValues(alpha: 0.18),
                        border: Border.all(color: color, width: 2),
                      ),
                      child: Text('${alert.aqi}',
                          style: AppTextStyles.h1.copyWith(color: color)),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(alert.placeName, style: AppTextStyles.sectionTitle),
                          const SizedBox(height: 2),
                          Text(
                            isForecast
                                ? 'Prakiraan: ${alert.category}'
                                : 'Saat ini: ${alert.category}',
                            style: AppTextStyles.body.copyWith(color: color),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(alert.title, style: AppTextStyles.sectionTitle),
                const SizedBox(height: 6),
                Text(alert.body, style: AppTextStyles.body),
                if (isForecast && alert.firstTime != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'Mulai ${_hhmm(alert.firstTime!)}'
                    '${alert.peakTime != null ? ' • puncak ${_hhmm(alert.peakTime!)}' : ''}',
                    style: AppTextStyles.hint,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('YANG SEBAIKNYA DILAKUKAN', style: AppTextStyles.sectionLabel),
                const SizedBox(height: 10),
                for (final step in _steps)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 3),
                          child: Icon(Icons.check_circle_outline,
                              size: 16, color: AppTheme.emerald),
                        ),
                        const SizedBox(width: 10),
                        Expanded(child: Text(step, style: AppTextStyles.body)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AlertSettingsScreen()),
            ),
            icon: const Icon(Icons.tune),
            label: const Text('Atur peringatan'),
          ),
        ],
      ),
    );
  }
}