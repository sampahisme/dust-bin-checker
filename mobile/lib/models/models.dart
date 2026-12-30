class UserProfile {
  final String id;
  final String nip;
  final String fullName;
  final String role; // 'driver' | 'admin'
  final String? groupId;
  final bool isActive;

  UserProfile({
    required this.id,
    required this.nip,
    required this.fullName,
    required this.role,
    this.groupId,
    required this.isActive,
  });

  factory UserProfile.fromMap(Map<String, dynamic> map) {
    return UserProfile(
      id: map['id'] as String,
      nip: map['nip'] as String,
      fullName: map['full_name'] as String,
      role: map['role'] as String,
      groupId: map['group_id'] as String?,
      isActive: (map['is_active'] as bool?) ?? true,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'nip': nip,
        'full_name': fullName,
        'role': role,
        'group_id': groupId,
        'is_active': isActive,
      };
}

class BinModel {
  final String id;
  final String qrCode;
  final String status; // 'unregistered' | 'active' | 'damaged' | 'missing'
  final String? repairStatus;
  final String? groupId;
  final double? latitude;
  final double? longitude;
  final String? district;
  final String? landmark;

  BinModel({
    required this.id,
    required this.qrCode,
    required this.status,
    this.repairStatus,
    this.groupId,
    this.latitude,
    this.longitude,
    this.district,
    this.landmark,
  });

  factory BinModel.fromMap(Map<String, dynamic> map) {
    return BinModel(
      id: map['id'] as String,
      qrCode: map['qr_code'] as String,
      status: map['status'] as String,
      repairStatus: map['repair_status'] as String?,
      groupId: map['group_id'] as String?,
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
      district: map['district'] as String?,
      landmark: map['landmark'] as String?,
    );
  }

  Map<String, dynamic> toSqlite() => {
        'id': id,
        'qr_code': qrCode,
        'status': status,
        'repair_status': repairStatus,
        'group_id': groupId,
        'latitude': latitude,
        'longitude': longitude,
        'district': district,
        'landmark': landmark,
      };
}

class PickupQueueItem {
  final int? localId;
  final String binId;
  final String qrCode;
  final String driverId;
  final String? groupId;
  final String scannedAt;
  final double? scanLatitude;
  final double? scanLongitude;
  final double? distanceMeters;
  final bool isOutOfRange;
  final bool isCrossRoute;
  final String? note;
  final String localPhotoPath;
  final List<String> quickTags;
  final bool isOfflineSync;

  PickupQueueItem({
    this.localId,
    required this.binId,
    required this.qrCode,
    required this.driverId,
    this.groupId,
    required this.scannedAt,
    this.scanLatitude,
    this.scanLongitude,
    this.distanceMeters,
    required this.isOutOfRange,
    required this.isCrossRoute,
    this.note,
    required this.localPhotoPath,
    required this.quickTags,
    required this.isOfflineSync,
  });
}
