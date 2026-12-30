import 'dart:io';
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';
import '../config/app_config.dart';

class ImageWatermarkService {
  /// Memberi watermark (QR, Driver, Waktu, Koordinat) dan mengompresi foto <= ~150 KB.
  static Future<String> processAndSave({
    required String sourcePath,
    required String outputPath,
    required String qrCode,
    required String driverLabel,
    required DateTime timestamp,
    double? latitude,
    double? longitude,
  }) async {
    final bytes = await File(sourcePath).readAsBytes();
    img.Image? decoded = img.decodeImage(bytes);
    if (decoded == null) {
      await File(sourcePath).copy(outputPath);
      return outputPath;
    }

    // Resize agar lebar maks 1024px (ramah memori & ukuran target ~150 KB)
    if (decoded.width > 1024) {
      decoded = img.copyResize(decoded, width: 1024);
    }

    final barHeight = 64;
    final yStart = decoded.height - barHeight;
    if (yStart > 0) {
      img.fillRect(
        decoded,
        x1: 0,
        y1: yStart,
        x2: decoded.width,
        y2: decoded.height,
        color: img.ColorRgba8(0, 0, 0, 175),
      );

      final timeStr = DateFormat('dd/MM/yyyy HH:mm').format(timestamp);
      final coordStr = (latitude != null && longitude != null)
          ? '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}'
          : 'GPS: -';

      img.drawString(
        decoded,
        '$qrCode | $driverLabel',
        font: img.arial14,
        x: 12,
        y: yStart + 10,
        color: img.ColorRgb8(255, 255, 255),
      );
      img.drawString(
        decoded,
        '$timeStr | $coordStr',
        font: img.arial14,
        x: 12,
        y: yStart + 34,
        color: img.ColorRgb8(220, 252, 231),
      );
    }

    int quality = 80;
    Uint8List encoded = Uint8List.fromList(img.encodeJpg(decoded, quality: quality));
    while (encoded.lengthInBytes > AppConfig.targetPhotoMaxBytes && quality > 30) {
      quality -= 10;
      encoded = Uint8List.fromList(img.encodeJpg(decoded, quality: quality));
    }

    await File(outputPath).writeAsBytes(encoded, flush: true);
    return outputPath;
  }
}
