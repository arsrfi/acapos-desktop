import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/constants.dart';
import '../core/database.dart';
import '../core/errors.dart';
import '../core/formatters.dart';
import '../core/services.dart';
import '../domain/models.dart';

class JournalLineInput {
  JournalLineInput({required this.accountId, this.debit = 0, this.credit = 0, this.description = ''});
  final int accountId;
  final int debit;
  final int credit;
  final String description;
}

class AutoJournalLine {
  AutoJournalLine(this.accountCode, {this.debit = 0, this.credit = 0, this.description = ''});
  final String accountCode;
  final int debit;
  final int credit;
  final String description;
}

/// Jurnal umum, jurnal otomatis, pembalik, dan chart of accounts.
class AccountingRepository {
  AccountingRepository(this.appDb);
  final AppDatabase appDb;

  DatabaseExecutor get _db => appDb.db;

  Future<List<Map<String, dynamic>>> accounts({bool activeOnly = false}) async {
    return _db.query('accounts', where: activeOnly ? 'is_active = 1' : null, orderBy: 'code');
  }

  Future<Map<String, dynamic>> accountByCode(DatabaseExecutor db, String code) async {
    final rows = await db.query('accounts', where: 'code = ?', whereArgs: [code], limit: 1);
    if (rows.isEmpty) throw ValidationException('Akun dengan kode $code tidak ditemukan.');
    return Map<String, dynamic>.from(rows.first);
  }

  Future<int> saveAccount({
    int? id,
    required String code,
    required String name,
    required String type,
    required String category,
    required String normalBalance,
    bool isCash = false,
    bool isActive = true,
    int? parentId,
    required SessionUser actor,
  }) async {
    if (actor.user.roleName != Permissions.superadmin && !actor.can('accounting.manage')) {
      throw PermissionException();
    }
    final cleanCode = code.trim();
    final cleanName = name.trim();
    if (cleanCode.isEmpty || cleanName.isEmpty) throw ValidationException('Kode dan nama akun wajib diisi.');
    const types = ['asset', 'liability', 'equity', 'revenue', 'expense'];
    if (!types.contains(type)) throw ValidationException('Tipe akun tidak valid.');
    if (normalBalance != 'debit' && normalBalance != 'credit') throw ValidationException('Saldo normal tidak valid.');
    if (!RegExp(r'^[A-Za-z0-9.\-]+$').hasMatch(cleanCode)) throw ValidationException('Kode akun hanya boleh huruf, angka, titik, dan strip.');
    final now = Dates.dateTime(Dates.now());
    try {
      if (id == null) {
        return await _db.insert('accounts', {
          'code': cleanCode, 'name': cleanName, 'type': type, 'category': category.trim(),
          'normal_balance': normalBalance, 'parent_id': parentId, 'is_cash': isCash ? 1 : 0,
          'is_active': isActive ? 1 : 0, 'created_at': now,
        });
      }
      final old = await _db.query('accounts', where: 'id = ?', whereArgs: [id]);
      if (old.isEmpty) throw NotFoundException('Akun tidak ditemukan.');
      if ((old.first['is_cash'] as int) == 1 && !isCash) {
        throw ValidationException('Akun kas/bank tidak dapat dinonaktifkan sebagai akun kas.');
      }
      await _db.update('accounts', {
        'code': cleanCode, 'name': cleanName, 'type': type, 'category': category.trim(),
        'normal_balance': normalBalance, 'parent_id': parentId, 'is_cash': isCash ? 1 : 0,
        'is_active': isActive ? 1 : 0,
      }, where: 'id = ?', whereArgs: [id]);
      await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'account.updated',
          module: 'accounting', reference: cleanCode, before: old.first,
          after: {'code': cleanCode, 'name': cleanName, 'type': type});
      return id;
    } on DatabaseException catch (e) {
      if (e.toString().contains('UNIQUE')) throw ValidationException('Kode akun "$cleanCode" sudah ada.');
      rethrow;
    }
  }

  Future<void> deleteAccount(int id, SessionUser actor) async {
    if (actor.user.roleName != Permissions.superadmin && !actor.can('accounting.manage')) {
      throw PermissionException();
    }
    final used = await _db.rawQuery('SELECT 1 FROM journal_details WHERE account_id = ? LIMIT 1', [id]);
    if (used.isNotEmpty) throw ValidationException('Akun sudah dipakai pada jurnal dan tidak dapat dihapus.');
    final children = await _db.query('accounts', where: 'parent_id = ?', whereArgs: [id], limit: 1);
    if (children.isNotEmpty) throw ValidationException('Akun memiliki sub-akun dan tidak dapat dihapus.');
    final rows = await _db.query('accounts', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return;
    if ((rows.first['is_cash'] as int) == 1) throw ValidationException('Akun kas/bank tidak dapat dihapus.');
    await _db.delete('accounts', where: 'id = ?', whereArgs: [id]);
    await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'account.deleted',
        module: 'accounting', reference: rows.first['code'].toString(), before: rows.first);
  }

  /// Posting jurnal otomatis di dalam transaksi pemanggil. Debit wajib = kredit.
  Future<int> autoPost(
    DatabaseExecutor tx, {
    required String date,
    required String reference,
    required String description,
    required String sourceType,
    int? sourceId,
    required SessionUser actor,
    required List<AutoJournalLine> lines,
  }) async {
    final resolved = <JournalLineInput>[];
    for (final l in lines) {
      if (l.debit == 0 && l.credit == 0) continue;
      final acc = await accountByCode(tx, l.accountCode);
      resolved.add(JournalLineInput(
        accountId: acc['id'] as int, debit: l.debit, credit: l.credit, description: l.description,
      ));
    }
    return _insertJournal(
      tx, date: date, reference: reference, description: description, sourceType: sourceType,
      sourceId: sourceId, actor: actor, lines: resolved,
    );
  }

  Future<int> postManual({
    required String date,
    required String reference,
    required String description,
    required List<JournalLineInput> lines,
    required SessionUser actor,
  }) async {
    if (actor.user.roleName != Permissions.superadmin && !actor.can('accounting.post')) {
      throw PermissionException();
    }
    return appDb.transaction((tx) async {
      final id = await _insertJournal(tx, date: date, reference: reference, description: description,
          sourceType: 'manual', sourceId: null, actor: actor, lines: lines);
      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'journal.posted',
          module: 'accounting', reference: reference, after: {'journal_id': id, 'description': description});
      return id;
    });
  }

  Future<int> _insertJournal(
    DatabaseExecutor tx, {
    required String date,
    required String reference,
    required String description,
    required String sourceType,
    int? sourceId,
    required SessionUser actor,
    required List<JournalLineInput> lines,
    int? reversalOf,
  }) async {
    final clean = lines.where((l) => l.debit != 0 || l.credit != 0).toList();
    if (clean.isEmpty) throw ValidationException('Jurnal harus memiliki minimal satu baris debit dan kredit.');
    var totalDebit = 0;
    var totalCredit = 0;
    for (final l in clean) {
      if (l.debit < 0 || l.credit < 0) throw ValidationException('Nilai debit/kredit tidak boleh negatif.');
      if (l.debit > 0 && l.credit > 0) throw ValidationException('Satu baris jurnal hanya boleh berisi debit atau kredit.');
      if (l.debit == 0 && l.credit == 0) continue;
      totalDebit += l.debit;
      totalCredit += l.credit;
    }
    if (totalDebit != totalCredit) {
      throw ValidationException('Jurnal tidak seimbang: debit ${Money.format(totalDebit)} vs kredit ${Money.format(totalCredit)}.');
    }
    if (totalDebit == 0) throw ValidationException('Nilai jurnal tidak boleh nol.');
    final dt = DateTime.tryParse(date) ?? Dates.now();
    final number = await NumberService.next(tx, 'journal', dt);
    final now = Dates.dateTime(Dates.now());
    final journalId = await tx.insert('journals', {
      'number': number, 'date': date, 'reference': reference, 'description': description,
      'source_type': sourceType, 'source_id': sourceId, 'status': 'posted',
      'reversal_of': reversalOf, 'created_by': actor.user.id, 'username': actor.user.username,
      'created_at': now,
    });
    for (final l in clean) {
      final acc = await tx.query('accounts', where: 'id = ?', whereArgs: [l.accountId], limit: 1);
      if (acc.isEmpty) throw ValidationException('Akun jurnal tidak ditemukan.');
      if ((acc.first['is_active'] as int) != 1) throw ValidationException('Akun ${acc.first['name']} tidak aktif.');
      await tx.insert('journal_details', {
        'journal_id': journalId, 'account_id': l.accountId,
        'account_code': acc.first['code'], 'account_name': acc.first['name'],
        'description': l.description, 'debit': l.debit, 'credit': l.credit,
      });
    }
    return journalId;
  }

  /// Membuat jurnal pembalik. Jurnal asli tidak diubah isinya, hanya ditandai 'reversed'.
  Future<int> reverseJournal(
    DatabaseExecutor tx, {
    required int journalId,
    required String date,
    required String reason,
    required SessionUser actor,
  }) async {
    final rows = await tx.query('journals', where: 'id = ?', whereArgs: [journalId], limit: 1);
    if (rows.isEmpty) throw NotFoundException('Jurnal tidak ditemukan.');
    final original = rows.first;
    if (original['status'] == 'reversed') {
      throw ValidationException('Jurnal ${original['number']} sudah dibalik sebelumnya.');
    }
    if (original['reversal_of'] != null) {
      throw ValidationException('Jurnal pembalik tidak dapat dibalik lagi.');
    }
    final details = await tx.query('journal_details', where: 'journal_id = ?', whereArgs: [journalId]);
    final lines = details.map((d) => JournalLineInput(
          accountId: d['account_id'] as int,
          debit: d['credit'] as int,
          credit: d['debit'] as int,
          description: 'Pembalik: ${d['description'] ?? ''}',
        )).toList();
    final reversedId = await _insertJournal(
      tx, date: date, reference: original['number'] as String,
      description: 'Pembalik ${original['number']}: ${reason.trim().isEmpty ? 'koreksi' : reason.trim()}',
      sourceType: 'reversal', sourceId: original['source_id'] as int?, actor: actor,
      lines: lines, reversalOf: journalId,
    );
    await tx.update('journals', {'status': 'reversed', 'reversed_by': reversedId},
        where: 'id = ?', whereArgs: [journalId]);
    return reversedId;
  }

  Future<List<Map<String, dynamic>>> listJournals({String? from, String? to, String search = '', String? sourceType}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (from != null) { where.add('date >= ?'); args.add(from); }
    if (to != null) { where.add('date <= ?'); args.add(to); }
    if (sourceType != null && sourceType.isNotEmpty) { where.add('source_type = ?'); args.add(sourceType); }
    if (search.trim().isNotEmpty) {
      where.add('(number LIKE ? OR reference LIKE ? OR description LIKE ?)');
      final q = '%${search.trim()}%';
      args.addAll([q, q, q]);
    }
    return _db.query('journals', where: where.isEmpty ? null : where.join(' AND '), whereArgs: args,
        orderBy: 'date DESC, id DESC');
  }

  Future<Map<String, dynamic>?> journalDetail(int id) async {
    final rows = await _db.query('journals', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    final details = await _db.query('journal_details', where: 'journal_id = ?', whereArgs: [id], orderBy: 'id');
    return {'journal': rows.first, 'details': details};
  }
}
