import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';

class RekapAbsensiSiswaScreen extends StatefulWidget {
  const RekapAbsensiSiswaScreen({super.key});

  @override
  State<RekapAbsensiSiswaScreen> createState() => _RekapAbsensiSiswaScreenState();
}

class _RekapAbsensiSiswaScreenState extends State<RekapAbsensiSiswaScreen> {
  final _supabase = Supabase.instance.client;
  bool _isLoading = true;

  // 🔥 DIPERBAIKI TOTAL: dulu cuma 2 pilihan hardcode ('Semester 1 Ganjil' /
  // 'Semester 2 Genap') yang MENGGABUNG semua tahun ajaran jadi satu (bug).
  // Sekarang daftar periode dibangun otomatis dari data absensi siswa yang
  // benar-benar ada, dipisah per tahun ajaran, dan tidak menampilkan periode
  // yang belum terjadi (misal siswa kelas X di semester ganjil pertamanya
  // tidak akan melihat opsi "Genap" karena memang belum pernah dijalani).
  String? _selectedPeriode;
  List<String> _daftarPeriode = [];

  List<Map<String, dynamic>> _semuaAbsen = [];
  List<Map<String, dynamic>> _absenDitampilkan = [];

  @override
  void initState() {
    super.initState();
    _fetchDataAbsensiSiswa();
  }

  String _labelPeriodeDariTanggal(DateTime tgl) {
    if (tgl.month >= 7) {
      return 'Ganjil ${tgl.year}/${tgl.year + 1}';
    } else {
      return 'Genap ${tgl.year - 1}/${tgl.year}';
    }
  }

  int _sortKeyPeriode(String periode) {
    final match = RegExp(r'(Ganjil|Genap)\s+(\d{4})/(\d{4})').firstMatch(periode);
    if (match == null) return -999999;
    final semester = match.group(1);
    final startYear = int.tryParse(match.group(2) ?? '0') ?? 0;
    final semesterUrutan = semester == 'Genap' ? 2 : 1;
    return (startYear * 10) + semesterUrutan;
  }

  Future<void> _fetchDataAbsensiSiswa() async {
    setState(() => _isLoading = true);
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;

      // 🔥 Ambil tanggal akun ini didaftarkan (created_at) DAN kelas saat ini,
      // dipakai sebagai 2 lapis pembatas (diambil yang PALING KETAT):
      // (1) periode sebelum akun ini dibuat tidak mungkin valid
      // (2) periode yang melebihi jumlah tahun wajar sesuai tingkat kelas
      //     (Kelas X maksimal 0 tahun ke belakang, XI maksimal 1, XII maksimal 2)
      //     -- ini jaga-jaga kalau created_at di database kebetulan tidak akurat
      //     (misal akun testing yang dibuat jauh sebelum siswa "resmi" masuk).
      DateTime batasBawahFinal;
      {
        final now = DateTime.now();
        final int currentStartYear = now.month >= 7 ? now.year : now.year - 1;

        DateTime? tanggalAkunDibuat;
        try {
          final profil = await _supabase.from('profiles').select('created_at, kelas').eq('id', user.id).maybeSingle();
          if (profil != null && profil['created_at'] != null) {
            tanggalAkunDibuat = DateTime.parse(profil['created_at'].toString());
          }
          final String kelasSekarang = (profil?['kelas'] ?? '').toString().trim().toUpperCase();
          final String tingkat = kelasSekarang.split(' ').first;
          int maksimalTahunKeBelakang;
          switch (tingkat) {
            case 'X': maksimalTahunKeBelakang = 0; break;
            case 'XI': maksimalTahunKeBelakang = 1; break;
            case 'XII': maksimalTahunKeBelakang = 2; break;
            default: maksimalTahunKeBelakang = 3;
          }
          final DateTime batasDariTingkat = DateTime(currentStartYear - maksimalTahunKeBelakang, 7, 1);
          final DateTime batasDariCreatedAt = tanggalAkunDibuat != null
              ? DateTime(tanggalAkunDibuat.year, tanggalAkunDibuat.month, 1)
              : DateTime(currentStartYear - 3, 7, 1);
          // Ambil yang lebih baru (lebih ketat) di antara keduanya
          batasBawahFinal = batasDariCreatedAt.isAfter(batasDariTingkat) ? batasDariCreatedAt : batasDariTingkat;
        } catch (_) {
          batasBawahFinal = DateTime(currentStartYear - 3, 7, 1);
        }
      }

      final res = await _supabase.from('absensi').select('*').eq('siswa_id', user.id).order('tanggal', ascending: false);
      List<Map<String, dynamic>> semuaAbsenMentah = List<Map<String, dynamic>>.from(res);

      // 🔥 Buang baris yang tanggalnya lebih tua dari batas final di atas
      semuaAbsenMentah = semuaAbsenMentah.where((absen) {
        if (absen['tanggal'] == null) return false;
        try {
          return !DateTime.parse(absen['tanggal'].toString()).isBefore(batasBawahFinal);
        } catch (_) {
          return true;
        }
      }).toList();
      _semuaAbsen = semuaAbsenMentah;

      final Set<String> periodeSet = {};
      for (var absen in _semuaAbsen) {
        if (absen['tanggal'] != null) {
          try {
            final tgl = DateTime.parse(absen['tanggal'].toString());
            periodeSet.add(_labelPeriodeDariTanggal(tgl));
          } catch (_) {}
        }
      }

      final now = DateTime.now();
      final periodeAktifSaatIni = _labelPeriodeDariTanggal(now);
      periodeSet.add(periodeAktifSaatIni);

      final list = periodeSet.toList()..sort((a, b) => _sortKeyPeriode(b).compareTo(_sortKeyPeriode(a)));

      setState(() {
        _daftarPeriode = list;
        _selectedPeriode = periodeAktifSaatIni;
      });

      _filterBerdasarkanPeriode();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal memuat rekap absensi: $e'), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _filterBerdasarkanPeriode() {
    if (_selectedPeriode == null) return;
    _absenDitampilkan = _semuaAbsen.where((absen) {
      if (absen['tanggal'] == null) return false;
      try {
        final tgl = DateTime.parse(absen['tanggal'].toString());
        return _labelPeriodeDariTanggal(tgl) == _selectedPeriode;
      } catch (_) {
        return false;
      }
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('Rekap Absensi Saya', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 16)),
        backgroundColor: Colors.white, elevation: 0.5,
        leading: IconButton(icon: const Icon(Icons.arrow_back, color: Colors.black), onPressed: () => Navigator.pop(context)),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Container(
                  width: double.infinity, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  decoration: BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: Colors.grey.shade200, width: 1))),
                  child: Row(
                    children: [
                      const Icon(Icons.filter_list_rounded, color: Color(0xFF1E40AF)),
                      const SizedBox(width: 12),
                      const Text("Pilih Semester: ", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.black87)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(color: Colors.grey.shade50, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.grey.shade300)),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: _selectedPeriode, isExpanded: true, icon: const Icon(Icons.keyboard_arrow_down, color: Colors.grey),
                              items: _daftarPeriode.map((String periode) {
                                final now = DateTime.now();
                                final isAktif = periode == _labelPeriodeDariTanggal(now);
                                return DropdownMenuItem<String>(
                                  value: periode,
                                  child: Text('$periode${isAktif ? ' (Aktif)' : ''}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: isAktif ? const Color(0xFF1E40AF) : Colors.black87)),
                                );
                              }).toList(),
                              onChanged: (String? newValue) {
                                if (newValue != null) {
                                  setState(() { _selectedPeriode = newValue; _filterBerdasarkanPeriode(); });
                                }
                              },
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _absenDitampilkan.isEmpty
                      ? Center(child: Padding(padding: const EdgeInsets.all(32.0), child: Text('Belum ada data absensi tercatat di Semester $_selectedPeriode.', style: const TextStyle(color: Colors.grey, fontSize: 13, height: 1.5), textAlign: TextAlign.center)))
                      : SingleChildScrollView(
                          scrollDirection: Axis.vertical,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              headingRowColor: MaterialStateProperty.resolveWith((states) => Colors.blue.shade50), columnSpacing: 24,
                              columns: const [
                                DataColumn(label: Text('Tanggal', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E40AF)))),
                                DataColumn(label: Text('Jam', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E40AF)))),
                                DataColumn(label: Text('Mata Pelajaran', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E40AF)))),
                                DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E40AF)))),
                                DataColumn(label: Text('Verifikasi Guru', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E40AF)))),
                              ],
                              rows: _absenDitampilkan.map((item) {
                                String tanggalTampil = item['tanggal'] ?? '-';
                                if (item['tanggal'] != null) {
                                  try {
                                    DateTime dt = DateTime.parse(item['tanggal'].toString());
                                    tanggalTampil = DateFormat('dd MMM yyyy').format(dt);
                                  } catch (_) {}
                                }
                                final String jamTampil = item['waktu_absen'] ?? '-';
                                final String statusKode = item['status']?.toString() ?? 'H';
                                String textStatus = 'Hadir'; Color warnaStatus = Colors.green;
                                if (statusKode == 'I') { textStatus = 'Izin / Sakit'; warnaStatus = Colors.orange; } else if (statusKode == 'A') { textStatus = 'Alfa'; warnaStatus = Colors.red; } else if (statusKode == 'T') { textStatus = 'Terlambat'; warnaStatus = Colors.amber.shade700; }

                                String verifikasi = item['status_verifikasi'] ?? 'Disetujui';
                                Color verifikasiColor = verifikasi == 'Pending' ? Colors.orange.shade700 : Colors.green;

                                return DataRow(
                                  cells: [
                                    DataCell(Text(tanggalTampil, style: const TextStyle(fontSize: 13))),
                                    DataCell(Text(jamTampil, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold))),
                                    DataCell(Text(item['mapel'] ?? 'Mata Pelajaran', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
                                    DataCell(Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: warnaStatus.withOpacity(0.1), borderRadius: BorderRadius.circular(6)), child: Text(textStatus, style: TextStyle(color: warnaStatus, fontWeight: FontWeight.bold, fontSize: 12)))),
                                    DataCell(Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: verifikasiColor.withOpacity(0.1), borderRadius: BorderRadius.circular(6)), child: Text(verifikasi, style: TextStyle(color: verifikasiColor, fontWeight: FontWeight.bold, fontSize: 12)))),
                                  ],
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                ),
              ],
            ),
    );
  }
}