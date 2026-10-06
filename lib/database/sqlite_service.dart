import 'dart:async';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart';

class SQLiteService {
  static final SQLiteService _instance = SQLiteService._internal();
  factory SQLiteService() => _instance;
  SQLiteService._internal();

  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final docsDir = await getApplicationDocumentsDirectory();
    final path = join(docsDir.path, 'ryubreed.db');

    return await openDatabase(
      path,
      version: 1,
      onCreate: _onCreate,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    debugPrint('Creating SQLite Database tables...');
    
    // Core settings table (e.g., active Institute, last sync time)
    await db.execute('''
      CREATE TABLE Settings (
        key TEXT PRIMARY KEY,
        value TEXT,
        lastUpdated INTEGER
      )
    ''');

    // Students Table
    await db.execute('''
      CREATE TABLE Students (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        name TEXT,
        batch TEXT,
        rollNo TEXT,
        phone TEXT,
        parentName TEXT,
        parentPhone TEXT,
        attendancePct REAL,
        feeDue REAL,
        feePaid REAL,
        status TEXT,
        attendanceToday TEXT,
        avatarUrl TEXT,
        recentRank TEXT,
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');

    // Batches Table
    await db.execute('''
      CREATE TABLE Batches (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        name TEXT,
        subject TEXT,
        time TEXT,
        room TEXT,
        capacity INTEGER,
        enrolled INTEGER,
        teacher TEXT,
        badgeColor INTEGER,
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');

    // Add other tables (Homework, Tests, Notices, AttendanceRecords)
    await db.execute('''
      CREATE TABLE Homework (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        title TEXT,
        batch TEXT,
        subject TEXT,
        deadline TEXT,
        submitted INTEGER,
        total INTEGER,
        isCompleted INTEGER,
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');
    
    await db.execute('''
      CREATE TABLE Tests (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        title TEXT,
        subject TEXT,
        batch TEXT,
        date TEXT,
        totalMarks INTEGER,
        avgScore REAL,
        topPerformer TEXT,
        status TEXT,
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE Notices (
        id TEXT PRIMARY KEY,
        instituteId TEXT,
        title TEXT,
        message TEXT,
        date TEXT,
        target TEXT,
        isUrgent INTEGER,
        syncStatus INTEGER DEFAULT 0,
        lastModified INTEGER
      )
    ''');
    
    await db.execute('''
      CREATE TABLE SyncLogs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        syncTime INTEGER,
        status TEXT,
        details TEXT
      )
    ''');
  }

  // --- Utility Methods ---
  
  Future<int> insert(String table, Map<String, dynamic> data) async {
    final db = await database;
    data['lastModified'] = DateTime.now().millisecondsSinceEpoch;
    data['syncStatus'] = 0; // 0 = unsynced, 1 = synced
    return await db.insert(table, data, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<int> update(String table, Map<String, dynamic> data, String idColumn, String idValue) async {
    final db = await database;
    data['lastModified'] = DateTime.now().millisecondsSinceEpoch;
    data['syncStatus'] = 0;
    return await db.update(table, data, where: '$idColumn = ?', whereArgs: [idValue]);
  }

  Future<int> markAsSynced(String table, String idColumn, String idValue) async {
    final db = await database;
    return await db.update(table, {'syncStatus': 1}, where: '$idColumn = ?', whereArgs: [idValue]);
  }

  Future<List<Map<String, dynamic>>> getUnsyncedRecords(String table) async {
    final db = await database;
    return await db.query(table, where: 'syncStatus = ?', whereArgs: [0]);
  }

  Future<List<Map<String, dynamic>>> queryAll(String table, {String? where, List<dynamic>? whereArgs}) async {
    final db = await database;
    return await db.query(table, where: where, whereArgs: whereArgs);
  }
}
