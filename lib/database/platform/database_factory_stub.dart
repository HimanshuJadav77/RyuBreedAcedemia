import 'package:sqflite/sqflite.dart';

DatabaseFactory? getPlatformDatabaseFactory() {
  return null;
}

Future<String> getPlatformDatabasePath({String? instituteId}) async {
  final databasesPath = await getDatabasesPath();
  if (instituteId == null || instituteId.trim().isEmpty) {
    return '$databasesPath/ryubreed.db';
  }
  final safe = instituteId.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  return '$databasesPath/ryubreed_$safe.db';
}
