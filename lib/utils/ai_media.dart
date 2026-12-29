import 'dart:convert';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:image/image.dart' as img;

/// Cross-platform image picker + JPEG downscaler for AI Bill Scan and AI Pack Reader.
/// Works identically on Windows PC and Android without extra native permissions.
class AiMedia {
  static const _imgGroup = XTypeGroup(
    label: 'Images',
    extensions: ['jpg', 'jpeg', 'png', 'webp', 'bmp'],
    mimeTypes: ['image/jpeg', 'image/png', 'image/webp'],
  );

  /// Picks a single image and returns a resized base64 JPEG (no data URI prefix), or null if cancelled.
  static Future<String?> pickOneJpegBase64({int maxDim = 1600, int quality = 78}) async {
    final file = await openFile(acceptedTypeGroups: const [_imgGroup]);
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    return _toJpegBase64(Uint8List.fromList(bytes), maxDim: maxDim, quality: quality);
  }

  /// Picks up to [limit] images and returns resized base64 JPEGs (no data URI prefix).
  static Future<List<String>> pickManyJpegBase64({int limit = 3, int maxDim = 1600, int quality = 78}) async {
    final files = await openFiles(acceptedTypeGroups: const [_imgGroup]);
    if (files.isEmpty) return const [];
    final out = <String>[];
    for (final f in files.take(limit)) {
      final bytes = await f.readAsBytes();
      final b64 = _toJpegBase64(Uint8List.fromList(bytes), maxDim: maxDim, quality: quality);
      if (b64 != null) out.add(b64);
    }
    return out;
  }

  static String? _toJpegBase64(Uint8List rawBytes, {required int maxDim, required int quality}) {
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) return null;
    var work = decoded;
    final longest = work.width > work.height ? work.width : work.height;
    if (longest > maxDim) {
      final scale = maxDim / longest;
      work = img.copyResize(
        work,
        width: (work.width * scale).round(),
        height: (work.height * scale).round(),
        interpolation: img.Interpolation.average,
      );
    }
    final jpg = img.encodeJpg(work, quality: quality);
    return base64Encode(jpg);
  }
}
