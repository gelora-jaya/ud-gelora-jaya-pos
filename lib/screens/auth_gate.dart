import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/sync_offline_service.dart';
import '../services/wifi_guard_service.dart';
import 'pos_screen.dart';
import 'quick_scan_screen.dart';
import 'inventory_screen.dart';
import 'debt_screen.dart';
import 'report_tax_screen.dart';
import 'employee_screen.dart';

typedef JsonMap = Map<String, dynamic>;

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final _supabase = Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    SyncOfflineService.init();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: _supabase.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = _supabase.auth.currentSession;
        if (session == null) {
          return const LoginRegisterScreen();
        }
        return AccessVerificationScreen(userId: session.user.id);
      },
    );
  }
}

class LoginRegisterScreen extends StatefulWidget {
  const LoginRegisterScreen({super.key});

  @override
  State<LoginRegisterScreen> createState() => _LoginRegisterScreenState();
}

class _LoginRegisterScreenState extends State<LoginRegisterScreen> {
  final _supabase = Supabase.instance.client;
  bool _isRegister = false;
  bool _loading = false;
  bool _obscurePass = true;

  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  String _toInternalEmail(String rawName) {
    final clean = rawName.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    return '$clean@udgelorajaya.id';
  }

  Future<void> _submit() async {
    final rawName = _nameCtrl.text.trim();
    final pass = _passCtrl.text.trim();
    final cleanId = rawName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

    if (cleanId.length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nama minimal 3 huruf/angka.'), backgroundColor: Colors.red),
      );
      return;
    }

    if (pass.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Password minimal 6 karakter.'), backgroundColor: Colors.red),
      );
      return;
    }

    setState(() => _loading = true);
    try {
      final internalEmail = _toInternalEmail(rawName);

      if (_isRegister) {
        final phone = _phoneCtrl.text.trim();
        if (phone.length < 9) {
          throw Exception('Nomor WhatsApp wajib diisi dengan benar (contoh: 0812xxxx).');
        }

        await _supabase.auth.signUp(
          email: internalEmail,
          password: pass,
          data: {
            'full_name': rawName,
            'phone': phone,
            'role': 'pegawai',
          },
        );

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Pendaftaran berhasil! Menunggu persetujuan Owner UD GELORA JAYA.'),
              backgroundColor: Colors.green,
            ),
          );
        }
      } else {
        await _supabase.auth.signInWithPassword(
          email: internalEmail,
          password: pass,
        );
      }
    } on AuthException catch (e) {
      String msg = e.message;
      if (msg.toLowerCase().contains('already registered')) {
        msg = 'Nama "$rawName" sudah dipakai. Tambahkan angka/nama belakang.';
      } else if (msg.toLowerCase().contains('invalid login')) {
        msg = 'Nama atau password salah. Pastikan penulisan nama sama seperti saat mendaftar.';
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: Colors.red),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'.replaceFirst('Exception: ', '')), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.store_mall_directory, size: 56, color: Color(0xFF1E3A8A)),
                    const SizedBox(height: 8),
                    const Text(
                      'UD GELORA JAYA',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Color(0xFF1E3A8A)),
                    ),
                    const Text('Sistem Kasir, Stok Gudang & Piutang Proyek', style: TextStyle(color: Colors.grey)),
                    const SizedBox(height: 24),
                    TextField(
                      controller: _nameCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: _isRegister ? 'Nama Lengkap / Nama Login' : 'Nama',
                        hintText: 'Contoh: Grandy',
                        prefixIcon: const Icon(Icons.person),
                      ),
                    ),
                    if (_isRegister) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _phoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Nomor WhatsApp (WA)',
                          hintText: 'Contoh: 081217519169',
                          prefixIcon: Icon(Icons.phone_android),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: _passCtrl,
                      obscureText: _obscurePass,
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock),
                        suffixIcon: IconButton(
                          icon: Icon(_obscurePass ? Icons.visibility : Icons.visibility_off),
                          onPressed: () => setState(() => _obscurePass = !_obscurePass),
                        ),
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton(
                        onPressed: _loading ? null : _submit,
                        child: _loading
                            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                            : Text(_isRegister ? 'Daftar Akun Karyawan' : 'Masuk Aplikasi'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () => setState(() => _isRegister = !_isRegister),
                      child: Text(
                        _isRegister
                            ? 'Sudah punya akun? Masuk di sini'
                            : 'Karyawan baru? Daftar di sini (Perlu ACC Owner)',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AccessVerificationScreen extends StatefulWidget {
  final String userId;
  const AccessVerificationScreen({super.key, required this.userId});

  @override
  State<AccessVerificationScreen> createState() => _AccessVerificationScreenState();
}

class _AccessVerificationScreenState extends State<AccessVerificationScreen> {
  final _supabase = Supabase.instance.client;
  bool _checking = true;
  JsonMap? _profile;
  bool _wifiAllowed = false;
  String _blockReason = '';
  Timer? _autoPollTimer;

  @override
  void initState() {
    super.initState();
    _verify(silent: false);
    SyncOfflineService.syncTick.addListener(_onRemoteSync);
    _autoPollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_profile == null || _profile?['status'] != 'active' || !_wifiAllowed) {
        _verify(silent: true);
      }
    });
  }

  @override
  void dispose() {
    SyncOfflineService.syncTick.removeListener(_onRemoteSync);
    _autoPollTimer?.cancel();
    super.dispose();
  }

  void _onRemoteSync() {
    _verify(silent: true);
  }

  Future<void> _verify({bool silent = false}) async {
    if (!silent && mounted) setState(() => _checking = true);
    try {
      final profile = await _supabase.from('profiles').select().eq('id', widget.userId).single();
      _profile = profile;

      if (profile['status'] == 'active') {
        final wifiCheck = await WifiGuardService.verifyAccess(profile);
        _wifiAllowed = wifiCheck['allowed'] == true;
        _blockReason = wifiCheck['reason'] ?? '';
      } else {
        _wifiAllowed = false;
      }
    } catch (e) {
      if (_profile != null && _profile!['status'] == 'active' &&
          (_profile!['role'] == 'owner' || _profile!['allow_outside_wifi'] == true)) {
        _wifiAllowed = true;
      } else {
        _blockReason = 'Gagal memverifikasi akun: $e';
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Memverifikasi hak akses & jaringan Wi-Fi UD GELORA JAYA...'),
            ],
          ),
        ),
      );
    }

    final status = _profile?['status'] ?? 'pending';

    if (status == 'pending') {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.hourglass_top, size: 60, color: Colors.orange),
                      const SizedBox(height: 12),
                      const Text('Menunggu Konfirmasi Owner', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text(
                        'Halo ${_profile?['full_name'] ?? 'Karyawan'}, akun Anda telah terdaftar (WA: ${_profile?['phone'] ?? '-'}). Layar ini akan otomatis terbuka begitu Owner menyetujui akun Anda.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          FilledButton.icon(onPressed: () => _verify(silent: false), icon: const Icon(Icons.refresh), label: const Text('Cek Status')),
                          const SizedBox(width: 12),
                          OutlinedButton(onPressed: () => _supabase.auth.signOut(), child: const Text('Keluar')),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (status == 'revoked' || !_wifiAllowed) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.wifi_off, size: 60, color: Colors.red),
                      const SizedBox(height: 12),
                      const Text('Akses Dibatasi', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.red)),
                      const SizedBox(height: 8),
                      Text(
                        status == 'revoked'
                            ? 'Akun karyawan Anda telah dinonaktifkan oleh Owner.'
                            : _blockReason,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (status != 'revoked')
                            FilledButton.icon(onPressed: () => _verify(silent: false), icon: const Icon(Icons.wifi_find), label: const Text('Cek Ulang Wi-Fi')),
                          const SizedBox(width: 12),
                          OutlinedButton(onPressed: () => _supabase.auth.signOut(), child: const Text('Keluar')),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return MainShellScreen(profile: _profile!);
  }
}

class MainShellScreen extends StatefulWidget {
  final JsonMap profile;
  const MainShellScreen({super.key, required this.profile});

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  int _selectedIndex = 0;

  bool get _isOwner => widget.profile['role'] == 'owner';

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      PosScreen(profile: widget.profile),
      QuickScanScreen(isOwner: _isOwner),
      InventoryScreen(profile: widget.profile),
      DebtScreen(profile: widget.profile),
      if (_isOwner) const ReportTaxScreen(),
      if (_isOwner) const EmployeeScreen(),
    ];

    final destinations = <NavigationDestination>[
      const NavigationDestination(icon: Icon(Icons.point_of_sale), label: 'Kasir'),
      const NavigationDestination(icon: Icon(Icons.qr_code_scanner), label: 'Cek Harga'),
      const NavigationDestination(icon: Icon(Icons.inventory_2), label: 'Stok & Gudang'),
      const NavigationDestination(icon: Icon(Icons.receipt_long), label: 'Bon Proyek'),
      if (_isOwner) const NavigationDestination(icon: Icon(Icons.bar_chart), label: 'Laporan/Pajak'),
      if (_isOwner) const NavigationDestination(icon: Icon(Icons.admin_panel_settings), label: 'Karyawan & Toko'),
    ];

    final isWide = MediaQuery.of(context).size.width >= 900;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Flexible(
              child: Text('UD GELORA JAYA', overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: _isOwner ? Colors.amber.shade700 : Colors.teal.shade700,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                _isOwner ? 'OWNER' : '${widget.profile['full_name']}',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        actions: [
          ValueListenableBuilder<bool>(
            valueListenable: SyncOfflineService.isOnline,
            builder: (context, online, _) {
              return ValueListenableBuilder<int>(
                valueListenable: SyncOfflineService.pendingCount,
                builder: (context, pending, _) {
                  return InkWell(
                    onTap: () => SyncOfflineService.flushQueue(),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: !online
                            ? Colors.red.shade700
                            : (pending > 0 ? Colors.orange.shade800 : Colors.green.shade700),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(online ? Icons.cloud_done : Icons.cloud_off, size: 14, color: Colors.white),
                          const SizedBox(width: 4),
                          Text(
                            !online
                                ? 'Offline${pending > 0 ? ' ($pending)' : ''}'
                                : (pending > 0 ? 'Kirim ($pending)' : 'Sinkron'),
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
          IconButton(
            tooltip: 'Keluar Akun',
            icon: const Icon(Icons.logout),
            onPressed: () => Supabase.instance.client.auth.signOut(),
          ),
        ],
      ),
      body: isWide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: _selectedIndex,
                  onDestinationSelected: (i) => setState(() => _selectedIndex = i),
                  labelType: NavigationRailLabelType.all,
                  destinations: destinations
                      .map((d) => NavigationRailDestination(icon: d.icon, label: Text(d.label)))
                      .toList(),
                ),
                const VerticalDivider(width: 1),
                Expanded(child: pages[_selectedIndex]),
              ],
            )
          : pages[_selectedIndex],
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (i) => setState(() => _selectedIndex = i),
              destinations: destinations,
            ),
    );
  }
}
