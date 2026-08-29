import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/popup_service.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

class NilaiRaporScreen extends StatefulWidget {
  final String siswaId;
  final String? initialSemester;
  final String? initialTahunAjaran;

  const NilaiRaporScreen({
    super.key,
    required this.siswaId,
    this.initialSemester,
    this.initialTahunAjaran,
  });

  @override
  State<NilaiRaporScreen> createState() => _NilaiRaporScreenState();
}

class _NilaiRaporScreenState extends State<NilaiRaporScreen> {
  final _supabase = Supabase.instance.client;
  bool _isLoading = true;

  Map<String, dynamic> _biodata = {};
  List<Map<String, dynamic>> _rekapMapel = [];

  // 🔥 Filter Histori Rapor
  String _selectedSmt = 'Ganjil';
  String _selectedTa = '';

  // 🔥 Tahun ajaran dibatasi 2 lapis, dipilih yang PALING KETAT dari keduanya:
  // (1) tidak boleh sebelum akun ini didaftarkan (created_at)
  // (2) tidak boleh melebihi jumlah tahun yang mungkin dijalani sesuai
  //     TINGKAT KELAS siswa saat ini — Kelas X maksimal 0 tahun ke belakang
  //     (baru masuk), Kelas XI maksimal 1 tahun, Kelas XII maksimal 2 tahun.
  // Ini supaya tetap benar walau data created_at di database kebetulan lama
  // (misal akun testing yang dibuat jauh sebelum siswa itu "resmi" masuk).
  List<String> get _listTahunAjaran {
    final now = DateTime.now();
    final int currentStartYear = now.month >= 7 ? now.year : now.year - 1;

    // Batas dari created_at
    int batasDariCreatedAt = currentStartYear - 3;
    final createdAtRaw = _biodata['created_at'];
    if (createdAtRaw != null) {
      try {
        final createdAt = DateTime.parse(createdAtRaw.toString());
        batasDariCreatedAt = createdAt.month >= 7 ? createdAt.year : createdAt.year - 1;
      } catch (_) {}
    }

    // Batas dari tingkat kelas saat ini
    final String kelasSekarang = (_biodata['kelas'] ?? '').toString().trim().toUpperCase();
    final String tingkat = kelasSekarang.split(' ').first;
    int maksimalTahunKeBelakang;
    switch (tingkat) {
      case 'X': maksimalTahunKeBelakang = 0; break;
      case 'XI': maksimalTahunKeBelakang = 1; break;
      case 'XII': maksimalTahunKeBelakang = 2; break;
      default: maksimalTahunKeBelakang = 3; // kelas tidak dikenali, jangan terlalu ketat
    }
    final int batasDariTingkat = currentStartYear - maksimalTahunKeBelakang;

    // Ambil yang PALING KETAT (angka tahun paling besar/paling baru)
    int batasBawahYear = batasDariCreatedAt > batasDariTingkat ? batasDariCreatedAt : batasDariTingkat;
    if (batasBawahYear > currentStartYear) batasBawahYear = currentStartYear;

    return List.generate(currentStartYear - batasBawahYear + 1, (i) => '${batasBawahYear + i}/${batasBawahYear + i + 1}');
  }

  // 🔥 Semester "Genap" cuma boleh dipilih kalau memang sudah/pernah berjalan.
  List<String> get _listSemesterTersedia {
    final now = DateTime.now();
    final int currentStartYear = now.month >= 7 ? now.year : now.year - 1;
    final int selectedStartYear = int.tryParse(_selectedTa.split('/').first) ?? currentStartYear;

    if (selectedStartYear < currentStartYear) return ['Ganjil', 'Genap'];
    if (selectedStartYear > currentStartYear) return ['Ganjil'];
    return now.month >= 7 ? ['Ganjil'] : ['Ganjil', 'Genap'];
  }

  @override
  void initState() {
    super.initState();
    
    // Otomatis deteksi semester atau gunakan parameter dari Admin Dashboard
    DateTime now = DateTime.now();
    int currentYear = now.month >= 7 ? now.year : now.year - 1;
    
    _selectedTa = widget.initialTahunAjaran ?? '$currentYear/${currentYear + 1}';
    _selectedSmt = widget.initialSemester ?? (now.month >= 7 ? 'Ganjil' : 'Genap');

    _fetchDataRapor();
  }

  Future<void> _fetchDataRapor() async {
    setState(() => _isLoading = true);
    try {
      // 1. Ambil Biodata Siswa
      final resProfile = await _supabase
          .from('profiles')
          .select('*')
          .eq('id', widget.siswaId)
          .maybeSingle();
      
      _biodata = resProfile ?? {};

      // 2. Ambil Nilai berdasarkan Filter Histori
      String smtDb = _selectedSmt == 'Ganjil' ? 'Semester 1 (Ganjil)' : 'Semester 2 (Genap)';
      final resNilai = await _supabase
          .from('nilai')
          .select('*')
          .eq('siswa_id', widget.siswaId)
          .eq('semester', smtDb)
          .eq('tahun_ajaran', _selectedTa);

      // 3. Kelompokkan Nilai per Mata Pelajaran & Hitung Rata-rata
      Map<String, Map<String, double>> grouped = {};
      
      for(var n in resNilai) {
         String mapel = (n['mapel'] ?? n['mata_pelajaran'] ?? 'Tidak Diketahui').toString();
         String kat = (n['kategori'] ?? '').toString().toLowerCase();
         double val = double.tryParse(n['nilai'].toString()) ?? 0.0;
         
         if(!grouped.containsKey(mapel)) {
            grouped[mapel] = {
              'harian': 0, 'tugas': 0, 'praktek': 0, 'pts': 0, 'pas': 0, 
              'count_harian': 0, 'count_tugas': 0
            };
         }
         
         if (kat.contains('harian') || kat.contains('ulangan')) { 
           grouped[mapel]!['harian'] = grouped[mapel]!['harian']! + val; 
           grouped[mapel]!['count_harian'] = grouped[mapel]!['count_harian']! + 1; 
         }
         else if (kat.contains('tugas')) { 
           grouped[mapel]!['tugas'] = grouped[mapel]!['tugas']! + val; 
           grouped[mapel]!['count_tugas'] = grouped[mapel]!['count_tugas']! + 1; 
         }
         else if (kat.contains('praktek')) { 
           grouped[mapel]!['praktek'] = val; 
         }
         else if (kat.contains('pts') || kat.contains('uts')) { 
           grouped[mapel]!['pts'] = val; 
         }
         else if (kat.contains('pas') || kat.contains('uas')) { 
           grouped[mapel]!['pas'] = val; 
         }
      }

      List<Map<String, dynamic>> finalRekap = [];
      grouped.forEach((mapel, data) {
         double avgHarian = data['count_harian']! > 0 ? data['harian']! / data['count_harian']! : 0;
         double avgTugas = data['count_tugas']! > 0 ? data['tugas']! / data['count_tugas']! : 0;
         
         double rataHarianTugas = (avgHarian + avgTugas) / ((avgHarian > 0 && avgTugas > 0) ? 2 : 1);
         if(avgHarian == 0 && avgTugas == 0) rataHarianTugas = 0;

         double praktek = data['praktek']!;
         double pts = data['pts']!;
         double pas = data['pas']!;

         // 🔥 FORMULA NILAI AKHIR (30% Harian, 20% Praktek, 20% PTS, 30% PAS)
         double akhir = (rataHarianTugas * 0.3) + (praktek * 0.2) + (pts * 0.2) + (pas * 0.3);
         
         String mutu = 'D';
         if(akhir >= 90) mutu = 'A';
         else if(akhir >= 80) mutu = 'B';
         else if(akhir >= 70) mutu = 'C';

         finalRekap.add({
            'mapel': mapel,
            'rata_harian': rataHarianTugas,
            'praktek': praktek,
            'pts': pts,
            'pas': pas,
            'akhir': akhir,
            'mutu': mutu
         });
      });

      // Urutkan abjad mata pelajaran
      finalRekap.sort((a, b) => a['mapel'].toString().compareTo(b['mapel'].toString()));

      if (mounted) {
        setState(() {
          _rekapMapel = finalRekap;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        PopupService.show(context, 'Gagal memuat e-Rapor: $e', isSuccess: false);
      }
    }
  }

  Color _getMutuColor(String mutu) {
    switch (mutu) {
      case 'A': return Colors.green.shade700;
      case 'B': return Colors.blue.shade700;
      case 'C': return Colors.orange.shade700;
      default: return Colors.red.shade700;
    }
  }

  // 🔥 CETAK RAPOR KE PDF
  bool _isGeneratingPdf = false;

  Future<void> _cetakRaporPdf() async {
    if (_rekapMapel.isEmpty) {
      PopupService.show(context, 'Belum ada nilai untuk dicetak pada periode ini.', isSuccess: false);
      return;
    }

    setState(() => _isGeneratingPdf = true);
    try {
      // Nama Kepala Sekolah — sesuai permintaan, ditampilkan tetap/fixed.
      const String namaKepsek = 'AGUS RAHMADANI, SE.';

      final pdf = pw.Document();
      final kopSurat = await imageFromAssetBundle('assets/images/kop_surat.png');
      final ttdStempel = await imageFromAssetBundle('assets/images/ttd_stempel.png');

      final nama = _biodata['full_name'] ?? '-';
      final nisn = _biodata['nisn'] ?? '-';
      final nipd = _biodata['nipd'] ?? '-';
      final kelas = _biodata['kelas'] ?? '-';

      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(32),
          header: (context) {
            if (context.pageNumber > 1) return pw.SizedBox();
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                // KOP SURAT RESMI SEKOLAH — lebar dibatasi eksplisit sesuai rasio asli
                // gambar (760x193) supaya tidak terpotong/gepeng saat dicetak.
                pw.Center(
                  child: pw.Image(kopSurat, width: 460, height: 460 * (193 / 760), fit: pw.BoxFit.contain),
                ),
                pw.SizedBox(height: 6),
                pw.Container(height: 2.5, color: PdfColors.blue900),
                pw.SizedBox(height: 4),
                pw.Container(height: 0.8, color: PdfColors.blue900),
                pw.SizedBox(height: 10),
              ],
            );
          },
          build: (context) {
            return [
                pw.Center(
                  child: pw.Text('LAPORAN HASIL BELAJAR (E-RAPOR)', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline)),
                ),
                pw.SizedBox(height: 12),

                // Biodata siswa
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          _pdfInfoRow('Nama Siswa', nama.toString()),
                          _pdfInfoRow('NISN', nisn.toString()),
                          _pdfInfoRow('NIPD', nipd.toString()),
                        ],
                      ),
                    ),
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          _pdfInfoRow('Kelas', kelas.toString()),
                          _pdfInfoRow('Semester', _selectedSmt),
                          _pdfInfoRow('Tahun Ajaran', _selectedTa),
                        ],
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 16),

                // Tabel nilai
                pw.Table(
                  border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.6),
                  columnWidths: {
                    0: const pw.FlexColumnWidth(2.6),
                    1: const pw.FlexColumnWidth(1),
                    2: const pw.FlexColumnWidth(1),
                    3: const pw.FlexColumnWidth(1),
                    4: const pw.FlexColumnWidth(1),
                    5: const pw.FlexColumnWidth(1),
                    6: const pw.FlexColumnWidth(0.8),
                  },
                  children: [
                    pw.TableRow(
                      decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                      children: [
                        _pdfCell('Mata Pelajaran', bold: true),
                        _pdfCell('Harian', bold: true),
                        _pdfCell('Praktek', bold: true),
                        _pdfCell('PTS', bold: true),
                        _pdfCell('PAS', bold: true),
                        _pdfCell('Nilai\nAkhir', bold: true),
                        _pdfCell('Mutu', bold: true),
                      ],
                    ),
                    ..._rekapMapel.map((m) => pw.TableRow(
                          children: [
                            _pdfCell(m['mapel'].toString(), align: pw.TextAlign.left),
                            _pdfCell((m['rata_harian'] as double).toStringAsFixed(1)),
                            _pdfCell((m['praktek'] as double).toStringAsFixed(1)),
                            _pdfCell((m['pts'] as double).toStringAsFixed(1)),
                            _pdfCell((m['pas'] as double).toStringAsFixed(1)),
                            _pdfCell((m['akhir'] as double).toStringAsFixed(1), bold: true),
                            _pdfCell(m['mutu'].toString(), bold: true),
                          ],
                        )),
                  ],
                ),
                pw.SizedBox(height: 8),
                pw.Text(
                  'Keterangan: Nilai Akhir = 30% Harian/Tugas + 20% Praktek + 20% PTS + 30% PAS',
                  style: pw.TextStyle(fontSize: 8, fontStyle: pw.FontStyle.italic, color: PdfColors.grey700),
                ),

                pw.SizedBox(height: 36),

                // TANDA TANGAN & STEMPEL KEPALA SEKOLAH
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.end,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.center,
                      children: [
                        pw.Text('Tangerang, ${_formatTanggalHariIni()}', style: const pw.TextStyle(fontSize: 9)),
                        pw.SizedBox(height: 2),
                        pw.Text('Kepala Sekolah,', style: const pw.TextStyle(fontSize: 9)),
                        pw.SizedBox(height: 4),
                        pw.Image(ttdStempel, width: 90, height: 90),
                        pw.SizedBox(height: 2),
                        pw.Text(namaKepsek, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline)),
                      ],
                    ),
                  ],
                ),
            ];
          },
        ),
      );

      await Printing.layoutPdf(
        onLayout: (format) async => pdf.save(),
        name: 'Rapor_${nama}_${_selectedSmt}_${_selectedTa.replaceAll('/', '-')}.pdf',
      );
    } catch (e) {
      if (mounted) PopupService.show(context, 'Gagal membuat PDF: $e', isSuccess: false);
    } finally {
      if (mounted) setState(() => _isGeneratingPdf = false);
    }
  }

  String _formatTanggalHariIni() {
    const bulan = ['Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'];
    final now = DateTime.now();
    return '${now.day} ${bulan[now.month - 1]} ${now.year}';
  }


  pw.Widget _pdfInfoRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 3),
      child: pw.Row(
        children: [
          pw.SizedBox(width: 80, child: pw.Text(label, style: const pw.TextStyle(fontSize: 9))),
          pw.Text(': ', style: const pw.TextStyle(fontSize: 9)),
          pw.Text(value, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
        ],
      ),
    );
  }

  pw.Widget _pdfCell(String text, {bool bold = false, pw.TextAlign align = pw.TextAlign.center}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 4),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(fontSize: 8.5, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal),
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    String fotoProfil = _biodata['foto_profil'] ?? '';
    String nama = _biodata['full_name'] ?? 'Siswa Tidak Diketahui';
    String nisn = _biodata['nisn'] ?? '-';
    String kelas = _biodata['kelas'] ?? '-';

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('E-Rapor Siswa', style: TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white, elevation: 0.5,
        leading: IconButton(icon: const Icon(Icons.arrow_back, color: Colors.black), onPressed: () => Navigator.pop(context)),
        actions: [
          IconButton(
            icon: _isGeneratingPdf
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.picture_as_pdf_rounded, color: Colors.redAccent),
            tooltip: 'Cetak Rapor (PDF)',
            onPressed: _isGeneratingPdf ? null : _cetakRaporPdf,
          ),
        ],
      ),
      body: Column(
        children: [
          // 🔥 HEADER PROFIL SISWA
          Container(
            padding: const EdgeInsets.all(20), width: double.infinity, decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0)))), 
            child: Row(
              children: [
                CircleAvatar(
                  radius: 30, backgroundColor: const Color(0xFFE6FFFA), 
                  backgroundImage: fotoProfil.isNotEmpty ? NetworkImage(fotoProfil) : null, 
                  child: fotoProfil.isEmpty ? const Icon(Icons.person, color: Colors.teal, size: 30) : null
                ), 
                const SizedBox(width: 16), 
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start, 
                    children: [
                      Text(nama, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))), 
                      const SizedBox(height: 4), 
                      Text('NISN: $nisn | Kelas: $kelas', style: const TextStyle(color: Colors.grey, fontSize: 13, fontWeight: FontWeight.w500))
                    ]
                  )
                )
              ]
            )
          ),
          
          // 🔥 FILTER HISTORI SEMESTER
          Container(
            padding: const EdgeInsets.all(20), decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0)))),
            child: Row(
              children: [
                Expanded(
                  flex: 1, 
                  child: DropdownButtonFormField<String>(
                    value: _selectedSmt, 
                    decoration: InputDecoration(labelText: 'Semester', filled: true, fillColor: const Color(0xFFF1F5F9), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none), contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12)), 
                    items: _listSemesterTersedia.map((b) => DropdownMenuItem(value: b, child: Text(b, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)))).toList(), 
                    onChanged: (val) { if (val != null) { setState(() => _selectedSmt = val); _fetchDataRapor(); } }
                  )
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 1, 
                  child: DropdownButtonFormField<String>(
                    value: _selectedTa, 
                    decoration: InputDecoration(labelText: 'Tahun Ajaran', filled: true, fillColor: const Color(0xFFF1F5F9), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none), contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12)), 
                    items: _listTahunAjaran.map((t) => DropdownMenuItem(value: t, child: Text(t, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)))).toList(), 
                    onChanged: (val) {
                      if (val == null) return;
                      setState(() {
                        _selectedTa = val;
                        // Kalau semester yang lagi dipilih jadi tidak valid untuk tahun ajaran baru, otomatis pindah ke Ganjil
                        if (!_listSemesterTersedia.contains(_selectedSmt)) _selectedSmt = 'Ganjil';
                      });
                      _fetchDataRapor();
                    }
                  )
                ),
              ],
            ),
          ),

          // 🔥 DAFTAR NILAI MAPEL
          Expanded(
            child: _isLoading 
              ? const Center(child: CircularProgressIndicator(color: Color(0xFF1E40AF))) 
              : _rekapMapel.isEmpty 
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.assignment_late_rounded, size: 60, color: Colors.grey.shade300),
                        const SizedBox(height: 16),
                        Text('Belum ada nilai yang diinputkan\npada periode $_selectedSmt $_selectedTa.', textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey, height: 1.5)),
                      ],
                    ),
                  ) 
                : ListView.builder(
                    padding: const EdgeInsets.all(20), 
                    itemCount: _rekapMapel.length,
                    itemBuilder: (context, index) {
                      final n = _rekapMapel[index];
                      final mapel = n['mapel'];
                      final rataHarian = (n['rata_harian'] as double).toStringAsFixed(1);
                      final praktek = (n['praktek'] as double).toStringAsFixed(1);
                      final pts = (n['pts'] as double).toStringAsFixed(1);
                      final pas = (n['pas'] as double).toStringAsFixed(1);
                      final akhir = (n['akhir'] as double).toStringAsFixed(1);
                      final mutu = n['mutu'];
                      final warnaMutu = _getMutuColor(mutu);

                      return Card(
                        elevation: 0, margin: const EdgeInsets.only(bottom: 16), 
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: Colors.grey.shade200)),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(child: Text(mapel, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF0F172A)))),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), 
                                    decoration: BoxDecoration(color: warnaMutu.withOpacity(0.1), borderRadius: BorderRadius.circular(8), border: Border.all(color: warnaMutu.withOpacity(0.5))), 
                                    child: Text('Predikat $mutu', style: TextStyle(fontWeight: FontWeight.bold, color: warnaMutu, fontSize: 11))
                                  )
                                ],
                              ),
                              const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Divider(height: 1)),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  _buildKomponenNilai('Harian/Tugas', rataHarian),
                                  _buildKomponenNilai('Praktek', praktek),
                                  _buildKomponenNilai('PTS', pts),
                                  _buildKomponenNilai('PAS', pas),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Container(
                                width: double.infinity, padding: const EdgeInsets.all(16), 
                                decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.blue.shade100)), 
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text('NILAI AKHIR', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.blue.shade900)),
                                    Text(akhir, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: Colors.blue.shade900)),
                                  ],
                                )
                              )
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          )
        ],
      )
    );
  }

  Widget _buildKomponenNilai(String label, String nilai) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey, fontWeight: FontWeight.bold)), 
        const SizedBox(height: 4),
        Text(nilai, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF1E293B))),
      ],
    );
  }
}