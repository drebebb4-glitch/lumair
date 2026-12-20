import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_theme.dart';
import '../../core/aqi_helper.dart';
import '../../domain/history_provider.dart';
import '../../domain/models/aqi_history.dart';
import '../../domain/providers.dart';
import '../widgets/glass.dart';

const _hari = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
const _bulan = [
  'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', //
  'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
];

String _shortDate(DateTime d) => '${d.day}/${d.month}';
String _longDate(DateTime d) =>
    '${_hari[d.weekday - 1]}, ${d.day} ${_bulan[d.month - 1]}';

/// Riwayat kualitas udara 7 / 14 / 30 hari terakhir di lokasi beranda.
///
/// Melengkapi halaman Prakiraan (yang hanya melihat ke depan): di sini
/// pengguna bisa melihat tren ke belakang, hari terbaik dan terburuk, serta
/// apakah udara di kotanya sedang membaik atau memburuk.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = ref.watch(historyDaysProvider);
    final history = ref.watch(aqiHistoryProvider);
    final locName = ref
        .watch(locationProvider)
        .maybeWhen(data: (l) => l.name, orElse: () => 'memuat lokasi…');

    return Scaffold(
      backgroundColor: AppTheme.night,
      appBar: AppBar(title: const Text('Riwayat Udara')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              const ScreenTitle(
                title: 'Riwayat Kualitas Udara',
                purpose: 'Jawabannya: udara di kotamu belakangan membaik atau memburuk?',
              ),
              const SizedBox(height: AppSpacing.md),
              Align(
                alignment: Alignment.centerLeft,
                child: GlassChip(icon: Icons.place_outlined, label: locName),
              ),
              const SizedBox(height: AppSpacing.lg),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: [
                    for (final r in historyRanges)
                      ButtonSegment<int>(value: r, label: Text('$r hari')),
                  ],
                  selected: {days},
                  onSelectionChanged: (s) =>
                      ref.read(historyDaysProvider.notifier).state = s.first,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              history.when(
                loading: () => const _LoadingCard(),
                error: (_, __) => _ErrorCard(
                  onRetry: () => ref.invalidate(aqiHistoryProvider),
                ),
                data: (list) => list.isEmpty
                    ? const _EmptyCard()
                    : _HistoryContent(data: list),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Status: memuat / gagal / kosong
// ---------------------------------------------------------------------------

class _LoadingCard extends StatelessWidget {
  const _LoadingCard();

  @override
  Widget build(BuildContext context) {
    return const GlassCard(
      child: Column(
        children: [
          SizedBox(height: AppSpacing.md),
          CircularProgressIndicator(),
          SizedBox(height: AppSpacing.lg),
          Text('Mengambil riwayat dari Open-Meteo…',
              style: AppTextStyles.hint),
          SizedBox(height: AppSpacing.md),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  final VoidCallback onRetry;
  const _ErrorCard({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      child: Column(
        children: [
          const Icon(Icons.cloud_off_outlined,
              size: 40, color: AppTheme.textFaint),
          const SizedBox(height: AppSpacing.md),
          const Text('Riwayat belum bisa dimuat',
              style: AppTextStyles.sectionTitle),
          const SizedBox(height: AppSpacing.xs),
          const Text(
            'Periksa koneksi internet lalu coba lagi. Riwayat tidak '
            'memakai data contoh agar angkanya tidak menyesatkan.',
            textAlign: TextAlign.center,
            style: AppTextStyles.hint,
          ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Coba lagi'),
          ),
        ],
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard();

  @override
  Widget build(BuildContext context) {
    return const GlassCard(
      child: Column(
        children: [
          Icon(Icons.insights_outlined, size: 40, color: AppTheme.textFaint),
          SizedBox(height: AppSpacing.md),
          Text('Belum ada data riwayat', style: AppTextStyles.sectionTitle),
          SizedBox(height: AppSpacing.xs),
          Text(
            'Open-Meteo belum punya data kualitas udara untuk lokasi ini.',
            textAlign: TextAlign.center,
            style: AppTextStyles.hint,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Isi: ringkasan, insight, grafik, rincian
// ---------------------------------------------------------------------------

class _HistoryContent extends StatelessWidget {
  final List<DailyAqi> data;
  const _HistoryContent({required this.data});

  @override
  Widget build(BuildContext context) {
    final s = AqiHistorySummary.from(data)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _StatCard(
                  label: 'Rata-rata',
                  aqi: s.avg,
                  sub: AqiHelper.category(s.avg),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _StatCard(
                  label: 'Terbaik',
                  aqi: s.best.avg,
                  sub: _shortDate(s.best.date),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _StatCard(
                  label: 'Terburuk',
                  aqi: s.worst.avg,
                  sub: _shortDate(s.worst.date),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _InsightCard(summary: s),
        const SizedBox(height: AppSpacing.lg),
        GlassCard(
          padding: const EdgeInsets.fromLTRB(16, 16, 12, 12),
          radius: 20,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('AQI rata-rata per hari',
                  style: AppTextStyles.sectionTitle),
              const SizedBox(height: 2),
              const Text(
                'Sentuh batang untuk detail. Garis putus-putus = batas kategori.',
                style: AppTextStyles.hint,
              ),
              const SizedBox(height: AppSpacing.lg),
              SizedBox(
                height: 220,
                child: Semantics(
                  label: 'Grafik batang AQI rata-rata harian, ${data.length} '
                      'hari terakhir. Terbaik ${s.best.avg} pada '
                      '${_longDate(s.best.date)}, terburuk ${s.worst.avg} pada '
                      '${_longDate(s.worst.date)}. Rincian ada di daftar '
                      'di bawah grafik.',
                  child: ExcludeSemantics(child: _HistoryBarChart(data: data)),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              const _AqiLegend(),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        const Padding(
          padding: EdgeInsets.only(left: 4, bottom: AppSpacing.sm),
          child: Text('RINCIAN PER HARI', style: AppTextStyles.sectionLabel),
        ),
        _DayList(data: data),
        const SizedBox(height: AppSpacing.md),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'Sumber: Open-Meteo Air Quality (US AQI). Angka harian adalah '
            'rata-rata data per jam; data hari ini baru sampai jam sekarang.',
            style: AppTextStyles.caption,
          ),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final int aqi;
  final String sub;
  const _StatCard({required this.label, required this.aqi, required this.sub});

  @override
  Widget build(BuildContext context) {
    final color = AqiHelper.color(aqi);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTextStyles.caption),
          const SizedBox(height: 4),
          Text('$aqi',
              style: TextStyle(
                  color: color, fontSize: 26, fontWeight: FontWeight.w800)),
          Text(sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.hint),
        ],
      ),
    );
  }
}

class _InsightCard extends StatelessWidget {
  final AqiHistorySummary summary;
  const _InsightCard({required this.summary});

  @override
  Widget build(BuildContext context) {
    final (icon, title, text, color) = switch (summary.trend) {
      AqiTrend.worsening => (
          Icons.trending_up,
          'Udara cenderung memburuk',
          'Rata-rata paruh akhir periode lebih tinggi dari paruh awal. '
              'Pantau prakiraan dan siapkan masker bila perlu.',
          AppTheme.dangerSoft,
        ),
      AqiTrend.improving => (
          Icons.trending_down,
          'Udara cenderung membaik',
          'Rata-rata paruh akhir periode lebih rendah dari paruh awal.',
          AppTheme.accent,
        ),
      AqiTrend.stable => (
          Icons.trending_flat,
          'Udara cukup stabil',
          'Tidak ada perubahan berarti antara paruh awal dan akhir periode.',
          AppTheme.warning,
        ),
    };

    return GlassCard(
      radius: 20,
      padding: const EdgeInsets.all(16),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          color.withValues(alpha: 0.16),
          Colors.white.withValues(alpha: 0.04),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 26),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTextStyles.sectionTitle),
                const SizedBox(height: 2),
                Text(text, style: AppTextStyles.body),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  '${summary.calmDays} dari ${summary.totalDays} hari '
                  'berkategori Baik atau Sedang (AQI ≤ 100).',
                  style: AppTextStyles.hint,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Grafik batang
// ---------------------------------------------------------------------------

class _HistoryBarChart extends StatelessWidget {
  final List<DailyAqi> data;
  const _HistoryBarChart({required this.data});

  @override
  Widget build(BuildContext context) {
    final maxAvg = data.map((d) => d.avg).reduce(math.max);
    // Batas atas sumbu Y: kelipatan 50 di atas nilai tertinggi, minimal 100.
    final maxY = math.max(100, ((maxAvg ~/ 50) + 1) * 50).toDouble();

    final n = data.length;
    final labelEvery = n <= 7 ? 1 : (n <= 14 ? 2 : 5);
    final barWidth = n <= 7 ? 22.0 : (n <= 14 ? 14.0 : 7.0);

    return BarChart(
      BarChartData(
        minY: 0,
        maxY: maxY,
        alignment: BarChartAlignment.spaceAround,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        barGroups: [
          for (var i = 0; i < n; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: data[i].avg.toDouble(),
                  color: AqiHelper.color(data[i].avg),
                  width: barWidth,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(4)),
                ),
              ],
            ),
        ],
        titlesData: FlTitlesData(
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 34,
              interval: 50,
              getTitlesWidget: (v, meta) => Text(
                v.toInt().toString(),
                style: const TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              interval: 1,
              getTitlesWidget: (v, meta) {
                final i = v.toInt();
                if (i < 0 || i >= n || i % labelEvery != 0) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _shortDate(data[i].date),
                    style: const TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600),
                  ),
                );
              },
            ),
          ),
        ),
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            for (final threshold in [50, 100, 150])
              if (maxY >= threshold)
                HorizontalLine(
                  y: threshold.toDouble(),
                  color: AqiHelper.color(threshold).withValues(alpha: 0.28),
                  strokeWidth: 1,
                  dashArray: [5, 4],
                ),
          ],
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => const Color(0xF20B1220),
            tooltipRoundedRadius: 12,
            tooltipPadding: const EdgeInsets.all(AppSpacing.md),
            tooltipMargin: 8,
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              final d = data[group.x];
              final color = AqiHelper.color(d.avg);
              return BarTooltipItem(
                '${_longDate(d.date)}\n',
                const TextStyle(
                  color: Color(0xFFF8FAFC),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  height: 1.5,
                ),
                children: [
                  TextSpan(
                    text: 'Rata-rata ${d.avg} • ${AqiHelper.category(d.avg)}\n',
                    style: TextStyle(color: color, fontWeight: FontWeight.w800),
                  ),
                  TextSpan(
                    text: 'Tertinggi ${d.max} • Terendah ${d.min}',
                    style: const TextStyle(
                        color: AppTheme.textSoft,
                        fontWeight: FontWeight.w500),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Legenda warna kategori AQI — agar arti warna batang tidak perlu diingat.
class _AqiLegend extends StatelessWidget {
  const _AqiLegend();

  // Satu nilai wakil per kategori; warna dan nama diambil dari AqiHelper.
  static const _samples = [25, 75, 125, 175, 250, 350];

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.xs,
      children: [
        for (final v in _samples)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: AqiHelper.color(v),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Text(AqiHelper.category(v), style: AppTextStyles.caption),
            ],
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Daftar rincian
// ---------------------------------------------------------------------------

class _DayList extends StatelessWidget {
  final List<DailyAqi> data;
  const _DayList({required this.data});

  @override
  Widget build(BuildContext context) {
    // Terbaru di atas.
    final rows = data.reversed.toList();
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      radius: 20,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),
            _DayRow(day: rows[i]),
          ],
        ],
      ),
    );
  }
}

class _DayRow extends StatelessWidget {
  final DailyAqi day;
  const _DayRow({required this.day});

  @override
  Widget build(BuildContext context) {
    final color = AqiHelper.color(day.avg);
    final pm = day.avgPm25;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color.withValues(alpha: 0.5)),
            ),
            child: Text('${day.avg}',
                style: TextStyle(
                    color: color, fontWeight: FontWeight.w800, fontSize: 15)),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  day.partial
                      ? '${_longDate(day.date)} • hari ini'
                      : _longDate(day.date),
                  style: AppTextStyles.sectionTitle,
                ),
                const SizedBox(height: 2),
                Text(
                  '${AqiHelper.category(day.avg)} • puncak ${day.max}'
                  '${pm == null ? '' : ' • PM2.5 ${pm.round()} µg/m³'}',
                  style: AppTextStyles.hint,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}