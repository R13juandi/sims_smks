import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/popup_service.dart'; 

class ManajemenJadwalScreen extends StatefulWidget {
  const ManajemenJadwalScreen({super.key});

  @override
  State<ManajemenJadwalScreen> createState() => _ManajemenJadwalScreenState();
}

class _ManajemenJadwalScreenState extends State<ManajemenJadwalScreen> {
  final _supabase = Supabase.instance.client;
  
  List<dynamic> _jadwalList = [];
  List<dynamic> _jadwalTerpilih = []; 
  List<String> _guruList = [];
  
  bool _isLoading = true;
  String _currentUserRole = 'admin'; 

  List<String> _kelasList = []; 
  final List<String> _hariList = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu'];
  Map<String, List<String>> _dynamicGuruMapel = {};

  String _selectedPeriode = '';
  List<String> _daftarPeriodeHistori = [];

  @override
  void initState() {
    super.initState();
    _fetchUserRole(); 
    _fetchGurus();
    _fetchJadwal();
  }

  Future<void> _fetchUserRole() async {
    try {
      final userAuth = _supabase.auth.currentUser;
      if (userAuth != null) {
        final profileRes = await _supabase.from('profiles').select('role').eq('id', userAuth.id).maybeSingle();
        if (mounted) {
          setState(() {
            _currentUserRole = profileRes?['role']?.toString().toLowerCase().trim() ?? 'admin';
          });
        }
      }
    } catch (e) {
      debugPrint("Gagal mengambil role: $e");
    }
  }

  Future<void> _fetchGurus() async {
    try {
      final response = await _supabase.from('profiles').select('full_name, role, mapel, mata_pelajaran');
      List<String> daftarGuru = [];
      Map<String, List<String>> tempGuruMapel = {};

      for (var user in response) {
        if (user['role'] != null && user['role'].toString().toLowerCase() == 'guru') {
          if (user['full_name'] != null) {
            String namaGuru = user['full_name'].toString();
            daftarGuru.add(namaGuru);
            List<String> mapelDiampu = [];
            var dataMapel = user['mapel'] ?? user['mata_pelajaran'];
            if (dataMapel != null) {
              if (dataMapel is List) { mapelDiampu = List<String>.from(dataMapel); } 
              else if (dataMapel is String) { mapelDiampu = dataMapel.split(',').map((e) => e.trim()).toList(); }
            }
            tempGuruMapel[namaGuru] = mapelDiampu;
          }
        }
      }
      daftarGuru.sort((a, b) => a.compareTo(b));
      if (mounted) setState(() { _guruList = daftarGuru; _dynamicGuruMapel = tempGuruMapel; });
    } catch (e) {
      if (mounted) PopupService.show(context, 'Gagal memuat daftar guru', isSuccess: false, judul: 'Gagal');
    }
  }

  Future<void> _fetchJadwal() async {
    setState(() => _isLoading = true);
    try {
      final data = await _supabase.from('jadwal').select().order('jam_mulai', ascending: true);
      
      Set<String> kSet = {};
      for (var j in data) {
         if (j['kelas'] != null) kSet.add(j['kelas'].toString().trim());
      }
      try {
        final pRes = await _supabase.from('profiles').select('kelas').eq('role', 'siswa');
        for (var p in pRes) {
          if (p['kelas'] != null && p['kelas'].toString().trim().isNotEmpty) kSet.add(p['kelas'].toString().trim());
        }
      } catch(_) {}

      if (mounted) {
        _kelasList = kSet.toList()..sort();
        if (_kelasList.isEmpty) _kelasList = ['X', 'XI', 'XII']; 
        
        _jadwalList = data;
        _extractPeriodeDariData(); 
      }
    } catch (e) {
      if (mounted) {
        PopupService.show(context, 'Gagal memuat jadwal', isSuccess: false, judul: 'Gagal');
        setState(() => _isLoading = false);
      }
    }
  }

  // 🔥 Urutan yang benar secara kronologis: tahun ajaran terbaru dulu, dan dalam
  // satu tahun ajaran, Genap (Jan-Jun) itu SETELAH Ganjil (Jul-Des) secara waktu.
  // "(Aktif)" selalu dipaksa nomor 1 di paling atas, apapun periode-nya.
  int _sortKeyPeriode(String periode) {
    final match = RegExp(r'(Ganjil|Genap)\s+(\d{4})/(\d{4})').firstMatch(periode);
    if (match == null) return -999999;
    final semester = match.group(1);
    final startYear = int.tryParse(match.group(2) ?? '0') ?? 0;
    final semesterUrutan = semester == 'Genap' ? 2 : 1;
    return (startYear * 10) + semesterUrutan;
  }

  void _extractPeriodeDariData() {
    Set<String> periods = {};
    
    DateTime now = DateTime.now();
    int currentStartYear = now.month >= 7 ? now.year : now.year - 1;
    String currentTa = "$currentStartYear/${currentStartYear + 1}";
    String currentSmtStr = now.month >= 7 ? "Ganjil" : "Genap";
    String activeKey = "$currentSmtStr $currentTa";

    for (var j in _jadwalList) {
      String dbSemester = (j['semester'] ?? '').toString().trim();
      String dbTahun = (j['tahun_ajaran'] ?? '').toString().trim();
      
      if (dbSemester.isNotEmpty && dbTahun.isNotEmpty) {
         String smtCap = dbSemester.toLowerCase().contains('ganjil') ? 'Ganjil' : 'Genap';
         String key = "$smtCap $dbTahun";
         
         if (key == activeKey) {
           periods.add('Semester $key (Aktif)');
         } else {
           periods.add('Semester $key (Histori)');
         }
      }
    }
    
    List<String> finalPeriods = periods.toList();
    // Urutkan kronologis (terbaru dulu), lalu paksa "(Aktif)" ke posisi teratas.
    finalPeriods.sort((a, b) => _sortKeyPeriode(b).compareTo(_sortKeyPeriode(a)));
    finalPeriods.sort((a, b) {
      if (a.contains('(Aktif)')) return -1;
      if (b.contains('(Aktif)')) return 1;
      return 0;
    });

    if (finalPeriods.isEmpty) {
      finalPeriods.add('Semester $activeKey (Aktif)');
    } else if (!finalPeriods.any((p) => p.contains('(Aktif)'))) {
      finalPeriods.insert(0, 'Semester $activeKey (Aktif)');
    }

    setState(() {
      _daftarPeriodeHistori = finalPeriods;
      _selectedPeriode = finalPeriods.firstWhere((p) => p.contains('(Aktif)'), orElse: () => finalPeriods.first);
    });

    _filterJadwalLokal(_selectedPeriode);
  }

  void _filterJadwalLokal(String periode) {
    String smtKeyword = periode.toLowerCase().contains('ganjil') ? 'ganjil' : 'genap';
    RegExp regExp = RegExp(r'\d{4}/\d{4}');
    String tahunKeyword = regExp.stringMatch(periode) ?? '';

    List<dynamic> hasil = _jadwalList.where((j) {
      String dbSemester = (j['semester'] ?? '').toString().toLowerCase();
      String dbTahun = (j['tahun_ajaran'] ?? '').toString().toLowerCase();
      bool matchSmt = dbSemester.contains(smtKeyword);
      bool matchTahun = tahunKeyword.isNotEmpty ? dbTahun.contains(tahunKeyword) : true;
      return matchSmt && matchTahun;
    }).toList();

    setState(() {
      _jadwalTerpilih = hasil;
      _isLoading = false;
    });
  }

  int _waktuKeMenit(String timeString) {
    try {
      final parts = timeString.split(':');
      return (int.parse(parts[0]) * 60) + int.parse(parts[1]);
    } catch (_) {
      return 0;
    }
  }

  String? _cekBentrokJadwal({
    required String hari,
    required String kelasTarget,
    required String guru,
    required String mulai,
    required String selesai,
    dynamic currentJadwalId, 
  }) {
    int newStart = _waktuKeMenit(mulai);
    int newEnd = _waktuKeMenit(selesai);

    if (newEnd <= newStart) return 'Waktu selesai tidak boleh lebih awal atau sama dengan waktu mulai.';

    for (var j in _jadwalList) {
      if (currentJadwalId != null && j['id'] == currentJadwalId) continue;
      if (j['hari'] != hari) continue;

      int oldStart = _waktuKeMenit(j['jam_mulai'] ?? '00:00');
      int oldEnd = _waktuKeMenit(j['jam_selesai'] ?? '00:00');

      if (newStart < oldEnd && newEnd > oldStart) {
        if (j['kelas'] == kelasTarget) {
          String jamInfo = '${j['jam_mulai'].toString().substring(0, 5)} - ${j['jam_selesai'].toString().substring(0, 5)}';
          return 'KELAS BENTROK: Kelas $kelasTarget sudah ada jadwal ${j['mata_pelajaran']} pada jam $jamInfo.';
        }
        String guruDb = (j['guru_pengampu'] ?? '-').toString();
        if (guru != '-' && guruDb == guru) {
          String jamInfo = '${j['jam_mulai'].toString().substring(0, 5)} - ${j['jam_selesai'].toString().substring(0, 5)}';
          return 'GURU BENTROK: $guru sudah dijadwalkan mengajar ${j['mata_pelajaran']} di Kelas ${j['kelas']} pada jam $jamInfo.';
        }
      }
    }
    return null; 
  }

  // 🔥 PERBAIKAN: Menambahkan Parameter Default Kelas dan Hari agar otomatis terisi
  void _showFormDialog({Map<String, dynamic>? jadwal, String? defaultKelas, String? defaultHari}) {
    if (_currentUserRole.contains('kepsek')) return; 

    final isEdit = jadwal != null;

    String? selectedHari = isEdit ? jadwal['hari'] : defaultHari;
    String? selectedKelas = isEdit ? jadwal['kelas'] : defaultKelas;
    String? selectedGuru = isEdit ? jadwal['guru_pengampu'] : null;
    String? selectedMapel = isEdit ? jadwal['mata_pelajaran'] : null;
    
    final ruangController = TextEditingController(text: isEdit ? (jadwal['ruang_kelas'] ?? 'Lt. 2 - R. 05') : 'Lt. 2 - R. 05');
    String selectedSemester = isEdit ? (jadwal['semester'] ?? 'Ganjil') : 'Ganjil';
    
    DateTime now = DateTime.now();
    int year = now.month >= 7 ? now.year : now.year - 1;
    final tahunController = TextEditingController(text: isEdit ? (jadwal['tahun_ajaran'] ?? '$year/${year+1}') : '$year/${year+1}');

    bool isIstirahat = isEdit && (selectedMapel?.toLowerCase().contains('istirahat') ?? false) || (selectedMapel?.toLowerCase().contains('ishoma') ?? false);
    String typeIstirahat = isIstirahat ? (selectedMapel ?? 'Istirahat 1') : 'Istirahat 1';

    List<String> currentMapelList = [];
    if (selectedGuru != null && selectedGuru != '-') currentMapelList = List.from(_dynamicGuruMapel[selectedGuru] ?? []);

    if (isEdit) {
      if (selectedKelas != null && !_kelasList.contains(selectedKelas)) _kelasList.add(selectedKelas!);
      if (selectedGuru != null && selectedGuru != '-' && !_guruList.contains(selectedGuru)) _guruList.add(selectedGuru!);
      if (selectedMapel != null && !isIstirahat && !currentMapelList.contains(selectedMapel)) currentMapelList.add(selectedMapel!);
    }

    TimeOfDay? jamMulai = isEdit && jadwal['jam_mulai'] != null ? TimeOfDay(hour: int.parse(jadwal['jam_mulai'].split(':')[0]), minute: int.parse(jadwal['jam_mulai'].split(':')[1])) : null;
    TimeOfDay? jamSelesai = isEdit && jadwal['jam_selesai'] != null ? TimeOfDay(hour: int.parse(jadwal['jam_selesai'].split(':')[0]), minute: int.parse(jadwal['jam_selesai'].split(':')[1])) : null;

    showDialog(
      context: context, barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Text(isEdit ? 'Edit Jadwal' : 'Tambah Jadwal Baru', style: const TextStyle(fontWeight: FontWeight.bold)),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), decoration: BoxDecoration(color: isIstirahat ? Colors.orange.shade50 : Colors.grey.shade100, borderRadius: BorderRadius.circular(8), border: Border.all(color: isIstirahat ? Colors.orange : Colors.grey.shade300)),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(children: [Icon(Icons.fastfood, color: isIstirahat ? Colors.orange : Colors.grey, size: 18), const SizedBox(width: 8), Text('Ini Jam Istirahat?', style: TextStyle(fontWeight: FontWeight.bold, color: isIstirahat ? Colors.orange.shade900 : Colors.grey.shade700))]),
                          Switch(
                            value: isIstirahat, activeColor: Colors.orange,
                            onChanged: (val) {
                              setDialogState(() {
                                isIstirahat = val;
                                if (val) { selectedGuru = '-'; selectedMapel = typeIstirahat; } 
                                else { selectedGuru = null; selectedMapel = null; }
                              });
                            }
                          )
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    Row(
                      children: [
                        Expanded(child: DropdownButtonFormField<String>(value: selectedHari, items: _hariList.map((h) => DropdownMenuItem(value: h, child: Text(h))).toList(), onChanged: (val) => setDialogState(() => selectedHari = val), decoration: const InputDecoration(labelText: 'Hari', border: OutlineInputBorder()))),
                        const SizedBox(width: 12),
                        Expanded(child: DropdownButtonFormField<String>(value: selectedKelas, items: _kelasList.map((k) => DropdownMenuItem(value: k, child: Text(k))).toList(), onChanged: (val) => setDialogState(() => selectedKelas = val), decoration: const InputDecoration(labelText: 'Kelas Target', border: OutlineInputBorder()))),
                      ],
                    ),
                    const SizedBox(height: 12),

                    Row(
                      children: [
                        Expanded(flex: 3, child: TextField(controller: ruangController, decoration: const InputDecoration(labelText: 'Ruang Kelas', border: OutlineInputBorder(), hintText: 'Lt. 2 - R. 05'))),
                        const SizedBox(width: 12),
                        Expanded(flex: 2, child: DropdownButtonFormField<String>(value: selectedSemester, items: ['Ganjil', 'Genap'].map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(), onChanged: (val) => setDialogState(() => selectedSemester = val!), decoration: const InputDecoration(labelText: 'Semester', border: OutlineInputBorder()))),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(controller: tahunController, decoration: const InputDecoration(labelText: 'Tahun Ajaran', border: OutlineInputBorder(), hintText: '2025/2026')),
                    const SizedBox(height: 12),

                    if (isIstirahat)
                      DropdownButtonFormField<String>(
                        value: typeIstirahat, items: ['Istirahat 1', 'Istirahat 2', 'Ishoma'].map((i) => DropdownMenuItem(value: i, child: Text(i))).toList(),
                        onChanged: (val) => setDialogState(() { typeIstirahat = val!; selectedMapel = val; }), decoration: const InputDecoration(labelText: 'Pilih Sesi Istirahat', border: OutlineInputBorder()),
                      )
                    else ...[
                      DropdownButtonFormField<String>(
                        value: selectedGuru, hint: Text(_guruList.isEmpty ? 'Tidak ada data guru' : 'Pilih Guru Pengampu'),
                        items: _guruList.map((g) => DropdownMenuItem(value: g, child: Text(g))).toList(),
                        onChanged: (val) {
                          setDialogState(() {
                            selectedGuru = val; selectedMapel = null; 
                            currentMapelList = (val != null && _dynamicGuruMapel.containsKey(val)) ? List.from(_dynamicGuruMapel[val]!) : [];
                          });
                        }, decoration: const InputDecoration(labelText: 'Guru Pengampu', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: selectedMapel, hint: Text(selectedGuru == null ? 'Pilih Guru Dulu' : (currentMapelList.isEmpty ? 'Guru ini belum punya mapel' : 'Pilih Mata Pelajaran')),
                        items: (selectedGuru == null || currentMapelList.isEmpty) ? null : currentMapelList.map((m) => DropdownMenuItem(value: m, child: Text(m.toUpperCase()))).toList(),
                        onChanged: (selectedGuru == null || currentMapelList.isEmpty) ? null : (val) => setDialogState(() => selectedMapel = val),
                        decoration: InputDecoration(labelText: 'Mata Pelajaran', border: const OutlineInputBorder(), filled: (selectedGuru == null || currentMapelList.isEmpty), fillColor: (selectedGuru == null || currentMapelList.isEmpty) ? Colors.grey.shade200 : Colors.white),
                      ),
                    ],
                    
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(child: ElevatedButton.icon(style: ElevatedButton.styleFrom(backgroundColor: Colors.blue.shade50, foregroundColor: Colors.blue.shade900, padding: const EdgeInsets.symmetric(vertical: 12)), onPressed: () async { final time = await showTimePicker(context: context, initialTime: jamMulai ?? const TimeOfDay(hour: 7, minute: 0)); if (time != null) setDialogState(() => jamMulai = time); }, icon: const Icon(Icons.access_time), label: Text(jamMulai == null ? 'Jam Mulai' : '${jamMulai!.hour.toString().padLeft(2, '0')}:${jamMulai!.minute.toString().padLeft(2, '0')}'))),
                        const SizedBox(width: 12),
                        Expanded(child: ElevatedButton.icon(style: ElevatedButton.styleFrom(backgroundColor: Colors.orange.shade50, foregroundColor: Colors.orange.shade900, padding: const EdgeInsets.symmetric(vertical: 12)), onPressed: () async { final time = await showTimePicker(context: context, initialTime: jamSelesai ?? const TimeOfDay(hour: 8, minute: 30)); if (time != null) setDialogState(() => jamSelesai = time); }, icon: const Icon(Icons.access_time_filled), label: Text(jamSelesai == null ? 'Jam Selesai' : '${jamSelesai!.hour.toString().padLeft(2, '0')}:${jamSelesai!.minute.toString().padLeft(2, '0')}'))),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal', style: TextStyle(color: Colors.grey))),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.blue.shade900),
                  onPressed: () async {
                    if (selectedHari == null || selectedKelas == null || selectedMapel == null || jamMulai == null || jamSelesai == null) {
                      PopupService.show(context, 'Harap lengkapi semua Pilihan dan Waktu!', isSuccess: false, judul: 'Peringatan'); 
                      return;
                    }
                    final formatMulai = '${jamMulai!.hour.toString().padLeft(2, '0')}:${jamMulai!.minute.toString().padLeft(2, '0')}:00';
                    final formatSelesai = '${jamSelesai!.hour.toString().padLeft(2, '0')}:${jamSelesai!.minute.toString().padLeft(2, '0')}:00';

                    final errorBentrok = _cekBentrokJadwal(
                      hari: selectedHari!,
                      kelasTarget: selectedKelas!,
                      guru: isIstirahat ? '-' : selectedGuru!,
                      mulai: formatMulai,
                      selesai: formatSelesai,
                      currentJadwalId: isEdit ? jadwal['id'] : null,
                    );

                    if (errorBentrok != null) {
                      PopupService.show(context, errorBentrok, isSuccess: false, judul: 'Jadwal Bentrok Terdeteksi!');
                      return;
                    }

                    try {
                      final data = {
                        'hari': selectedHari, 'kelas': selectedKelas, 'mata_pelajaran': selectedMapel, 'guru_pengampu': isIstirahat ? '-' : selectedGuru, 'jam_mulai': formatMulai, 'jam_selesai': formatSelesai,
                        'ruang_kelas': ruangController.text.trim(), 'semester': selectedSemester, 'tahun_ajaran': tahunController.text.trim()
                      };
                      
                      if (isEdit) await _supabase.from('jadwal').update(data).eq('id', jadwal['id']);
                      else await _supabase.from('jadwal').insert(data);
                      
                      Navigator.pop(context); _fetchJadwal(); 
                      if (mounted) PopupService.show(context, 'Jadwal berhasil disimpan!', isSuccess: true);
                    } catch (e) { 
                      if (mounted) PopupService.show(context, 'Error: $e', isSuccess: false, judul: 'Gagal'); 
                    }
                  },
                  child: const Text('Simpan Jadwal', style: TextStyle(color: Colors.white)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _hapusJadwal(dynamic id) {
    if (_currentUserRole.contains('kepsek')) return; 
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Hapus Jadwal"), content: const Text("Apakah Anda yakin ingin menghapus jadwal ini?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("Batal")),
          TextButton(
            onPressed: () async { 
              Navigator.pop(context);
              try { 
                await _supabase.from('jadwal').delete().eq('id', id); 
                _fetchJadwal(); 
                if (mounted) PopupService.show(context, 'Jadwal berhasil dihapus', isSuccess: true); 
              } 
              catch (e) { 
                if (mounted) PopupService.show(context, 'Gagal menghapus: $e', isSuccess: false, judul: 'Gagal'); 
              }
            }, 
            child: const Text("Hapus", style: TextStyle(color: Colors.red))
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    bool isKepsek = _currentUserRole.contains('kepsek');

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(title: const Text('Manajemen Jadwal Real-Time', style: TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.bold)), backgroundColor: Colors.white, elevation: 1, iconTheme: const IconThemeData(color: Colors.black)),
      // 🔥 FAB dihapus karena tombol tambah sudah dipindah ke sebelah hari
      body: _isLoading 
        ? const Center(child: CircularProgressIndicator()) 
        : Column(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
                ),
                child: DropdownButtonFormField<String>(
                  value: _selectedPeriode,
                  isExpanded: true,
                  icon: const Icon(Icons.history_edu_rounded, color: Color(0xFF1E40AF)),
                  decoration: InputDecoration(
                    labelText: 'Pilih Periode / Histori Jadwal',
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.blue.shade100, width: 1.5)),
                    focusedBorder: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)), borderSide: BorderSide(color: Color(0xFF1E40AF), width: 2)),
                  ),
                  items: _daftarPeriodeHistori.map((p) => DropdownMenuItem(
                    value: p,
                    child: Text(p, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF1E293B))),
                  )).toList(),
                  onChanged: (val) {
                    if (val != null && val != _selectedPeriode) {
                      setState(() => _selectedPeriode = val);
                      _filterJadwalLokal(val);
                    }
                  },
                ),
              ),
              
              Expanded(
                child: _jadwalTerpilih.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.event_busy_rounded, size: 60, color: Colors.grey.shade400),
                            const SizedBox(height: 16),
                            Text('Belum ada jadwal / riwayat\npada \n$_selectedPeriode.', textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey, fontSize: 14, height: 1.5)),
                          ],
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(16), 
                        itemCount: _kelasList.length,
                        itemBuilder: (context, index) {
                          String kelasTujuan = _kelasList[index];
                          List<dynamic> jadwalKelasIni = _jadwalTerpilih.where((j) => j['kelas'] == kelasTujuan).toList();
                          
                          if (jadwalKelasIni.isEmpty) return const SizedBox.shrink();

                          return Card(
                            elevation: 2, margin: const EdgeInsets.only(bottom: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            child: ExpansionTile(
                              title: Text(kelasTujuan, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.blue.shade900)),
                              leading: Icon(Icons.folder_shared_rounded, color: Colors.blue.shade700, size: 32),
                              children: _hariList.map((hariTujuan) {
                                List<dynamic> jadwalHariIni = jadwalKelasIni.where((j) => j['hari'] == hariTujuan).toList();
                                
                                // 🔥 TOMBOL TAMBAH DIPINDAHKAN KE SINI
                                return ExpansionTile(
                                  title: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(hariTujuan, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black87)),
                                      if (!isKepsek)
                                        TextButton.icon(
                                          style: TextButton.styleFrom(
                                            foregroundColor: Colors.blue.shade900,
                                            backgroundColor: Colors.blue.shade50,
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                            minimumSize: Size.zero,
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))
                                          ),
                                          icon: const Icon(Icons.add_circle_outline, size: 16),
                                          label: const Text('Tambah', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                          onPressed: () => _showFormDialog(defaultKelas: kelasTujuan, defaultHari: hariTujuan),
                                        ),
                                    ],
                                  ), 
                                  leading: const Icon(Icons.calendar_today_rounded, color: Colors.orange), 
                                  backgroundColor: Colors.grey.shade50,
                                  children: jadwalHariIni.isEmpty 
                                    ? [const Padding(padding: EdgeInsets.all(16.0), child: Text('Jadwal Kosong', style: TextStyle(color: Colors.grey, fontStyle: FontStyle.italic)))]
                                    : jadwalHariIni.map((jadwal) {
                                      final jamMulai = jadwal['jam_mulai'] != null && jadwal['jam_mulai'].toString().length >= 5 ? jadwal['jam_mulai'].toString().substring(0, 5) : '00:00';
                                      final jamSelesai = jadwal['jam_selesai'] != null && jadwal['jam_selesai'].toString().length >= 5 ? jadwal['jam_selesai'].toString().substring(0, 5) : '00:00';
                                      
                                      final mapel = (jadwal['mata_pelajaran'] ?? '-').toString().toUpperCase();
                                      final ruang = (jadwal['ruang_kelas'] ?? 'R. 101').toString();
                                      bool isIstirahat = mapel.contains('ISTIRAHAT') || mapel.contains('ISHOMA');

                                      return Container(
                                        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                                        decoration: BoxDecoration(color: isIstirahat ? Colors.orange.shade50 : Colors.white, border: Border(left: BorderSide(color: isIstirahat ? Colors.orange : Colors.blue.shade900, width: 4)), boxShadow: [BoxShadow(color: Colors.grey.shade200, blurRadius: 2, offset: const Offset(0, 1))]),
                                        child: ListTile(
                                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                          title: Text(mapel, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: isIstirahat ? Colors.orange.shade900 : Colors.black)),
                                          subtitle: isIstirahat ? Text('$jamMulai - $jamSelesai WIB', style: TextStyle(color: Colors.orange.shade800, fontWeight: FontWeight.w600, fontSize: 12)) : Padding(padding: const EdgeInsets.only(top: 4), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Guru: ${jadwal['guru_pengampu']} | Ruang: $ruang', style: TextStyle(color: Colors.grey.shade800, fontWeight: FontWeight.w500)), const SizedBox(height: 2), Text('Waktu: $jamMulai - $jamSelesai WIB (${jadwal['semester'] ?? "Ganjil"})', style: const TextStyle(color: Colors.blue, fontWeight: FontWeight.w600))])),
                                          trailing: isKepsek 
                                              ? null 
                                              : Row(mainAxisSize: MainAxisSize.min, children: [
                                                  IconButton(icon: const Icon(Icons.edit, color: Colors.orange, size: 20), onPressed: () => _showFormDialog(jadwal: jadwal)), 
                                                  IconButton(icon: const Icon(Icons.delete, color: Colors.red, size: 20), onPressed: () => _hapusJadwal(jadwal['id']))
                                                ]),
                                        ),
                                      );
                                    }).toList(),
                                );
                              }).toList(),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
    );
  }
}