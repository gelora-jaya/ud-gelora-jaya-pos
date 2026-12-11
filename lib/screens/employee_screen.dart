import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/sync_offline_service.dart';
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
    SyncOfflineService.syncTick.addListener(_onAutoSync);
  }

  @override
  void dispose() {
    SyncOfflineService.syncTick.removeListener(_onAutoSync);
    super.dispose();
  }

  void _onAutoSync() {
    _loadData(silent: true);
  }

  Future<void> _loadData({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final emp = await _supabase.from('profiles').select().neq('role', 'owner').order('created_at', ascending: false);
      final st = await _supabase.from('store_settings').select().eq('id', 1).single();
      if (mounted) {
        setState(() {
          _employees = List<JsonMap>.from(emp);
          _storeSettings = st;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _approveEmployee(String id) async {
    await _supabase.from('profiles').update({'status': 'active'}).eq('id', id);
    _loadData(silent: true);
  }

  Future<void> _toggleOutsideWifi(JsonMap emp, bool allowOutside) async {
    setState(() {
      emp['allow_outside_wifi'] = allowOutside;
    });
    try {
      await _supabase.from('profiles').update({'allow_outside_wifi': allowOutside}).eq('id', emp['id']);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(allowOutside
                ? '${emp['full_name']} sekarang BISA akses dari luar Wi-Fi toko.'
                : '${emp['full_name']} sekarang DIKUNCI hanya bisa akses dari Wi-Fi toko.'),
            backgroundColor: allowOutside ? Colors.teal.shade700 : Colors.indigo.shade800,
          ),
        );
      }
    } catch (e) {
      _loadData(silent: true);
    }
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
      _loadData(silent: true);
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
      _loadData(silent: true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal mengunci lokasi: $e'), backgroundColor: Colors.red));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final isWide = MediaQuery.of(context).size.width >= 680;

    final wifiInfo = Row(
      children: [
        const Icon(Icons.wifi_lock, size: 34, color: Color(0xFF1E3A8A)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Wi-Fi IndiHome Toko & Gudang', style: TextStyle(fontWeight: FontWeight.bold)),
              Text('IP Terdaftar: ${_storeSettings?['allowed_public_ip'] ?? 'Belum dikunci'}'),
            ],
          ),
        ),
      ],
    );

    final lockButton = FilledButton.icon(
      onPressed: _lockStoreWifiAndGps,
      icon: const Icon(Icons.my_location, size: 18),
      label: const Text('Kunci Wi-Fi Sekarang'),
    );

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            color: Colors.blue.shade50,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: isWide
                  ? Row(
                      children: [
                        Expanded(child: wifiInfo),
                        const SizedBox(width: 12),
                        lockButton,
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        wifiInfo,
                        const SizedBox(height: 10),
                        lockButton,
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 14),
          const Text('Daftar Akun & Hak Akses Wi-Fi Karyawan', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Expanded(
            child: _employees.isEmpty
                ? const Center(child: Text('Belum ada karyawan yang mendaftar.'))
                : ListView.builder(
                    itemCount: _employees.length,
                    itemBuilder: (ctx, i) {
                      final emp = _employees[i];
                      final isPending = emp['status'] == 'pending';
                      final allowOutside = emp['allow_outside_wifi'] == true;

                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor: isPending ? Colors.orange : Colors.green,
                                    child: Icon(isPending ? Icons.hourglass_bottom : Icons.person, color: Colors.white),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(emp['full_name'], style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                                        Text('WA: ${emp['phone'] ?? '-'} • Status: ${emp['status'].toString().toUpperCase()}',
                                            style: const TextStyle(fontSize: 12, color: Colors.grey)),
                                      ],
                                    ),
                                  ),
                                  if (isPending)
                                    FilledButton(
                                      style: FilledButton.styleFrom(backgroundColor: Colors.green),
                                      onPressed: () => _approveEmployee(emp['id']),
                                      child: const Text('ACC'),
                                    ),
                                  IconButton(
                                    tooltip: 'Hapus Karyawan',
                                    icon: const Icon(Icons.delete_forever, color: Colors.red),
                                    onPressed: () => _deleteEmployee(emp),
                                  ),
                                ],
                              ),
                              const Divider(),
                              SwitchListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                activeColor: Colors.teal.shade700,
                                secondary: Icon(
                                  allowOutside ? Icons.public : Icons.wifi_lock,
                                  color: allowOutside ? Colors.teal.shade700 : Colors.indigo.shade800,
                                ),
                                title: const Text('Boleh Akses dari Luar Wi-Fi Toko', style: TextStyle(fontWeight: FontWeight.w600)),
                                subtitle: Text(
                                  allowOutside
                                      ? 'Aktif: Karyawan dipercaya (bisa login pakai kuota/dari rumah)'
                                      : 'Mati: Terkunci hanya bisa masuk lewat Wi-Fi IndiHome toko',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: allowOutside ? Colors.teal.shade800 : Colors.grey.shade700,
                                  ),
                                ),
                                value: allowOutside,
                                onChanged: (val) => _toggleOutsideWifi(emp, val),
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
