import 'package:sqflite/sqflite.dart';

DatabaseFactory? getPlatformDatabaseFactory() {
  return null;
}

Future<String> getPlatformDatabasePath() async {
  final databasesPath = await getDatabasesPath();
  return '$databasesPath/ryubreed.db';
}
