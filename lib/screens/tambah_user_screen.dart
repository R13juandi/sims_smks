import 'dart:io';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:image_picker/image_picker.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import '../services/face_recognition_service.dart';
import '../services/popup_service.dart'; // 🔥 IMPOR POPUP TENGAH LAYAR

class TambahUserScreen extends StatefulWidget {
  const TambahUserScreen({super.key});

  @override
  State<TambahUserScreen> createState() => _TambahUserScreenState();
}

class _TambahUserScreenState extends State<TambahUserScreen> {
  final _supabase = Supabase.instance.client;
  final _formKey = GlobalKey<FormState>();

  bool _isLoading = false;
  
  // Variabel Wajah
  List<double>? _faceEmbeddingBaru;
  bool _isDaftarWajahLoading = false;

  // 🔥 VARIABEL FOTO PROFIL (POIN 1)
  XFile? _fotoProfilBaru;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _namaController = TextEditingController();
  final _tempatLahirController = TextEditingController();
  final _alamatController = TextEditingController();
  final _nikController = TextEditingController();
  final _nipdController = TextEditingController();
  final _nisnController = TextEditingController();
  final _hpController = TextEditingController();

  String _selectedRole = 'siswa';
  String _selectedAgama = 'Islam';
  String _selectedJK = 'Laki-laki';
  String? _selectedKelasSiswa;
  DateTime? _selectedTanggalLahir;

  List<String> _selectedMapelGuru = [];
  List<String> _selectedKelasGuru = [];

  final List<String> _daftarKelas = ['X TKJ', 'XI TKJ', 'XII TKJ'];
  final List<String> _daftarAgama = ['Islam', 'Kristen', 'Katolik', 'Hindu', 'Buddha', 'Khonghucu'];
  final List<String> _daftarJK = ['Laki-laki', 'Perempuan'];
  List<String> _daftarMapelDinamis = [];

  final List<Map<String, String>> _listRole = [
    {'label': 'Siswa', 'value': 'siswa'},
    {'label': 'Guru / Pendidik', 'value': 'guru'},
    {'label': 'Tata Usaha (TU)', 'value': 'tata_usaha'},
    {'label': 'Kepala Sekolah', 'value': 'kepsek'},
  ];

  @override
  void initState() {
    super.initState();
    _fetchMataPelajaran();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _namaController.dispose();
    _tempatLahirController.dispose();
    _alamatController.dispose();
    _nikController.dispose();
    _nipdController.dispose();
    _nisnController.dispose();
    _hpController.dispose();
    super.dispose();
  }

  void _showSnackBar(String pesan, Color warna) {
    if (!mounted) return;
    final bool isSuccess = (warna == Colors.green);
    PopupService.show(context, pesan, isSuccess: isSuccess);
  }

  Future<void> _fetchMataPelajaran() async {
    try {
      final res = await _supabase.from('mata_pelajaran').select('nama_mapel').order('nama_mapel', ascending: true);
      if (res.isEmpty) { 
        _gunakanMapelDefault(); 
      } else { 
        setState(() { _daftarMapelDinamis = List<String>.from(res.map((m) => m['nama_mapel'])); }); 
      }
    } catch (e) {
      _gunakanMapelDefault();
    }
  }

  void _gunakanMapelDefault() {
    setState(() {
      _daftarMapelDinamis = [
        'PAI dan Budi Pekerti', 'PPKN', 'Bahasa Indonesia', 'Matematika', 'Bahasa Inggris', 
        'Sejarah', 'PJOK', 'Seni Budaya', 'Project IPAS', 'Informatika', 'Kejuruan TKJ', 
        'KKA (Koding dan Kecerdasan AI)', 'Produk Kreatif dan Kewirausahaan', 'Muatan Lokal'
      ];
    });
  }

  // 🔥 FUNGSI MENGAMBIL FOTO PROFIL (GALERI/KAMERA)
  Future<void> _pilihFotoProfil() async {
    final picker = ImagePicker();
    final foto = await picker.pickImage(
      source: ImageSource.gallery, // Bisa diganti .camera jika butuh jepret langsung
      imageQuality: 50,
    );
    if (foto != null) {
      setState(() => _fotoProfilBaru = foto);
    }
  }

  Future<void> _daftarkanWajah() async {
    setState(() => _isDaftarWajahLoading = true);
    
    final detector = FaceDetector(
      options: FaceDetectorOptions(performanceMode: FaceDetectorMode.accurate),
    );
    
    try {
      await FaceRecognitionService.instance.init();
      final picker = ImagePicker();

      // 🔥 PENDAFTARAN WAJAH 3 FOTO — dirata-rata jadi satu baseline yang lebih
      // stabil, tahan variasi pencahayaan/sudut/ekspresi saat presensi harian.
      const List<String> instruksi = [
        'Foto 1 dari 3: hadap lurus ke kamera',
        'Foto 2 dari 3: tetap hadap kamera, sedikit senyum',
        'Foto 3 dari 3: hadap kamera, coba miringkan wajah sedikit',
      ];
      final List<List<double>> semuaEmbedding = [];
      XFile? fotoUntukProfil;

      for (int i = 0; i < 3; i++) {
        if (mounted) _showSnackBar(instruksi[i], Colors.blue);

        final foto = await picker.pickImage(
          source: ImageSource.camera,
          preferredCameraDevice: CameraDevice.front,
          imageQuality: 60,
        );

        if (foto == null) {
          _showSnackBar('Pendaftaran wajah dibatalkan.', Colors.orange);
          return;
        }

        // 🔥 Foto pertama (hadap lurus ke kamera) otomatis dipakai sebagai
        // foto profil juga, supaya Admin/TU tidak perlu upload foto terpisah.
        if (i == 0) fotoUntukProfil = foto;

        final inputImage = InputImage.fromFilePath(foto.path);
        final faces = await detector.processImage(inputImage);

        if (faces.isEmpty) throw 'Wajah tidak terdeteksi pada foto ke-${i + 1}, ulangi pendaftaran.';
        if (faces.length > 1) throw 'Terdeteksi lebih dari satu wajah pada foto ke-${i + 1}, pastikan hanya satu orang di kamera.';

        final embedding = await FaceRecognitionService.instance.getEmbedding(File(foto.path), faces.first);
        if (embedding == null) throw 'Gagal memproses wajah pada foto ke-${i + 1}, coba ulangi.';

        semuaEmbedding.add(embedding);
      }

      final embeddingRataRata = FaceRecognitionService.instance.averageEmbeddings(semuaEmbedding);

      setState(() {
        _faceEmbeddingBaru = embeddingRataRata;
        // Hanya isi otomatis kalau Admin/TU belum sempat pilih foto profil manual sendiri
        if (_fotoProfilBaru == null && fotoUntukProfil != null) {
          _fotoProfilBaru = fotoUntukProfil;
        }
      });
      _showSnackBar('Wajah berhasil didaftarkan dari 3 foto! Foto profil otomatis terisi dari foto pertama.', Colors.green);
      
    } catch (e) {
      _showSnackBar('Gagal mendaftarkan wajah: $e', Colors.red);
    } finally {
      detector.close();
      if (mounted) setState(() => _isDaftarWajahLoading = false);
    }
  }

  void _showMultiSelectMapel() async {
    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setPopupState) {
            return AlertDialog(
              title: const Text('Pilih Mata Pelajaran', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
              content: SizedBox(
                width: double.maxFinite,
                child: ListView.builder(
                  shrinkWrap: true, itemCount: _daftarMapelDinamis.length,
                  itemBuilder: (context, index) {
                    final item = _daftarMapelDinamis[index];
                    return CheckboxListTile(
                      title: Text(item, style: const TextStyle(fontSize: 13)), value: _selectedMapelGuru.contains(item),
                      onChanged: (bool? checked) {
                        setPopupState(() { if (checked == true) { _selectedMapelGuru.add(item); } else { _selectedMapelGuru.remove(item); } });
                        setState(() {});
                      },
                    );
                  },
                ),
              ),
              actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Selesai'))],
            );
          },
        );
      },
    );
  }

  void _showMultiSelectKelas() async {
    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setPopupState) {
            return AlertDialog(
              title: const Text('Pilih Kelas Mengajar', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
              content: SizedBox(
                width: double.maxFinite,
                child: ListView.builder(
                  shrinkWrap: true, itemCount: _daftarKelas.length,
                  itemBuilder: (context, index) {
                    final kelas = _daftarKelas[index];
                    return CheckboxListTile(
                      title: Text(kelas, style: const TextStyle(fontSize: 13)), value: _selectedKelasGuru.contains(kelas),
                      onChanged: (bool? checked) {
                        setPopupState(() { if (checked == true) { _selectedKelasGuru.add(kelas); } else { _selectedKelasGuru.remove(kelas); } });
                        setState(() {});
                      },
                    );
                  },
                ),
              ),
              actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Selesai'))],
            );
          },
        );
      },
    );
  }

  // =========================================================================
  // 🔥 REKAYASA SISTEM: MENYIMPAN FOTO PROFIL LALU REGISTRASI USER
  // =========================================================================
  Future<void> _prosesRegistrasiUser() async {
    if (_selectedRole == 'siswa' && _faceEmbeddingBaru == null) {
      debugPrint('INFO: Akun siswa dibuat TANPA biometrik wajah (Deferred Enrollment).');
    }
    
    if (!_formKey.currentState!.validate()) return;
    
    if (_selectedRole == 'siswa' && _selectedKelasSiswa == null) { 
      _showSnackBar('Silakan pilih kelas siswa!', Colors.orange); 
      return; 
    }
    
    if (_selectedRole == 'guru' && (_selectedMapelGuru.isEmpty || _selectedKelasGuru.isEmpty)) { 
      _showSnackBar('Guru wajib memiliki minimal 1 mapel & 1 kelas!', Colors.orange); 
      return; 
    }

    setState(() => _isLoading = true);

    try {
      // 1. Buat akun Auth Supabase terlebih dahulu (Untuk mendapatkan UID)
      final AuthResponse authRes = await _supabase.auth.signUp(
        email: _emailController.text.trim(), 
        password: _passwordController.text.trim()
      );
      final String? newUserId = authRes.user?.id;

      if (newUserId != null) {
        
        // 2. Upload Foto Profil jika ada
        String urlFotoProfil = '';
        if (_fotoProfilBaru != null) {
          try {
            final ekstensiFile = _fotoProfilBaru!.path.split('.').last;
            final namaFileUnik = 'PROFIL_${newUserId}_${DateTime.now().millisecondsSinceEpoch}.$ekstensiFile';
            
            await _supabase.storage.from('foto_profil').upload(namaFileUnik, File(_fotoProfilBaru!.path));
            urlFotoProfil = _supabase.storage.from('foto_profil').getPublicUrl(namaFileUnik);
          } catch (e) {
            debugPrint('Gagal upload foto profil, mengabaikan: $e');
          }
        }

        // 3. Susun data Profile
        Map<String, dynamic> profileData = {
          'id': newUserId, 
          'full_name': _namaController.text.trim(), 
          'role': _selectedRole,
          'email': _emailController.text.trim(), 
          'status_aktif': true,
          'nomor_hp': _hpController.text.trim(), 
          'alamat': _alamatController.text.trim(),
          'agama': _selectedAgama, 
          'jenis_kelamin': _selectedJK,
          'foto_profil': urlFotoProfil, // 🔥 POIN 1: SIMPAN LINK FOTO KE DB
          'face_baseline': _faceEmbeddingBaru != null 
              ? FaceRecognitionService.instance.encodeEmbedding(_faceEmbeddingBaru!) 
              : null,
        };

        if (_selectedRole == 'guru') {
          profileData['mapel'] = _selectedMapelGuru; 
          profileData['kelas_mengajar'] = _selectedKelasGuru; 
          profileData['nik'] = _nikController.text.trim();
        }

        if (_selectedRole == 'siswa') {
          profileData.addAll({
            'kelas': _selectedKelasSiswa, 
            'tempat_lahir': _tempatLahirController.text.trim(),
            'tanggal_lahir': _selectedTanggalLahir != null ? DateFormat('yyyy-MM-dd').format(_selectedTanggalLahir!) : null,
            'nik': _nikController.text.trim(), 
            'nipd': _nipdController.text.trim(), 
            'nisn': _nisnController.text.trim(),
          });
        }

        // 4. Masukkan ke Database
        await _supabase.from('profiles').insert(profileData);
        if (!mounted) return;
        
        PopupService.show(
          context, 
          'Akun ${_selectedRole.toUpperCase()} sukses diterbitkan ke sistem!\n${_selectedRole == "siswa" && _faceEmbeddingBaru == null ? "(Status Biometrik: Belum Terdaftar)" : "(Status Biometrik: Aktif)"}', 
          isSuccess: true,
          judul: 'Registrasi Berhasil',
          onClose: () => Navigator.pop(context, true),
        );
      }
    } catch (e) {
      if (!mounted) return;
      _showSnackBar('Gagal: $e', Colors.red);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(title: const Text('Registrasi Pengguna Baru', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF0F172A))), backgroundColor: Colors.white, elevation: 0),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF1E3A8A)))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 🔥 SEKSI UPLOAD FOTO PROFIL (UI BARU)
                    Center(
                      child: Column(
                        children: [
                          GestureDetector(
                            onTap: _pilihFotoProfil,
                            child: Stack(
                              alignment: Alignment.bottomRight,
                              children: [
                                CircleAvatar(
                                  radius: 50,
                                  backgroundColor: Colors.blue.shade50,
                                  backgroundImage: _fotoProfilBaru != null ? FileImage(File(_fotoProfilBaru!.path)) : null,
                                  child: _fotoProfilBaru == null ? Icon(Icons.person, size: 50, color: Colors.blue.shade200) : null,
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
                          const Text('Upload Foto Profil', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 32),

                    const Text('PILIH PERAN AKUN / ROLE', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF64748B))),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: _selectedRole, decoration: InputDecoration(fillColor: Colors.white, filled: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                      items: _listRole.map((role) { return DropdownMenuItem<String>(value: role['value'], child: Text(role['label']!)); }).toList(),
                      onChanged: (val) => setState(() => _selectedRole = val!),
                    ),
                    const SizedBox(height: 20),

                    _buildTextField('Alamat Email Resmi', _emailController, TextInputType.emailAddress, Icons.email_rounded), const SizedBox(height: 12),
                    _buildTextField('Kata Sandi Akun', _passwordController, TextInputType.text, Icons.lock_rounded, isPassword: true), const SizedBox(height: 24),

                    _buildTextField('Nama Lengkap', _namaController, TextInputType.name, Icons.person_rounded), const SizedBox(height: 12),
                    _buildDropdownField('Jenis Kelamin', _selectedJK, _daftarJK, (val) => setState(() => _selectedJK = val!)), const SizedBox(height: 12),
                    _buildDropdownField('Agama', _selectedAgama, _daftarAgama, (val) => setState(() => _selectedAgama = val!)), const SizedBox(height: 12),
                    _buildTextField('Nomor Handphone Aktif', _hpController, TextInputType.phone, Icons.phone_android_rounded), const SizedBox(height: 12),
                    _buildTextField('Alamat Domisili', _alamatController, TextInputType.text, Icons.home_rounded, maxLines: 2), const SizedBox(height: 12),
                    _buildTextField('NIK', _nikController, TextInputType.number, Icons.credit_card_rounded),

                    if (_selectedRole == 'guru') ...[
                      const SizedBox(height: 20), const Text('PENGATURAN TUGAS MENGAJAR MULTI-MAPEL', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF1E40AF))), const SizedBox(height: 10),
                      InkWell(
                        onTap: _showMultiSelectMapel,
                        child: Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.white, border: Border.all(color: Colors.grey.shade300), borderRadius: BorderRadius.circular(12)), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Expanded(child: Text(_selectedMapelGuru.isEmpty ? 'Pilih Mata Pelajaran (Klik Di Sini)' : 'Mapel Terpilih: ${_selectedMapelGuru.join(", ")}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold))), const Icon(Icons.book_rounded, color: Colors.blue)])),
                      ),
                      const SizedBox(height: 12),
                      InkWell(
                        onTap: _showMultiSelectKelas,
                        child: Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.white, border: Border.all(color: Colors.grey.shade300), borderRadius: BorderRadius.circular(12)), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Expanded(child: Text(_selectedKelasGuru.isEmpty ? 'Pilih Kelas Mengajar (Klik Di Sini)' : 'Kelas Terpilih: ${_selectedKelasGuru.join(", ")}', style: const TextStyle(fontWeight: FontWeight.bold))), const Icon(Icons.school_rounded, color: Colors.indigo)])),
                      ),
                    ],

                    if (_selectedRole == 'siswa') ...[
                      const SizedBox(height: 12),
                      _buildTextField('Tempat Lahir', _tempatLahirController, TextInputType.text, Icons.location_city_rounded), const SizedBox(height: 12),
                      _buildTextField('NIPD', _nipdController, TextInputType.number, Icons.badge_rounded), const SizedBox(height: 12),
                      _buildTextField('NISN', _nisnController, TextInputType.number, Icons.fingerprint_rounded), const SizedBox(height: 12),
                      _buildDropdownField('Kelas Aktif', _selectedKelasSiswa ?? 'X TKJ', _daftarKelas, (val) => setState(() => _selectedKelasSiswa = val)),
                    ],

                    // 🔥 TOMBOL WAJAH HANYA MUNCUL KETIKA ROLE SISWA DIPILIH
                    if (_selectedRole == 'siswa') ...[
                      const SizedBox(height: 20),
                      const Text(
                        'PENDAFTARAN WAJAH (UNTUK PRESENSI CNN)',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF1E40AF)),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _isDaftarWajahLoading ? null : _daftarkanWajah,
                        icon: _isDaftarWajahLoading
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : Icon(_faceEmbeddingBaru != null ? Icons.check_circle : Icons.face_retouching_natural,
                                color: _faceEmbeddingBaru != null ? Colors.green : Colors.blue),
                        label: Text(_faceEmbeddingBaru != null ? 'Wajah Terdaftar ✓' : 'Ambil Foto Wajah (Opsional)'),
                        style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
                      ),
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text(
                          '*Opsional: Boleh dilewatkan saat input massal awal semester. Siswa dapat didaftarkan wajahnya menyusul melalui menu Edit Pengguna di Manajemen User.',
                          style: TextStyle(color: Colors.blueGrey, fontSize: 11, fontStyle: FontStyle.italic),
                        ),
                      ),
                    ],

                    const SizedBox(height: 32),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1E40AF), foregroundColor: Colors.white, minimumSize: const Size(double.infinity, 52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      onPressed: _prosesRegistrasiUser, child: const Text('DAFTARKAN PENGGUNA BARU', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildTextField(String label, TextEditingController controller, TextInputType type, IconData icon, {bool isPassword = false, int maxLines = 1}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.w500)), const SizedBox(height: 4),
        TextFormField(controller: controller, keyboardType: type, obscureText: isPassword, maxLines: maxLines, decoration: InputDecoration(fillColor: Colors.white, filled: true, prefixIcon: Icon(icon, color: const Color(0xFF64748B), size: 20), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300)), contentPadding: const EdgeInsets.symmetric(vertical: 14)), validator: (val) => val == null || val.trim().isEmpty ? 'Wajib diisi' : null),
      ],
    );
  }

  Widget _buildDropdownField(String label, String value, List<String> items, ValueChanged<String?> onChanged) {
    final String verifiedValue = items.contains(value) ? value : items.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.w500)), const SizedBox(height: 4),
        DropdownButtonFormField<String>(value: verifiedValue, decoration: InputDecoration(fillColor: Colors.white, filled: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade300))), items: items.map((i) => DropdownMenuItem(value: i, child: Text(i))).toList(), onChanged: onChanged),
      ],
    );
  }
}