import 'package:bcrypt/bcrypt.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/constants.dart';
import '../core/database.dart';
import '../core/errors.dart';
import '../core/formatters.dart';
import '../core/services.dart';
import '../domain/models.dart';

/// Autentikasi, pengguna, role, permission, dan riwayat login.
class AuthRepository {
  AuthRepository(this.appDb);
  final AppDatabase appDb;
  DatabaseExecutor get _db => appDb.db;

  Future<SessionUser> login(String username, String password) async {
    final uname = username.trim();
    if (uname.isEmpty || password.isEmpty) throw AuthException('Username dan password wajib diisi.');
    final rows = await _db.rawQuery('''
      SELECT u.*, r.name AS role_name FROM users u JOIN roles r ON r.id = u.role_id
      WHERE u.username = ? COLLATE NOCASE LIMIT 1
    ''', [uname]);
    final now = Dates.now();
    final nowStr = Dates.dateTime(now);
    if (rows.isEmpty) {
      await _recordLogin(null, uname, false, 'Username tidak ditemukan', nowStr);
      throw AuthException('Username atau password salah.');
    }
    final row = rows.first;
    final userId = row['id'] as int;
    if ((row['is_active'] as int) != 1) {
      await _recordLogin(userId, uname, false, 'Akun nonaktif', nowStr);
      throw AuthException('Akun dinonaktifkan. Hubungi administrator.');
    }
    final lockedUntil = DateTime.tryParse(row['locked_until']?.toString() ?? '');
    if (lockedUntil != null && lockedUntil.isAfter(now)) {
      await _recordLogin(userId, uname, false, 'Akun terkunci', nowStr);
      throw AuthException('Akun terkunci sementara sampai ${Dates.time(lockedUntil)}. Coba lagi nanti.');
    }
    final ok = BCrypt.checkpw(password, row['password_hash'] as String);
    if (!ok) {
      final maxAttempts = await Settings.getInt(_db, 'login.max_attempts', fallback: 5);
      final failed = (row['failed_attempts'] as int) + 1;
      if (failed >= maxAttempts) {
        final until = Dates.dateTime(now.add(const Duration(minutes: 15)));
        await _db.update('users', {'failed_attempts': 0, 'locked_until': until, 'updated_at': nowStr}, where: 'id = ?', whereArgs: [userId]);
        await _recordLogin(userId, uname, false, 'Password salah; akun dikunci 15 menit', nowStr);
        throw AuthException('Terlalu banyak percobaan gagal. Akun dikunci 15 menit.');
      }
      await _db.update('users', {'failed_attempts': failed, 'updated_at': nowStr}, where: 'id = ?', whereArgs: [userId]);
      await _recordLogin(userId, uname, false, 'Password salah ($failed/$maxAttempts)', nowStr);
      throw AuthException('Username atau password salah.');
    }
    await _db.update('users', {'failed_attempts': 0, 'locked_until': null, 'last_login_at': nowStr, 'updated_at': nowStr}, where: 'id = ?', whereArgs: [userId]);
    await _recordLogin(userId, row['username'] as String, true, 'Login berhasil', nowStr);
    final user = User.fromRow(row);
    final perms = await permissionsFor(user);
    return SessionUser(user: user, permissions: perms);
  }

  Future<void> _recordLogin(int? userId, String username, bool success, String message, String now) async {
    await _db.insert('login_history', {
      'user_id': userId, 'username': username, 'success': success ? 1 : 0, 'message': message, 'created_at': now,
    });
    await AuditLogger.log(_db, userId: userId, username: username, action: success ? 'login.success' : 'login.failed',
        module: 'auth', reference: username, after: message);
  }

  Future<Set<String>> permissionsFor(User user) async {
    final allPerms = await _db.query('permissions');
    if (user.roleName == Permissions.superadmin) {
      return allPerms.map((e) => e['code'] as String).toSet();
    }
    final rolePerms = await _db.rawQuery('''
      SELECT p.code FROM role_permissions rp JOIN permissions p ON p.id = rp.permission_id WHERE rp.role_id = ?
    ''', [user.roleId]);
    final set = rolePerms.map((e) => e['code'] as String).toSet();
    final overrides = await _db.rawQuery('''
      SELECT p.code, up.effect FROM user_permissions up JOIN permissions p ON p.id = up.permission_id WHERE up.user_id = ?
    ''', [user.id]);
    for (final o in overrides) {
      if (o['effect'] == 'allow') {
        set.add(o['code'] as String);
      } else {
        set.remove(o['code'] as String);
      }
    }
    return set;
  }

  Future<SessionUser> refreshUser(SessionUser current) async {
    final rows = await _db.rawQuery('SELECT u.*, r.name AS role_name FROM users u JOIN roles r ON r.id = u.role_id WHERE u.id = ?', [current.user.id]);
    if (rows.isEmpty) throw AuthException('Sesi tidak valid.');
    final user = User.fromRow(rows.first);
    return SessionUser(user: user, permissions: await permissionsFor(user));
  }

  Future<void> changeOwnPassword({required SessionUser actor, required String oldPassword, required String newPassword}) async {
    if (newPassword.length < 6) throw ValidationException('Password baru minimal 6 karakter.');
    if (newPassword == oldPassword) throw ValidationException('Password baru harus berbeda dari password lama.');
    final rows = await _db.query('users', where: 'id = ?', whereArgs: [actor.user.id], limit: 1);
    if (rows.isEmpty) throw NotFoundException('Pengguna tidak ditemukan.');
    if (!BCrypt.checkpw(oldPassword, rows.first['password_hash'] as String)) {
      throw AuthException('Password lama salah.');
    }
    final now = Dates.dateTime(Dates.now());
    await _db.update('users', {
      'password_hash': BCrypt.hashpw(newPassword, BCrypt.gensalt(logRounds: 10)),
      'must_change_password': 0, 'updated_at': now,
    }, where: 'id = ?', whereArgs: [actor.user.id]);
    await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'user.password_changed',
        module: 'users', reference: actor.user.username);
  }

  Future<void> resetPassword({required int userId, required String newPassword, required SessionUser actor}) async {
    if (!actor.can('user.manage')) throw PermissionException();
    if (newPassword.length < 6) throw ValidationException('Password minimal 6 karakter.');
    await _db.update('users', {
      'password_hash': BCrypt.hashpw(newPassword, BCrypt.gensalt(logRounds: 10)),
      'must_change_password': 1, 'failed_attempts': 0, 'locked_until': null, 'updated_at': Dates.dateTime(Dates.now()),
    }, where: 'id = ?', whereArgs: [userId]);
    await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'user.password_reset',
        module: 'users', reference: 'user#$userId', after: {'must_change_password': true});
  }

  Future<List<Map<String, dynamic>>> listUsers() async {
    final rows = await _db.rawQuery('''
      SELECT u.id, u.username, u.full_name, u.role_id, r.name AS role_name, u.customer_id, u.is_active,
             u.must_change_password, u.last_login_at, u.locked_until, u.created_at, c.name AS customer_name
      FROM users u JOIN roles r ON r.id = u.role_id LEFT JOIN customers c ON c.id = u.customer_id
      ORDER BY u.id
    ''');
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  Future<List<Map<String, dynamic>>> listRoles() async => _db.query('roles', orderBy: 'id');

  Future<List<Map<String, dynamic>>> listPermissions() async => _db.query('permissions', orderBy: 'group_name, code');

  Future<Set<int>> rolePermissionIds(int roleId) async {
    final rows = await _db.query('role_permissions', where: 'role_id = ?', whereArgs: [roleId]);
    return rows.map((e) => e['permission_id'] as int).toSet();
  }

  Future<Map<int, String>> userOverrides(int userId) async {
    final rows = await _db.query('user_permissions', where: 'user_id = ?', whereArgs: [userId]);
    return {for (final r in rows) r['permission_id'] as int: r['effect'] as String};
  }

  Future<void> saveRolePermissions({required int roleId, required Set<int> permissionIds, required SessionUser actor}) async {
    if (!actor.can('role.manage')) throw PermissionException();
    final role = await _db.query('roles', where: 'id = ?', whereArgs: [roleId], limit: 1);
    if (role.isEmpty) throw NotFoundException('Role tidak ditemukan.');
    if (role.first['name'] == Permissions.superadmin) throw ValidationException('Permission Superadmin tidak dapat dibatasi.');
    await appDb.transaction((tx) async {
      await tx.delete('role_permissions', where: 'role_id = ?', whereArgs: [roleId]);
      for (final id in permissionIds) {
        await tx.insert('role_permissions', {'role_id': roleId, 'permission_id': id}, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'role.permissions_changed',
          module: 'roles', reference: role.first['name'].toString(), after: {'permission_ids': permissionIds.toList()});
    });
  }

  Future<int> saveUser({
    int? id, required String username, required String fullName, required int roleId,
    String? password, int? customerId, bool isActive = true, required SessionUser actor,
  }) async {
    if (!actor.can('user.manage')) throw PermissionException();
    final clean = username.trim();
    if (!RegExp(r'^[a-zA-Z0-9._\-]{3,30}$').hasMatch(clean)) {
      throw ValidationException('Username 3-30 karakter; hanya huruf, angka, titik, garis bawah, strip.');
    }
    if (password != null && password.isNotEmpty && password.length < 6) {
      throw ValidationException('Password minimal 6 karakter.');
    }
    final role = await _db.query('roles', where: 'id = ?', whereArgs: [roleId], limit: 1);
    if (role.isEmpty) throw ValidationException('Role tidak valid.');
    if (roleId == 0) throw ValidationException('Role tidak valid.');
    final now = Dates.dateTime(Dates.now());
    try {
      return await appDb.transaction((tx) async {
        if (id == null) {
          if (password == null || password.isEmpty) throw ValidationException('Password wajib diisi untuk pengguna baru.');
          final newId = await tx.insert('users', {
            'username': clean, 'password_hash': BCrypt.hashpw(password, BCrypt.gensalt(logRounds: 10)),
            'full_name': fullName.trim(), 'role_id': roleId, 'customer_id': customerId,
            'is_active': isActive ? 1 : 0, 'must_change_password': 1, 'created_at': now, 'updated_at': now,
          });
          await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'user.created',
              module: 'users', reference: clean, after: {'role_id': roleId, 'full_name': fullName.trim()});
          return newId;
        }
        final old = await tx.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
        if (old.isEmpty) throw NotFoundException('Pengguna tidak ditemukan.');
        if (old.first['username'] == 'admin' && old.first['id'] == actor.user.id && (clean != 'admin' || !isActive || roleId != old.first['role_id'])) {
          throw ValidationException('Akun Superadmin utama tidak dapat diubah username, role, atau dinonaktifkan.');
        }
        if (!isActive && id == actor.user.id) throw ValidationException('Anda tidak dapat menonaktifkan akun sendiri.');
        final values = <String, Object?>{
          'username': clean, 'full_name': fullName.trim(), 'role_id': roleId, 'customer_id': customerId,
          'is_active': isActive ? 1 : 0, 'updated_at': now,
        };
        if (password != null && password.isNotEmpty) {
          values['password_hash'] = BCrypt.hashpw(password, BCrypt.gensalt(logRounds: 10));
          values['must_change_password'] = 1;
        }
        await tx.update('users', values, where: 'id = ?', whereArgs: [id]);
        await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'user.updated',
            module: 'users', reference: clean,
            before: {'username': old.first['username'], 'role_id': old.first['role_id'], 'is_active': old.first['is_active']},
            after: {'username': clean, 'role_id': roleId, 'is_active': isActive ? 1 : 0});
        return id;
      });
    } on DatabaseException catch (e) {
      if (e.toString().contains('UNIQUE')) throw ValidationException('Username "$clean" sudah dipakai.');
      rethrow;
    }
  }

  Future<void> deleteUser(int id, SessionUser actor) async {
    if (!actor.can('user.manage')) throw PermissionException();
    if (id == actor.user.id) throw ValidationException('Anda tidak dapat menghapus akun sendiri.');
    await appDb.transaction((tx) async {
      final rows = await tx.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) throw NotFoundException('Pengguna tidak ditemukan.');
      if (rows.first['username'] == 'admin') throw ValidationException('Akun admin utama tidak dapat dihapus.');
      final used = await tx.rawQuery('SELECT 1 FROM sales WHERE user_id = ? LIMIT 1', [id]);
      final usedP = await tx.rawQuery('SELECT 1 FROM purchases WHERE user_id = ? LIMIT 1', [id]);
      if (used.isNotEmpty || usedP.isNotEmpty) {
        throw ValidationException('Pengguna memiliki transaksi. Nonaktifkan pengguna ini sebagai gantinya.');
      }
      await tx.delete('users', where: 'id = ?', whereArgs: [id]);
      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'user.deleted',
          module: 'users', reference: rows.first['username'].toString(), before: {'username': rows.first['username']});
    });
  }

  Future<void> setUserPermissions({required int userId, required Map<int, String?> overrides, required SessionUser actor}) async {
    if (!actor.can('role.manage')) throw PermissionException();
    await appDb.transaction((tx) async {
      await tx.delete('user_permissions', where: 'user_id = ?', whereArgs: [userId]);
      for (final e in overrides.entries) {
        if (e.value == 'allow' || e.value == 'deny') {
          await tx.insert('user_permissions', {'user_id': userId, 'permission_id': e.key, 'effect': e.value});
        }
      }
      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'user.permissions_changed',
          module: 'users', reference: 'user#$userId', after: overrides.map((k, v) => MapEntry(k.toString(), v)));
    });
  }

  Future<List<Map<String, dynamic>>> loginHistory({int limit = 200}) async {
    return _db.query('login_history', orderBy: 'id DESC', limit: limit);
  }

  Future<List<Map<String, dynamic>>> auditLogs({String search = '', String module = '', int limit = 500}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (search.trim().isNotEmpty) {
      where.add('(username LIKE ? OR action LIKE ? OR reference LIKE ? OR module LIKE ?)');
      final q = '%${search.trim()}%';
      args.addAll([q, q, q, q]);
    }
    if (module.isNotEmpty) { where.add('module = ?'); args.add(module); }
    return _db.query('audit_logs', where: where.isEmpty ? null : where.join(' AND '), whereArgs: args, orderBy: 'id DESC', limit: limit);
  }
}
