import 'dart:io';
import 'dart:math';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DeviceIdentity {
  final String deviceId;
  final String deviceModel;

  DeviceIdentity({required this.deviceId, required this.deviceModel});
}

class DeviceService {
  static const _fallbackKey = 'local_device_uuid';

  static Future<DeviceIdentity> getDeviceIdentity() async {
    final info = DeviceInfoPlugin();
    String id = '';
    String model = 'Android Device';

    if (Platform.isAndroid) {
      final android = await info.androidInfo;
      id = android.id;
      model = '${android.manufacturer} ${android.model}'.trim();
    } else if (Platform.isIOS) {
      final ios = await info.iosInfo;
      id = ios.identifierForVendor ?? '';
      model = ios.utsname.machine;
    }

    if (id.isEmpty) {
      final prefs = await SharedPreferences.getInstance();
      id = prefs.getString(_fallbackKey) ?? '';
      if (id.isEmpty) {
        final rand = Random.secure();
        id = List.generate(16, (_) => rand.nextInt(16).toRadixString(16)).join();
        await prefs.setString(_fallbackKey, id);
      }
    }

    return DeviceIdentity(deviceId: id, deviceModel: model);
  }
}
