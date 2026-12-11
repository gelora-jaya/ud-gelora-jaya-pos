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
  List<JsonMap> _users = [];
  JsonMap? _storeSettings;
  bool _loading = true;

  String? get _currentUserId => _supabase.auth.currentUser?.id;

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
      final allUsers = await _supabase
          .from('profiles')
          .select()
          .order('role', ascending: true)
          .order('created_at', ascending: false);
      final st = await _supabase.from('store_settings').select().eq('id', 1).single();
      if (mounted) {
        setState(() {
          _users = List<JsonMap>.from(allUsers);
          _storeSettings = st;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showAddOwnerDialog() {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    bool obscure = true;
    bool saving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.verified_user, color: Color(0xFFD97706)),
              SizedBox(width: 8),
              Text('Tambah Owner Baru'),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Akun Owner baru langsung aktif, bisa mengakses laporan pajak & HPP modal, serta bebas login dari luar Wi-Fi toko.',
                  style: TextStyle(fontSize: 12, color: Colors.black87),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nama Login Owner',
                    hintText: 'Contoh: Budi',
                    prefixIcon: Icon(Icons.person),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Nomor WhatsApp (WA)',
                    hintText: 'Contoh: 0812xxxx',
                    prefixIcon: Icon(Icons.phone_android),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    labelText: 'Password (Min. 6 Karakter)',
                    prefixIcon: const Icon(Icons.lock),
                    suffixIcon: IconButton(
                      icon: Icon(obscure ? Icons.visibility : Icons.visibility_off),
                      onPressed: () => setDlg(() => obscure = !obscure),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFD97706)),
              icon: saving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Icon(Icons.check),
              label: const Text('Simpan Owner'),
              onPressed: saving
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      final phone = phoneCtrl.text.trim();
                      final pass = passCtrl.text.trim();

                      if (name.length < 3 || pass.length < 6) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Nama minimal 3 huruf dan password minimal 6 karakter.'),
                            backgroundColor: Colors.red,
                          ),
                        );
                        return;
                      }

                      setDlg(() => saving = true);
                      try {
                        await _supabase.rpc('create_co_owner', params: {
                          'p_full_name': name,
                          'p_phone': phone,
                          'p_password': pass,
                        });
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Owner "$name" berhasil dibuat dan langsung aktif!'),
                              backgroundColor: Colors.green,
                            ),
                          );
                        }
                        _loadData(silent: true);
                      } catch (e) {
                        setDlg(() => saving = false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Gagal: $e'), backgroundColor: Colors.red),
                          );
                        }
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _changeUserRole(JsonMap user, String newRole) async {
    final isPromoting = newRole == 'owner';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isPromoting ? 'Angkat Menjadi Owner?' : 'Turunkan ke Pegawai?'),
        content: Text(
          isPromoting
              ? '"${user['full_name']}" akan mendapatkan akses penuh sebagai Owner (melihat HPP modal, laporan pajak, mengelola karyawan, dan bebas akses luar Wi-Fi).'
              : '"${user['full_name']}" akan diubah menjadi Pegawai biasa dan mengikuti aturan penguncian Wi-Fi toko.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: isPromoting ? const Color(0xFFD97706) : const Color(0xFF1E3A8A),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isPromoting ? 'Ya, Jadikan Owner' : 'Ya, Jadikan Pegawai'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _supabase.from('profiles').update({
        'role': newRole,
        'status': 'active',
        if (isPromoting) 'allow_outside_wifi': true,
      }).eq('id', user['id']);
      _loadData(silent: true);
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

  Future<void> _deleteUser(JsonMap user) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Permanen Akun?'),
        content: Text('Akun "${user['full_name']}" akan langsung dicabut aksesnya dan dihapus dari sistem.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus Akun'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _supabase.rpc('delete_employee_user', params: {'target_user_id': user['id']});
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
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Daftar Owner & Karyawan',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFFD97706)),
                onPressed: _showAddOwnerDialog,
                icon: const Icon(Icons.person_add_alt_1, size: 18),
                label: const Text('+ Owner Baru'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _users.isEmpty
                ? const Center(child: Text('Belum ada akun terdaftar.'))
                : ListView.builder(
                    itemCount: _users.length,
                    itemBuilder: (ctx, i) {
                      final user = _users[i];
                      final isSelf = user['id'] == _currentUserId;
                      final isOwnerRole = user['role'] == 'owner';
                      final isPending = user['status'] == 'pending';
                      final allowOutside = user['allow_outside_wifi'] == true;

                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        color: isOwnerRole ? Colors.amber.shade50.withOpacity(0.5) : null,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor: isOwnerRole
                                        ? const Color(0xFFD97706)
                                        : (isPending ? Colors.orange : Colors.green),
                                    child: Icon(
                                      isOwnerRole
                                          ? Icons.verified_user
                                          : (isPending ? Icons.hourglass_bottom : Icons.person),
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                '${user['full_name']}${isSelf ? ' (Anda)' : ''}',
                                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: isOwnerRole ? Colors.amber.shade700 : Colors.blueGrey.shade600,
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                isOwnerRole ? 'OWNER' : 'PEGAWAI',
                                                style: const TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        Text(
                                          'WA: ${user['phone'] ?? '-'} • Status: ${user['status'].toString().toUpperCase()}',
                                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (!isOwnerRole && isPending)
                                    FilledButton(
                                      style: FilledButton.styleFrom(backgroundColor: Colors.green),
                                      onPressed: () => _approveEmployee(user['id']),
                                      child: const Text('ACC'),
                                    ),
                                  if (!isSelf)
                                    IconButton(
                                      tooltip: 'Hapus Akun',
                                      icon: const Icon(Icons.delete_forever, color: Colors.red),
                                      onPressed: () => _deleteUser(user),
                                    ),
                                ],
                              ),
                              const Divider(),
                              if (isOwnerRole) ...[
                                Row(
                                  children: [
                                    const Expanded(
                                      child: Text(
                                        'Hak Akses Penuh Owner • Bebas Akses Luar Wi-Fi',
                                        style: TextStyle(fontSize: 12, color: Colors.black87, fontWeight: FontWeight.w500),
                                      ),
                                    ),
                                    if (!isSelf)
                                      TextButton.icon(
                                        onPressed: () => _changeUserRole(user, 'pegawai'),
                                        icon: const Icon(Icons.arrow_downward, size: 16),
                                        label: const Text('Jadikan Pegawai', style: TextStyle(fontSize: 12)),
                                      ),
                                  ],
                                ),
                              ] else ...[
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
                                  onChanged: (val) => _toggleOutsideWifi(user, val),
                                ),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: () => _changeUserRole(user, 'owner'),
                                    icon: const Icon(Icons.verified_user, size: 16, color: Color(0xFFD97706)),
                                    label: const Text(
                                      'Angkat Jadi Owner',
                                      style: TextStyle(fontSize: 12, color: Color(0xFFD97706), fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ),
                              ],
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
