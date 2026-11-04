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

Future<String> getPlatformDatabasePath() async {
  try {
    final docsDir = await getApplicationDocumentsDirectory();
    return join(docsDir.path, 'ryubreed.db');
  } catch (e) {
    AppLogger.info('Fallback to sqflite getDatabasesPath: $e');
    final databasesPath = await getDatabasesPath();
    return join(databasesPath, 'ryubreed.db');
  }
}
