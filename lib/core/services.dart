import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/errors.dart';
import '../core/formatters.dart';

/// Audit log append-only. Menerima DatabaseExecutor agar bisa dipakai di dalam transaksi.
class AuditLogger {
  static Future<void> log(
    DatabaseExecutor db, {
    int? userId,
    String username = 'system',
    required String action,
    required String module,
    String reference = '',
    Object? before,
    Object? after,
  }) async {
    await db.insert('audit_logs', {
      'user_id': userId,
      'username': username,
      'action': action,
      'module': module,
      'reference': reference,
      'before_value': before == null ? null : (before is String ? before : jsonEncode(before)),
      'after_value': after == null ? null : (after is String ? after : jsonEncode(after)),
      'created_at': Dates.dateTime(Dates.now()),
    });
  }
}

/// Akses pengaturan berbasis key/value.
class Settings {
  static Future<String> getString(DatabaseExecutor db, String key, {String fallback = ''}) async {
    final rows = await db.query('settings', columns: ['value'], where: 'key = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return fallback;
    return (rows.first['value'] ?? '').toString();
  }

  static Future<int> getInt(DatabaseExecutor db, String key, {int fallback = 0}) async {
    final s = await getString(db, key, fallback: fallback.toString());
    return int.tryParse(s.trim()) ?? fallback;
  }

  static Future<bool> getBool(DatabaseExecutor db, String key, {bool fallback = false}) async {
    final s = await getString(db, key, fallback: fallback ? '1' : '0');
    return s == '1' || s.toLowerCase() == 'true';
  }

  static Future<void> set(DatabaseExecutor db, String key, String value, {String group = 'umum'}) async {
    await db.insert(
      'settings',
      {'key': key, 'value': value, 'group_name': group, 'updated_at': Dates.dateTime(Dates.now())},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<Map<String, String>> all(DatabaseExecutor db) async {
    final rows = await db.query('settings');
    return {for (final r in rows) r['key'] as String: (r['value'] ?? '').toString()};
  }
}

/// Generator nomor transaksi otomatis dan unik per database.
/// Harus dipanggil di dalam transaksi yang sama dengan penyimpanan dokumen.
class NumberService {
  static const _defaults = <String, String>{
    'sale': 'INV-{yyyyMMdd}-{seq:4}',
    'purchase': 'PUR-{yyyyMMdd}-{seq:4}',
    'so': 'SO-{yyyyMMdd}-{seq:4}',
    'po': 'PO-{yyyyMMdd}-{seq:4}',
    'journal': 'JRN-{yyyyMMdd}-{seq:4}',
    'return': 'RTR-{yyyyMMdd}-{seq:4}',
    'payment': 'PAY-{yyyyMMdd}-{seq:4}',
    'adjustment': 'ADJ-{yyyyMMdd}-{seq:4}',
    'opname': 'OPN-{yyyyMMdd}-{seq:4}',
  };

  static Future<String> next(DatabaseExecutor db, String key, DateTime date) async {
    final template = await Settings.getString(db, 'format.$key', fallback: _defaults[key] ?? '$key-{yyyyMMdd}-{seq:4}');
    final reset = await Settings.getString(db, 'period.reset', fallback: 'daily');
    final period = switch (reset) {
      'monthly' => '${date.year}${date.month.toString().padLeft(2, '0')}',
      'yearly' => '${date.year}',
      'never' => 'all',
      _ => Dates.date(date).replaceAll('-', ''),
    };
    final rows = await db.query('number_sequences',
        where: 'prefix_key = ? AND period = ?', whereArgs: [key, period], limit: 1);
    final nextSeq = rows.isEmpty ? 1 : (rows.first['last_number'] as int) + 1;
    if (rows.isEmpty) {
      await db.insert('number_sequences', {'prefix_key': key, 'period': period, 'last_number': nextSeq});
    } else {
      await db.update('number_sequences', {'last_number': nextSeq},
          where: 'prefix_key = ? AND period = ?', whereArgs: [key, period]);
    }
    final result = render(template, date, nextSeq);
    // Jaminan tambahan: tidak boleh ada nomor ganda.
    final year = date.year.toString();
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    final probe = result
        .replaceAll('{yyyyMMdd}', '$year$month$day')
        .replaceAll('{yyyyMM}', '$year$month')
        .replaceAll('{yyyy}', year)
        .replaceAll('{MM}', month)
        .replaceAll('{dd}', day);
    for (final table in ['sales', 'purchases', 'sales_orders', 'purchase_orders', 'journals', 'sales_returns', 'purchase_returns', 'stock_adjustments', 'stock_opnames', 'customer_payments']) {
      final exists = await db.rawQuery('SELECT 1 FROM $table WHERE number = ? LIMIT 1', [probe]);
      if (exists.isNotEmpty) {
        throw AppException('Nomor transaksi $probe sudah ada. Periksa format nomor transaksi.');
      }
    }
    return result;
  }

  static String render(String template, DateTime date, int seq) {
    final y = date.year.toString();
    final mo = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    var out = template
        .replaceAll('{yyyyMMdd}', '$y$mo$d')
        .replaceAll('{yyyyMM}', '$y$mo')
        .replaceAll('{yyyy}', y)
        .replaceAll('{MM}', mo)
        .replaceAll('{dd}', d);
    out = out.replaceAllMapped(RegExp(r'\{seq(?::(\d+))?\}'), (m) {
      final width = int.tryParse(m.group(1) ?? '') ?? 0;
      return seq.toString().padLeft(width, '0');
    });
    if (!template.contains('{seq')) {
      out = '$out-${seq.toString().padLeft(4, '0')}';
    }
    return out;
  }
}
