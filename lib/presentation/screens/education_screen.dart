import 'package:flutter/material.dart';
import '../../core/app_theme.dart';

// ---------------------------------------------------------------------------
// Data artikel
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

// ---------------------------------------------------------------------------
// Halaman: satu artikel penuh
// ---------------------------------------------------------------------------

class EducationScreen extends StatelessWidget {
  const EducationScreen({super.key});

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Edukasi Udara')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Judul
                  const Text(_judul,
                      style: TextStyle(
                          color: AppTheme.textPrimary,
                          fontSize: 23,
                          height: 1.3,
                          fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  // Penulis dan tanggal publikasi
                  const Text('Oleh $_penulis  •  $_tanggal',
                      style:
                          TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
                  const SizedBox(height: 16),
                  // Foto dan caption
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: AspectRatio(
                      aspectRatio: 3 / 2,
                      child: Image.network(
                        _fotoUrl,
                        fit: BoxFit.cover,
                        headers: const {
                          'User-Agent':
                              'LumairApp/1.0 (educational; contact dev@lumair.id)',
                        },
                        errorBuilder: (_, __, ___) => Container(
                          color: AppTheme.nightSurface,
                          alignment: Alignment.center,
                          child: const Icon(Icons.image_outlined,
                              color: AppTheme.textMuted, size: 36),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(_caption,
                      style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 12,
                          fontStyle: FontStyle.italic)),
                  const SizedBox(height: 18),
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
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
