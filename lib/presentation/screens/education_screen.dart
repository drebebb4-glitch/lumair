import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/api/articles_api.dart';
import '../widgets/glass.dart';
import '../../core/app_theme.dart';

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

class ArticlesNotifier extends StateNotifier<AsyncValue<ArticlesResult>> {
  final ArticlesApi _api;
  ArticlesNotifier(this._api) : super(const AsyncValue.loading()) {
    load();
  }

  /// Ambil artikel terbaru dari repo (fallback cache/bawaan saat gagal).
  Future<void> load() async {
    try {
      final r = await _api.load();
      state = AsyncValue.data(r);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }
}

final articlesProvider =
    StateNotifierProvider<ArticlesNotifier, AsyncValue<ArticlesResult>>(
        (ref) => ArticlesNotifier(ArticlesApi()));

// ---------------------------------------------------------------------------
// Screen
// ---------------------------------------------------------------------------

/// Halaman edukasi dengan panel pengetahuan singkat dan artikel.
/// Artikel hidup dari JSON repo — auto-refresh tiap 5 menit, bisa tarik-kebawah.
class EducationScreen extends ConsumerStatefulWidget {
  const EducationScreen({super.key});

  @override
  ConsumerState<EducationScreen> createState() => _EducationScreenState();
}

class _EducationScreenState extends ConsumerState<EducationScreen> {
  Timer? _poll;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Poling konten tiap 5 menit selama tab edukasi terbuka.
    _poll = Timer.periodic(const Duration(minutes: 5),
        (_) => ref.read(articlesProvider.notifier).load());
    // Label "terakhir diperbarui" di-refresh tiap menit.
    _tick = Timer.periodic(
        const Duration(minutes: 1), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  String _rel(DateTime? t) {
    if (t == null) return '—';
    final d = DateTime.now().toUtc().difference(t);
    if (d.inMinutes < 2) return 'baru saja';
    if (d.inMinutes < 60) return '${d.inMinutes} menit lalu';
    if (d.inHours < 24) return '${d.inHours} jam lalu';
    return '${d.inDays} hari lalu';
  }

  String _stamp(DateTime? t) {
    if (t == null) return '';
    final local = t.toLocal();
    final h = local.hour.toString().padLeft(2, '0');
    final m = local.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final articles = ref.watch(articlesProvider);
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: const ScreenTitle(
          title: 'Edukasi Udara',
          purpose: 'Kenapa udara kotor bahaya & cara melindungi diri',
        ),
      ),
      body: RefreshIndicator(
        color: Colors.white,
        backgroundColor: AppTheme.nightSurface,
        onRefresh: () => ref.read(articlesProvider.notifier).load(),
        child: LayoutBuilder(
          builder: (context, c) {
            const learning = _DidYouKnowPanel();
            final status = _ArticlesStatus(
              result: articles.maybeWhen(data: (a) => a, orElse: () => null),
              loading: articles.isLoading,
              rel: _rel,
              stamp: _stamp,
            );
            final feed = articles.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(40),
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
              error: (e, _) => Padding(
                padding: const EdgeInsets.all(30),
                child: Column(
                  children: [
                    const Icon(Icons.wifi_off_outlined,
                        color: AppTheme.textMuted, size: 36),
                    const SizedBox(height: 10),
                    const Text('Gagal ambil artikel',
                        style: TextStyle(
                            color: AppTheme.textPrimary,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text('Tarik kebawah buat coba lagi',
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.5),
                            fontSize: 12)),
                  ],
                ),
              ),
              data: (result) => _VariedFeed(result: result),
            );

            // Lanskap: dua panel — kiri kondisi udara, kanan konten.
            if (c.maxWidth > 640) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 5,
                    child: SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          learning,
                        ],
                      ),
                    ),
                  ),
                  const VerticalDivider(width: 1, color: Color(0x14FFFFFF)),
                  Expanded(
                    flex: 7,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(16),
                      children: const [_ArtikelBerita()],
                    ),
                  ),
                ],
              );
            }

            // Potret: satu kolom penuh.
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                learning,
                const SizedBox(height: 8),
                const _ArtikelBerita(),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Bar status kecil: "Terakhir diperbarui x • auto tiap 5 menit".
class _ArticlesStatus extends StatelessWidget {
  final ArticlesResult? result;
  final bool loading;
  final String Function(DateTime?) rel;
  final String Function(DateTime?) stamp;
  const _ArticlesStatus({
    required this.result,
    this.loading = false,
    required this.rel,
    required this.stamp,
  });

  @override
  Widget build(BuildContext context) {
    final r = result;
    final leading = loading
        ? const SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 1.6))
        : Icon(
            r?.fromRemote == true
                ? Icons.cloud_done_outlined
                : Icons.offline_bolt_outlined,
            size: 13,
            color: r?.fromRemote == true
                ? AppTheme.accent
                : AppTheme.textMuted,
          );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Terakhir diperbarui: ${rel(r?.lastModified)}'
              '${stamp(r?.lastModified).isNotEmpty ? " (${stamp(r?.lastModified)})" : ""}'
              ' • unggah ulang otomatis tiap 5 menit',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.55),
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Feed bervariasi — bukan kotak seragam
// ---------------------------------------------------------------------------

/// Header User-Agent untuk memuat foto Wikimedia.
const _imgHeaders = {
  'User-Agent': 'LumairApp/1.0 (educational; contact dev@lumair.id)',
};

/// Palet aksen kicker — berputar per urutan artikel agar feed tidak monoton.
const _accentCycle = [
  AppTheme.emerald, // emerald
  AppTheme.sky, // sky
  AppTheme.warning, // amber
  Color(0xFFFB7185), // rose
  Color(0xFFA78BFA), // violet
];

Color _accentFor(int i) => _accentCycle[i % _accentCycle.length];

void _openArticle(BuildContext context, Article a) => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _ArticleDetail(article: a)),
    );

Widget _netImage(String url, {BoxFit fit = BoxFit.cover}) => Image.network(
      url,
      fit: fit,
      headers: _imgHeaders,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : _imgPlaceholder(),
      errorBuilder: (_, __, ___) => _imgPlaceholder(),
    );

Widget _imgPlaceholder() => Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF12203A), AppTheme.nightSurface],
        ),
      ),
      alignment: Alignment.center,
      child:
          const Icon(Icons.image_outlined, color: Color(0xFF334155), size: 36),
    );

/// Feed artikel dengan blok berbeda-beda per posisi:
/// [0] hero utama → [1,2] mini → [3] editorial → [4,5] tile kembar
/// → [6] editorial → [7] mini → [8] wide → sisanya mini.
/// List lebih pendek pun aman — tiap cabang memeriksa panjangnya.
class _VariedFeed extends StatelessWidget {
  final ArticlesResult result;
  const _VariedFeed({required this.result});

  @override
  Widget build(BuildContext context) {
    final arts = result.articles;
    final items = <Widget>[];
    var i = 0;
    while (i < arts.length) {
      if (i == 0) {
        // ── HERO: artikel utama, foto full-bleed ──
        items.add(_HeroCard(article: arts[0], accent: _accentFor(0)));
        items.add(const SizedBox(height: 16));
        i++;
      } else if (i == 3 || i == 6) {
        // ── EDITORIAL: kartu teks tanpa foto, gaya kutipan ──
        items.add(_EditorialCard(article: arts[i], accent: _accentFor(i)));
        items.add(const SizedBox(height: 14));
        i++;
      } else if (i == 4 && arts.length >= 6) {
        // ── TILE KEMBAR: dua kartu bersebelahan ──
        items.add(Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _TileCard(article: arts[4], accent: _accentFor(4))),
            const SizedBox(width: 10),
            Expanded(child: _TileCard(article: arts[5], accent: _accentFor(5))),
          ],
        ));
        items.add(const SizedBox(height: 14));
        i += 2;
      } else if (i == 8 && arts.length >= 9) {
        // ── WIDE: kartu lebar dengan foto besar di kiri ──
        items.add(_WideCard(article: arts[8], accent: _accentFor(8)));
        items.add(const SizedBox(height: 14));
        i++;
      } else {
        // ── MINI: kartu horizontal kompak ──
        items.add(_MiniCard(article: arts[i], accent: _accentFor(i)));
        items.add(const SizedBox(height: 12));
        i++;
      }
    }
    items.add(const SizedBox(height: 6));
    items.add(const Text(
      'Artikel dimuat dari repositori LUMAIR. '
      'Foto dokumentasi Wikimedia Commons, sesuai lisensinya masing-masing.',
      textAlign: TextAlign.center,
      style: TextStyle(color: Color(0x59FFFFFF), fontSize: 12),
    ));
    return Column(children: items);
  }
}

/// Kartu utama: foto memenuhi kartu, judul di atas gradasi gelap.
class _HeroCard extends StatelessWidget {
  final Article article;
  final Color accent;
  const _HeroCard({required this.article, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: InkWell(
        onTap: () => _openArticle(context, article),
        child: SizedBox(
          height: 236,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _netImage(article.image),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black54,
                      Color(0xE6000000),
                    ],
                    stops: [0.3, 0.62, 1.0],
                  ),
                ),
              ),
              Positioned(
                top: 12,
                left: 12,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text('SOROTAN',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.4)),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 14,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(article.kicker,
                        style: TextStyle(
                            color: accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.6)),
                    const SizedBox(height: 5),
                    Text(article.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            height: 1.25)),
                    const SizedBox(height: 4),
                    Text(article.teaser,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.72),
                            fontSize: 12,
                            height: 1.4)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kartu mini horizontal: thumbnail di kiri, teks di kanan.
class _MiniCard extends StatelessWidget {
  final Article article;
  final Color accent;
  const _MiniCard({required this.article, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: InkWell(
        onTap: () => _openArticle(context, article),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 94,
                  height: 80,
                  child: _netImage(article.image),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(article.kicker,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.4)),
                    const SizedBox(height: 3),
                    Text(article.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            height: 1.25)),
                    const SizedBox(height: 3),
                    Text(article.teaser,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.45),
                            fontSize: 12)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right,
                  size: 18, color: AppTheme.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kartu editorial: tanpa foto, gaya kutipan dengan aksen di kiri.
/// "BACA SELENGKAPNYA" sungguhan: ketuk kartu → isi artikel expand
/// inline dibawah teaser (animasi halus), ketuk lagi → tutup. Dari
/// keadaan terbuka ada pintasan ke halaman detail penuh.
class _EditorialCard extends StatefulWidget {
  final Article article;
  final Color accent;
  const _EditorialCard({required this.article, required this.accent});

  @override
  State<_EditorialCard> createState() => _EditorialCardState();
}

class _EditorialCardState extends State<_EditorialCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final article = widget.article;
    final accent = widget.accent;
    return Container(
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: accent.withValues(alpha: _expanded ? 0.6 : 0.35),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.format_quote_rounded, color: accent, size: 20),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(article.kicker,
                          style: TextStyle(
                              color: accent,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.6)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(article.title,
                    style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        height: 1.3)),
                const SizedBox(height: 6),
                Text(article.teaser,
                    style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.55),
                        fontSize: 12.5,
                        height: 1.5)),
                // ── ISI_ARTIKEL: dibuka-tutup inline dengan animasi ──
                AnimatedSize(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOut,
                  alignment: Alignment.topCenter,
                  child: _expanded
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 8),
                            for (final p in article.body) ...[
                              Text(p,
                                  style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.72),
                                      fontSize: 13,
                                      height: 1.6)),
                              const SizedBox(height: 6),
                            ],
                            const SizedBox(height: 4),
                            // Pintasan halaman penuh (foto + layout lengkap).
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _openArticle(context, article),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.open_in_new,
                                      size: 13, color: accent),
                                  const SizedBox(width: 4),
                                  Text('Buka halaman penuh',
                                      style: TextStyle(
                                          color: accent,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700)),
                                ],
                              ),
                            ),
                          ],
                        )
                      : const SizedBox(width: double.infinity),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(_expanded ? 'TUTUP' : 'BACA SELENGKAPNYA',
                        style: TextStyle(
                            color: accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2)),
                    const SizedBox(width: 4),
                    AnimatedRotation(
                      duration: const Duration(milliseconds: 260),
                      turns: _expanded ? -0.5 : 0,
                      child: Icon(Icons.expand_more, color: accent, size: 16),
                    ),
                    const Spacer(),
                    Text('${article.body.length} paragraf',
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.35),
                            fontSize: 12)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tile kecil untuk pasangan kolom ganda: foto atas, teks bawah.
class _TileCard extends StatelessWidget {
  final Article article;
  final Color accent;
  const _TileCard({required this.article, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: InkWell(
        onTap: () => _openArticle(context, article),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 4 / 3,
              child: _netImage(article.image),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(article.kicker,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: accent,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.3)),
                  const SizedBox(height: 4),
                  Text(article.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          height: 1.3)),
                  const SizedBox(height: 5),
                  Text(article.teaser,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.45),
                          fontSize: 12,
                          height: 1.4)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kartu lebar: foto besar di kiri (40%), teks di kanan.
class _WideCard extends StatelessWidget {
  final Article article;
  final Color accent;
  const _WideCard({required this.article, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: InkWell(
        onTap: () => _openArticle(context, article),
        child: SizedBox(
          height: 132,
          child: Row(
            children: [
              SizedBox(width: 140, child: _netImage(article.image)),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(article.kicker,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: accent,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.4)),
                      const SizedBox(height: 4),
                      Text(article.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              height: 1.25)),
                      const Spacer(),
                      Row(
                        children: [
                          Text('Baca selengkapnya',
                              style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.6),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(width: 2),
                          Icon(Icons.chevron_right, size: 16, color: accent),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ArticleDetail extends StatelessWidget {
  final Article article;
  const _ArticleDetail({required this.article});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(article.kicker)),
      // Layout responsif: landscape → foto & teks bersebelahan
      // (orientation sesuai harapan kontributor UI), portrait → susunan
      // kolom klasik seperti sebelumnya.
      body: OrientationBuilder(
        builder: (context, orientation) {
          if (orientation == Orientation.landscape) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 4,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 12, 28),
                    children: [
                      _detailImage(),
                      _detailCredit(),
                    ],
                  ),
                ),
                Expanded(
                  flex: 6,
                  child: _detailContent(),
                ),
              ],
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            children: [
              _detailImage(),
              _detailCredit(),
              ..._contentParts(),
            ],
          );
        },
      ),
    );
  }

  Widget _detailImage() => ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Image.network(
            article.image,
            fit: BoxFit.cover,
            headers: _imgHeaders,
            loadingBuilder: (context, child, progress) => progress == null
                ? child
                : const Center(
                    child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2))),
            errorBuilder: (_, __, ___) =>
                Container(color: AppTheme.nightSurface),
          ),
        ),
      );

  Widget _detailCredit() {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(article.credit,
          style: TextStyle(
              color: Colors.white.withValues(alpha: 0.4), fontSize: 12)),
    );
  }

  List<Widget> _contentParts() {
    return [
      const SizedBox(height: 14),
      Text(article.title,
          style: const TextStyle(
              fontSize: 22, fontWeight: FontWeight.w800, height: 1.3)),
      const SizedBox(height: 6),
      Text(article.teaser,
          style: const TextStyle(
              color: AppTheme.textMuted,
              fontSize: 14,
              height: 1.55,
              fontWeight: FontWeight.w500)),
      const Divider(color: Color(0xFF1E293B), height: 32),
      for (final p in article.body) ...[
        Text(p,
            style: const TextStyle(
                fontSize: 15, height: 1.75, color: AppTheme.textSoft)),
        const SizedBox(height: 14),
      ],
      const SizedBox(height: 10),
      const GlassChip(
        icon: Icons.school_outlined,
        label: 'Edukasi LUMAIR',
        color: AppTheme.textMuted,
      ),
    ];
  }

  Widget _detailContent() => ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: _contentParts(),
      );
}

/// Kartu edukasi singkat sebagai pengganti panel kondisi udara saat ini.
class _DidYouKnowPanel extends StatelessWidget {
  const _DidYouKnowPanel();

  @override
  Widget build(BuildContext context) {
    const accent = AppTheme.accent;

    return GlassCard(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0x2634D399),
          Color(0x0DFFFFFF),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'TAHUKAH KAMU?',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.58),
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          const Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(
                Icons.air_outlined,
                color: accent,
                size: 34,
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PM2.5',
                      style: TextStyle(
                        color: AppTheme.accent,
                        fontSize: 27,
                        fontWeight: FontWeight.w800,
                        height: 1.0,
                      ),
                    ),
                    SizedBox(height: 5),
                    Text(
                      'Partikel halus yang sangat kecil dan dapat masuk jauh ke dalam paru-paru.',
                      style: TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.055),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.08),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.lightbulb_outline,
                  color: accent,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Tips: Periksa kualitas udara sebelum beraktivitas di luar ruangan.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.68),
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Baris "Cari informasi, tips, dan panduan lainnya" — buka pencarian artikel.
class _SearchRow extends StatelessWidget {
  final AsyncValue<ArticlesResult> articles;
  const _SearchRow({required this.articles});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.05),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: () => _openSearch(context),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
          ),
          child: const Row(
            children: [
              Icon(Icons.explore_outlined, color: AppTheme.accent, size: 20),
              SizedBox(width: 10),
              Expanded(
                child: Text('Cari informasi, tips, dan panduan lainnya',
                    style: TextStyle(color: AppTheme.textSoft, fontSize: 13)),
              ),
              Icon(Icons.chevron_right, size: 18, color: AppTheme.textFaint),
            ],
          ),
        ),
      ),
    );
  }

  void _openSearch(BuildContext context) {
    final arts = articles.maybeWhen(
        data: (a) => a.articles, orElse: () => const <Article>[]);
    showDialog(
      context: context,
      builder: (_) => _ArticleSearchDialog(articles: arts),
    );
  }
}

/// Dialog pencarian judul artikel — hasil ketuk → halaman detail.
class _ArticleSearchDialog extends StatefulWidget {
  final List<Article> articles;
  const _ArticleSearchDialog({required this.articles});

  @override
  State<_ArticleSearchDialog> createState() => _ArticleSearchDialogState();
}

class _ArticleSearchDialogState extends State<_ArticleSearchDialog> {
  String _q = '';

  List<Article> get _hits {
    final q = _q.toLowerCase().trim();
    if (q.isEmpty) return widget.articles;
    return widget.articles
        .where((a) =>
            a.title.toLowerCase().contains(q) ||
            a.kicker.toLowerCase().contains(q) ||
            a.teaser.toLowerCase().contains(q))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppTheme.nightSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Cari di Edukasi',
                  style: TextStyle(
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 16)),
              const SizedBox(height: 12),
              TextField(
                autofocus: true,
                onChanged: (v) => setState(() => _q = v),
                decoration: const InputDecoration(
                  hintText: 'mis. PM2.5, masker, AQI…',
                  prefixIcon: Icon(Icons.search, size: 20),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: _hits.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('Tidak ada artikel yang cocok',
                            style: TextStyle(color: AppTheme.textFaint)),
                      )
                    : ListView(
                        shrinkWrap: true,
                        children: [
                          for (final a in _hits)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              leading: const Icon(Icons.article_outlined,
                                  size: 18, color: AppTheme.accent),
                              title: Text(a.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: AppTheme.textPrimary,
                                      fontSize: 13.5)),
                              subtitle: Text(a.kicker,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.45),
                                      fontSize: 12)),
                              onTap: () {
                                Navigator.of(context).pop();
                                _openArticle(context, a);
                              },
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// BARU: satu artikel berita sesuai ketentuan dosen
// ---------------------------------------------------------------------------

const _judul = 'WHO Perketat Batas Aman PM2.5 untuk Lindungi Kesehatan';
const _penulis = '[Nama Anda]'; // GANTI dengan nama penulis
const _tanggal = '5 Desember 2026';

const _fotoUrl =
    'https://commons.wikimedia.org/wiki/Special:FilePath/Jakarta_Skyline_West.JPG?width=800';
const _caption =
    'Jakarta Barat dilihat dari Monas pada hari berkabut asap (foto arsip). '
    'Foto: jpatokal / Wikimedia Commons, CC BY-SA 3.0.';

const _lead =
    'Organisasi Kesehatan Dunia (WHO) pada 22 September 2021 menerbitkan '
    'pedoman kualitas udara global yang baru dari Jenewa dan Kopenhagen. '
    'Batas anjuran polutan, termasuk partikel halus PM2.5, diperketat karena '
    'bukti menunjukkan polusi udara merusak kesehatan.';

const _isiAwal = [
  'Pembaruan ini merupakan pembaruan global pertama sejak 2005. WHO '
      'menyesuaikan hampir semua batas anjuran menjadi lebih rendah setelah '
      'meninjau bukti ilmiah yang terus bertambah.',
  'PM2.5 adalah partikel berdiameter 2,5 mikrometer atau lebih kecil. '
      'Partikel ini dapat menembus jauh ke paru-paru, bahkan masuk ke aliran '
      'darah, sehingga berdampak pada jantung, pernapasan, dan organ lain. '
      'Sumber utamanya adalah pembakaran bahan bakar di sektor transportasi, '
      'energi, rumah tangga, dan industri, serta kegiatan pertanian.',
  'Cara penyusunannya: kelompok penyusun pedoman memakai metode yang ketat '
      'dan enam tinjauan sistematis yang mempertimbangkan lebih dari 500 '
      'makalah ilmiah.',
];

const _kutipan =
    '"Polusi udara adalah ancaman bagi kesehatan di semua negara."';
const _narasumber = 'Dr. Tedros Adhanom Ghebreyesus, Direktur Jenderal WHO '
    '(diterjemahkan dari bahasa Inggris)';

const _isiLanjut = [
  'Tedros menambahkan bahwa dampak terberat dirasakan masyarakat di negara '
      'berpenghasilan rendah dan menengah. Ia mengajak semua negara memakai '
      'pedoman tersebut untuk mengurangi penderitaan dan menyelamatkan nyawa.',
];

const _data = [
  'Batas tahunan PM2.5 turun dari 10 menjadi 5 µg/m³.',
  'Batas 24 jam PM2.5 turun dari 25 menjadi 15 µg/m³.',
  'Paparan polusi udara diperkirakan menyebabkan 7 juta kematian dini per tahun.',
  'Pada 2019, lebih dari 90% penduduk dunia tinggal di wilayah yang melampaui '
      'batas tahunan PM2.5 versi 2005.',
  'Hampir 80% kematian terkait PM2.5 dapat dihindari jika tingkat polusi '
      'diturunkan sesuai pedoman baru.',
];

const _penutup =
    'Pedoman WHO tidak mengikat secara hukum, tetapi menjadi acuan bagi '
    'pembuat kebijakan. Masyarakat dapat ikut melindungi diri dengan memeriksa '
    'kualitas udara sebelum beraktivitas di luar ruangan.';

const _sumber = [
  'WHO, "New WHO Global Air Quality Guidelines aim to save millions of lives '
      'from air pollution", 22 September 2021. '
      'https://who.int/news/item/22-09-2021-new-who-global-air-quality-guidelines-aim-to-save-millions-of-lives-from-air-pollution',
  'IQAir, "New WHO air quality guidelines will save lives" (angka batas PM2.5). '
      'https://www.iqair.com/qa/newsroom/2021-who-air-quality-guidelines',
];

class _ArtikelBerita extends StatelessWidget {
  const _ArtikelBerita();

  static const _bodyStyle =
      TextStyle(fontSize: 15, height: 1.7, color: AppTheme.textSoft);

  Widget _paragraf(String teks) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Text(teks, style: _bodyStyle),
      );

  Widget _subjudul(String teks) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 10),
        child: Text(teks,
            style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800)),
      );

  Widget _sorotan() => ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: SizedBox(
          height: 236,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.network(
                _fotoUrl,
                fit: BoxFit.cover,
                headers: _imgHeaders,
                errorBuilder: (_, __, ___) =>
                    Container(color: AppTheme.nightSurface),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black54,
                      Color(0xE6000000),
                    ],
                    stops: [0.3, 0.62, 1.0],
                  ),
                ),
              ),
              Positioned(
                top: 12,
                left: 12,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppTheme.emerald,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text('SOROTAN',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.4)),
                ),
              ),
              const Positioned(
                left: 16,
                right: 16,
                bottom: 14,
                child: Text(_judul,
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        height: 1.25,
                        fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
      );

  List<Widget> _artikel() => [
        _sorotan(),
                  const SizedBox(height: 8),
                  const Text(_caption,
                      style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 12,
                          fontStyle: FontStyle.italic)),
                  const SizedBox(height: 18),
                  // Penulis dan tanggal publikasi
                  const Text('Oleh $_penulis  •  $_tanggal',
                      style:
                          TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
                  const SizedBox(height: 16),
                  // Lead (teras berita)
                  const Text(_lead,
                      style: TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 16,
                          height: 1.65,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 16),
                  // Isi berita
                  for (final p in _isiAwal) _paragraf(p),
                  // Kutipan narasumber
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                    decoration: const BoxDecoration(
                      border: Border(
                          left: BorderSide(color: AppTheme.accent, width: 3)),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_kutipan,
                            style: TextStyle(
                                color: AppTheme.textPrimary,
                                fontSize: 17,
                                height: 1.5,
                                fontStyle: FontStyle.italic)),
                        SizedBox(height: 6),
                        Text(_narasumber,
                            style: TextStyle(
                                color: AppTheme.textMuted, fontSize: 12)),
                      ],
                    ),
                  ),
                  for (final p in _isiLanjut) _paragraf(p),
                  // Data dan fakta pendukung
                  _subjudul('Data dan Fakta'),
                  for (final d in _data) _paragraf('•  $d'),
                  // Penutup berita
                  _subjudul('Penutup'),
                  _paragraf(_penutup),
                  const Divider(height: 32),
                  // Sumber informasi
                  _subjudul('Sumber Informasi'),
                  for (final s in _sumber)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SelectableText(s,
                          style: const TextStyle(
                              color: AppTheme.textMuted, fontSize: 12)),
                    ),
      ];

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _artikel(),
      );
}