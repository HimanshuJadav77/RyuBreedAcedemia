import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../core/security/app_logger.dart';

/// Cross-platform file saver and exporter.
/// Automatically handles:
/// - Mobile (Android/iOS): Saves to app temp storage, attempts save to Downloads on Android, opens system share sheet.
/// - Desktop (Windows/macOS/Linux): Opens native Save File dialog via file_selector.
/// - Web: Initiates direct browser download.
class FileExportService {
  FileExportService._();

  static Future<bool> saveOrShareFile({
    required List<int> bytes,
    required String filename,
    required String mimeType,
    String? shareSubject,
  }) async {
    try {
      if (kIsWeb) {
        final xFile = XFile.fromData(
          Uint8List.fromList(bytes),
          name: filename,
          mimeType: mimeType,
        );
        await xFile.saveTo(filename);
        return true;
      }

      if (Platform.isAndroid || Platform.isIOS) {
        final tempDir = await getTemporaryDirectory();
        final filePath = '${tempDir.path}/$filename';
        final file = File(filePath);
        await file.writeAsBytes(bytes, flush: true);

        // On Android, also attempt to save a copy directly into the public Downloads directory
        if (Platform.isAndroid) {
          try {
            final downloadDir = Directory('/storage/emulated/0/Download');
            if (await downloadDir.exists()) {
              final downloadFile = File('${downloadDir.path}/$filename');
              await downloadFile.writeAsBytes(bytes, flush: true);
              AppLogger.info('Saved file copy to Android Downloads: ${downloadFile.path}');
            }
          } catch (e) {
            AppLogger.info('Could not save to public Downloads folder: $e');
          }
        }

        final xFile = XFile(filePath, mimeType: mimeType, name: filename);
        final params = ShareParams(
          files: [xFile],
          subject: shareSubject ?? filename,
          text: 'Exported from RyuBreed Academia',
        );
        final result = await SharePlus.instance.share(params);
        return result.status != ShareResultStatus.dismissed;
      }

      // Desktop: Windows, macOS, Linux
      final ext = filename.contains('.') ? filename.split('.').last : '';
      final typeGroup = XTypeGroup(
        label: ext.toUpperCase(),
        extensions: ext.isNotEmpty ? [ext] : null,
        mimeTypes: [mimeType],
      );

      final saveLocation = await getSaveLocation(
        suggestedName: filename,
        acceptedTypeGroups: [typeGroup],
      );

      if (saveLocation == null) return false;

      final xFile = XFile.fromData(
        Uint8List.fromList(bytes),
        name: filename,
        mimeType: mimeType,
      );
      await xFile.saveTo(saveLocation.path);
      return true;
    } catch (e, stack) {
      AppLogger.warning('FileExportService failed to save/share $filename', e);
      debugPrintStack(stackTrace: stack);
      rethrow;
    }
  }
}
