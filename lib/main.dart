import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'application/providers.dart';
import 'core/app_paths.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final support = await getApplicationSupportDirectory();
  // Database aktif tidak pernah disimpan di folder instalasi Program Files.
  final paths = AppPaths(p.join(support.path, 'ACAPOS'));
  await paths.ensureBase();
  // Log file sederhana untuk diagnosa.
  try {
    final logFile = File(p.join(paths.logsDir, 'acapos.log'));
    logFile.writeAsStringSync('ACAPOS start ${DateTime.now().toIso8601String()} root=${paths.root}\n', mode: FileMode.append);
  } catch (_) {}
  runApp(ProviderScope(
    overrides: [appPathsProvider.overrideWithValue(paths)],
    child: const AcaposApp(),
  ));
}
