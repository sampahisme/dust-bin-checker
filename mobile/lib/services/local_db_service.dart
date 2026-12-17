import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/models.dart';

class LocalDbService {
  static final LocalDbService instance = LocalDbService._();
  LocalDbService._();

  Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    final dbPath = await getDatabasesPath();
    _db = await openDatabase(
      p.join(dbPath, 'bin_monitoring.db'),
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE cached_bins (
            id TEXT PRIMARY KEY,
            qr_code TEXT UNIQUE NOT NULL,
            status TEXT NOT NULL,
            repair_status TEXT,
            group_id TEXT,
            latitude REAL,
            longitude REAL,
            district TEXT,
            landmark TEXT
          )
        ''');

        await db.execute('''
          CREATE TABLE pickup_queue (
            local_id INTEGER PRIMARY KEY AUTOINCREMENT,
            bin_id TEXT NOT NULL,
            qr_code TEXT NOT NULL,
            driver_id TEXT NOT NULL,
            group_id TEXT,
            scanned_at TEXT NOT NULL,
            scan_latitude REAL,
            scan_longitude REAL,
            distance_meters REAL,
            is_out_of_range INTEGER NOT NULL DEFAULT 0,
            is_cross_route INTEGER NOT NULL DEFAULT 0,
            note TEXT,
            local_photo_path TEXT NOT NULL,
            quick_tags_json TEXT NOT NULL,
            is_offline_sync INTEGER NOT NULL DEFAULT 0
          )
        ''');

        await db.execute('''
          CREATE TABLE local_cooldowns (
            bin_id TEXT PRIMARY KEY,
            last_scanned_at TEXT NOT NULL
          )
        ''');
      },
    );
    return _db!;
  }

  Future<void> replaceCachedBins(List<BinModel> bins) async {
    final d = await db;
    await d.transaction((txn) async {
      await txn.delete('cached_bins');
      for (final b in bins) {
        await txn.insert('cached_bins', b.toSqlite());
      }
    });
  }

  Future<BinModel?> findBinByQr(String qrCode) async {
    final d = await db;
    final rows = await d.query(
      'cached_bins',
      where: 'qr_code = ?',
      whereArgs: [qrCode.trim()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return BinModel.fromMap(rows.first);
  }

  Future<DateTime?> getLastScanTime(String binId) async {
    final d = await db;
    final rows = await d.query(
      'local_cooldowns',
      where: 'bin_id = ?',
      whereArgs: [binId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DateTime.tryParse(rows.first['last_scanned_at'] as String);
  }

  Future<void> setLastScanTime(String binId, DateTime scannedAt) async {
    final d = await db;
    await d.insert(
      'local_cooldowns',
      {'bin_id': binId, 'last_scanned_at': scannedAt.toIso8601String()},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> enqueuePickup(PickupQueueItem item) async {
    final d = await db;
    return d.insert('pickup_queue', {
      'bin_id': item.binId,
      'qr_code': item.qrCode,
      'driver_id': item.driverId,
      'group_id': item.groupId,
      'scanned_at': item.scannedAt,
      'scan_latitude': item.scanLatitude,
      'scan_longitude': item.scanLongitude,
      'distance_meters': item.distanceMeters,
      'is_out_of_range': item.isOutOfRange ? 1 : 0,
      'is_cross_route': item.isCrossRoute ? 1 : 0,
      'note': item.note,
      'local_photo_path': item.localPhotoPath,
      'quick_tags_json': jsonEncode(item.quickTags),
      'is_offline_sync': item.isOfflineSync ? 1 : 0,
    });
  }

  Future<List<PickupQueueItem>> getPendingQueue() async {
    final d = await db;
    final rows = await d.query('pickup_queue', orderBy: 'local_id ASC');
    return rows.map((r) {
      return PickupQueueItem(
        localId: r['local_id'] as int,
        binId: r['bin_id'] as String,
        qrCode: r['qr_code'] as String,
        driverId: r['driver_id'] as String,
        groupId: r['group_id'] as String?,
        scannedAt: r['scanned_at'] as String,
        scanLatitude: (r['scan_latitude'] as num?)?.toDouble(),
        scanLongitude: (r['scan_longitude'] as num?)?.toDouble(),
        distanceMeters: (r['distance_meters'] as num?)?.toDouble(),
        isOutOfRange: (r['is_out_of_range'] as int) == 1,
        isCrossRoute: (r['is_cross_route'] as int) == 1,
        note: r['note'] as String?,
        localPhotoPath: r['local_photo_path'] as String,
        quickTags: (jsonDecode(r['quick_tags_json'] as String) as List)
            .map((e) => e.toString())
            .toList(),
        isOfflineSync: (r['is_offline_sync'] as int) == 1,
      );
    }).toList();
  }

  Future<int> getPendingQueueCount() async {
    final d = await db;
    final res = await d.rawQuery('SELECT COUNT(*) AS cnt FROM pickup_queue');
    return Sqflite.firstIntValue(res) ?? 0;
  }

  Future<void> deleteQueueItem(int localId) async {
    final d = await db;
    await d.delete('pickup_queue', where: 'local_id = ?', whereArgs: [localId]);
  }
}
