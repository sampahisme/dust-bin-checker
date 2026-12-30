import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../services/device_service.dart';
import '../services/sync_service.dart';
import 'driver_scanner_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _nipCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _rememberDevice = true;
  bool _loading = false;
  String? _errorMsg;

  Future<void> _handleLogin() async {
    final nip = _nipCtrl.text.trim();
    final pass = _passCtrl.text;
    if (nip.isEmpty || pass.isEmpty) {
      setState(() => _errorMsg = 'NIP dan Password wajib diisi.');
      return;
    }

    setState(() {
      _loading = true;
      _errorMsg = null;
    });

    try {
      final sb = Supabase.instance.client;
      final email = '$nip@${AppConfig.authEmailDomain}';
      final authRes = await sb.auth.signInWithPassword(
        email: email,
        password: pass,
      );

      final uid = authRes.user?.id;
      if (uid == null) throw Exception('Gagal mendapatkan sesi user.');

      final dev = await DeviceService.getDeviceIdentity();
      final devCheck = await sb.rpc('check_or_register_device', params: {
        'p_device_id': dev.deviceId,
        'p_device_model': dev.deviceModel,
      });

      final allowed = (devCheck['allowed'] as bool?) ?? false;
      if (!allowed) {
        final reason = devCheck['reason']?.toString() ?? 'BLOCKED';
        if (mounted) {
          await _showDeviceBlockedDialog(uid, dev, reason);
        }
        await sb.auth.signOut();
        return;
      }

      final profileRow = await sb
          .from('users')
          .select('id, nip, full_name, role, group_id, is_active')
          .eq('id', uid)
          .single();

      final profile = UserProfile.fromMap(Map<String, dynamic>.from(profileRow));
      if (!profile.isActive) {
        await sb.auth.signOut();
        setState(() => _errorMsg = 'Akun dinonaktifkan oleh Admin.');
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('remember_device', _rememberDevice);
      if (_rememberDevice) {
        await prefs.setString('cached_user_profile', jsonEncode(profile.toMap()));
      } else {
        await prefs.remove('cached_user_profile');
      }

      await SyncService.syncMasterBins();

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => DriverScannerScreen(user: profile),
        ),
      );
    } on AuthException catch (e) {
      setState(() => _errorMsg = 'Login gagal: ${e.message}');
    } catch (e) {
      setState(() => _errorMsg = 'Terjadi kesalahan: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showDeviceBlockedDialog(
    String userId,
    DeviceIdentity dev,
    String reason,
  ) async {
    final reasonCtrl = TextEditingController();
    final msg = reason == 'MAX_DEVICES_REACHED'
        ? 'Akun ini sudah terdaftar di 2 perangkat aktif. Pergantian perangkat hanya dapat disetujui oleh Admin.'
        : 'Perangkat ini telah dinonaktifkan oleh Admin.';

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Perangkat Tidak Diizinkan'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(msg),
            const SizedBox(height: 12),
            Text('Perangkat: ${dev.deviceModel}',
                style: const TextStyle(fontSize: 12, color: Colors.grey)),
            const SizedBox(height: 8),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Alasan ganti perangkat',
                hintText: 'Contoh: HP lama rusak / ganti unit',
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup'),
          ),
          FilledButton(
            onPressed: () async {
              await Supabase.instance.client.from('device_requests').insert({
                'user_id': userId,
                'new_device_id': dev.deviceId,
                'new_device_model': dev.deviceModel,
                'reason': reasonCtrl.text.trim().isEmpty
                    ? 'Permohonan ganti perangkat'
                    : reasonCtrl.text.trim(),
              });
              if (ctx.mounted) {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Permohonan ganti perangkat terkirim ke Admin.'),
                  ),
                );
              }
            },
            child: const Text('Ajukan Ganti Perangkat'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _nipCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.delete_outline, size: 64, color: Colors.teal),
                const SizedBox(height: 12),
                const Text(
                  'Monitoring Bin Sampah',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Masuk menggunakan NIP Anda',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey),
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: _nipCtrl,
                  decoration: const InputDecoration(
                    labelText: 'NIP',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Password',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                ),
                CheckboxListTile(
                  value: _rememberDevice,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text(
                    'Ingat perangkat ini (tetap masuk)',
                    style: TextStyle(fontSize: 14),
                  ),
                  onChanged: (val) =>
                      setState(() => _rememberDevice = val ?? true),
                ),
                const SizedBox(height: 8),
                if (_errorMsg != null) ...[
                  Text(
                    _errorMsg!,
                    style: const TextStyle(color: Colors.red, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                ],
                FilledButton(
                  onPressed: _loading ? null : _handleLogin,
                  child: _loading
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Masuk'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
