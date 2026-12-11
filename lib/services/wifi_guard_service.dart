import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef JsonMap = Map<String, dynamic>;

class WifiGuardService {
  static final _supabase = Supabase.instance.client;

  static Future<String?> getCurrentPublicIp() async {
    try {
      final res = await http
          .get(Uri.parse('https://api.ipify.org?format=json'))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        return jsonDecode(res.body)['ip'];
      }
    } catch (_) {}
    return null;
  }

  static Future<JsonMap> verifyAccess(JsonMap profile) async {
    final role = profile['role']?.toString() ?? 'pegawai';
    final allowOutsideWifi = profile['allow_outside_wifi'] == true;

    if (role == 'owner') {
      final currentIp = await getCurrentPublicIp();
      try {
        final settings = await _supabase.from('store_settings').select().eq('id', 1).single();
        if (currentIp != null && settings['store_lat'] != null) {
          final pos = await Geolocator.getCurrentPosition();
          final dist = Geolocator.distanceBetween(
            pos.latitude,
            pos.longitude,
            settings['store_lat'],
            settings['store_lng'],
          );
          if (dist <= (settings['allowed_radius_meters'] ?? 120)) {
            await _supabase.from('store_settings').update({
              'allowed_public_ip': currentIp,
              'updated_at': DateTime.now().toIso8601String(),
            }).eq('id', 1);
          }
        }
      } catch (_) {}
      return {'allowed': true, 'reason': 'Akses Owner Terverifikasi'};
    }

    if (allowOutsideWifi) {
      return {'allowed': true, 'reason': 'Karyawan Terpercaya (Bebas Akses Luar Wi-Fi)'};
    }

    final settings = await _supabase.from('store_settings').select().eq('id', 1).single();
    final allowedIp = settings['allowed_public_ip'] as String?;
    final currentIp = await getCurrentPublicIp();

    if (allowedIp == null || allowedIp.isEmpty) {
      return {
        'allowed': false,
        'reason': 'Wi-Fi toko belum dikunci oleh Owner. Minta Owner menekan "Kunci Wi-Fi Sekarang" atau mengaktifkan izin "Akses Luar Wi-Fi" untuk akun Anda.'
      };
    }

    if (currentIp == null || currentIp != allowedIp) {
      return {
        'allowed': false,
        'reason': 'Akses Ditolak: Akun Anda hanya diizinkan masuk melalui Wi-Fi IndiHome UD GELORA JAYA.'
      };
    }

    return {'allowed': true, 'reason': 'Terhubung ke Wi-Fi Toko'};
  }
}
