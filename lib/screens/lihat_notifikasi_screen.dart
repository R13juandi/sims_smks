import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';

class LihatNotifikasiScreen extends StatefulWidget {
  const LihatNotifikasiScreen({super.key});

  @override
  State<LihatNotifikasiScreen> createState() => _LihatNotifikasiScreenState();
}

class _LihatNotifikasiScreenState extends State<LihatNotifikasiScreen> {
  final _supabase = Supabase.instance.client;
  bool _isLoading = true;
  List<Map<String, dynamic>> _listNotifikasi = [];
  String? _errorMessage; // 🔥 supaya kalau gagal fetch, ada pesan jelas ke layar

  @override
  void initState() {
    super.initState();
    _fetchNotifikasi();
  }

  Future<void> _fetchNotifikasi() async {
    setState(() { _isLoading = true; _errorMessage = null; });
    try {
      final res = await _supabase
          .from('pengumuman')
          .select('id, judul, pesan, tipe, created_at')
          .inFilter('tipe', ['rapat', 'libur'])
          .order('created_at', ascending: false);
      _listNotifikasi = List<Map<String, dynamic>>.from(res as List);
    } catch (e) {
      debugPrint('Gagal memuat notifikasi: $e');
      _errorMessage = 'Gagal memuat notifikasi. Coba tarik ke bawah untuk muat ulang.\n($e)';
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('Notifikasi Sekolah', style: TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        elevation: 0.5,
        leading: IconButton(icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.black, size: 20), onPressed: () => Navigator.pop(context)),
      ),
      body: RefreshIndicator(
        onRefresh: _fetchNotifikasi,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator(color: Color(0xFF1E3A8A)))
            : _errorMessage != null
                ? ListView(
                    children: [
                      const SizedBox(height: 100),
                      Icon(Icons.error_outline_rounded, size: 48, color: Colors.red.shade300),
                      const SizedBox(height: 12),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 32), child: Text(_errorMessage!, textAlign: TextAlign.center, style: TextStyle(color: Colors.red.shade700, fontSize: 12))),
                    ],
                  )
                : _listNotifikasi.isEmpty
                ? ListView(
                    children: const [
                      SizedBox(height: 120),
                      Center(child: Icon(Icons.notifications_off_rounded, size: 56, color: Colors.grey)),
                      SizedBox(height: 12),
                      Center(child: Text('Belum ada notifikasi.', style: TextStyle(color: Colors.grey))),
                    ],
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(20),
                    itemCount: _listNotifikasi.length,
                    itemBuilder: (context, index) {
                      final n = _listNotifikasi[index];
                      final isLibur = n['tipe'] == 'libur';
                      String tgl = '-';
                      try {
                        tgl = DateFormat('EEEE, dd MMMM yyyy • HH:mm', 'id_ID').format(DateTime.parse(n['created_at'].toString()).toLocal());
                      } catch (_) {}

                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: Colors.grey.shade200)),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(color: isLibur ? Colors.orange.shade50 : Colors.indigo.shade50, borderRadius: BorderRadius.circular(12)),
                                child: Icon(isLibur ? Icons.beach_access_rounded : Icons.groups_rounded, color: isLibur ? Colors.orange.shade700 : Colors.indigo.shade700),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(color: isLibur ? Colors.orange.shade100 : Colors.indigo.shade100, borderRadius: BorderRadius.circular(6)),
                                          child: Text(isLibur ? 'LIBUR' : 'RAPAT', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: isLibur ? Colors.orange.shade800 : Colors.indigo.shade800)),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(n['judul'] ?? '-', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                    const SizedBox(height: 4),
                                    Text(n['pesan'] ?? '-', style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                                    const SizedBox(height: 8),
                                    Text(tgl, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
      ),
    );
  }
}