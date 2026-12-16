import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/constants.dart';
import '../core/database.dart';
import '../core/errors.dart';
import '../core/formatters.dart';
import '../core/services.dart';
import '../domain/models.dart';
import 'accounting_repository.dart';

/// Hasil pergerakan stok.
class MovementResult {
  MovementResult(this.balance, this.avgCost);
  final int balance;
  final int avgCost;
}

/// Mesin persediaan: saldo dan kartu stok (append-only). Average cost.
class StockEngine {
  static Future<Map<String, dynamic>> ensureBalance(DatabaseExecutor db, int itemId) async {
    final rows = await db.query('stock_balances', where: 'item_id = ?', whereArgs: [itemId], limit: 1);
    if (rows.isNotEmpty) return Map<String, dynamic>.from(rows.first);
    await db.insert('stock_balances', {
      'item_id': itemId, 'qty': 0, 'avg_cost': 0, 'updated_at': Dates.dateTime(Dates.now()),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    final again = await db.query('stock_balances', where: 'item_id = ?', whereArgs: [itemId], limit: 1);
    return Map<String, dynamic>.from(again.first);
  }

  static Future<MovementResult> applyMovement(
    DatabaseExecutor db, {
    required int itemId,
    required String date,
    required String documentNo,
    required String type,
    required String referenceType,
    int? referenceId,
    int qtyIn = 0,
    int qtyOut = 0,
    int costPerBase = 0,
    bool updateAvg = false,
    String note = '',
    int? userId,
  }) async {
    if (qtyIn < 0 || qtyOut < 0) throw ValidationException('Qty pergerakan stok tidak valid.');
    if (qtyIn == 0 && qtyOut == 0) {
      final b = await ensureBalance(db, itemId);
      return MovementResult(b['qty'] as int, b['avg_cost'] as int);
    }
    final bal = await ensureBalance(db, itemId);
    final oldQty = bal['qty'] as int;
    final oldAvg = bal['avg_cost'] as int;
    final newQty = oldQty + qtyIn - qtyOut;
    if (newQty < 0) {
      final allow = await Settings.getBool(db, 'stock.allow_negative', fallback: false);
      if (!allow) {
        final item = await db.query('items', columns: ['name'], where: 'id = ?', whereArgs: [itemId], limit: 1);
        final name = item.isEmpty ? '#$itemId' : item.first['name'].toString();
        throw InsufficientStockException('Stok $name tidak cukup. Tersedia ${Qty.format(oldQty)}, dibutuhkan ${Qty.format(qtyOut)}.');
      }
    }
    var newAvg = oldAvg;
    if (qtyIn > 0 && updateAvg) {
      final baseQty = oldQty > 0 ? oldQty : 0;
      newAvg = Money.roundDiv(baseQty * oldAvg + qtyIn * costPerBase, baseQty + qtyIn);
    }
    // Untuk stok minus, nilai rata-rata dipertahankan.
    final now = Dates.dateTime(Dates.now());
    await db.update('stock_balances', {'qty': newQty, 'avg_cost': newAvg, 'updated_at': now},
        where: 'item_id = ?', whereArgs: [itemId]);
    await db.insert('stock_movements', {
      'item_id': itemId, 'date': date, 'document_no': documentNo, 'type': type,
      'reference_type': referenceType, 'reference_id': referenceId,
      'qty_in': qtyIn, 'qty_out': qtyOut, 'balance': newQty,
      'cost_per_base': costPerBase, 'value_change': qtyIn * costPerBase - qtyOut * costPerBase,
      'note': note, 'user_id': userId, 'created_at': now,
    });
    return MovementResult(newQty, newAvg);
  }

  /// Total unit tersedia untuk item (paket dihitung dari komponen).
  static Future<int> availableQty(DatabaseExecutor db, int itemId, {required String stockEffect}) async {
    if (stockEffect == StockEffects.inventory) {
      final rows = await db.query('stock_balances', where: 'item_id = ?', whereArgs: [itemId], limit: 1);
      return rows.isEmpty ? 0 : rows.first['qty'] as int;
    }
    if (stockEffect == StockEffects.bundle) {
      final comps = await db.query('item_components', where: 'item_id = ?', whereArgs: [itemId]);
      if (comps.isEmpty) return 0;
      int? minAvail;
      for (final c in comps) {
        final rows = await db.query('stock_balances', where: 'item_id = ?', whereArgs: [c['component_item_id']], limit: 1);
        final q = rows.isEmpty ? 0 : rows.first['qty'] as int;
        final avail = q ~/ (c['qty'] as int);
        if (minAvail == null || avail < minAvail) minAvail = avail;
      }
      return minAvail ?? 0;
    }
    return 0;
  }
}

class StockAdjustmentInput {
  StockAdjustmentInput({
    required this.itemId, required this.itemName, required this.unitId, required this.unitName,
    required this.conversion, required this.qty, this.countedQty, this.costPerBase, this.note = '',
  });
  final int itemId;
  final String itemName;
  final int unitId;
  final String unitName;
  final int conversion;
  final int qty;
  final int? countedQty;
  final int? costPerBase;
  final String note;
}

class StockAdjustmentRequest {
  StockAdjustmentRequest({
    required this.type, required this.date, this.reference = '', this.note = '', required this.lines,
  });
  final String type;
  final String date;
  final String reference;
  final String note;
  final List<StockAdjustmentInput> lines;
}

class InventoryRepository {
  InventoryRepository(this.appDb, this.accounting);
  final AppDatabase appDb;
  final AccountingRepository accounting;

  DatabaseExecutor get _db => appDb.db;

  Future<List<Map<String, dynamic>>> stockBalances({String search = '', bool lowOnly = false}) async {
    final args = <Object?>[];
    var where = "t.stock_effect = 'inventory' AND i.is_active = 1";
    if (search.trim().isNotEmpty) {
      where += ' AND (i.name LIKE ? OR i.code LIKE ? OR i.barcode LIKE ?)';
      final q = '%${search.trim()}%';
      args.addAll([q, q, q]);
    }
    final rows = await _db.rawQuery('''
      SELECT i.id AS item_id, i.code, i.name, i.barcode, i.sku, i.min_stock, i.max_stock, i.location,
             i.buy_price, i.sell_price, i.image_path, t.name AS type_name, t.code AS type_code,
             u.name AS unit_name, COALESCE(sb.qty, 0) AS qty, COALESCE(sb.avg_cost, 0) AS avg_cost,
             COALESCE(sb.updated_at, '') AS updated_at
      FROM items i
      JOIN item_types t ON t.id = i.item_type_id
      JOIN units u ON u.id = i.unit_id
      LEFT JOIN stock_balances sb ON sb.item_id = i.id
      WHERE $where
      ORDER BY i.name
    ''', args);
    final result = rows.map((r) {
      final m = Map<String, dynamic>.from(r);
      final qty = m['qty'] as int;
      final avg = m['avg_cost'] as int;
      m['value'] = qty * avg;
      m['is_low'] = qty <= (m['min_stock'] as int) && (m['min_stock'] as int) > 0;
      m['is_out'] = qty <= 0;
      return m;
    }).where((m) => !lowOnly || (m['is_low'] as bool) || (m['is_out'] as bool)).toList();
    return result;
  }

  Future<List<Map<String, dynamic>>> lowStock({bool outOnly = false}) async {
    final all = await stockBalances();
    return all.where((m) => outOnly ? (m['is_out'] as bool) : ((m['is_out'] as bool) || (m['is_low'] as bool))).toList();
  }

  Future<int> inventoryValue() async {
    final row = await _db.rawQuery('SELECT COALESCE(SUM(sb.qty * sb.avg_cost), 0) AS v FROM stock_balances sb JOIN items i ON i.id = sb.item_id WHERE i.is_active = 1');
    return (row.first['v'] as num?)?.toInt() ?? 0;
  }

  Future<List<Map<String, dynamic>>> stockMovements({
    int? itemId, String? from, String? to, String? type, String reference = '', int? limit,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    if (itemId != null) { where.add('item_id = ?'); args.add(itemId); }
    if (from != null) { where.add('date >= ?'); args.add(from); }
    if (to != null) { where.add('date <= ?'); args.add(to); }
    if (type != null && type.isNotEmpty) { where.add('type = ?'); args.add(type); }
    if (reference.trim().isNotEmpty) {
      where.add('(document_no LIKE ? OR note LIKE ? OR reference_type LIKE ?)');
      final q = '%${reference.trim()}%';
      args.addAll([q, q, q]);
    }
    final rows = await _db.query('stock_movements', where: where.isEmpty ? null : where.join(' AND '),
        whereArgs: args, orderBy: 'date ASC, id ASC', limit: limit);
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  Future<List<Map<String, dynamic>>> adjustments({int limit = 100}) async {
    return _db.query('stock_adjustments', orderBy: 'date DESC, id DESC', limit: limit);
  }

  Future<List<Map<String, dynamic>>> adjustmentDetails(int id) async {
    return _db.query('stock_adjustment_details', where: 'adjustment_id = ?', whereArgs: [id], orderBy: 'id');
  }

  Future<String> postAdjustment(StockAdjustmentRequest req, SessionUser actor) async {
    if (!actor.can('inventory.adjust')) throw PermissionException();
    if (req.lines.isEmpty) throw ValidationException('Minimal satu item harus diisi.');
    final allowed = [AdjustmentTypes.opening, AdjustmentTypes.correction, AdjustmentTypes.found, AdjustmentTypes.damaged, AdjustmentTypes.lost, AdjustmentTypes.opname];
    if (!allowed.contains(req.type)) throw ValidationException('Jenis penyesuaian tidak valid.');
    final date = DateTime.tryParse(req.date);
    if (date == null) throw ValidationException('Tanggal tidak valid.');
    return appDb.transaction((tx) async {
      final isOpname = req.type == AdjustmentTypes.opname;
      final docNo = await NumberService.next(tx, isOpname ? 'opname' : 'adjustment', date);
      final adjId = await tx.insert('stock_adjustments', {
        'number': docNo, 'date': req.date, 'type': req.type, 'reference': req.reference.trim(),
        'note': req.note.trim(), 'total_cost': 0, 'user_id': actor.user.id,
        'created_at': Dates.dateTime(Dates.now()),
      });
      if (isOpname) {
        await tx.insert('stock_opnames', {
          'number': docNo, 'date': req.date, 'adjustment_id': adjId, 'note': req.note.trim(),
          'user_id': actor.user.id, 'created_at': Dates.dateTime(Dates.now()),
        });
      }
      var totalValue = 0;
      for (final line in req.lines) {
        final items = await tx.rawQuery('''
          SELECT i.*, t.stock_effect AS stock_effect FROM items i
          JOIN item_types t ON t.id = i.item_type_id WHERE i.id = ?
        ''', [line.itemId]);
        if (items.isEmpty) throw NotFoundException('Item tidak ditemukan.');
        final item = items.first;
        if (item['stock_effect'] != StockEffects.inventory) {
          throw ValidationException('${item['name']} bukan barang persediaan; stoknya tidak dapat disesuaikan.');
        }
        if (line.conversion <= 0) throw ValidationException('Konversi satuan tidak valid untuk ${item['name']}.');
        if (line.qty < 0 || (line.countedQty ?? 0) < 0) throw ValidationException('Qty tidak boleh negatif.');
        final bal = await StockEngine.ensureBalance(tx, line.itemId);
        final systemQty = bal['qty'] as int;
        final avg = bal['avg_cost'] as int;
        int deltaBase;
        int countedBase;
        if (isOpname) {
          countedBase = (line.countedQty ?? line.qty) * line.conversion;
          deltaBase = countedBase - systemQty;
        } else {
          final negative = req.type == AdjustmentTypes.damaged || req.type == AdjustmentTypes.lost;
          deltaBase = line.qty * line.conversion * (negative ? -1 : 1);
          countedBase = systemQty + deltaBase;
        }
        if (deltaBase == 0) {
          await tx.insert('stock_adjustment_details', {
            'adjustment_id': adjId, 'item_id': line.itemId, 'item_name': item['name'],
            'unit_id': line.unitId, 'unit_name': line.unitName, 'qty': line.qty,
            'conversion': line.conversion, 'base_qty': 0, 'system_qty': systemQty,
            'counted_qty': countedBase, 'diff_qty': 0, 'cost_per_base': avg, 'note': line.note,
          });
          continue;
        }
        int cost;
        if (deltaBase > 0) {
          cost = line.costPerBase ?? 0;
          if (cost <= 0) {
            cost = req.type == AdjustmentTypes.opening ? (item['buy_price'] as int) : (avg > 0 ? avg : item['buy_price'] as int);
          }
        } else {
          cost = avg > 0 ? avg : (line.costPerBase ?? (item['buy_price'] as int));
        }
        await StockEngine.applyMovement(
          tx, itemId: line.itemId, date: req.date, documentNo: docNo,
          type: isOpname ? StockMoveType.opname.code : StockMoveType.adjustment.code,
          referenceType: isOpname ? 'stock_opname' : 'stock_adjustment', referenceId: adjId,
          qtyIn: deltaBase > 0 ? deltaBase : 0, qtyOut: deltaBase < 0 ? -deltaBase : 0,
          costPerBase: cost, updateAvg: deltaBase > 0, userId: actor.user.id,
          note: '${AdjustmentTypes.labels[req.type]} ${req.reference}'.trim(),
        );
        totalValue += deltaBase * cost;
        await tx.insert('stock_adjustment_details', {
          'adjustment_id': adjId, 'item_id': line.itemId, 'item_name': item['name'],
          'unit_id': line.unitId, 'unit_name': line.unitName, 'qty': line.qty,
          'conversion': line.conversion, 'base_qty': deltaBase, 'system_qty': systemQty,
          'counted_qty': countedBase, 'diff_qty': deltaBase, 'cost_per_base': cost, 'note': line.note,
        });
      }
      await tx.update('stock_adjustments', {'total_cost': totalValue}, where: 'id = ?', whereArgs: [adjId]);
      if (totalValue != 0) {
        final lines = <AutoJournalLine>[];
        if (totalValue > 0) {
          lines.add(AutoJournalLine(AccountCodes.inventory, debit: totalValue, description: 'Penambahan persediaan'));
          lines.add(totalValue > 0 && req.type == AdjustmentTypes.opening
              ? AutoJournalLine(AccountCodes.capital, credit: totalValue, description: 'Stok awal')
              : AutoJournalLine('5101', credit: totalValue, description: 'Selisih persediaan'));
        } else {
          lines.add(AutoJournalLine('5101', debit: -totalValue, description: 'Selisih persediaan'));
          lines.add(AutoJournalLine(AccountCodes.inventory, credit: -totalValue, description: 'Pengurangan persediaan'));
        }
        await accounting.autoPost(tx, date: req.date, reference: docNo,
            description: '${AdjustmentTypes.labels[req.type]} ${req.reference}'.trim(),
            sourceType: isOpname ? 'stock_opname' : 'stock_adjustment', sourceId: adjId, actor: actor, lines: lines);
      }
      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username,
          action: 'inventory.adjusted', module: 'inventory', reference: docNo,
          after: {'type': req.type, 'items': req.lines.length, 'value': totalValue, 'note': req.note});
      return docNo;
    });
  }
}
