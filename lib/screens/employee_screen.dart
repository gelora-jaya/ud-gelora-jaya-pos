import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/wifi_guard_service.dart';

typedef JsonMap = Map<String, dynamic>;

class EmployeeScreen extends StatefulWidget {
  const EmployeeScreen({super.key});

  @override
  State<EmployeeScreen> createState() => _EmployeeScreenState();
}

class _EmployeeScreenState extends State<EmployeeScreen> {
  final _supabase = Supabase.instance.client;
  List<JsonMap> _employees = [];
  JsonMap? _storeSettings;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final emp = await _supabase.from('profiles').select().neq('role', 'owner').order('created_at', ascending: false);
    final st = await _supabase.from('store_settings').select().eq('id', 1).single();
    if (mounted) {
      setState(() {
        _employees = List<JsonMap>.from(emp);
        _storeSettings = st;
        _loading = false;
      });
    }
  }

  Future<void> _approveEmployee(String id) async {
    await _supabase.from('profiles').update({'status': 'active'}).eq('id', id);
    _loadData();
  }

  Future<void> _deleteEmployee(JsonMap emp) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Permanen Karyawan?'),
        content: Text('Akun "${emp['full_name']}" akan langsung dicabut aksesnya dan dihapus dari sistem.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus Karyawan'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _supabase.rpc('delete_employee_user', params: {'target_user_id': emp['id']});
      _loadData();
    }
  }

  Future<void> _lockStoreWifiAndGps() async {
    try {
      final ip = await WifiGuardService.getCurrentPublicIp();
      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      final pos = await Geolocator.getCurrentPosition();

      await _supabase.from('store_settings').update({
        'allowed_public_ip': ip,
        'store_lat': pos.latitude,
        'store_lng': pos.longitude,
        'updated_at': DateTime.now().toIso8601String(),
      }).eq('id', 1);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Wi-Fi IndiHome ($ip) & GPS Toko berhasil dikunci!'), backgroundColor: Colors.green),
        );
      }
      _loadData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal mengunci lokasi: $e'), backgroundColor: Colors.red));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            color: Colors.blue.shade50,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const Icon(Icons.wifi_lock, size: 36, color: Color(0xFF1E3A8A)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Kunci Wi-Fi IndiHome Toko & Gudang', style: TextStyle(fontWeight: FontWeight.bold)),
                        Text('IP Terdaftar: ${_storeSettings?['allowed_public_ip'] ?? 'Belum diset'}'),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _lockStoreWifiAndGps,
                    icon: const Icon(Icons.my_location),
                    label: const Text('Kunci Wi-Fi Sekarang'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text('Daftar Akun Karyawan', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Expanded(
            child: _employees.isEmpty
                ? const Center(child: Text('Belum ada karyawan yang mendaftar.'))
                : ListView.builder(
                    itemCount: _employees.length,
                    itemBuilder: (ctx, i) {
                      final emp = _employees[i];
                      final isPending = emp['status'] == 'pending';
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: isPending ? Colors.orange : Colors.green,
                            child: Icon(isPending ? Icons.hourglass_bottom : Icons.person, color: Colors.white),
                          ),
                          title: Text(emp['full_name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text('HP: ${emp['phone'] ?? '-'} • Status: ${emp['status'].toString().toUpperCase()}'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (isPending)
                                FilledButton(
                                  style: FilledButton.styleFrom(backgroundColor: Colors.green),
                                  onPressed: () => _approveEmployee(emp['id']),
                                  child: const Text('ACC / Terima'),
                                ),
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Hapus Karyawan (Resign)',
                                icon: const Icon(Icons.delete_forever, color: Colors.red),
                                onPressed: () => _deleteEmployee(emp),
                              ),
                            ],
                          ),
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
