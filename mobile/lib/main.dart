import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'config/app_config.dart';
import 'models/models.dart';
import 'screens/driver_scanner_screen.dart';
import 'screens/login_screen.dart';
import 'services/device_service.dart';
import 'services/sync_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    anonKey: AppConfig.supabaseAnonKey,
  );

  runApp(const BinMonitoringApp());
}

class BinMonitoringApp extends StatelessWidget {
  const BinMonitoringApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Monitoring Bin Sampah',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.teal,
        useMaterial3: true,
      ),
      home: const AuthGateScreen(),
    );
  }
}

class AuthGateScreen extends StatefulWidget {
  const AuthGateScreen({super.key});

  @override
  State<AuthGateScreen> createState() => _AuthGateScreenState();
}

class _AuthGateScreenState extends State<AuthGateScreen> {
  @override
  void initState() {
    super.initState();
    _resolveSession();
  }

  Future<void> _resolveSession() async {
    final prefs = await SharedPreferences.getInstance();
    final remember = prefs.getBool('remember_device') ?? false;
    final sb = Supabase.instance.client;
    final session = sb.auth.currentSession;

    if (!remember || session == null) {
      _goToLogin();
      return;
    }

    UserProfile? profile;
    final cachedJson = prefs.getString('cached_user_profile');
    if (cachedJson != null && cachedJson.isNotEmpty) {
      try {
        profile = UserProfile.fromMap(
          Map<String, dynamic>.from(jsonDecode(cachedJson) as Map),
        );
      } catch (_) {}
    }

    final online = await SyncService.isOnline();
    if (online) {
      try {
        final dev = await DeviceService.getDeviceIdentity();
        final devCheck = await sb.rpc('check_or_register_device', params: {
          'p_device_id': dev.deviceId,
          'p_device_model': dev.deviceModel,
        });
        final allowed = (devCheck['allowed'] as bool?) ?? false;
        if (!allowed) {
          await _clearAndLogout(prefs, sb);
          return;
        }

        final row = await sb
            .from('users')
            .select('id, nip, full_name, role, group_id, is_active')
            .eq('id', session.user.id)
            .single();
        profile = UserProfile.fromMap(Map<String, dynamic>.from(row));
        if (!profile.isActive) {
          await _clearAndLogout(prefs, sb);
          return;
        }

        await prefs.setString('cached_user_profile', jsonEncode(profile.toMap()));
        await SyncService.syncMasterBins();
      } catch (_) {
        // Jika jaringan bermasalah saat startup, tetap pakai profil cache lokal
      }
    }

    if (profile != null && profile.isActive) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => DriverScannerScreen(user: profile!),
        ),
      );
    } else {
      _goToLogin();
    }
  }

  Future<void> _clearAndLogout(
    SharedPreferences prefs,
    SupabaseClient sb,
  ) async {
    await prefs.setBool('remember_device', false);
    await prefs.remove('cached_user_profile');
    await sb.auth.signOut();
    _goToLogin();
  }

  void _goToLogin() {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: CircularProgressIndicator()),
    );
  }
}
