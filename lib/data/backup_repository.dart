import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/app_paths.dart';
import '../core/constants.dart';
import '../core/database.dart';
import '../core/errors.dart';
import '../core/formatters.dart';
import '../core/services.dart';
import '../domain/models.dart';
import 'database_manager.dart';

class BackupValidation {
  BackupValidation({required this.valid, required this.message, this.manifest, this.dbBytes, this.dataFiles = const {}});
  final bool valid;
  final String message;
  final Map<String, dynamic>? manifest;
  final Uint8List? dbBytes;
  final Map<String, Uint8List> dataFiles;
}

class BackupRepository {
  BackupRepository(this.appDb, this.manager, this.paths);
  final AppDatabase appDb;
  final DatabaseManager manager;
  final AppPaths paths;

  Future<List<Map<String, dynamic>>> logs() async {
    return appDb.db.query('backup_logs', orderBy: 'id DESC', limit: 200);
  }

  String _safe(String name) => name.replaceAll(RegExp(r'[^A-Za-z0-9_\-]+'), '_');

  /// Backup lengkap: snapshot SQLite konsisten (VACUUM INTO) + seluruh file data client.
  Future<BackupInfo> backup(DatabaseInfo info, {String type = 'manual', String? targetDir}) async {
    await paths.ensureBase();
    final tempSnapshot = p.join(paths.tempDir, 'snapshot_${info.id}_${DateTime.now().millisecondsSinceEpoch}.sqlite');
    final isActive = appDb.isOpen && appDb.path == info.path;
    Database? separate;
    try {
      if (isActive) {
        await appDb.vacuumInto(tempSnapshot);
      } else {
        final src = File(info.path);
        if (!await src.exists()) throw NotFoundException('File database tidak ditemukan.');
        sqfliteFfiInit();
        separate = await databaseFactoryFfi.openDatabase(info.path, options: OpenDatabaseOptions(singleInstance: false));
        await separate.execute('VACUUM INTO ?', [tempSnapshot]);
      }
      final snapFile = File(tempSnapshot);
      final snapBytes = await snapFile.readAsBytes();
      final archive = Archive();
      final manifest = {
        'format': 'acapos-backup', 'version': 1, 'db_id': info.id, 'db_name': info.name,
        'created_at': Dates.dateTime(Dates.now()), 'app_version': kAppVersion, 'schema_version': kSchemaVersion,
      };
      final manifestBytes = utf8.encode(jsonEncode(manifest));
      archive.addFile(ArchiveFile('manifest.json', manifestBytes.length, manifestBytes));
      archive.addFile(ArchiveFile('database.sqlite', snapBytes.length, snapBytes));
      final dataDir = Directory(paths.clientDataDir(info.id));
      if (await dataDir.exists()) {
        await for (final entity in dataDir.list(recursive: true, followLinks: false)) {
          if (entity is File) {
            final rel = p.relative(entity.path, from: dataDir.path).replaceAll('\\', '/');
            final bytes = await entity.readAsBytes();
            archive.addFile(ArchiveFile('data/$rel', bytes.length, bytes));
          }
        }
      }
      final encoded = ZipEncoder().encode(archive);
      if (encoded == null) throw AppException('Gagal membuat arsip backup.');
      final outDir = Directory(targetDir == null || targetDir.trim().isEmpty ? paths.backupsDir : targetDir);
      await outDir.create(recursive: true);
      final stamp = Dates.dateTime(Dates.now()).replaceAll(RegExp(r'[^0-9]'), '');
      final fileName = 'backup_${_safe(info.name)}_$stamp.acaposbak';
      final outFile = File(p.join(outDir.path, fileName));
      await outFile.writeAsBytes(encoded, flush: true);
      final size = await outFile.length();
      final now = Dates.dateTime(Dates.now());
      if (separate != null) {
        await separate.insert('backup_logs', {
          'file_name': fileName, 'file_path': outFile.path, 'size_bytes': size, 'type': type,
          'db_id': info.id, 'db_name': info.name, 'status': 'success', 'notes': '', 'created_at': now,
        });
      } else {
        await appDb.db.insert('backup_logs', {
          'file_name': fileName, 'file_path': outFile.path, 'size_bytes': size, 'type': type,
          'db_id': info.id, 'db_name': info.name, 'status': 'success', 'notes': '', 'created_at': now,
        });
      }
      return BackupInfo(fileName: fileName, path: outFile.path, sizeBytes: size, type: type,
          dbId: info.id, dbName: info.name, createdAt: Dates.now());
    } finally {
      if (separate != null) {
        try { await separate.close(); } catch (_) {}
      }
      final f = File(tempSnapshot);
      if (await f.exists()) {
        try { await f.delete(); } catch (_) {}
      }
    }
  }

  /// Validasi arsip backup tanpa mengubah database aktif.
  Future<BackupValidation> validateBackupFile(String backupPath) async {
    final f = File(backupPath);
    if (!await f.exists()) return BackupValidation(valid: false, message: 'File backup tidak ditemukan.');
    late Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(await f.readAsBytes());
    } catch (e) {
      return BackupValidation(valid: false, message: 'File bukan arsip backup ACAPOS yang valid.');
    }
    ArchiveFile? manifestFile;
    ArchiveFile? dbFile;
    final dataFiles = <String, Uint8List>{};
    for (final file in archive.files) {
      if (!file.isFile) continue;
      final name = file.name.replaceAll('\\', '/');
      final content = file.content as List<int>;
      if (name == 'manifest.json') {
        manifestFile = file;
      } else if (name == 'database.sqlite') {
        dbFile = ArchiveFile(name, content.length, Uint8List.fromList(content));
      } else if (name.startsWith('data/')) {
        dataFiles[name.substring(5)] = Uint8List.fromList(content);
      }
    }
    if (manifestFile == null || dbFile == null) {
      return BackupValidation(valid: false, message: 'Arsip tidak memiliki manifest.json atau database.sqlite.');
    }
    Map<String, dynamic> manifest;
    try {
      manifest = Map<String, dynamic>.from(jsonDecode(utf8.decode(manifestFile.content as List<int>)));
    } catch (_) {
      return BackupValidation(valid: false, message: 'Manifest backup rusak.');
    }
    if (manifest['format'] != 'acapos-backup') return BackupValidation(valid: false, message: 'Format backup tidak dikenal.');
    final dbBytes = Uint8List.fromList(dbFile.content as List<int>);
    await paths.ensureBase();
    final tempCheck = p.join(paths.tempDir, 'validate_${DateTime.now().millisecondsSinceEpoch}.sqlite');
    try {
      await File(tempCheck).writeAsBytes(dbBytes, flush: true);
      final integrity = await checkSqliteFileIntegrity(tempCheck);
      if (integrity.trim().toLowerCase() != 'ok') {
        return BackupValidation(valid: false, message: 'Integrity check gagal: $integrity');
      }
      sqfliteFfiInit();
      final db = await databaseFactoryFfi.openDatabase(tempCheck, options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
      try {
        final tables = (await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'")).map((e) => e['name'].toString()).toSet();
        const required = ['users', 'roles', 'items', 'sales', 'purchases', 'accounts', 'journals', 'settings'];
        final missing = required.where((t) => !tables.contains(t)).toList();
        if (missing.isNotEmpty) return BackupValidation(valid: false, message: 'Tabel inti tidak lengkap: ${missing.join(', ')}');
      } finally {
        await db.close();
      }
      return BackupValidation(valid: true, message: 'Backup valid. Integrity check OK.', manifest: manifest, dbBytes: dbBytes, dataFiles: dataFiles);
    } finally {
      final tmp = File(tempCheck);
      if (await tmp.exists()) {
        try { await tmp.delete(); } catch (_) {}
      }
    }
  }

  /// Restore. Pemanggil (AppSession) bertanggung jawab menutup/membuka koneksi database aktif.
  Future<({String backupPreRestore, String message})> restoreArchive({
    required String backupPath,
    required DatabaseInfo target,
    required Future<void> Function() closeDb,
    required Future<void> Function() reopenDb,
    required bool wasActive,
    required SessionUser? actor,
  }) async {
    final validation = await validateBackupFile(backupPath);
    if (!validation.valid) throw AppException(validation.message);
    // 1. Backup database aktif sebelum restore.
    String prePath = '';
    try {
      final pre = await backup(target, type: 'pre_restore');
      prePath = pre.path;
    } catch (_) {
      // Jika file target rusak, backup pra-restore bisa gagal; restore tetap dilanjutkan.
    }
    await paths.ensureClientDirs(target.id);
    final dbFile = File(paths.dbFile(target.id));
    final sameActive = wasActive && appDb.path == target.path;
    if (sameActive) await closeDb();
    try {
      for (final suffix in ['', '-wal', '-shm', '-journal']) {
        final f = File('${dbFile.path}$suffix');
        if (await f.exists()) await f.delete();
      }
      await dbFile.writeAsBytes(validation.dbBytes!, flush: true);
      final dataDir = Directory(paths.clientDataDir(target.id));
      if (await dataDir.exists()) await dataDir.delete(recursive: true);
      await paths.ensureClientDirs(target.id);
      for (final e in validation.dataFiles.entries) {
        final safeRel = e.key.replaceAll('\\', '/');
        if (safeRel.contains('..') || safeRel.startsWith('/')) continue;
        final dest = File(p.join(dataDir.path, safeRel));
        await dest.parent.create(recursive: true);
        await dest.writeAsBytes(e.value, flush: true);
      }
    } finally {
      if (sameActive) await reopenDb();
    }
    final integrity = sameActive ? await appDb.integrityCheck() : await checkSqliteFileIntegrity(dbFile.path);
    if (integrity.trim().toLowerCase() != 'ok') throw AppException('Restore selesai tetapi integrity check gagal: $integrity');
    final now = Dates.dateTime(Dates.now());
    final logRow = {
      'file_name': p.basename(backupPath), 'file_path': backupPath,
      'size_bytes': await File(backupPath).length(), 'type': 'restore',
      'db_id': target.id, 'db_name': target.name, 'status': 'success',
      'notes': 'Restore berhasil. Pra-restore: ${prePath.isEmpty ? '-' : p.basename(prePath)}', 'created_at': now,
    };
    if (sameActive) {
      await appDb.db.insert('backup_logs', logRow);
      if (actor != null) {
        await AuditLogger.log(appDb.db, userId: actor.user.id, username: actor.user.username, action: 'database.restored',
            module: 'backup', reference: target.name, after: {'file': p.basename(backupPath), 'pre_restore': p.basename(prePath)});
      }
    } else {
      final f = File(paths.dbFile(target.id));
      if (await f.exists()) {
        final db = await databaseFactoryFfi.openDatabase(f.path, options: OpenDatabaseOptions(singleInstance: false));
        try {
          await db.insert('backup_logs', logRow);
        } catch (_) {
        } finally {
          await db.close();
        }
      }
    }
    return (backupPreRestore: prePath, message: 'Restore berhasil. Integrity check OK. Silakan login kembali.');
  }

  Future<BackupInfo?> runAutoBackupIfDue(DatabaseInfo info) async {
    if (!appDb.isOpen) return null;
    final enabled = await Settings.getBool(appDb.db, 'backup.auto_enabled', fallback: false);
    if (!enabled) return null;
    final days = await Settings.getInt(appDb.db, 'backup.interval_days', fallback: 1);
    final last = await Settings.getString(appDb.db, 'backup.last_auto');
    final lastDate = DateTime.tryParse(last);
    if (lastDate != null && Dates.now().difference(lastDate).inHours < (days < 1 ? 1 : days) * 24) return null;
    final dir = await Settings.getString(appDb.db, 'backup.auto_dir');
    final infoB = await backup(info, type: 'auto', targetDir: dir.trim().isEmpty ? null : dir.trim());
    await Settings.set(appDb.db, 'backup.last_auto', Dates.dateTime(Dates.now()), group: 'backup');
    return infoB;
  }
}
