import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

DatabaseFactory? getPlatformDatabaseFactory() {
  return databaseFactoryFfiWeb;
}

Future<String> getPlatformDatabasePath({String? instituteId}) async {
  if (instituteId == null || instituteId.trim().isEmpty) {
    return 'ryubreed.db';
  }
  final safe = instituteId.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  return 'ryubreed_$safe.db';
}
