import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../services/image_watermark_service.dart';
import '../services/local_db_service.dart';
import '../services/location_service.dart';
import '../services/sync_service.dart';
import 'asset_registration_screen.dart';
import 'login_screen.dart';

class DriverScannerScreen extends StatefulWidget {
  final UserProfile user;

  const DriverScannerScreen({super.key, required this.user});

  @override
  State<DriverScannerScreen> createState() => _DriverScannerScreenState();
}

class _DriverScannerScreenState extends State<DriverScannerScreen> {
  final MobileScannerController _scannerCtrl = MobileScannerController(
    formats: [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.normal,
  );
  bool _processingScan = false;
  bool _cameraGranted = false;
  int _pendingCount = 0;

  static const List<String> _quickTagOptions = [
    'Normal/Bersih',
    'Volume Meluber',
    'Akses Terhalang',
    'Bin Rusak',
  ];

  @override
  void initState() {
    super.initState();
    _initCameraPermission();
    _refreshQueueAndSync();
  }

  Future<void> _initCameraPermission() async {
    var status = await Permission.camera.status;
    if (!status.isGranted) {
      status = await Permission.camera.request();
    }
    if (mounted) {
      setState(() => _cameraGranted = status.isGranted);
    }
  }

  Future<void> _refreshQueueAndSync() async {
    await SyncService.flushPickupQueue();
    final cnt = await LocalDbService.instance.getPendingQueueCount();
    if (mounted) setState(() => _pendingCount = cnt);
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_processingScan) return;
    final raw = capture.barcodes.isEmpty
        ? null
        : capture.barcodes.first.rawValue?.trim();
    if (raw == null || raw.isEmpty) return;

    await _processQrCode(raw);
  }

  Future<void> _showManualQrDialog() async {
    final ctrl = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Input Kode QR Manual'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Kode QR Bin',
            hintText: 'Contoh: BIN-001',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Lanjut'),
          ),
        ],
      ),
    );
    if (code != null && code.isNotEmpty) {
      await _processQrCode(code);
    }
  }

  Future<void> _processQrCode(String raw) async {
    if (_processingScan) return;
    setState(() => _processingScan = true);
    try {
      await _scannerCtrl.stop();
    } catch (_) {}

    try {
      final bin = await LocalDbService.instance.findBinByQr(raw);
      if (bin == null) {
        _showSnack('QR "$raw" tidak ditemukan. Lakukan sinkronisasi data.');
        return;
      }

      if (bin.status == 'unregistered') {
        if (widget.user.role == 'admin') {
          if (mounted) {
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => AssetRegistrationScreen(bin: bin),
              ),
            );
          }
        } else {
          _showSnack('Bin ${bin.qrCode} belum diregistrasi oleh Admin/Surveyor.');
        }
        return;
      }

      // Validasi cooldown 2 jam secara lokal
      final lastScan = await LocalDbService.instance.getLastScanTime(bin.id);
      if (lastScan != null) {
        final diff = DateTime.now().difference(lastScan);
        if (diff < AppConfig.scanCooldown) {
          final sisaMenit = (AppConfig.scanCooldown - diff).inMinutes;
          _showSnack(
            'Bin ${bin.qrCode} baru diangkut. Cooldown tersisa $sisaMenit menit.',
          );
          return;
        }
      }

      // Hitung jarak GPS (tetap boleh scan dengan flag jika > 50m)
      final pos = await LocationService.getCurrentPosition();
      double? distanceMeters;
      bool isOutOfRange = false;
      if (pos != null && bin.latitude != null && bin.longitude != null) {
        distanceMeters = LocationService.haversineMeters(
          pos.latitude,
          pos.longitude,
          bin.latitude!,
          bin.longitude!,
        );
        isOutOfRange = distanceMeters > AppConfig.geofenceRadiusMeters;
      }

      // Cek lintas rute (tetap boleh scan dengan flag + catatan)
      final bool isCrossRoute =
          bin.groupId != null && bin.groupId != widget.user.groupId;

      // Tap 2: Buka kamera otomatis untuk 1 foto kondisi setelah diangkut
      final photo = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 1280,
      );
      if (photo == null) {
        _showSnack('Pengambilan foto dibatalkan.');
        return;
      }

      // Tap 3: Pilih Quick-Tag & Catatan lalu Simpan
      if (!mounted) return;
      await _showQuickTagSheet(
        bin: bin,
        rawPhotoPath: photo.path,
        lat: pos?.latitude,
        lon: pos?.longitude,
        distanceMeters: distanceMeters,
        isOutOfRange: isOutOfRange,
        isCrossRoute: isCrossRoute,
      );
    } finally {
      if (mounted) {
        setState(() => _processingScan = false);
        try {
          await _scannerCtrl.start();
        } catch (_) {}
      }
    }
  }

  Future<void> _showQuickTagSheet({
    required BinModel bin,
    required String rawPhotoPath,
    double? lat,
    double? lon,
    double? distanceMeters,
    required bool isOutOfRange,
    required bool isCrossRoute,
  }) async {
    final selectedTags = <String>{'Normal/Bersih'};
    final noteCtrl = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 16,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Konfirmasi Angkut: ${bin.qrCode}',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                if (isOutOfRange)
                  Text(
                    'Peringatan: Jarak GPS ${distanceMeters?.round()} m (>50 m). Log akan ditandai flag.',
                    style: const TextStyle(color: Colors.orange, fontSize: 12),
                  ),
                if (isCrossRoute)
                  const Text(
                    'Info: Bin di luar rute kelompok Anda. Tambahkan catatan bila perlu.',
                    style: TextStyle(color: Colors.blue, fontSize: 12),
                  ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: _quickTagOptions.map((tag) {
                    final active = selectedTags.contains(tag);
                    return FilterChip(
                      label: Text(tag),
                      selected: active,
                      onSelected: (val) {
                        setSheetState(() {
                          if (val) {
                            selectedTags.add(tag);
                          } else if (selectedTags.length > 1) {
                            selectedTags.remove(tag);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Catatan (Opsional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () async {
                    final now = DateTime.now();
                    final dir = await getApplicationDocumentsDirectory();
                    final outPath = p.join(
                      dir.path,
                      'pickup_${bin.qrCode}_${now.millisecondsSinceEpoch}.jpg',
                    );

                    await ImageWatermarkService.processAndSave(
                      sourcePath: rawPhotoPath,
                      outputPath: outPath,
                      qrCode: bin.qrCode,
                      driverLabel: '${widget.user.fullName} (${widget.user.nip})',
                      timestamp: now,
                      latitude: lat,
                      longitude: lon,
                    );

                    final online = await SyncService.isOnline();
                    await LocalDbService.instance.enqueuePickup(
                      PickupQueueItem(
                        binId: bin.id,
                        qrCode: bin.qrCode,
                        driverId: widget.user.id,
                        groupId: widget.user.groupId ?? bin.groupId,
                        scannedAt: now.toIso8601String(),
                        scanLatitude: lat,
                        scanLongitude: lon,
                        distanceMeters: distanceMeters,
                        isOutOfRange: isOutOfRange,
                        isCrossRoute: isCrossRoute,
                        note: noteCtrl.text.trim().isEmpty
                            ? null
                            : noteCtrl.text.trim(),
                        localPhotoPath: outPath,
                        quickTags: selectedTags.toList(),
                        isOfflineSync: !online,
                      ),
                    );

                    await LocalDbService.instance.setLastScanTime(bin.id, now);
                    if (ctx.mounted) Navigator.pop(ctx);
                    await _refreshQueueAndSync();
                    _showSnack('Data pengangkutan ${bin.qrCode} tersimpan.');
                  },
                  child: const Text('Simpan Pengangkutan'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  void dispose() {
    _scannerCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Scan QR (${widget.user.nip})'),
        actions: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Chip(
                label: Text('Antrean: $_pendingCount'),
                backgroundColor:
                    _pendingCount > 0 ? Colors.orange.shade100 : Colors.green.shade100,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Input QR Manual',
            icon: const Icon(Icons.keyboard),
            onPressed: _showManualQrDialog,
          ),
          IconButton(
            tooltip: 'Sinkronkan Sekarang',
            icon: const Icon(Icons.sync),
            onPressed: () async {
              await SyncService.syncMasterBins();
              await _refreshQueueAndSync();
              _showSnack('Sinkronisasi selesai.');
            },
          ),
          IconButton(
            tooltip: 'Keluar',
            icon: const Icon(Icons.logout),
            onPressed: () async {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setBool('remember_device', false);
              await prefs.remove('cached_user_profile');
              await Supabase.instance.client.auth.signOut();
              if (!mounted) return;
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => const LoginScreen()),
              );
            },
          ),
        ],
      ),
      body: !_cameraGranted
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.camera_alt_outlined, size: 56, color: Colors.grey),
                    const SizedBox(height: 12),
                    const Text(
                      'Izin kamera diperlukan untuk memindai QR Code bin.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _initCameraPermission,
                      child: const Text('Izinkan Kamera'),
                    ),
                  ],
                ),
              ),
            )
          : Stack(
              children: [
                MobileScanner(
                  controller: _scannerCtrl,
                  onDetect: _onDetect,
                  errorBuilder: (context, error, child) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline,
                                size: 48, color: Colors.red),
                            const SizedBox(height: 12),
                            Text(
                              'Kamera error (${error.errorCode.name}): ${error.errorDetails?.message ?? "Tidak diketahui"}',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: () => _scannerCtrl.start(),
                              child: const Text('Muat Ulang Kamera'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: double.infinity,
                    color: Colors.black54,
                    padding: const EdgeInsets.all(12),
                    child: const Text(
                      'Arahkan kamera ke stiker QR Code pada bin sampah',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
