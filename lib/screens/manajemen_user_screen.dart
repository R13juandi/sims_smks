import 'dart:io';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:image_picker/image_picker.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import '../services/face_recognition_service.dart';
import '../services/popup_service.dart'; 
import 'tambah_user_screen.dart';

class ManajemenUserScreen extends StatefulWidget {
  const ManajemenUserScreen({super.key});

  @override
  State<ManajemenUserScreen> createState() => _ManajemenUserScreenState();
}

class _ManajemenUserScreenState extends State<ManajemenUserScreen> with TickerProviderStateMixin {
  final _supabase = Supabase.instance.client;
  bool _isLoading = true;
  List<Map<String, dynamic>> _users = [];
  String _searchQuery = '';

  TabController? _tabController;
  bool _isKepsek = false;
  bool _isTataUsaha = false;
  bool _isUpdatingFace = false;

  // 🔥 Filter dropdown Kelas untuk tab Siswa (menggantikan folder)
  String _filterKelas = 'Semua';

  @override
  void initState() {
    super.initState();
    _fetchUsersAndRole();
  }

  Future<void> _fetchUsersAndRole() async {
    setState(() => _isLoading = true);
    try {
      final currentUser = _supabase.auth.currentUser;
      final myProfile = await _supabase.from('profiles').select('role').eq('id', currentUser!.id).single();
      
      bool isKepsekLogin = myProfile['role'] == 'kepsek';
      bool isTataUsahaLogin = myProfile['role'] == 'tata_usaha';

      final res = await _supabase.from('profiles').select('*').order('full_name', ascending: true);
      
      if (mounted) {
        setState(() {
          _isKepsek = isKepsekLogin;
          _isTataUsaha = isTataUsahaLogin;
          _tabController = TabController(length: _isKepsek ? 2 : 3, vsync: this);
          _tabController!.addListener(() {
            if (mounted) setState(() {}); // 🔥 supaya baris pencarian+dropdown ikut update saat pindah tab
          });
          _users = List<Map<String, dynamic>>.from(res);
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        PopupService.show(context, 'Gagal memuat data: $e', isSuccess: false, judul: 'Terjadi Kesalahan');
      }
    }
  }

  // =========================================================================
  // 🔥 REKAYASA SISTEM: PENDAFTARAN WAJAH MENYUSUL (DEFERRED ENROLLMENT)
  // =========================================================================
  Future<void> _updateWajahSiswaMenyusul(String userId, String namaSiswa, {String fotoProfilLama = ''}) async {
    setState(() => _isUpdatingFace = true);
    final detector = FaceDetector(options: FaceDetectorOptions(performanceMode: FaceDetectorMode.accurate));
    
    try {
      await FaceRecognitionService.instance.init();
      final picker = ImagePicker();

      // 🔥 PENDAFTARAN WAJAH 3 FOTO — dirata-rata jadi satu baseline yang lebih
      // stabil, tahan variasi pencahayaan/sudut/ekspresi saat presensi harian.
      final List<String> instruksi = [
        'Foto 1 dari 3: minta $namaSiswa hadap lurus ke kamera',
        'Foto 2 dari 3: tetap hadap kamera, sedikit senyum',
        'Foto 3 dari 3: hadap kamera, coba miringkan wajah sedikit',
      ];
      final List<List<double>> semuaEmbedding = [];
      XFile? fotoUntukProfil;

      for (int i = 0; i < 3; i++) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(instruksi[i]), backgroundColor: Colors.blue));
        }

        final foto = await picker.pickImage(source: ImageSource.camera, preferredCameraDevice: CameraDevice.front, imageQuality: 60);

        if (foto == null) {
          if (mounted) PopupService.show(context, 'Pengambilan foto dibatalkan.', isSuccess: false, judul: 'Batal');
          return;
        }

        if (i == 0) fotoUntukProfil = foto;

        final inputImage = InputImage.fromFilePath(foto.path);
        final faces = await detector.processImage(inputImage);

        if (faces.isEmpty) throw 'Wajah tidak terdeteksi pada foto ke-${i + 1}, ulangi pengambilan foto.';
        if (faces.length > 1) throw 'Terdeteksi lebih dari 1 wajah pada foto ke-${i + 1}. Pastikan hanya $namaSiswa di depan kamera.';

        final embedding = await FaceRecognitionService.instance.getEmbedding(File(foto.path), faces.first);
        if (embedding == null) throw 'Gagal mengekstraksi vektor wajah pada foto ke-${i + 1}, coba ulangi.';

        semuaEmbedding.add(embedding);
      }

      final embeddingRataRata = FaceRecognitionService.instance.averageEmbeddings(semuaEmbedding);
      final encodedString = FaceRecognitionService.instance.encodeEmbedding(embeddingRataRata);

      Map<String, dynamic> updates = {'face_baseline': encodedString};

      // 🔥 Kalau siswa ini belum punya foto profil sama sekali, otomatis isi
      // dari foto pertama pendaftaran wajah (hadap lurus) — hemat langkah manual.
      if (fotoProfilLama.isEmpty && fotoUntukProfil != null) {
        try {
          final ext = fotoUntukProfil.path.split('.').last;
          final namaFile = 'PROFIL_${userId}_${DateTime.now().millisecondsSinceEpoch}.$ext';
          await _supabase.storage.from('foto_profil').upload(namaFile, File(fotoUntukProfil.path));
          updates['foto_profil'] = _supabase.storage.from('foto_profil').getPublicUrl(namaFile);
        } catch (e) {
          debugPrint('Gagal upload foto profil otomatis: $e');
        }
      }
      
      await _supabase.from('profiles').update(updates).eq('id', userId);
      
      if (!mounted) return;
      Navigator.pop(context); // Tutup dialog edit
      _fetchUsersAndRole(); // Refresh tabel data
      
      PopupService.show(
        context, 
        'Biometrik wajah untuk $namaSiswa sukses didaftarkan dari 3 foto dan diaktifkan!', 
        isSuccess: true, 
        judul: 'Biometrik Aktif'
      );
    } catch (e) {
      if (mounted) PopupService.show(context, 'Gagal mendaftarkan wajah: $e', isSuccess: false, judul: 'Gagal');
    } finally {
      detector.close();
      if (mounted) setState(() => _isUpdatingFace = false);
    }
  }

  void _bukaDialogDetail(Map<String, dynamic> user) {
    bool isSiswa = user['role'] == 'siswa';
    String fotoProfil = user['foto_profil'] ?? ''; // 🔥 POIN 1 FOTO PROFIL
    String tglLahir = user['tanggal_lahir'] ?? '-';
    
    if (tglLahir != '-') {
      try { tglLahir = DateFormat('dd MMMM yyyy').format(DateTime.parse(tglLahir)); } catch (_) {}
    }

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: Colors.blue.shade50, 
                backgroundImage: fotoProfil.isNotEmpty ? NetworkImage(fotoProfil) : null,
                child: fotoProfil.isEmpty ? Icon(isSiswa ? Icons.school : Icons.badge, color: Colors.blue.shade900) : null,
              ),
              const SizedBox(width: 16),
              Expanded(child: Text('Detail Pengguna', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.blue.shade900))),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 12),
                _buildInfoRow('Nama Lengkap', user['full_name']),
                _buildInfoRow('Email Akun', user['email']),
                _buildInfoRow('Role / Jabatan', user['role'].toString().toUpperCase()),
                const Divider(height: 24),
                
                if (isSiswa) ...[
                  _buildInfoRow('Kelas Aktif', user['kelas']),
                  _buildInfoRow('NISN', user['nisn']),
                  _buildInfoRow('NIPD', user['nipd']),
                  _buildInfoRow('Status Biometrik', user['face_baseline'] != null ? 'TERDAFTAR (SIAP ABSEN)' : 'KOSONG / BELUM TERDAFTAR'),
                ] else ...[
                  _buildInfoRow('NIP', user['nip']),
                  _buildInfoRow('Mata Pelajaran', (user['mapel'] as List<dynamic>?)?.join(', ') ?? user['mata_pelajaran']),
                  _buildInfoRow('Kelas Mengajar', (user['kelas_mengajar'] as List<dynamic>?)?.join(', ')),
                ],
                
                const Divider(height: 24),
                _buildInfoRow('Jenis Kelamin', user['jenis_kelamin']),
                _buildInfoRow('Tempat, Tgl Lahir', '${user['tempat_lahir'] ?? '-'}, $tglLahir'),
                _buildInfoRow('Agama', user['agama']),
                _buildInfoRow('Nomor HP', user['nomor_hp']),
                _buildInfoRow('NIK', user['nik']),
                _buildInfoRow('Alamat Domisili', user['alamat']),
              ],
            ),
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.blue.shade900, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), padding: const EdgeInsets.symmetric(horizontal: 20)),
              onPressed: () => Navigator.pop(context),
              child: const Text('Tutup', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        );
      }
    );
  }

  Widget _buildInfoRow(String label, String? value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(value != null && value.isNotEmpty ? value : '-', style: const TextStyle(fontSize: 14, color: Colors.black87, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  void _bukaDialogEdit(Map<String, dynamic> user) {
    bool isSiswa = user['role'] == 'siswa';

    final nameCtrl = TextEditingController(text: user['full_name']);
    final hpCtrl = TextEditingController(text: user['nomor_hp']);
    final alamatCtrl = TextEditingController(text: user['alamat']);
    final nikCtrl = TextEditingController(text: user['nik']);
    final tempatLahirCtrl = TextEditingController(text: user['tempat_lahir']);
    final tglLahirCtrl = TextEditingController(text: user['tanggal_lahir']);
    final passwordCtrl = TextEditingController();

    final nisnCtrl = TextEditingController(text: user['nisn']);
    final nipdCtrl = TextEditingController(text: user['nipd']);
    final nipCtrl = TextEditingController(text: user['nip']);
    
    String mapelStr = (user['mapel'] as List<dynamic>?)?.join(', ') ?? '';
    String kelasMengajarStr = (user['kelas_mengajar'] as List<dynamic>?)?.join(', ') ?? '';
    final mapelCtrl = TextEditingController(text: mapelStr);
    final kelasMengajarCtrl = TextEditingController(text: kelasMengajarStr);

    String selectedRole = user['role'] ?? 'siswa';
    String? selectedJK = user['jenis_kelamin'];
    String? selectedAgama = user['agama'];
    String? selectedKelasSiswa = user['kelas'];
    String aksiKenaikanKelas = 'tetap'; // 'tetap' | 'naik' | 'lulus'

    final List<String> listRole = ['siswa', 'guru', 'tata_usaha', 'admin', 'kepsek'];
    final List<String> listAgama = ['Islam', 'Kristen', 'Katolik', 'Hindu', 'Buddha', 'Khonghucu'];
    final List<String> listJK = ['Laki-laki', 'Perempuan'];
    final List<String> listKelasTersedia = ['X TKJ', 'XI TKJ', 'XII TKJ']; 
    
    String fotoProfilLama = user['foto_profil'] ?? '';
    XFile? fotoProfilBaru;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: Text('Edit Data: ${user['full_name']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              content: SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 🔥 SEKSI UPLOAD FOTO PROFIL
                      Center(
                        child: Column(
                          children: [
                            GestureDetector(
                              onTap: () async {
                                final picker = ImagePicker();
                                final foto = await picker.pickImage(source: ImageSource.gallery, imageQuality: 50);
                                if (foto != null) {
                                  setStateDialog(() => fotoProfilBaru = foto);
                                }
                              },
                              child: Stack(
                                alignment: Alignment.bottomRight,
                                children: [
                                  CircleAvatar(
                                    radius: 50,
                                    backgroundColor: Colors.blue.shade50,
                                    backgroundImage: fotoProfilBaru != null 
                                      ? FileImage(File(fotoProfilBaru!.path)) 
                                      : (fotoProfilLama.isNotEmpty ? NetworkImage(fotoProfilLama) : null) as ImageProvider?,
                                    child: (fotoProfilBaru == null && fotoProfilLama.isEmpty) ? Icon(Icons.person, size: 50, color: Colors.blue.shade200) : null,
                                  ),
                                  Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(color: const Color(0xFF1E40AF), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                                    child: const Icon(Icons.camera_alt, color: Colors.white, size: 16),
                                  )
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text('Ubah Foto Profil', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),

                      _buildHeaderSection('Keamanan Akun'),
                      TextField(
                        controller: passwordCtrl, obscureText: true,
                        decoration: const InputDecoration(labelText: 'Reset Password (Kosongkan jika tidak diganti)', border: OutlineInputBorder(), hintText: 'Masukkan sandi baru...'),
                      ),
                      const SizedBox(height: 16),

                      // 🔥 INDIKATOR & TOMBOL UPDATE BIOMETRIK WAJAH KHUSUS SISWA
                      if (isSiswa) ...[
                        _buildHeaderSection('Biometrik Wajah (CNN Baseline)'),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: user['face_baseline'] != null ? Colors.green.shade50 : Colors.orange.shade50,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: user['face_baseline'] != null ? Colors.green : Colors.orange),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    user['face_baseline'] != null ? Icons.check_circle : Icons.warning_amber_rounded,
                                    color: user['face_baseline'] != null ? Colors.green : Colors.orange,
                                    size: 24,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      user['face_baseline'] != null 
                                          ? 'Biometrik Wajah Aktif' 
                                          : 'Wajah Belum Terdaftar!',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: user['face_baseline'] != null ? Colors.green.shade800 : Colors.orange.shade800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                user['face_baseline'] != null 
                                    ? 'Siswa sudah dapat melakukan presensi Smart Scan.' 
                                    : 'Siswa ditolak akses absen hingga wajahnya didaftarkan.',
                                style: const TextStyle(fontSize: 12, color: Colors.blueGrey),
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF1E40AF),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  ),
                                  onPressed: _isUpdatingFace 
                                      ? null 
                                      : () => _updateWajahSiswaMenyusul(user['id'], user['full_name'] ?? 'Siswa', fotoProfilLama: (user['foto_profil'] ?? '').toString()),
                                  icon: _isUpdatingFace 
                                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                      : const Icon(Icons.camera_alt_rounded, size: 18),
                                  label: Text(
                                    user['face_baseline'] != null ? 'Perbarui Wajah Siswa Ini' : 'Daftarkan Wajah Sekarang',
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      _buildHeaderSection('Data Pribadi'),
                      _buildTextField('Nama Lengkap', nameCtrl),
                      _buildTextField('NIK', nikCtrl, isNumber: true),
                      _buildTextField('Nomor HP', hpCtrl, isNumber: true),
                      _buildTextField('Tempat Lahir', tempatLahirCtrl),
                      _buildTextField('Tanggal Lahir (YYYY-MM-DD)', tglLahirCtrl),
                      _buildTextField('Alamat Domisili', alamatCtrl, maxLines: 2),

                      DropdownButtonFormField<String>(
                        value: listJK.contains(selectedJK) ? selectedJK : null, decoration: const InputDecoration(labelText: 'Jenis Kelamin', border: OutlineInputBorder()),
                        items: listJK.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(), onChanged: (v) => setStateDialog(() => selectedJK = v),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: listAgama.contains(selectedAgama) ? selectedAgama : null, decoration: const InputDecoration(labelText: 'Agama', border: OutlineInputBorder()),
                        items: listAgama.map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(), onChanged: (v) => setStateDialog(() => selectedAgama = v),
                      ),
                      const SizedBox(height: 16),

                      _buildHeaderSection('Data Akademik & Hak Akses'),
                      DropdownButtonFormField<String>(
                        value: listRole.contains(selectedRole) ? selectedRole : null, decoration: const InputDecoration(labelText: 'Role / Jabatan', border: OutlineInputBorder()),
                        items: listRole.map((e) => DropdownMenuItem(value: e, child: Text(e.toUpperCase()))).toList(),
                        onChanged: isSiswa ? null : (v) => setStateDialog(() => selectedRole = v!),
                      ),
                      if (isSiswa) const Padding(padding: EdgeInsets.only(top: 4, bottom: 12), child: Text('*Akun Siswa tidak dapat diubah rolenya', style: TextStyle(color: Colors.red, fontSize: 11))),
                      const SizedBox(height: 12),

                      if (selectedRole == 'siswa') ...[
                        _buildTextField('NISN', nisnCtrl, isNumber: true),
                        _buildTextField('NIPD', nipdCtrl, isNumber: true),
                        const Padding(padding: EdgeInsets.only(bottom: 6), child: Align(alignment: Alignment.centerLeft, child: Text('Kelas Aktif Sekarang', style: TextStyle(fontSize: 11, color: Colors.grey)))),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(12)),
                          child: Text(selectedKelasSiswa ?? '-', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                        ),
                        const SizedBox(height: 14),
                        _buildOpsiKenaikanKelas(selectedKelasSiswa, aksiKenaikanKelas, (v) => setStateDialog(() => aksiKenaikanKelas = v)),
                        const SizedBox(height: 8),
                      ],

                      if (selectedRole != 'siswa') ...[
                        _buildTextField('NIP (Opsional)', nipCtrl, isNumber: true),
                        _buildTextField('Mata Pelajaran', mapelCtrl, hint: 'Cth: Matematika, B. Inggris (Pisahkan dgn koma)'),
                        _buildTextField('Kelas Mengajar', kelasMengajarCtrl, hint: 'Cth: X TKJ, XI TKJ (Pisahkan dgn koma)'),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal', style: TextStyle(color: Colors.grey))),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.blue.shade900, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), padding: const EdgeInsets.symmetric(horizontal: 16)),
                  onPressed: () async {
                    Navigator.pop(context);

                    // 🔥 Terapkan hasil pilihan Kenaikan Kelas ke kelas yang akan disimpan
                    String? kelasFinal = selectedKelasSiswa;
                    if (isSiswa && aksiKenaikanKelas == 'naik') {
                      kelasFinal = _kelasTingkatBerikutnya(selectedKelasSiswa) ?? selectedKelasSiswa;
                    }

                    if (isSiswa && aksiKenaikanKelas == 'lulus') {
                      // Jalur KELULUSAN: simpan biodata dulu, baru proses luluskan (masuk Buku Induk Alumni)
                      await _prosesUpdateUser(
                        userId: user['id'], roleAsliSiswa: isSiswa, name: nameCtrl.text, hp: hpCtrl.text, alamat: alamatCtrl.text, nik: nikCtrl.text,
                        tmptLahir: tempatLahirCtrl.text, tglLahir: tglLahirCtrl.text, jk: selectedJK, agama: selectedAgama, roleBaru: selectedRole,
                        nisn: nisnCtrl.text, nipd: nipdCtrl.text, kelasSiswa: kelasFinal, nip: nipCtrl.text, mapelStr: mapelCtrl.text, kelasMngjrStr: kelasMengajarCtrl.text, passwordBaru: passwordCtrl.text,
                        fotoBaru: fotoProfilBaru, tampilkanNotif: false,
                      );
                      await _luluskanSiswa(user['id'], nameCtrl.text.isEmpty ? (user['full_name'] ?? 'Siswa') : nameCtrl.text, kelasFinal ?? '-');
                      return;
                    }

                    _prosesUpdateUser(
                      userId: user['id'], roleAsliSiswa: isSiswa, name: nameCtrl.text, hp: hpCtrl.text, alamat: alamatCtrl.text, nik: nikCtrl.text,
                      tmptLahir: tempatLahirCtrl.text, tglLahir: tglLahirCtrl.text, jk: selectedJK, agama: selectedAgama, roleBaru: selectedRole,
                      nisn: nisnCtrl.text, nipd: nipdCtrl.text, kelasSiswa: kelasFinal, nip: nipCtrl.text, mapelStr: mapelCtrl.text, kelasMngjrStr: kelasMengajarCtrl.text, passwordBaru: passwordCtrl.text,
                      fotoBaru: fotoProfilBaru // 🔥 KIRIM DATA FOTO
                    );
                  },
                  child: const Text('Simpan Perubahan', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ],
            );
          },
        );
      }
    );
  }

  Widget _buildTextField(String label, TextEditingController ctrl, {bool isNumber = false, int maxLines = 1, String hint = ''}) {
    return Padding(padding: const EdgeInsets.only(bottom: 12), child: TextField(controller: ctrl, keyboardType: isNumber ? TextInputType.number : TextInputType.text, maxLines: maxLines, decoration: InputDecoration(labelText: label, hintText: hint, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))));
  }

  // 🔥 KENAIKAN KELAS PINTAR — opsi yang muncul menyesuaikan tingkat siswa saat ini:
  // X    -> Tetap di X, atau Naik ke XI
  // XI   -> Tetap di XI, atau Naik ke XII
  // XII  -> Tetap di XII, atau Luluskan (masuk Buku Induk Alumni)
  String? _kelasTingkatBerikutnya(String? kelasSekarang) {
    if (kelasSekarang == null || kelasSekarang.isEmpty) return null;
    final parts = kelasSekarang.split(' ');
    final tingkat = parts.first.toUpperCase();
    final jurusan = parts.length > 1 ? parts.sublist(1).join(' ') : '';
    switch (tingkat) {
      case 'X': return 'XI $jurusan'.trim();
      case 'XI': return 'XII $jurusan'.trim();
      default: return null; // XII tidak naik lagi, cuma bisa Lulus
    }
  }

  bool _isKelasXII(String? kelas) => (kelas ?? '').trim().toUpperCase().startsWith('XII');

  Widget _buildOpsiKenaikanKelas(String? kelasSekarang, String aksiTerpilih, void Function(String) onChanged) {
    final kelasBerikutnya = _kelasTingkatBerikutnya(kelasSekarang);
    final isXII = _isKelasXII(kelasSekarang);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(border: Border.all(color: Colors.blue.shade100), borderRadius: BorderRadius.circular(12), color: Colors.blue.shade50.withOpacity(0.4)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Kenaikan Kelas', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF0F172A))),
          const SizedBox(height: 6),
          RadioListTile<String>(
            dense: true, contentPadding: EdgeInsets.zero,
            title: Text('Tetap di $kelasSekarang', style: const TextStyle(fontSize: 13)),
            value: 'tetap', groupValue: aksiTerpilih, onChanged: (v) => onChanged(v!),
          ),
          if (!isXII && kelasBerikutnya != null)
            RadioListTile<String>(
              dense: true, contentPadding: EdgeInsets.zero,
              title: Text('Naik ke $kelasBerikutnya', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              value: 'naik', groupValue: aksiTerpilih, onChanged: (v) => onChanged(v!),
            ),
          if (isXII)
            RadioListTile<String>(
              dense: true, contentPadding: EdgeInsets.zero,
              activeColor: Colors.amber.shade800,
              title: const Text('Luluskan (masuk Buku Induk Alumni)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF92400E))),
              value: 'lulus', groupValue: aksiTerpilih, onChanged: (v) => onChanged(v!),
            ),
        ],
      ),
    );
  }

  Widget _buildHeaderSection(String title) {
    return Padding(padding: const EdgeInsets.only(top: 8, bottom: 16), child: Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.blue.shade900)));
  }

  Future<void> _prosesUpdateUser({
    required String userId, required bool roleAsliSiswa, required String name, required String hp,
    required String alamat, required String nik, required String tmptLahir, required String tglLahir,
    String? jk, String? agama, required String roleBaru, required String nisn, required String nipd, String? kelasSiswa,
    required String nip, required String mapelStr, required String kelasMngjrStr, required String passwordBaru,
    XFile? fotoBaru, // Menerima foto baru
    bool tampilkanNotif = true, // 🔥 dimatikan saat dipanggil dari alur Kelulusan, biar tidak dobel notifikasi
  }) async {
    setState(() => _isLoading = true);
    try {
      Map<String, dynamic> updates = {
        'full_name': name, 'nomor_hp': hp, 'alamat': alamat, 'nik': nik, 'tempat_lahir': tmptLahir, 'tanggal_lahir': tglLahir.isEmpty ? null : tglLahir, 'jenis_kelamin': jk, 'agama': agama,
      };

      // 🔥 JIKA ADA FOTO BARU, UPLOAD KE STORAGE SUPABASE DULU
      if (fotoBaru != null) {
        try {
          final ext = fotoBaru.path.split('.').last;
          final namaFile = 'PROFIL_${userId}_${DateTime.now().millisecondsSinceEpoch}.$ext';
          await _supabase.storage.from('foto_profil').upload(namaFile, File(fotoBaru.path));
          final urlFoto = _supabase.storage.from('foto_profil').getPublicUrl(namaFile);
          updates['foto_profil'] = urlFoto; // Simpan URL-nya ke Updates
        } catch (e) {
          debugPrint('Gagal upload foto: $e');
        }
      }

      if (roleAsliSiswa) {
        updates['nisn'] = nisn; updates['nipd'] = nipd; updates['kelas'] = kelasSiswa;
      } else {
        updates['role'] = roleBaru; updates['nip'] = nip;
        updates['mapel'] = mapelStr.isEmpty ? [] : mapelStr.split(',').map((e) => e.trim()).toList();
        updates['kelas_mengajar'] = kelasMngjrStr.isEmpty ? [] : kelasMngjrStr.split(',').map((e) => e.trim()).toList();
      }

      await _supabase.from('profiles').update(updates).eq('id', userId);

      if (passwordBaru.isNotEmpty) {
        try {
          await _supabase.rpc('admin_update_password', params: {'uid': userId, 'new_pass': passwordBaru});
          if (mounted && tampilkanNotif) PopupService.show(context, 'Biodata, Foto & Password berhasil diperbarui!', isSuccess: true);
        } catch (e) {
          if (mounted && tampilkanNotif) PopupService.show(context, 'Biodata & Foto diperbarui, TAPI gagal ubah password.', isSuccess: false, judul: 'Peringatan');
        }
      } else {
        if (mounted && tampilkanNotif) PopupService.show(context, 'Biodata & Foto berhasil diperbarui!', isSuccess: true);
      }
      if (tampilkanNotif) _fetchUsersAndRole();
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted && tampilkanNotif) PopupService.show(context, 'Gagal memperbarui: $e', isSuccess: false, judul: 'Terjadi Kesalahan');
    }
  }

  // 🔥 LULUSKAN SISWA — dipanggil saat opsi "Luluskan" dipilih di Kenaikan Kelas (kelas XII).
  // Mencatat riwayat kelas terakhir, menandai status Lulus, dan otomatis akan
  // muncul di menu Buku Induk Alumni.
  Future<void> _luluskanSiswa(String userId, String namaSiswa, String kelasTerakhir) async {
    try {
      String tahunAjaranAktif = '-';
      try {
        final pengaturan = await _supabase.from('pengaturan_sistem').select('tahun_ajaran_aktif').eq('id', 1).maybeSingle();
        tahunAjaranAktif = pengaturan?['tahun_ajaran_aktif']?.toString() ?? '-';
      } catch (_) {}

      if (tahunAjaranAktif != '-') {
        final existing = await _supabase
            .from('riwayat_kelas_siswa')
            .select('id')
            .eq('siswa_id', userId)
            .eq('tahun_ajaran', tahunAjaranAktif)
            .maybeSingle();
        if (existing == null) {
          await _supabase.from('riwayat_kelas_siswa').insert({'siswa_id': userId, 'kelas': kelasTerakhir, 'tahun_ajaran': tahunAjaranAktif});
        }
      }

      // 🔥 Tentukan tahun_lulus dari tahun akhir tahun_ajaran_aktif (mis. "2025/2026" -> "2026")
      String tahunLulus = DateTime.now().year.toString();
      if (tahunAjaranAktif != '-' && tahunAjaranAktif.contains('/')) {
        tahunLulus = tahunAjaranAktif.split('/').last;
      }

      await _supabase.from('profiles').update({'status': 'Lulus', 'status_aktif': false, 'tahun_lulus': tahunLulus}).eq('id', userId);

      if (!mounted) return;
      _fetchUsersAndRole();
      PopupService.show(
        context,
        '$namaSiswa berhasil diluluskan dan otomatis masuk ke Buku Induk Alumni!',
        isSuccess: true,
        judul: 'Kelulusan Berhasil',
      );
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) PopupService.show(context, 'Gagal meluluskan siswa: $e', isSuccess: false, judul: 'Terjadi Kesalahan');
    }
  }

  void _konfirmasiHapus(String id, String nama) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus Pengguna?'), content: Text('Anda yakin ingin menghapus data $nama? Aksi ini tidak dapat dibatalkan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(context);
              setState(() => _isLoading = true);
              try {
                await _supabase.from('profiles').delete().eq('id', id);
                _fetchUsersAndRole();
                if (mounted) PopupService.show(context, 'Pengguna berhasil dihapus', isSuccess: true);
              } catch (e) {
                setState(() => _isLoading = false);
                if (mounted) PopupService.show(context, 'Gagal menghapus pengguna.', isSuccess: false, judul: 'Gagal');
              }
            },
            child: const Text('Ya, Hapus', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    var filteredList = _users.where((u) {
      if (_searchQuery.isEmpty) return true;
      final nama = (u['full_name'] ?? '').toString().toLowerCase();
      final r = (u['role'] ?? '').toString().toLowerCase();
      final nisn = (u['nisn'] ?? '').toString().toLowerCase();
      final nik = (u['nik'] ?? '').toString().toLowerCase(); // 🔥 dulu diklaim di hint tapi belum dicek, sekarang benar dipakai
      return nama.contains(_searchQuery) || r.contains(_searchQuery) || nisn.contains(_searchQuery) || nik.contains(_searchQuery);
    }).toList();

    // 🔥 Siswa yang statusnya "Lulus" (alumni) TIDAK ditampilkan di sini —
    // khusus muncul di menu Buku Induk Alumni saja, sesuai instruksi.
    final listSiswa = filteredList.where((u) => u['role'] == 'siswa' && u['status'] != 'Lulus').toList();
    final listGuru = filteredList.where((u) => u['role'] == 'guru' || u['role'] == 'kepsek').toList();
    final listStaff = filteredList.where((u) => u['role'] == 'tata_usaha' || u['role'] == 'admin').toList();

    if (_tabController == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('Manajemen Pengguna', style: TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white, elevation: 0.5, iconTheme: const IconThemeData(color: Colors.black),
        bottom: TabBar(
          controller: _tabController, labelColor: Colors.blue.shade900, unselectedLabelColor: Colors.grey, indicatorColor: Colors.blue.shade900,
          tabs: [
            const Tab(text: 'Siswa'), 
            const Tab(text: 'Pendidik'), 
            if (!_isKepsek) const Tab(text: 'Staff & Admin')
          ],
        ),
      ),
      // 🔥 Tambah User (create akun baru role apapun) = eksklusif Admin (Tabel 4.19).
      // TU cuma boleh EDIT data siswa yang sudah ada, bukan membuat akun baru.
      floatingActionButton: (_isKepsek || _isTataUsaha) ? null : FloatingActionButton.extended(
        backgroundColor: Colors.blue.shade900, icon: const Icon(Icons.person_add, color: Colors.white),
        label: const Text('Tambah User', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        onPressed: () {
          Navigator.push(context, MaterialPageRoute(builder: (context) => const TambahUserScreen())).then((_) => _fetchUsersAndRole());
        },
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16), color: Colors.white,
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: 'Cari Nama, NISN, atau NIK...', prefixIcon: const Icon(Icons.search, color: Colors.grey, size: 20),
                      filled: true, fillColor: const Color(0xFFF1F5F9), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none), contentPadding: const EdgeInsets.symmetric(vertical: 0),
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
                  ),
                ),
                // 🔥 Dropdown "Pilih Kelas" cuma muncul di tab Siswa (index 0), disamping kolom cari, setengah-setengah
                if (_tabController != null && _tabController!.index == 0) ...[
                  const SizedBox(width: 10),
                  Expanded(child: _buildDropdownKelas(listSiswa)),
                ],
              ],
            ),
          ),
          Expanded(
            child: _isLoading ? const Center(child: CircularProgressIndicator())
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildSiswaList(listSiswa), 
                    // 🔥 Sesuai Tabel 4.19: CRUD lintas-role (Guru, Staff & Admin) itu
                    // eksklusif Admin. Tata Usaha hanya boleh edit data SISWA
                    // (instruksi dosen pembimbing), tab lain untuk TU jadi read-only.
                    _buildPegawaiList(listGuru, bisaEdit: !_isTataUsaha),
                    if (!_isKepsek) _buildPegawaiList(listStaff, bisaEdit: !_isTataUsaha),
                  ],
                ),
          ),
        ],
      ),
    );
  }

  // 🔥 Urutan tingkat yang benar (bukan alfabetis, karena "XI" < "XII" < "X" kalau diurutkan huruf biasa)
  int _urutanTingkat(String tingkat) {
    switch (tingkat.trim().toUpperCase()) {
      case 'X': return 1;
      case 'XI': return 2;
      case 'XII': return 3;
      default: return 99;
    }
  }

  Widget _buildDropdownKelas(List<Map<String, dynamic>> siswaData) {
    final semuaKelas = siswaData.map((s) => (s['kelas'] ?? '-').toString()).toSet().toList()
      ..sort((a, b) {
        final tA = _urutanTingkat(a.split(' ').first);
        final tB = _urutanTingkat(b.split(' ').first);
        if (tA != tB) return tA.compareTo(tB);
        return a.compareTo(b);
      });

    return DropdownButtonFormField<String>(
      value: semuaKelas.contains(_filterKelas) || _filterKelas == 'Semua' ? _filterKelas : 'Semua',
      isExpanded: true,
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.class_rounded, color: Colors.grey, size: 20),
        filled: true, fillColor: const Color(0xFFF1F5F9), contentPadding: const EdgeInsets.symmetric(horizontal: 8), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        isDense: true,
      ),
      items: ['Semua Kelas', ...semuaKelas].map((k) => DropdownMenuItem(value: k == 'Semua Kelas' ? 'Semua' : k, child: Text(k, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis))).toList(),
      onChanged: (val) {
        if (val == null) return;
        setState(() => _filterKelas = val);
      },
    );
  }

  Widget _buildSiswaList(List<Map<String, dynamic>> siswaData) {
    if (siswaData.isEmpty) return const Center(child: Text('Data siswa tidak ditemukan.', style: TextStyle(color: Colors.grey)));

    List<Map<String, dynamic>> hasilAkhir = _filterKelas == 'Semua'
        ? siswaData
        : siswaData.where((s) => (s['kelas'] ?? '-').toString() == _filterKelas).toList();

    // Kalau lagi mencari (search), abaikan filter dropdown, tampilkan hasil pencarian saja
    final bool sedangMencari = _searchQuery.isNotEmpty;

    return sedangMencari
        ? _buildSiswaFlatList(siswaData) // hasil pencarian: dari semua data, abaikan filter dropdown
        : (_filterKelas == 'Semua')
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.filter_alt_rounded, size: 48, color: Colors.grey.shade300),
                      const SizedBox(height: 12),
                      Text('Pilih Kelas di atas, atau gunakan pencarian\nuntuk menampilkan daftar siswa.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade500, fontSize: 13)),
                    ],
                  ),
                ),
              )
            : _buildSiswaFlatList(hasilAkhir);
  }

  Widget _buildSiswaFlatList(List<Map<String, dynamic>> data) {
    if (data.isEmpty) return const Center(child: Text('Tidak ada siswa yang cocok.', style: TextStyle(color: Colors.grey)));
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: data.length,
      itemBuilder: (context, index) => _buildSiswaTile(data[index]),
    );
  }

  Widget _buildSiswaTile(Map<String, dynamic> siswa) {
    String fotoProfil = siswa['foto_profil'] ?? '';
    return Card(
      elevation: 0, margin: const EdgeInsets.only(bottom: 10), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: Colors.grey.shade200)),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: CircleAvatar(
          radius: 20, backgroundColor: const Color(0xFFE6FFFA),
          backgroundImage: fotoProfil.isNotEmpty ? NetworkImage(fotoProfil) : null,
          child: fotoProfil.isEmpty ? const Icon(Icons.school, color: Colors.teal) : null,
        ),
        title: Text(siswa['full_name'] ?? 'Tanpa Nama', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        subtitle: Text('Kelas ${siswa['kelas'] ?? '-'} • NISN: ${siswa['nisn'] ?? '-'}', style: const TextStyle(fontSize: 12)),
        onTap: () => _bukaDialogDetail(siswa), 
        trailing: _isKepsek ? const Icon(Icons.chevron_right, color: Colors.grey) : Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(icon: const Icon(Icons.edit, color: Colors.orange), onPressed: () => _bukaDialogEdit(siswa)),
            IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () => _konfirmasiHapus(siswa['id'], siswa['full_name'])),
          ],
        ),
      ),
    );
  }

  Widget _buildPegawaiList(List<Map<String, dynamic>> usersData, {bool bisaEdit = true}) {
    if (usersData.isEmpty) return const Center(child: Text('Data tidak ditemukan.', style: TextStyle(color: Colors.grey)));
    
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: usersData.length,
      itemBuilder: (context, index) {
        final user = usersData[index];
        final role = (user['role'] ?? 'Siswa').toString().toUpperCase();
        String fotoProfil = user['foto_profil'] ?? '';
        
        return Card(
          elevation: 0, margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: Colors.grey.shade300)),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            leading: CircleAvatar(
              radius: 22, backgroundColor: Colors.blue.shade50,
              backgroundImage: fotoProfil.isNotEmpty ? NetworkImage(fotoProfil) : null,
              child: fotoProfil.isEmpty ? Icon(Icons.badge, color: Colors.blue.shade900) : null,
            ),
            title: Text(user['full_name'] ?? 'Tanpa Nama', style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Text('Role: $role', style: TextStyle(color: Colors.blue.shade800, fontWeight: FontWeight.w600, fontSize: 12)),
                Text('Email: ${user['email'] ?? '-'}', style: const TextStyle(fontSize: 12)),
              ],
            ),
            onTap: () => _bukaDialogDetail(user),
            trailing: (_isKepsek || !bisaEdit) ? const Icon(Icons.chevron_right, color: Colors.grey) : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(icon: const Icon(Icons.edit, color: Colors.orange), onPressed: () => _bukaDialogEdit(user)),
                IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () => _konfirmasiHapus(user['id'], user['full_name'])),
              ],
            ),
          ),
        );
      },
    );
  }
}