import 'dart:io';

import 'package:logger/logger.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'constants.dart';
import 'migrations.dart';
import 'seed.dart';

final appLogger = Logger(printer: SimplePrinter(colors: false));

/// Koneksi aktif ke satu database SQLite. Hanya satu koneksi aktif pada satu waktu.
class AppDatabase {
  Database? _db;
  String? _path;
  bool _ffiInitialized = false;

  Database get db {
    final d = _db;
    if (d == null) {
      throw StateError('Database belum dibuka.');
    }
    return d;
  }

  String? get path => _path;
  bool get isOpen => _db != null;

  void _initFfi() {
    if (!_ffiInitialized) {
      sqfliteFfiInit();
      _ffiInitialized = true;
      databaseFactory = databaseFactoryFfi;
    }
  }

  /// Buka koneksi. Koneksi lama selalu ditutup lebih dulu.
  Future<Database> open(String dbPath, {bool seed = true}) async {
    _initFfi();
    await close();
    final dir = Directory(p.dirname(dbPath));
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    final database = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: kSchemaVersion,
        singleInstance: false,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
          await db.execute('PRAGMA busy_timeout = 5000');
        },
        onCreate: (db, version) async {
          await runMigrations(db, 0, version);
          if (seed) {
            await seedDatabase(db);
          }
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          await runMigrations(db, oldVersion, newVersion);
        },
      ),
    );
    try {
      await database.rawQuery('PRAGMA journal_mode = WAL');
      await database.execute('PRAGMA foreign_keys = ON');
      await database.execute('PRAGMA busy_timeout = 5000');
    } catch (_) {
      // Beberapa filesystem tidak mendukung WAL; tetap lanjut dengan mode default.
    }
    _db = database;
    _path = dbPath;
    return database;
  }

  Future<void> close() async {
    final d = _db;
    _db = null;
    if (d != null) {
      try {
        await d.close();
      } catch (e) {
        appLogger.w('Gagal menutup database: $e');
      }
    }
    _path = null;
  }

  Future<T> transaction<T>(Future<T> Function(Transaction txn) action) {
    return db.transaction(action);
  }

  /// Snapshot konsisten memakai SQLite `VACUUM INTO` (aman saat ada WAL).
  Future<void> vacuumInto(String targetPath) async {
    final target = File(targetPath);
    if (await target.exists()) await target.delete();
    await db.execute('VACUUM INTO ?', [targetPath]);
  }

  /// Integritas database. Mengembalikan 'ok' atau daftar masalah.
  Future<String> integrityCheck() async {
    final rows = await db.rawQuery('PRAGMA integrity_check');
    if (rows.isEmpty) return 'unknown';
    return rows.map((r) => r.values.first.toString()).join('; ');
  }
}

/// Jalankan integrity check pada file database tanpa membukanya sebagai koneksi aktif.
Future<String> checkSqliteFileIntegrity(String filePath) async {
  sqfliteFfiInit();
  Database? db;
  try {
    db = await databaseFactoryFfi.openDatabase(
      filePath,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    final rows = await db.rawQuery('PRAGMA integrity_check');
    return rows.map((r) => r.values.first.toString()).join('; ');
  } catch (e) {
    return 'error: $e';
  } finally {
    await db?.close();
  }
}
