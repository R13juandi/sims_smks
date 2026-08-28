// =========================================================================
// LOKASI FILE: lib/screens/notifikasi_screen.dart  (DIPERBAIKI)
// Use Case: Kirim Notifikasi oleh Admin (Gambar 4.14 & 4.28 skripsi)
// =========================================================================
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';

class NotifikasiScreen extends StatefulWidget {
  const NotifikasiScreen({super.key});

  @override
  State<NotifikasiScreen> createState() => _NotifikasiScreenState();
}

class _NotifikasiScreenState extends State<NotifikasiScreen> {
  final _supabase = Supabase.instance.client;
  final _formKey = GlobalKey<FormState>();
  final _judulController = TextEditingController();
  final _pesanController = TextEditingController();
  String _selectedTipe = 'rapat';
  bool _isSending = false;
  bool _isLoadingHistori = true;
  List<Map<String, dynamic>> _histori = [];
  String? _errorHistori;

  @override
  void initState() {
    super.initState();
    _fetchHistori();
  }

  Future<void> _fetchHistori() async {
    setState(() => _isLoadingHistori = true);
    try {
      final res = await _supabase
          .from('pengumuman')
          .select('id, judul, pesan, tipe, created_at')
          .inFilter('tipe', ['rapat', 'libur'])
          .order('created_at', ascending: false)
          .limit(20);
      _histori = List<Map<String, dynamic>>.from(res as List);
      _errorHistori = null;
    } catch (e) {
      debugPrint('Gagal memuat histori notifikasi: $e');
      _errorHistori = 'Gagal memuat histori: $e';
    } finally {
      if (mounted) setState(() => _isLoadingHistori = false);
    }
  }

  Future<void> _kirimNotifikasi() async {
    if (_judulController.text.trim().isEmpty || _pesanController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Judul dan pesan wajib diisi!'), backgroundColor: Colors.redAccent),
      );
      return;
    }

    setState(() => _isSending = true);
    try {
      final user = _supabase.auth.currentUser;
      await _supabase.from('pengumuman').insert({
        'judul': _judulController.text.trim(),
        'pesan': _pesanController.text.trim(),
        'tipe': _selectedTipe,
        'penulis_id': user?.id,
      });

      _judulController.clear();
      _pesanController.clear();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Notifikasi berhasil dikirim ke semua user'), backgroundColor: Colors.green),
      );
      _fetchHistori();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal mengirim: $e'), backgroundColor: Colors.redAccent));
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('Kirim Notifikasi', style: TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        elevation: 0.5,
        leading: IconButton(icon: const Icon(Icons.arrow_back, color: Colors.black), onPressed: () => Navigator.pop(context)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Form(
            key: _formKey,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Buat Notifikasi Baru', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  const SizedBox(height: 16),
                  const Text('Tipe Notifikasi', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.grey)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('RAPAT'),
                          selected: _selectedTipe == 'rapat',
                          selectedColor: Colors.indigo.shade100,
                          onSelected: (_) => setState(() => _selectedTipe = 'rapat'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('LIBUR'),
                          selected: _selectedTipe == 'libur',
                          selectedColor: Colors.orange.shade100,
                          onSelected: (_) => setState(() => _selectedTipe = 'libur'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _judulController,
                    decoration: InputDecoration(labelText: 'Judul Notifikasi', filled: true, fillColor: const Color(0xFFF1F5F9), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _pesanController,
                    maxLines: 4,
                    decoration: InputDecoration(labelText: 'Pesan / Informasi', filled: true, fillColor: const Color(0xFFF1F5F9), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1E40AF), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                      icon: _isSending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send_rounded),
                      onPressed: _isSending ? null : _kirimNotifikasi,
                      label: const Text('Kirim ke Semua Pengguna', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          const Text('Riwayat Notifikasi Terkirim', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          const SizedBox(height: 12),
          _isLoadingHistori
              ? const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
              : _errorHistori != null
                  ? Padding(padding: const EdgeInsets.all(20), child: Text(_errorHistori!, style: TextStyle(color: Colors.red.shade700, fontSize: 12)))
                  : _histori.isEmpty
                  ? const Padding(padding: EdgeInsets.all(20), child: Text('Belum ada notifikasi yang dikirim.', style: TextStyle(color: Colors.grey)))
                  : Column(
                      children: _histori.map((n) {
                        final isLibur = n['tipe'] == 'libur';
                        String tgl = '-';
                        try {
                          tgl = DateFormat('dd MMM yyyy, HH:mm', 'id_ID').format(DateTime.parse(n['created_at'].toString()).toLocal());
                        } catch (_) {}
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.grey.shade200)),
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: isLibur ? Colors.orange.shade50 : Colors.indigo.shade50,
                              child: Icon(isLibur ? Icons.beach_access_rounded : Icons.groups_rounded, color: isLibur ? Colors.orange : Colors.indigo, size: 20),
                            ),
                            title: Text(n['judul'] ?? '-', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            subtitle: Text('${n['pesan'] ?? ''}\n$tgl', style: const TextStyle(fontSize: 11)),
                            isThreeLine: true,
                          ),
                        );
                      }).toList(),
                    ),
        ],
      ),
    );
  }
}