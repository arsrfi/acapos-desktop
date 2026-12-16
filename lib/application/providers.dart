import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_paths.dart';
import '../core/database.dart';
import '../core/errors.dart';
import '../core/formatters.dart';
import '../core/printer_service.dart';
import '../core/services.dart';
import '../data/accounting_repository.dart';
import '../data/auth_repository.dart';
import '../data/backup_repository.dart';
import '../data/database_manager.dart';
import '../data/inventory_repository.dart';
import '../data/master_repository.dart';
import '../data/order_repository.dart';
import '../data/purchase_repository.dart';
import '../data/report_repository.dart';
import '../data/sales_repository.dart';
import '../domain/models.dart';
import 'router.dart';

final appPathsProvider = Provider<AppPaths>((ref) => throw UnimplementedError('appPathsProvider belum di-override'));
final databaseManagerProvider = Provider<DatabaseManager>((ref) => DatabaseManager(ref.watch(appPathsProvider)));
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});
final accountingRepoProvider = Provider<AccountingRepository>((ref) => AccountingRepository(ref.watch(appDatabaseProvider)));
final authRepoProvider = Provider<AuthRepository>((ref) => AuthRepository(ref.watch(appDatabaseProvider)));
final masterRepoProvider = Provider<MasterRepository>((ref) => MasterRepository(ref.watch(appDatabaseProvider), ref.watch(accountingRepoProvider)));
final inventoryRepoProvider = Provider<InventoryRepository>((ref) => InventoryRepository(ref.watch(appDatabaseProvider), ref.watch(accountingRepoProvider)));
final salesRepoProvider = Provider<SalesRepository>((ref) => SalesRepository(ref.watch(appDatabaseProvider), ref.watch(accountingRepoProvider)));
final purchaseRepoProvider = Provider<PurchaseRepository>((ref) => PurchaseRepository(ref.watch(appDatabaseProvider), ref.watch(accountingRepoProvider)));
final orderRepoProvider = Provider<OrderRepository>((ref) => OrderRepository(ref.watch(appDatabaseProvider)));
final reportRepoProvider = Provider<ReportRepository>((ref) => ReportRepository(ref.watch(appDatabaseProvider), ref.watch(inventoryRepoProvider)));
final backupRepoProvider = Provider<BackupRepository>((ref) => BackupRepository(ref.watch(appDatabaseProvider), ref.watch(databaseManagerProvider), ref.watch(appPathsProvider)));
final printerServiceProvider = Provider<PrinterService>((ref) => PrinterService(ref.watch(appDatabaseProvider), ref.watch(appPathsProvider)));

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.light;
  void setMode(ThemeMode mode) => state = mode;
  void toggle() => state = state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

class SessionState {
  const SessionState({this.database, this.session, this.loading = false, this.error});
  final DatabaseInfo? database;
  final SessionUser? session;
  final bool loading;
  final String? error;

  bool get loggedIn => session != null;
  bool get mustChangePassword => session?.user.mustChangePassword ?? false;
  bool can(String permission) => session?.permissions.contains(permission) ?? false;
  String get role => session?.user.roleName ?? '';
}

class AppSession extends Notifier<SessionState> {
  DateTime _lastActivity = Dates.now();
  Timer? _idleTimer;

  @override
  SessionState build() {
    ref.onDispose(() => _idleTimer?.cancel());
    return const SessionState();
  }

  void touch() {
    if (state.session != null) _lastActivity = Dates.now();
  }

  void _ensureTimer() {
    _idleTimer ??= Timer.periodic(const Duration(seconds: 20), (_) async {
      if (state.session == null) return;
      try {
        final timeout = await Settings.getInt(ref.read(appDatabaseProvider).db, 'session.timeout_minutes', fallback: 30);
        if (timeout > 0 && Dates.now().difference(_lastActivity).inMinutes >= timeout) {
          logout(message: 'Sesi berakhir karena tidak aktif selama $timeout menit. Silakan login kembali.');
        }
      } catch (_) {}
    });
  }

  Future<void> selectDatabase(DatabaseInfo info) async {
    final db = ref.read(appDatabaseProvider);
    state = const SessionState(loading: true);
    try {
      await db.close(); // Pastikan koneksi lama tertutup sebelum membuka database baru.
      await db.open(info.path);
      var theme = 'light';
      try {
        theme = await Settings.getString(db.db, 'theme.mode', fallback: 'light');
        await ref.read(backupRepoProvider).runAutoBackupIfDue(info);
      } catch (e) {
        appLogger.w('Auto backup dilewati: $e');
      }
      ref.read(themeModeProvider.notifier).setMode(theme == 'dark' ? ThemeMode.dark : ThemeMode.light);
      state = SessionState(database: info);
    } catch (e) {
      appLogger.e('Gagal membuka database', error: e);
      state = SessionState(error: 'Gagal membuka database: $e');
    }
  }

  Future<void> login(String username, String password) async {
    final info = state.database;
    if (info == null) throw AuthException('Pilih database terlebih dahulu.');
    final session = await ref.read(authRepoProvider).login(username, password);
    _lastActivity = Dates.now();
    _ensureTimer();
    state = SessionState(database: info, session: session);
  }

  Future<void> changeOwnPassword(String oldPassword, String newPassword) async {
    final current = state.session;
    if (current == null) throw AuthException('Sesi tidak valid.');
    await ref.read(authRepoProvider).changeOwnPassword(actor: current, oldPassword: oldPassword, newPassword: newPassword);
    final refreshed = await ref.read(authRepoProvider).refreshUser(current);
    _lastActivity = Dates.now();
    state = SessionState(database: state.database, session: refreshed);
  }

  void logout({String? message}) {
    state = SessionState(database: state.database, error: message);
  }

  Future<void> switchDatabase() async {
    await ref.read(appDatabaseProvider).close();
    state = const SessionState();
  }

  Future<void> refreshSession() async {
    final current = state.session;
    if (current == null) return;
    final refreshed = await ref.read(authRepoProvider).refreshUser(current);
    state = SessionState(database: state.database, session: refreshed, error: state.error);
  }

  /// Restore backup ke database aktif. Setelah restore, pengguna harus login kembali.
  Future<String> restoreActiveBackup(String backupPath) async {
    final info = state.database;
    if (info == null) throw ValidationException('Tidak ada database aktif.');
    final db = ref.read(appDatabaseProvider);
    final result = await ref.read(backupRepoProvider).restoreArchive(
      backupPath: backupPath,
      target: info,
      wasActive: true,
      closeDb: db.close,
      reopenDb: () => db.open(info.path),
      actor: state.session,
    );
    state = SessionState(database: info, error: result.message);
    return result.message;
  }
}

final sessionProvider = NotifierProvider<AppSession, SessionState>(AppSession.new);

class _RouterRefresh extends ChangeNotifier {
  _RouterRefresh(Ref ref) {
    ref.listen<SessionState>(sessionProvider, (_, _) => notifyListeners());
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _RouterRefresh(ref);
  ref.onDispose(refresh.dispose);
  return buildRouter(ref, refresh);
});
