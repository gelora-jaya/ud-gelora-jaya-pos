import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/wifi_guard_service.dart';
import 'pos_screen.dart';
import 'quick_scan_screen.dart';
import 'inventory_screen.dart';
import 'debt_screen.dart';
import 'report_tax_screen.dart';
import 'employee_screen.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final _supabase = Supabase.instance.client;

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

  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  Future<void> _submit() async {
    setState(() => _loading = true);
    try {
      if (_isRegister) {
        if (_nameCtrl.text.trim().isEmpty || _phoneCtrl.text.trim().isEmpty) {
          throw Exception('Nama lengkap dan nomor HP/WA wajib diisi.');
        }
        await _supabase.auth.signUp(
          email: _emailCtrl.text.trim(),
          password: _passCtrl.text.trim(),
          data: {
            'full_name': _nameCtrl.text.trim(),
            'phone': _phoneCtrl.text.trim(),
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
          email: _emailCtrl.text.trim(),
          password: _passCtrl.text.trim(),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal: $e'), backgroundColor: Colors.red),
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
                    if (_isRegister) ...[
                      TextField(
                        controller: _nameCtrl,
                        decoration: const InputDecoration(labelText: 'Nama Lengkap Karyawan', prefixIcon: Icon(Icons.person)),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _phoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(labelText: 'Nomor HP / WhatsApp', prefixIcon: Icon(Icons.phone)),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.email)),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _passCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Password', prefixIcon: Icon(Icons.lock)),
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
  Map<String, dynamic>? _profile;
  bool _wifiAllowed = false;
  String _blockReason = '';

  @override
  void initState() {
    super.initState();
    _verify();
  }

  Future<void> _verify() async {
    setState(() => _checking = true);
    try {
      final profile = await _supabase.from('profiles').select().eq('id', widget.userId).single();
      _profile = profile;

      if (profile['status'] == 'active') {
        final wifiCheck = await WifiGuardService.verifyAccess(profile['role']);
        _wifiAllowed = wifiCheck['allowed'] == true;
        _blockReason = wifiCheck['reason'] ?? '';
      }
    } catch (e) {
      _blockReason = 'Gagal memverifikasi akun: $e';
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
                        'Halo ${_profile?['full_name']}, akun Anda telah terdaftar namun belum diaktifkan oleh Owner UD GELORA JAYA.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          FilledButton.icon(onPressed: _verify, icon: const Icon(Icons.refresh), label: const Text('Cek Status')),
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
                            FilledButton.icon(onPressed: _verify, icon: const Icon(Icons.wifi_find), label: const Text('Cek Ulang Wi-Fi')),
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
  final Map<String, dynamic> profile;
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
            const Text('UD GELORA JAYA', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: _isOwner ? Colors.amber.shade700 : Colors.teal.shade700,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                _isOwner ? 'OWNER' : 'PEGAWAI: ${widget.profile['full_name']}',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        actions: [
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
