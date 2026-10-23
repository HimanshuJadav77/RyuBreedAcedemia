import '../database/sqlite_service.dart';

abstract class BaseRepository<T> {
  final SQLiteService dbService = SQLiteService();
  String get tableName;
  String get primaryKey => 'id';

  Future<List<T>> getAll();
  Future<T?> getById(String id);
  Future<int> insert(T item);
  Future<int> update(T item);
  Future<int> delete(String id, {String? instituteId});
}
