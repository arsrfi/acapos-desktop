import 'dart:convert';
import 'dart:io';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/app_paths.dart';
import '../core/database.dart';
import '../core/errors.dart';
import '../core/formatters.dart';
import '../domain/models.dart';

/// Mengelola registry multi-database: 1 client = 1 file SQLite.
class DatabaseManager {
  DatabaseManager(this.paths);

  final AppPaths paths;
  List<DatabaseInfo> _registry = [];
  bool _loaded = false;

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    await paths.ensureBase();
    final file = File(paths.registryFile);
    _registry = [];
    if (await file.exists()) {
      try {
        final raw = jsonDecode(await file.readAsString());
        if (raw is List) {
          for (final e in raw) {
            if (e is Map<String, dynamic>) {
              final info = DatabaseInfo.fromRegistry(e, paths.dbFile(e['id'] as String));
              _registry.add(info);
            }
          }
        }
      } catch (e) {
        appLogger.w('Registry database rusak: $e');
      }
    }
    _loaded = true;
  }

  Future<void> _save() async {
    await paths.ensureBase();
    final tmp = File('${paths.registryFile}.tmp');
    await tmp.writeAsString(jsonEncode(_registry.map((e) => e.toRegistry()).toList()));
    if (await File(paths.registryFile).exists()) {
      await File(paths.registryFile).delete();
    }
    await tmp.rename(paths.registryFile);
  }

  Future<List<DatabaseInfo>> list({bool validate = false}) async {
    await load();
    final result = <DatabaseInfo>[];
    for (final d in _registry) {
      final f = File(d.path);
      var status = 'ok';
      if (!await f.exists()) {
        status = 'missing';
      } else if (validate) {
        final check = await checkSqliteFileIntegrity(d.path);
        status = check.trim().toLowerCase() == 'ok' ? 'ok' : 'invalid';
      }
      result.add(d.copyWith(
        sizeBytes: await f.exists() ? await f.length() : 0,
        status: status,
      ));
    }
    result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  Future<DatabaseInfo> createDatabase(String name) async {
    await load();
    final clean = name.trim();
    if (clean.isEmpty) throw ValidationException('Nama database wajib diisi.');
    if (clean.length > 60) throw ValidationException('Nama database maksimal 60 karakter.');
    if (_registry.any((d) => d.name.toLowerCase() == clean.toLowerCase())) {
      throw ValidationException('Nama database "$clean" sudah dipakai.');
    }
    final now = Dates.now();
    var id = 'db_${now.millisecondsSinceEpoch}';
    var n = 1;
    while (_registry.any((d) => d.id == id) || await File(paths.dbFile(id)).exists()) {
      id = 'db_${now.millisecondsSinceEpoch}_${n++}';
    }
    await paths.ensureClientDirs(id);
    final temp = AppDatabase();
    try {
      final db = await temp.open(paths.dbFile(id), seed: true);
      final check = await db.rawQuery('PRAGMA integrity_check');
      if (check.isEmpty || check.first.values.first.toString().toLowerCase() != 'ok') {
        throw AppException('Database baru gagal melewati integrity check.');
      }
    } catch (e) {
      await temp.close();
      await _deleteFiles(id);
      rethrow;
    }
    await temp.close();
    final info = DatabaseInfo(
      id: id, name: clean, fileName: '$id.db', createdAt: now, path: paths.dbFile(id),
    );
    _registry.add(info);
    await _save();
    return info;
  }

  Future<DatabaseInfo> renameDatabase(String id, String newName) async {
    await load();
    final clean = newName.trim();
    if (clean.isEmpty) throw ValidationException('Nama database wajib diisi.');
    if (_registry.any((d) => d.id != id && d.name.toLowerCase() == clean.toLowerCase())) {
      throw ValidationException('Nama database "$clean" sudah dipakai.');
    }
    final idx = _registry.indexWhere((d) => d.id == id);
    if (idx < 0) throw NotFoundException('Database tidak ditemukan.');
    _registry[idx] = _registry[idx].copyWith(name: clean);
    await _save();
    return _registry[idx];
  }

  /// Hapus database dari disk. Pemanggil wajib memastikan database tidak aktif.
  Future<void> deleteDatabase(String id) async {
    await load();
    final idx = _registry.indexWhere((d) => d.id == id);
    if (idx < 0) throw NotFoundException('Database tidak ditemukan.');
    await _deleteFiles(id);
    _registry.removeAt(idx);
    await _save();
  }

  Future<void> _deleteFiles(String id) async {
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final f = File('${paths.dbFile(id)}$suffix');
      if (await f.exists()) {
        try {
          await f.delete();
        } catch (_) {}
      }
    }
    final dir = Directory(paths.clientDataDir(id));
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  Future<DatabaseInfo?> findById(String id) async {
    await load();
    for (final d in _registry) {
      if (d.id == id) return d;
    }
    return null;
  }

  Future<void> register(DatabaseInfo info) async {
    await load();
    _registry.removeWhere((d) => d.id == info.id);
    _registry.add(info);
    await _save();
  }

  /// Validasi file database: integrity check + tabel inti harus ada.
  Future<({bool ok, String message})> validateDatabase(String id) async {
    final info = await findById(id);
    if (info == null) return (ok: false, message: 'Database tidak terdaftar.');
    if (!await File(info.path).exists()) return (ok: false, message: 'File database tidak ditemukan.');
    final integrity = await checkSqliteFileIntegrity(info.path);
    if (integrity.trim().toLowerCase() != 'ok') {
      return (ok: false, message: 'Integrity check gagal: $integrity');
    }
    sqfliteFfiInit();
    Database? db;
    try {
      db = await databaseFactoryFfi.openDatabase(
        info.path,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      final tables = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'");
      final names = tables.map((e) => e['name'].toString()).toSet();
      const required = ['users', 'roles', 'items', 'sales', 'purchases', 'accounts', 'journals', 'settings'];
      final missing = required.where((t) => !names.contains(t)).toList();
      if (missing.isNotEmpty) {
        return (ok: false, message: 'Tabel inti tidak ditemukan: ${missing.join(', ')}');
      }
      final cols = await db.rawQuery('PRAGMA user_version');
      final version = cols.isEmpty ? 0 : int.tryParse(cols.first.values.first.toString()) ?? 0;
      return (ok: true, message: 'Database valid. Skema versi $version. ${names.length} tabel.');
    } catch (e) {
      return (ok: false, message: 'Gagal membaca database: $e');
    } finally {
      await db?.close();
    }
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / 1024 / 1024).toStringAsFixed(2)} MB';
    return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
  }
}
