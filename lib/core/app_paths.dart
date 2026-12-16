import 'dart:io';

import 'package:path/path.dart' as p;

/// Struktur folder aplikasi:
/// `root/databases/id.db`, `root/data/id/{images,documents,attachments}`,
/// `root/backups`, `root/logs`, `root/databases.json`.
class AppPaths {
  AppPaths(this.root);

  final String root;

  String get databasesDir => p.join(root, 'databases');
  String get dataDir => p.join(root, 'data');
  String get backupsDir => p.join(root, 'backups');
  String get logsDir => p.join(root, 'logs');
  String get registryFile => p.join(root, 'databases.json');
  String get tempDir => p.join(root, 'temp');

  String dbFile(String id) => p.join(databasesDir, '$id.db');
  String clientDataDir(String id) => p.join(dataDir, id);
  String imagesDir(String id) => p.join(clientDataDir(id), 'images');
  String documentsDir(String id) => p.join(clientDataDir(id), 'documents');
  String attachmentsDir(String id) => p.join(clientDataDir(id), 'attachments');

  Directory get _dbDir => Directory(databasesDir);
  Directory get _dataDir => Directory(dataDir);
  Directory get _backupsDir => Directory(backupsDir);
  Directory get _logsDir => Directory(logsDir);
  Directory get _tempDir => Directory(tempDir);

  Future<void> ensureBase() async {
    await _dbDir.create(recursive: true);
    await _dataDir.create(recursive: true);
    await _backupsDir.create(recursive: true);
    await _logsDir.create(recursive: true);
    await _tempDir.create(recursive: true);
  }

  Future<void> ensureClientDirs(String id) async {
    await Directory(imagesDir(id)).create(recursive: true);
    await Directory(documentsDir(id)).create(recursive: true);
    await Directory(attachmentsDir(id)).create(recursive: true);
  }
}
