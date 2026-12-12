import 'dart:io' show Platform;
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../../core/security/app_logger.dart';

DatabaseFactory? getPlatformDatabaseFactory() {
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    return databaseFactoryFfi;
  }
  // Android and iOS use the default sqflite plugin channel natively
  return null;
}

String _dbFileName(String? instituteId) {
  if (instituteId == null || instituteId.trim().isEmpty) {
    return 'ryubreed.db';
  }
  final safe = instituteId.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  return 'ryubreed_$safe.db';
}

Future<String> getPlatformDatabasePath({String? instituteId}) async {
  final fileName = _dbFileName(instituteId);
  try {
    final docsDir = await getApplicationDocumentsDirectory();
    return join(docsDir.path, fileName);
  } catch (e) {
    AppLogger.info('Fallback to sqflite getDatabasesPath: $e');
    final databasesPath = await getDatabasesPath();
    return join(databasesPath, fileName);
  }
}
