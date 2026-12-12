import 'dart:convert';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../core/security/app_logger.dart';

enum FileExportOutcome { saved, shared, cancelled }

class FileSaveResult {
  final FileExportOutcome outcome;
  final String? path;

  const FileSaveResult({required this.outcome, this.path});

  bool get isSuccess => outcome != FileExportOutcome.cancelled;
  bool get isCancelled => outcome == FileExportOutcome.cancelled;
}

/// Cross-platform file saver, importer, and exporter.
/// Automatically handles:
/// - Desktop (Windows/macOS/Linux): Opens native Save File dialog via file_selector.
/// - Mobile (Android/iOS): Attempts folder/file location selection via file_selector first,
///   with clean save/share fallback when the OS does not expose a native save picker.
/// - Web: Initiates save location / direct browser download.
class FileExportService {
  FileExportService._();

  @visibleForTesting
  static Future<FileSaveResult> Function(String jsonContent, String filename)?
      saveJsonOverrideForTesting;

  @visibleForTesting
  static Future<String?> Function()? pickJsonOverrideForTesting;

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
        final docsDir = await getApplicationDocumentsDirectory();
        final backupsDir = Directory('${docsDir.path}/backups');
        if (!await backupsDir.exists()) {
          await backupsDir.create(recursive: true);
        }
        final localBackupFile = File('${backupsDir.path}/$filename');
        await localBackupFile.writeAsBytes(bytes, flush: true);

        final tempDir = await getTemporaryDirectory();
        final shareFile = File('${tempDir.path}/$filename');
        await shareFile.writeAsBytes(bytes, flush: true);

        if (!await shareFile.exists() || await shareFile.length() == 0) {
          throw FileSystemException('Backup file could not be verified on disk', shareFile.path);
        }

        final xFile = XFile(shareFile.path, mimeType: mimeType, name: filename);
        final params = ShareParams(
          files: [xFile],
          subject: shareSubject ?? filename,
          text: 'Exported from RyuBreed Academia',
        );
        final result = await SharePlus.instance.share(params);
        return result.status != ShareResultStatus.dismissed || await localBackupFile.exists();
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

  /// Exports JSON content while allowing the user to pick the save location.
  static Future<FileSaveResult> saveJsonWithLocationPicker({
    required String jsonContent,
    required String suggestedFilename,
  }) async {
    if (saveJsonOverrideForTesting != null) {
      return saveJsonOverrideForTesting!(jsonContent, suggestedFilename);
    }

    final bytes = Uint8List.fromList(utf8.encode(jsonContent));
    const jsonGroup = XTypeGroup(
      label: 'JSON Backup',
      extensions: ['json'],
      mimeTypes: ['application/json'],
    );

    if (kIsWeb) {
      // Browsers do not support native save pickers reliably; saveTo triggers
      // a direct download with the suggested filename.
      final xFile = XFile.fromData(
        bytes,
        name: suggestedFilename,
        mimeType: 'application/json',
      );
      await xFile.saveTo(suggestedFilename);
      return FileSaveResult(
        outcome: FileExportOutcome.saved,
        path: suggestedFilename,
      );
    }

    // Mobile platforms (Android/iOS): save locally in ApplicationDocuments/backups AND share verified temp copy
    if (Platform.isAndroid || Platform.isIOS) {
      final docsDir = await getApplicationDocumentsDirectory();
      final backupsDir = Directory('${docsDir.path}/backups');
      if (!await backupsDir.exists()) {
        await backupsDir.create(recursive: true);
      }
      final localFile = File('${backupsDir.path}/$suggestedFilename');
      await localFile.writeAsBytes(bytes, flush: true);
      if (!await localFile.exists() || await localFile.length() == 0) {
        throw FileSystemException('Failed to persist local backup file', localFile.path);
      }

      final tempDir = await getTemporaryDirectory();
      final shareFile = File('${tempDir.path}/$suggestedFilename');
      await shareFile.writeAsBytes(bytes, flush: true);
      if (await shareFile.exists() && await shareFile.length() > 0) {
        try {
          await SharePlus.instance.share(
            ShareParams(
              files: [XFile(shareFile.path, mimeType: 'application/json', name: suggestedFilename)],
              subject: 'RyuBreed Academia Database Backup',
              text: 'Exported from RyuBreed Academia',
            ),
          );
        } catch (e) {
          AppLogger.info('Share sheet notice (local backup still saved): $e');
        }
      }
      return FileSaveResult(outcome: FileExportOutcome.saved, path: localFile.path);
    }

    // Try native Save File dialog first (Desktop + platforms supporting getSaveLocation)
    try {
      final saveLocation = await getSaveLocation(
        suggestedName: suggestedFilename,
        acceptedTypeGroups: [jsonGroup],
      );
      if (saveLocation == null) {
        return const FileSaveResult(outcome: FileExportOutcome.cancelled);
      }
      final file = File(saveLocation.path);
      await file.writeAsBytes(bytes, flush: true);
      return FileSaveResult(outcome: FileExportOutcome.saved, path: saveLocation.path);
    } on UnimplementedError {
      // Fallback below
    } catch (e) {
      AppLogger.info('getSaveLocation fallback triggered: $e');
    }

    final shared = await saveOrShareFile(
      bytes: bytes,
      filename: suggestedFilename,
      mimeType: 'application/json',
      shareSubject: 'RyuBreed Academia Database Backup',
    );
    return FileSaveResult(
      outcome: shared ? FileExportOutcome.shared : FileExportOutcome.cancelled,
    );
  }

  /// Opens a file picker for selecting a JSON backup file and returns its text content.
  /// Returns `null` if the user cancels the picker.
  static Future<String?> pickJsonFileContent() async {
    if (pickJsonOverrideForTesting != null) {
      return pickJsonOverrideForTesting!();
    }

    const typeGroups = [
      XTypeGroup(
        label: 'JSON Backup Files',
        extensions: ['json', 'txt'],
        mimeTypes: ['application/json', 'text/plain'],
      ),
    ];

    final file = await openFile(acceptedTypeGroups: typeGroups);
    if (file == null) return null;
    return await file.readAsString();
  }
}
