import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';

class DetailAlumniScreen extends StatefulWidget {
  final Map<String, dynamic> alumni;
  const DetailAlumniScreen({super.key, required this.alumni});

  @override
  State<DetailAlumniScreen> createState() => _DetailAlumniScreenState();
}

class _DetailAlumniScreenState extends State<DetailAlumniScreen> with SingleTickerProviderStateMixin {
  final _supabase = Supabase.instance.client;
  late TabController _tabController;
  bool _isLoading = true;
  String? _errorMessage; // 🔥 supaya kalau gagal fetch, ada pesan jelas ke layar (bukan diam-diam kosong)

  // Riwayat kelas per tahun ajaran (kelas 10 s.d. 12)
  List<Map<String, dynamic>> _riwayatKelas = [];
  // Jadwal pelajaran per tahun ajaran, dikelompokkan per riwayat kelas
  Map<String, List<Map<String, dynamic>>> _jadwalPerTahun = {};
  // Nilai, dikelompokkan per tahun ajaran + semester
  List<Map<String, dynamic>> _listNilai = [];
  // Rekap absensi total (H/I/S/A/T)
  Map<String, int> _rekapAbsensi = {'H': 0, 'I': 0, 'S': 0, 'A': 0, 'T': 0};
  int _totalAbsensi = 0;

  bool _riwayatDariTabelResmi = true; // penanda sumber data riwayat kelas

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _fetchSemuaData();
  }

  Future<void> _fetchSemuaData() async {
    final siswaId = widget.alumni['id'];
    try {
      // 1. Coba ambil riwayat kelas resmi dari tabel riwayat_kelas_siswa
      final riwayatRes = await _supabase
          .from('riwayat_kelas_siswa')
          .select('kelas, tahun_ajaran')
          .eq('siswa_id', siswaId)
          .order('tahun_ajaran', ascending: true);
      _riwayatKelas = List<Map<String, dynamic>>.from(riwayatRes as List);

      // 2. Ambil rekap nilai (sekaligus dipakai untuk fallback riwayat kelas
      //    jika tabel riwayat_kelas_siswa masih kosong, karena tabel nilai
      //    sudah menyimpan kolom kelas & tahun_ajaran di setiap barisnya)
      final nilaiRes = await _supabase
          .from('nilai')
          .select('mapel, kelas, semester, tahun_ajaran, tipe_nilai, kategori, nilai, skor')
          .eq('siswa_id', siswaId)
          .order('tahun_ajaran', ascending: true);
      _listNilai = List<Map<String, dynamic>>.from(nilaiRes as List);

      if (_riwayatKelas.isEmpty && _listNilai.isNotEmpty) {
        _riwayatDariTabelResmi = false;
        final Map<String, Map<String, dynamic>> hasil = {};
        for (final n in _listNilai) {
          final key = '${n['tahun_ajaran']}|${n['kelas']}';
          hasil[key] = {'kelas': n['kelas'], 'tahun_ajaran': n['tahun_ajaran']};
        }
        _riwayatKelas = hasil.values.toList()
          ..sort((a, b) => (a['tahun_ajaran'] ?? '').toString().compareTo((b['tahun_ajaran'] ?? '').toString()));
      }

      // 3. Ambil jadwal pelajaran untuk setiap (kelas, tahun_ajaran) di riwayat
      for (final r in _riwayatKelas) {
        final kelas = r['kelas']?.toString() ?? '';
        final tahunAjaran = r['tahun_ajaran']?.toString() ?? '';
        if (kelas.isEmpty || tahunAjaran.isEmpty) continue;
        try {
          final jadwalRes = await _supabase
              .from('jadwal')
              .select('hari, mata_pelajaran, guru_pengampu, jam_mulai, jam_selesai, semester')
              .eq('kelas', kelas)
              .eq('tahun_ajaran', tahunAjaran)
              .order('hari', ascending: true);
          _jadwalPerTahun['$tahunAjaran|$kelas'] = List<Map<String, dynamic>>.from(jadwalRes as List);
        } catch (_) {
          _jadwalPerTahun['$tahunAjaran|$kelas'] = [];
        }
      }

      // 4. Rekap absensi total sepanjang masa sekolah
      final absensiRes = await _supabase.from('absensi').select('status').eq('siswa_id', siswaId);
      final listAbsensi = List<Map<String, dynamic>>.from(absensiRes as List);
      _totalAbsensi = listAbsensi.length;
      for (final a in listAbsensi) {
        final st = (a['status'] ?? '').toString().toUpperCase();
        if (st.contains('H')) {
          _rekapAbsensi['H'] = (_rekapAbsensi['H'] ?? 0) + 1;
        } else if (st.contains('I')) {
          _rekapAbsensi['I'] = (_rekapAbsensi['I'] ?? 0) + 1;
        } else if (st.contains('S')) {
          _rekapAbsensi['S'] = (_rekapAbsensi['S'] ?? 0) + 1;
        } else if (st.contains('T')) {
          _rekapAbsensi['T'] = (_rekapAbsensi['T'] ?? 0) + 1;
        } else if (st.contains('A')) {
          _rekapAbsensi['A'] = (_rekapAbsensi['A'] ?? 0) + 1;
        }
      }
    } catch (e) {
      debugPrint('Gagal memuat data alumni: $e');
      if (mounted) _errorMessage = 'Gagal memuat sebagian data alumni: $e';
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.alumni;
    String tglLahir = '-';
    if (a['tanggal_lahir'] != null && a['tanggal_lahir'].toString().isNotEmpty) {
      try {
        tglLahir = DateFormat('dd MMMM yyyy', 'id_ID').format(DateTime.parse(a['tanggal_lahir'].toString()));
      } catch (_) {
        tglLahir = a['tanggal_lahir'].toString();
      }
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.amber.shade600,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(a['full_name'] ?? 'Detail Alumni', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          tabs: const [
            Tab(text: 'Biodata'),
            Tab(text: 'Riwayat Kelas & Jadwal'),
            Tab(text: 'Rekap Nilai'),
            Tab(text: 'Rekap Absensi'),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF1E40AF)))
          : Column(
              children: [
                if (_errorMessage != null)
                  Container(
                    width: double.infinity, color: Colors.red.shade50, padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Icon(Icons.error_outline_rounded, color: Colors.red.shade700, size: 18),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_errorMessage!, style: TextStyle(color: Colors.red.shade900, fontSize: 11.5))),
                    ]),
                  ),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildTabBiodata(a, tglLahir),
                      _buildTabRiwayatKelas(),
                      _buildTabNilai(),
                      _buildTabAbsensi(),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  // ---------------------------------------------------------------------
  // TAB 1: BIODATA
  // ---------------------------------------------------------------------
  Widget _buildTabBiodata(Map<String, dynamic> a, String tglLahir) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Center(
          child: Column(
            children: [
              CircleAvatar(
                radius: 45,
                backgroundColor: Colors.amber.shade50,
                backgroundImage: (a['foto_profil'] ?? '').toString().isNotEmpty ? NetworkImage(a['foto_profil']) : null,
                child: (a['foto_profil'] ?? '').toString().isEmpty ? const Icon(Icons.school, size: 45, color: Colors.amber) : null,
              ),
              const SizedBox(height: 12),
              Text(a['full_name'] ?? '-', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(color: Colors.amber.shade100, borderRadius: BorderRadius.circular(20)),
                child: Text('STATUS: ${(a['status'] ?? 'LULUS').toString().toUpperCase()}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.amber.shade900)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        _sectionTitle('INFORMASI AKADEMIK'),
        _infoRow(Icons.badge_rounded, 'NISN', a['nisn'] ?? '-'),
        _infoRow(Icons.confirmation_number_rounded, 'NIPD', a['nipd'] ?? '-'),
        _infoRow(Icons.class_rounded, 'Kelas Terakhir', a['kelas'] ?? '-'),
        _infoRow(Icons.email_rounded, 'Email Akun', a['email'] ?? '-'),
        const SizedBox(height: 20),
        _sectionTitle('DATA PRIBADI'),
        _infoRow(Icons.cake_rounded, 'Tempat, Tanggal Lahir', '${a['tempat_lahir'] ?? '-'}, $tglLahir'),
        _infoRow(Icons.wc_rounded, 'Jenis Kelamin', a['jenis_kelamin'] ?? '-'),
        _infoRow(Icons.mosque_rounded, 'Agama', a['agama'] ?? '-'),
        _infoRow(Icons.badge_outlined, 'NIK', a['nik'] ?? '-'),
        _infoRow(Icons.phone_android_rounded, 'No. Handphone', a['nomor_hp'] ?? '-'),
        _infoRow(Icons.home_rounded, 'Alamat', a['alamat'] ?? '-'),
      ],
    );
  }

  // ---------------------------------------------------------------------
  // TAB 2: RIWAYAT KELAS & JADWAL PER TAHUN
  // ---------------------------------------------------------------------
  Widget _buildTabRiwayatKelas() {
    if (_riwayatKelas.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Belum ada data riwayat kelas untuk siswa ini.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey))));
    }
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (!_riwayatDariTabelResmi)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(10)),
            child: const Text(
              'Catatan: tabel "riwayat_kelas_siswa" belum terisi untuk siswa ini, sehingga riwayat kelas di bawah ini disusun otomatis dari riwayat nilai yang pernah diinput guru.',
              style: TextStyle(fontSize: 12, color: Colors.blueGrey),
            ),
          ),
        ..._riwayatKelas.map((r) {
          final kelas = r['kelas']?.toString() ?? '-';
          final tahunAjaran = r['tahun_ajaran']?.toString() ?? '-';
          final jadwal = _jadwalPerTahun['$tahunAjaran|$kelas'] ?? [];
          return Card(
            margin: const EdgeInsets.only(bottom: 14),
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: Colors.grey.shade200)),
            child: ExpansionTile(
              leading: const Icon(Icons.school_rounded, color: Colors.indigo),
              title: Text('Kelas $kelas', style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text('Tahun Ajaran $tahunAjaran'),
              children: jadwal.isEmpty
                  ? [const Padding(padding: EdgeInsets.all(16), child: Text('Data jadwal untuk tahun ajaran ini tidak ditemukan.', style: TextStyle(color: Colors.grey, fontSize: 12)))]
                  : jadwal.map((j) {
                      return ListTile(
                        dense: true,
                        leading: const Icon(Icons.calendar_today_rounded, size: 18, color: Colors.orange),
                        title: Text('${j['mata_pelajaran'] ?? '-'}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                        subtitle: Text('${j['hari'] ?? '-'}, ${j['jam_mulai'] ?? ''}-${j['jam_selesai'] ?? ''} • Guru: ${j['guru_pengampu'] ?? '-'}', style: const TextStyle(fontSize: 11)),
                      );
                    }).toList(),
            ),
          );
        }),
      ],
    );
  }

  // ---------------------------------------------------------------------
  // TAB 3: REKAP NILAI (dikelompokkan per tahun ajaran & semester)
  // ---------------------------------------------------------------------
  Widget _buildTabNilai() {
    if (_listNilai.isEmpty) {
      return const Center(child: Text('Belum ada riwayat nilai untuk siswa ini.', style: TextStyle(color: Colors.grey)));
    }
    final Map<String, List<Map<String, dynamic>>> grouped = {};
    for (final n in _listNilai) {
      final key = '${n['tahun_ajaran'] ?? '-'} • Semester ${n['semester'] ?? '-'}';
      grouped.putIfAbsent(key, () => []).add(n);
    }
    return ListView(
      padding: const EdgeInsets.all(20),
      children: grouped.entries.map((entry) {
        return Card(
          margin: const EdgeInsets.only(bottom: 14),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: Colors.grey.shade200)),
          child: ExpansionTile(
            leading: const Icon(Icons.grade_rounded, color: Colors.green),
            title: Text(entry.key, style: const TextStyle(fontWeight: FontWeight.bold)),
            children: entry.value.map((n) {
              final skor = n['nilai'] ?? n['skor'] ?? '-';
              return ListTile(
                dense: true,
                title: Text('${n['mapel'] ?? '-'}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                subtitle: Text('${n['kategori'] ?? n['tipe_nilai'] ?? '-'}', style: const TextStyle(fontSize: 11)),
                trailing: Text('$skor', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E40AF))),
              );
            }).toList(),
          ),
        );
      }).toList(),
    );
  }

  // ---------------------------------------------------------------------
  // TAB 4: REKAP ABSENSI TOTAL
  // ---------------------------------------------------------------------
  Widget _buildTabAbsensi() {
    if (_totalAbsensi == 0) {
      return const Center(child: Text('Belum ada riwayat absensi untuk siswa ini.', style: TextStyle(color: Colors.grey)));
    }
    final items = [
      {'label': 'Hadir', 'key': 'H', 'color': Colors.green},
      {'label': 'Izin', 'key': 'I', 'color': Colors.blue},
      {'label': 'Sakit', 'key': 'S', 'color': Colors.orange},
      {'label': 'Terlambat', 'key': 'T', 'color': Colors.amber},
      {'label': 'Alpa', 'key': 'A', 'color': Colors.red},
    ];
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Total $_totalAbsensi catatan kehadiran sepanjang masa sekolah', style: const TextStyle(color: Colors.grey, fontSize: 12)),
        const SizedBox(height: 16),
        ...items.map((it) {
          final count = _rekapAbsensi[it['key']] ?? 0;
          final pct = _totalAbsensi == 0 ? 0.0 : count / _totalAbsensi;
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(it['label'] as String, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    Text('$count hari', style: TextStyle(color: it['color'] as Color, fontWeight: FontWeight.bold, fontSize: 13)),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(value: pct, minHeight: 8, backgroundColor: Colors.grey.shade200, color: it['color'] as Color),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
      );

  Widget _infoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: Colors.blueGrey.shade50, borderRadius: BorderRadius.circular(8)), child: Icon(icon, size: 18, color: Colors.blueGrey.shade700)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(color: Colors.grey, fontSize: 11)),
                const SizedBox(height: 2),
                Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF1E293B))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}