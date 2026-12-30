import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/models.dart';
import 'local_db_service.dart';

class SyncService {
  static SupabaseClient get _sb => Supabase.instance.client;

  static Future<bool> isOnline() async {
    final result = await Connectivity().checkConnectivity();
    return !result.contains(ConnectivityResult.none);
  }

  /// Unduh data master bin ke SQLite lokal agar validasi QR & GPS tetap jalan offline.
  static Future<int> syncMasterBins() async {
    if (!await isOnline()) return 0;

    final rows = await _sb.from('bins').select(
          'id, qr_code, status, repair_status, group_id, latitude, longitude, district, landmark',
        );

    final bins = (rows as List)
        .map((e) => BinModel.fromMap(Map<String, dynamic>.from(e)))
        .toList();

    await LocalDbService.instance.replaceCachedBins(bins);
    return bins.length;
  }

  /// Unggah antrean offline ke Supabase Storage + tabel pickup_logs.
  static Future<int> flushPickupQueue() async {
    if (!await isOnline()) return 0;

    final queue = await LocalDbService.instance.getPendingQueue();
    int uploaded = 0;

    for (final item in queue) {
      try {
        String? photoUrl;
        final file = File(item.localPhotoPath);
        if (await file.exists()) {
          final storagePath =
              'pickups/${item.driverId}/${item.qrCode}_${DateTime.now().millisecondsSinceEpoch}.jpg';
          await _sb.storage.from('bin-photos').upload(storagePath, file);
          photoUrl = _sb.storage.from('bin-photos').getPublicUrl(storagePath);
        }

        await _sb.from('pickup_logs').insert({
          'bin_id': item.binId,
          'driver_id': item.driverId,
          'group_id': item.groupId,
          'scanned_at': item.scannedAt,
          'scan_latitude': item.scanLatitude,
          'scan_longitude': item.scanLongitude,
          'distance_meters': item.distanceMeters,
          'is_out_of_range': item.isOutOfRange,
          'is_cross_route': item.isCrossRoute,
          'note': item.note,
          'photo_url': photoUrl,
          'quick_tags': item.quickTags,
          'is_offline_sync': item.isOfflineSync,
        });

        if (item.localId != null) {
          await LocalDbService.instance.deleteQueueItem(item.localId!);
        }
        if (await file.exists()) {
          await file.delete();
        }
        uploaded++;
      } catch (_) {
        // Biarkan tetap di antrean untuk dicoba ulang saat sinyal stabil.
      }
    }

    return uploaded;
  }
}
