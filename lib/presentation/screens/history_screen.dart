import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_theme.dart';
import '../../core/aqi_helper.dart';
import '../../domain/history_provider.dart';
import '../../domain/models/air_quality.dart' show FavoritePlace;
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
String _hh(int h) => '${h.toString().padLeft(2, '0')}.00';

/// Nama pendek tempat: "Bandung, Jawa Barat, Indonesia" -> "Bandung".
String _shortPlace(String name) => name.split(',').first.trim();

/// Riwayat kualitas udara 7 / 14 / 30 hari terakhir.
///
/// Melengkapi halaman Prakiraan (yang hanya melihat ke depan): pengguna bisa
/// memilih lokasi (beranda atau favorit) dan ukuran (AQI atau PM2.5), melihat
/// tren, hari terbaik dan terburuk, membandingkan dengan periode sebelumnya,
/// lalu mengetuk satu hari untuk melihat rincian per jamnya.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(historyPrefsProvider);
    final notifier = ref.read(historyPrefsProvider.notifier);
    final place = ref.watch(historyPlaceProvider);
    final history = ref.watch(aqiHistoryProvider);
    final favs = ref.watch(favoritesProvider);

    // Favorit yang dipilih mungkin sudah dihapus -> dianggap lokasi beranda.
    final selectedId =
        favs.any((f) => f.id == prefs.placeId) ? prefs.placeId : null;
    final placeName = place.maybeWhen(
        data: (p) => _shortPlace(p.name), orElse: () => 'memuat lokasi…');

    return Scaffold(
      backgroundColor: AppTheme.night,
      appBar: AppBar(title: const Text('Riwayat Udara')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: RefreshIndicator(
            onRefresh: () async {
              try {
                ref.invalidate(aqiHistoryProvider);
                await ref.read(aqiHistoryProvider.future);
              } catch (_) {
                // Kegagalan ditampilkan lewat kartu gagal di bawah.
              }
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                const ScreenTitle(
                  title: 'Riwayat Kualitas Udara',
                  purpose:
                      'Jawabannya: udara di kotamu belakangan membaik atau memburuk?',
                ),
                const SizedBox(height: AppSpacing.lg),
                const _Label('LOKASI'),
                _PlacePicker(
                  favs: favs,
                  selectedId: selectedId,
                  onSelect: notifier.setPlace,
                ),
                const SizedBox(height: AppSpacing.xs),
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text('Menampilkan data untuk $placeName.',
                      style: AppTextStyles.hint),
                ),
                const SizedBox(height: AppSpacing.lg),
                const _Label('UKURAN'),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<HistoryMetric>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                          value: HistoryMetric.aqi, label: Text('AQI')),
                      ButtonSegment(
                          value: HistoryMetric.pm25, label: Text('PM2.5')),
                    ],
                    selected: {prefs.metric},
                    onSelectionChanged: (s) => notifier.setMetric(s.first),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                const _Label('RENTANG WAKTU'),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: [
                      for (final r in historyRanges)
                        ButtonSegment<int>(value: r, label: Text('$r hari')),
                    ],
                    selected: {prefs.days},
                    onSelectionChanged: (s) => notifier.setDays(s.first),
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                history.when(
                  loading: () => const _LoadingCard(),
                  error: (_, __) => _ErrorCard(
                    onRetry: () => ref.invalidate(aqiHistoryProvider),
                  ),
                  data: (d) => _HistoryContent(
                    data: d,
                    metric: prefs.metric,
                    days: prefs.days,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: AppSpacing.sm),
      child: Text(text, style: AppTextStyles.sectionLabel),
    );
  }
}

// ---------------------------------------------------------------------------
// Pemilih lokasi
// ---------------------------------------------------------------------------

class _PlacePicker extends StatelessWidget {
  final List<FavoritePlace> favs;
  final String? selectedId;
  final Future<void> Function(String? id) onSelect;

  const _PlacePicker({
    required this.favs,
    required this.selectedId,
    required this.onSelect,
  });

  Widget _chip({
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ChoiceChip(
      showCheckmark: false,
      avatar: Icon(icon,
          size: 16, color: selected ? AppTheme.sky : AppTheme.textMuted),
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: AppTheme.sky.withValues(alpha: 0.22),
      backgroundColor: Colors.white.withValues(alpha: 0.06),
      side: BorderSide(
          color: selected
              ? AppTheme.sky.withValues(alpha: 0.6)
              : Colors.white.withValues(alpha: 0.12)),
      labelStyle: TextStyle(
          color: selected ? AppTheme.textPrimary : AppTheme.textSoft,
          fontWeight: FontWeight.w700,
          fontSize: 13),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _chip(
            icon: Icons.home_outlined,
            label: 'Beranda',
            selected: selectedId == null,
            onTap: () => onSelect(null),
          ),
          for (final f in favs) ...[
            const SizedBox(width: AppSpacing.sm),
            _chip(
              icon: Icons.favorite_border,
              label: _shortPlace(f.name),
              selected: selectedId == f.id,
              onTap: () => onSelect(f.id),
            ),
          ],
        ],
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
  final String text;
  const _EmptyCard(this.text);

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      child: Column(
        children: [
          const Icon(Icons.insights_outlined,
              size: 40, color: AppTheme.textFaint),
          const SizedBox(height: AppSpacing.md),
          const Text('Belum ada data riwayat',
              style: AppTextStyles.sectionTitle),
          const SizedBox(height: AppSpacing.xs),
          Text(text, textAlign: TextAlign.center, style: AppTextStyles.hint),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Isi: ringkasan, perbandingan, insight, grafik, rincian
// ---------------------------------------------------------------------------

class _HistoryContent extends StatelessWidget {
  final HistoryData data;
  final HistoryMetric metric;
  final int days;

  const _HistoryContent({
    required this.data,
    required this.metric,
    required this.days,
  });

  @override
  Widget build(BuildContext context) {
    final list = data.current;
    if (list.isEmpty) {
      return const _EmptyCard(
          'Open-Meteo belum punya data kualitas udara untuk lokasi ini.');
    }
    final s = AqiHistorySummary.from(list, metric: metric);
    if (s == null) {
      return _EmptyCard(
          'Data ${metric.label} belum tersedia untuk lokasi ini. Coba pilih AQI.');
    }
    final cmp = PeriodComparison.from(list, data.previous, metric);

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
                  metric: metric,
                  value: s.avg,
                  sub: AqiHelper.category(metric.level(s.avg)),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _StatCard(
                  label: 'Terbaik',
                  metric: metric,
                  value: s.bestValue,
                  sub: _shortDate(s.best.date),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _StatCard(
                  label: 'Terburuk',
                  metric: metric,
                  value: s.worstValue,
                  sub: _shortDate(s.worst.date),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _CompareCard(cmp: cmp, metric: metric, days: days),
        const SizedBox(height: AppSpacing.lg),
        _InsightCard(summary: s),
        const SizedBox(height: AppSpacing.lg),
        GlassCard(
          padding: const EdgeInsets.fromLTRB(16, 16, 12, 12),
          radius: 20,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                metric == HistoryMetric.aqi
                    ? 'AQI rata-rata per hari'
                    : 'PM2.5 rata-rata per hari (µg/m³)',
                style: AppTextStyles.sectionTitle,
              ),
              const SizedBox(height: 2),
              const Text(
                'Sentuh batang untuk ringkasan. Ketuk hari pada daftar di '
                'bawah untuk melihat rincian per jam.',
                style: AppTextStyles.hint,
              ),
              const SizedBox(height: AppSpacing.lg),
              SizedBox(
                height: 220,
                child: Semantics(
                  label: 'Grafik batang ${metric.label} rata-rata harian, '
                      '${list.length} hari terakhir. Terbaik '
                      '${metric.format(s.bestValue)} pada '
                      '${_longDate(s.best.date)}, terburuk '
                      '${metric.format(s.worstValue)} pada '
                      '${_longDate(s.worst.date)}. Rincian ada di daftar '
                      'di bawah grafik.',
                  child: ExcludeSemantics(
                    child: _HistoryBarChart(data: list, metric: metric),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              const _AqiLegend(),
              if (metric == HistoryMetric.pm25) ...[
                const SizedBox(height: AppSpacing.xs),
                const Text(
                  'Kategori PM2.5 adalah perkiraan dari batas konsentrasi.',
                  style: AppTextStyles.caption,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        const _Label('RINCIAN PER HARI'),
        _DayList(
          data: list,
          metric: metric,
          onTap: (d) => _showDayDetail(context, d, metric),
        ),
        const SizedBox(height: AppSpacing.md),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'Sumber: Open-Meteo Air Quality (US AQI). Angka harian adalah '
            'rata-rata data per jam; data hari ini baru sampai jam sekarang. '
            'Tarik layar ke bawah untuk menyegarkan.',
            style: AppTextStyles.caption,
          ),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final HistoryMetric metric;
  final double value;
  final String sub;

  const _StatCard({
    required this.label,
    required this.metric,
    required this.value,
    required this.sub,
  });

  @override
  Widget build(BuildContext context) {
    final color = AqiHelper.color(metric.level(value));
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
          Text(metric.format(value),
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

/// Perbandingan dengan periode sebelumnya dengan panjang yang sama.
class _CompareCard extends StatelessWidget {
  final PeriodComparison? cmp;
  final HistoryMetric metric;
  final int days;

  const _CompareCard({
    required this.cmp,
    required this.metric,
    required this.days,
  });

  @override
  Widget build(BuildContext context) {
    final c = cmp;
    final IconData icon;
    final Color color;
    final String title;
    final String text;

    if (c == null) {
      icon = Icons.compare_arrows;
      color = AppTheme.textFaint;
      title = 'Dibanding $days hari sebelumnya';
      text = 'Data periode sebelumnya belum cukup untuk dibandingkan.';
    } else {
      final cur = metric.format(c.current);
      final prev = metric.format(c.previous);
      final pct = c.percent.abs().round();
      if (c.isSimilar) {
        icon = Icons.trending_flat;
        color = AppTheme.warning;
        title = 'Hampir sama dengan periode sebelumnya';
        text = 'Rata-rata ${metric.label} $cur, dibanding $prev pada '
            '${c.previousDays} hari sebelumnya (selisih kurang dari 5%).';
      } else if (c.delta < 0) {
        icon = Icons.arrow_downward;
        color = AppTheme.accent;
        title = 'Lebih bersih dari periode sebelumnya';
        text = 'Rata-rata ${metric.label} $cur, turun $pct% dari $prev '
            'pada ${c.previousDays} hari sebelumnya.';
      } else {
        icon = Icons.arrow_upward;
        color = AppTheme.dangerSoft;
        title = 'Lebih kotor dari periode sebelumnya';
        text = 'Rata-rata ${metric.label} $cur, naik $pct% dari $prev '
            'pada ${c.previousDays} hari sebelumnya.';
      }
    }

    return GlassCard(
      radius: 20,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTextStyles.sectionTitle),
                const SizedBox(height: 2),
                Text(text, style: AppTextStyles.body),
              ],
            ),
          ),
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
          'Tren: cenderung memburuk',
          'Rata-rata paruh akhir periode lebih tinggi dari paruh awal. '
              'Pantau prakiraan dan siapkan masker bila perlu.',
          AppTheme.dangerSoft,
        ),
      AqiTrend.improving => (
          Icons.trending_down,
          'Tren: cenderung membaik',
          'Rata-rata paruh akhir periode lebih rendah dari paruh awal.',
          AppTheme.accent,
        ),
      AqiTrend.stable => (
          Icons.trending_flat,
          'Tren: cukup stabil',
          'Tidak ada perubahan berarti antara paruh awal dan akhir periode.',
          AppTheme.warning,
        ),
    };

    final limit = summary.metric == HistoryMetric.aqi
        ? 'AQI ≤ 100'
        : 'PM2.5 ≤ 35,4 µg/m³';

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
                  'berkategori Baik atau Sedang ($limit).',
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
// Grafik batang harian
// ---------------------------------------------------------------------------

class _HistoryBarChart extends StatelessWidget {
  final List<DailyAqi> data;
  final HistoryMetric metric;
  const _HistoryBarChart({required this.data, required this.metric});

  @override
  Widget build(BuildContext context) {
    final values = [for (final d in data) d.valueOf(metric) ?? 0.0];
    final maxVal = values.reduce(math.max);

    // Sumbu Y: kelipatan "step" di atas nilai tertinggi.
    final double step;
    if (metric == HistoryMetric.aqi) {
      step = 50;
    } else {
      step = maxVal <= 60 ? 20 : (maxVal <= 150 ? 50 : 100);
    }
    final maxY = math.max(
      metric == HistoryMetric.aqi ? 100.0 : 40.0,
      ((maxVal / step).floor() + 1) * step,
    );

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
                  toY: values[i],
                  color: AqiHelper.color(metric.level(values[i])),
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
              interval: step,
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
            for (final r in metric.refLines)
              if (maxY >= r)
                HorizontalLine(
                  y: r,
                  color: AqiHelper.color(metric.level(r))
                      .withValues(alpha: 0.28),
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
              final v = values[group.x];
              final color = AqiHelper.color(metric.level(v));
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
                    text: '${metric.label} ${metric.format(v)} • '
                        '${AqiHelper.category(metric.level(v))}\n',
                    style: TextStyle(color: color, fontWeight: FontWeight.w800),
                  ),
                  TextSpan(
                    text: 'AQI tertinggi ${d.max} • terendah ${d.min}',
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
  final HistoryMetric metric;
  final ValueChanged<DailyAqi> onTap;

  const _DayList({
    required this.data,
    required this.metric,
    required this.onTap,
  });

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
            _DayRow(
                day: rows[i], metric: metric, onTap: () => onTap(rows[i])),
          ],
        ],
      ),
    );
  }
}

class _DayRow extends StatelessWidget {
  final DailyAqi day;
  final HistoryMetric metric;
  final VoidCallback onTap;

  const _DayRow({
    required this.day,
    required this.metric,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final v = day.valueOf(metric);
    final level = v == null ? day.avg : metric.level(v);
    final color = AqiHelper.color(level);
    final pm = day.avgPm25;
    final extra = metric == HistoryMetric.aqi
        ? (pm == null ? '' : ' • PM2.5 ${pm.round()} µg/m³')
        : ' • AQI ${day.avg}';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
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
              child: Text(v == null ? '–' : metric.format(v),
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
                    '${AqiHelper.category(level)} • puncak AQI ${day.max}$extra',
                    style: AppTextStyles.hint,
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: AppTheme.textFaint),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Detail satu hari (per jam)
// ---------------------------------------------------------------------------

void _showDayDetail(BuildContext context, DailyAqi day, HistoryMetric metric) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.nightSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _DayDetailSheet(day: day, metric: metric),
  );
}

class _DayDetailSheet extends StatelessWidget {
  final DailyAqi day;
  final HistoryMetric metric;
  const _DayDetailSheet({required this.day, required this.metric});

  @override
  Widget build(BuildContext context) {
    final hourly = day.hourly(metric);
    final present = [
      for (var h = 0; h < hourly.length; h++)
        if (hourly[h] != null) h,
    ];

    Widget body;
    if (present.isEmpty) {
      body = const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
        child: Text('Tidak ada data per jam untuk hari ini.',
            style: AppTextStyles.hint),
      );
    } else {
      var bestH = present.first;
      var worstH = present.first;
      var sum = 0.0;
      for (final h in present) {
        final v = hourly[h]!;
        if (v < hourly[bestH]!) bestH = h;
        if (v > hourly[worstH]!) worstH = h;
        sum += v;
      }
      final avg = sum / present.length;
      final bestV = hourly[bestH]!;
      final worstV = hourly[worstH]!;

      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _StatCard(
                    label: 'Rata-rata',
                    metric: metric,
                    value: avg,
                    sub: AqiHelper.category(metric.level(avg)),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _StatCard(
                    label: 'Terendah',
                    metric: metric,
                    value: bestV,
                    sub: 'jam ${_hh(bestH)}',
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _StatCard(
                    label: 'Tertinggi',
                    metric: metric,
                    value: worstV,
                    sub: 'jam ${_hh(worstH)}',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            '${metric.label} per jam',
            style: AppTextStyles.sectionTitle,
          ),
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            height: 160,
            child: _HourlyChart(values: hourly, metric: metric),
          ),
          const SizedBox(height: AppSpacing.lg),
          GlassCard(
            radius: 16,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Paling bersih sekitar jam ${_hh(bestH)} '
                  '(${metric.label} ${metric.format(bestV)}).',
                  style: AppTextStyles.body,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Paling kotor sekitar jam ${_hh(worstH)} '
                  '(${metric.label} ${metric.format(worstV)}).',
                  style: AppTextStyles.body,
                ),
              ],
            ),
          ),
        ],
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_longDate(day.date), style: AppTextStyles.h1),
          const SizedBox(height: 2),
          Text(
            day.partial
                ? 'Hari ini • data baru sampai jam sekarang '
                    '(${day.hours} jam)'
                : 'Rincian per jam, 24 jam',
            style: AppTextStyles.hint,
          ),
          const SizedBox(height: AppSpacing.lg),
          body,
        ],
      ),
    );
  }
}

/// Grafik batang 24 jam untuk satu hari.
class _HourlyChart extends StatelessWidget {
  final List<double?> values; // indeks = jam
  final HistoryMetric metric;
  const _HourlyChart({required this.values, required this.metric});

  @override
  Widget build(BuildContext context) {
    final vals = [for (final v in values) v ?? 0.0];
    final maxV = vals.isEmpty ? 1.0 : vals.reduce(math.max);

    return BarChart(
      BarChartData(
        minY: 0,
        maxY: maxV <= 0 ? 1 : maxV * 1.15,
        alignment: BarChartAlignment.spaceBetween,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        barGroups: [
          for (var h = 0; h < vals.length; h++)
            BarChartGroupData(
              x: h,
              barRods: [
                BarChartRodData(
                  toY: vals[h],
                  color: values[h] == null
                      ? Colors.transparent
                      : AqiHelper.color(metric.level(vals[h])),
                  width: 7,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(3)),
                ),
              ],
            ),
        ],
        titlesData: FlTitlesData(
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              interval: 1,
              getTitlesWidget: (v, meta) {
                final h = v.toInt();
                if (h < 0 || h >= vals.length || h % 6 != 0) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    h.toString().padLeft(2, '0'),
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
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => const Color(0xF20B1220),
            tooltipRoundedRadius: 10,
            tooltipPadding: const EdgeInsets.all(AppSpacing.sm),
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              final v = values[group.x];
              if (v == null) return null;
              return BarTooltipItem(
                'Jam ${_hh(group.x)}\n',
                const TextStyle(
                  color: Color(0xFFF8FAFC),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
                children: [
                  TextSpan(
                    text: '${metric.label} ${metric.format(v)}',
                    style: TextStyle(
                      color: AqiHelper.color(metric.level(v)),
                      fontWeight: FontWeight.w800,
                    ),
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