import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/constants.dart';
import '../core/database.dart';
import '../core/errors.dart';
import '../core/formatters.dart';
import '../core/services.dart';
import '../domain/models.dart';
import 'accounting_repository.dart';
import 'inventory_repository.dart';
import 'sales_repository.dart' show ReturnItemInput;

class _ResolvedPurchaseLine {
  _ResolvedPurchaseLine({
    required this.item, required this.stockEffect, required this.unitId, required this.unitName,
    required this.qty, required this.conversion, required this.price, required this.lineDiscount,
    required this.orderDetailId,
  });
  final Map<String, dynamic> item;
  final String stockEffect;
  final int unitId;
  final String unitName;
  final int qty;
  final int conversion;
  final int price;
  final int lineDiscount;
  final int? orderDetailId;
  int extraDiscount = 0;
  int get itemId => item['id'] as int;
  int get baseQty => qty * conversion;
  int get gross => qty * price;
  int get discount => lineDiscount + extraDiscount;
  int get net => gross - discount;
}

/// Modul pembelian: stok masuk, hutang, pembayaran, retur, pembatalan.
class PurchaseRepository {
  PurchaseRepository(this.appDb, this.accounting);
  final AppDatabase appDb;
  final AccountingRepository accounting;

  DatabaseExecutor get _db => appDb.db;

  Future<List<Map<String, dynamic>>> listPurchases({
    String? from, String? to, String search = '', int? supplierId, String? status,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    if (from != null && from.isNotEmpty) { where.add('date(p.date) >= ?'); args.add(from); }
    if (to != null && to.isNotEmpty) { where.add('date(p.date) <= ?'); args.add(to); }
    if (supplierId != null) { where.add('p.supplier_id = ?'); args.add(supplierId); }
    if (status != null && status.isNotEmpty) { where.add('p.status = ?'); args.add(status); }
    if (search.trim().isNotEmpty) {
      where.add('(p.number LIKE ? OR p.supplier_name LIKE ? OR p.notes LIKE ?)');
      final q = '%${search.trim()}%';
      args.addAll([q, q, q]);
    }
    final rows = await _db.rawQuery('''
      SELECT p.*, COALESCE((SELECT SUM(d.qty) FROM purchase_details d WHERE d.purchase_id = p.id), 0) AS total_qty,
             COALESCE((SELECT SUM(r.total) FROM purchase_returns r WHERE r.purchase_id = p.id), 0) AS returned_total
      FROM purchases p ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ORDER BY p.date DESC, p.id DESC
    ''', args);
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  Future<Map<String, dynamic>?> purchaseDetail(int id) async {
    final rows = await _db.rawQuery('''
      SELECT p.*, s.phone AS supplier_phone, s.address AS supplier_address, s.code AS supplier_code
      FROM purchases p LEFT JOIN suppliers s ON s.id = p.supplier_id WHERE p.id = ?
    ''', [id]);
    if (rows.isEmpty) return null;
    final details = await _db.query('purchase_details', where: 'purchase_id = ?', whereArgs: [id], orderBy: 'id');
    final payments = await _db.query('purchase_payments', where: 'purchase_id = ?', whereArgs: [id], orderBy: 'id');
    final returns = await _db.query('purchase_returns', where: 'purchase_id = ?', whereArgs: [id], orderBy: 'id');
    return {
      'purchase': Map<String, dynamic>.from(rows.first),
      'details': details.map((e) => Map<String, dynamic>.from(e)).toList(),
      'payments': payments.map((e) => Map<String, dynamic>.from(e)).toList(),
      'returns': returns.map((e) => Map<String, dynamic>.from(e)).toList(),
    };
  }

  Future<Map<String, dynamic>> createPurchase(PurchaseRequest req, SessionUser actor) async {
    if (!actor.can('purchase.create')) throw PermissionException();
    if (req.lines.isEmpty) throw ValidationException('Minimal satu item harus diisi.');
    if (req.taxRateBp < 0 || req.taxRateBp > 10000) throw ValidationException('Tarif pajak tidak valid.');
    if (req.extraFee < 0) throw ValidationException('Biaya tambahan tidak boleh negatif.');
    if (req.paymentType != 'cash' && req.paymentType != 'credit') throw ValidationException('Jenis pembayaran tidak valid.');
    if (req.accountCode != AccountCodes.cash && req.accountCode != AccountCodes.bank) throw ValidationException('Akun kas/bank tidak valid.');
    final now = Dates.now();
    final dateStr = Dates.dateTime(now);
    return appDb.transaction((tx) async {
      if (req.supplierId == null) throw ValidationException('Supplier wajib dipilih.');
      final srows = await tx.query('suppliers', where: 'id = ?', whereArgs: [req.supplierId], limit: 1);
      if (srows.isEmpty) throw NotFoundException('Supplier tidak ditemukan.');
      final supplier = srows.first;

      final lines = <_ResolvedPurchaseLine>[];
      for (final l in req.lines) {
        if (l.qty <= 0) throw ValidationException('Qty item harus lebih dari nol.');
        if (l.price < 0) throw ValidationException('Harga beli tidak boleh negatif.');
        final rows = await tx.rawQuery('''
          SELECT i.*, t.stock_effect AS stock_effect, u.name AS unit_name
          FROM items i JOIN item_types t ON t.id = i.item_type_id JOIN units u ON u.id = i.unit_id
          WHERE i.id = ?
        ''', [l.itemId]);
        if (rows.isEmpty) throw NotFoundException('Item tidak ditemukan.');
        final item = Map<String, dynamic>.from(rows.first);
        int conversion = 1;
        String unitName = item['unit_name'] as String;
        if (l.unitId != item['unit_id']) {
          final conv = await tx.rawQuery('''
            SELECT uc.conversion_qty, u.name AS unit_name FROM unit_conversions uc
            JOIN units u ON u.id = uc.unit_id WHERE uc.item_id = ? AND uc.unit_id = ?
          ''', [l.itemId, l.unitId]);
          if (conv.isEmpty) throw ValidationException('Satuan tidak valid untuk item ${item['name']}.');
          conversion = conv.first['conversion_qty'] as int;
          unitName = conv.first['unit_name'] as String;
        }
        if (l.discount < 0 || l.discount > l.qty * l.price) throw ValidationException('Diskon item ${item['name']} tidak valid.');
        lines.add(_ResolvedPurchaseLine(
          item: item, stockEffect: item['stock_effect'] as String, unitId: l.unitId, unitName: unitName,
          qty: l.qty, conversion: conversion, price: l.price, lineDiscount: l.discount, orderDetailId: l.orderDetailId,
        ));
      }
      final netBase = lines.fold<int>(0, (s, l) => s + (l.gross - l.lineDiscount));
      if (req.billDiscount < 0 || req.billDiscount > netBase) throw ValidationException('Diskon keseluruhan tidak valid.');
      if (req.billDiscount > 0 && netBase > 0) {
        var allocated = 0;
        for (var i = 0; i < lines.length; i++) {
          final l = lines[i];
          final share = i == lines.length - 1
              ? req.billDiscount - allocated
              : Money.roundDiv(req.billDiscount * (l.gross - l.lineDiscount), netBase);
          final capped = share.clamp(0, l.gross - l.lineDiscount);
          l.extraDiscount = capped;
          allocated += capped;
        }
      }
      final subtotal = lines.fold<int>(0, (s, l) => s + l.gross);
      final discount = lines.fold<int>(0, (s, l) => s + l.discount);
      final netTotal = subtotal - discount;
      final tax = Money.applyRate(netTotal, req.taxRateBp);
      final extraFee = req.extraFee;
      final total = netTotal + tax + extraFee;
      int paid;
      int due;
      if (req.paymentType == 'cash') {
        paid = total;
        due = 0;
      } else {
        if (req.paidAmount < 0) throw ValidationException('Jumlah bayar tidak boleh negatif.');
        paid = req.paidAmount > total ? total : req.paidAmount;
        due = total - paid;
      }

      final number = await NumberService.next(tx, 'purchase', now);
      final dueDate = req.paymentType == 'credit' ? (req.dueDate ?? Dates.date(Dates.startOfDay(now).add(const Duration(days: 30)))) : null;
      final purchaseId = await tx.insert('purchases', {
        'number': number, 'date': dateStr, 'supplier_id': req.supplierId, 'supplier_name': supplier['name'],
        'user_id': actor.user.id, 'purchase_order_id': req.purchaseOrderId, 'payment_type': req.paymentType,
        'due_date': dueDate, 'subtotal': subtotal, 'discount': discount, 'tax_rate': req.taxRateBp,
        'tax': tax, 'extra_fee': extraFee, 'total': total, 'paid': paid, 'due': due,
        'payment_summary': '${req.paymentType == 'cash' ? 'Tunai' : 'Kredit'}${paid > 0 ? ': ${Money.format(paid)}' : ''}',
        'notes': req.notes.trim(), 'status': 'posted', 'created_at': dateStr,
      });

      var stockValue = 0;
      var nonStockValue = 0;
      final orderIds = <int>{};
      for (final l in lines) {
        final item = l.item;
        final itemName = item['name'] as String;
        int costPerBase = 0;
        if (l.stockEffect == StockEffects.inventory) {
          costPerBase = Money.roundDiv(l.net, l.baseQty);
          await StockEngine.applyMovement(tx, itemId: l.itemId, date: dateStr, documentNo: number,
              type: StockMoveType.purchase.code, referenceType: 'purchase', referenceId: purchaseId,
              qtyIn: l.baseQty, costPerBase: costPerBase, updateAvg: true, userId: actor.user.id,
              note: 'Pembelian $number');
          stockValue += l.baseQty * costPerBase;
        } else {
          nonStockValue += l.net;
        }
        await tx.insert('purchase_details', {
          'purchase_id': purchaseId, 'item_id': l.itemId, 'item_code': item['code'], 'item_name': itemName,
          'stock_effect': l.stockEffect, 'unit_id': l.unitId, 'unit_name': l.unitName, 'qty': l.qty,
          'received_qty': 0, 'conversion': l.conversion, 'base_qty': l.baseQty, 'returned_qty': 0,
          'price': l.price, 'subtotal': l.gross, 'discount': l.discount, 'total': l.net,
          'cost_per_base': costPerBase, 'purchase_order_detail_id': l.orderDetailId,
        });
        if (l.orderDetailId != null) {
          final od = await tx.rawQuery('''
            SELECT d.*, o.status AS order_status, o.id AS order_id FROM purchase_order_details d
            JOIN purchase_orders o ON o.id = d.order_id WHERE d.id = ?
          ''', [l.orderDetailId]);
          if (od.isEmpty) throw ValidationException('Detail Purchase Order tidak ditemukan.');
          final odr = od.first;
          if (![PurchaseOrderStatus.approved, PurchaseOrderStatus.sent, PurchaseOrderStatus.partial].contains(odr['order_status'])) {
            throw ValidationException('Purchase Order tidak dalam status yang dapat diterima.');
          }
          final newReceived = (odr['received_qty'] as int) + l.qty;
          if (newReceived > (odr['qty'] as int)) throw ValidationException('Qty melebihi sisa pesanan untuk $itemName.');
          await tx.update('purchase_order_details', {'received_qty': newReceived}, where: 'id = ?', whereArgs: [l.orderDetailId]);
          orderIds.add(odr['order_id'] as int);
        }
      }
      for (final orderId in orderIds) {
        final ods = await tx.query('purchase_order_details', where: 'order_id = ?', whereArgs: [orderId]);
        final complete = ods.isNotEmpty && ods.every((d) => (d['received_qty'] as int) >= (d['qty'] as int));
        await tx.update('purchase_orders', {
          'status': complete ? PurchaseOrderStatus.completed : PurchaseOrderStatus.partial,
          'updated_at': Dates.dateTime(Dates.now()),
        }, where: 'id = ?', whereArgs: [orderId]);
      }
      if (orderIds.length == 1) {
        await tx.update('purchases', {'purchase_order_id': orderIds.first}, where: 'id = ?', whereArgs: [purchaseId]);
      }

      if (paid > 0) {
        await tx.insert('purchase_payments', {
          'purchase_id': purchaseId, 'supplier_id': req.supplierId, 'number': number, 'amount': paid,
          'account_code': req.accountCode, 'method': req.accountCode == AccountCodes.cash ? 'cash' : 'transfer',
          'reference': req.reference.trim(), 'is_initial': 1, 'paid_at': dateStr, 'created_by': actor.user.id,
        });
      }
      if (due > 0) {
        await tx.rawUpdate('UPDATE suppliers SET payable_balance = payable_balance + ?, updated_at = ? WHERE id = ?',
            [due, dateStr, req.supplierId]);
      }

      final linesJ = <AutoJournalLine>[];
      final debitBase = stockValue + nonStockValue + extraFee + tax;
      final diff = total - debitBase;
      if (stockValue > 0) linesJ.add(AutoJournalLine(AccountCodes.inventory, debit: stockValue, description: 'Persediaan $number'));
      final expense = nonStockValue + extraFee + (diff > 0 ? diff : 0);
      if (expense > 0) linesJ.add(AutoJournalLine(AccountCodes.operatingExpense, debit: expense, description: 'Beban pembelian $number'));
      if (tax > 0) linesJ.add(AutoJournalLine(AccountCodes.taxIn, debit: tax, description: 'PPN Masukan $number'));
      if (paid > 0) linesJ.add(AutoJournalLine(req.accountCode, credit: paid, description: 'Pembayaran pembelian $number'));
      if (due > 0) linesJ.add(AutoJournalLine(AccountCodes.payable, credit: due, description: 'Hutang pembelian $number'));
      if (diff < 0) linesJ.add(AutoJournalLine('5101', credit: -diff, description: 'Selisih pembulatan persediaan $number'));
      await accounting.autoPost(tx, date: dateStr, reference: number, description: 'Pembelian $number',
          sourceType: 'purchase', sourceId: purchaseId, actor: actor, lines: linesJ);

      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'purchase.created',
          module: 'purchases', reference: number,
          after: {'total': total, 'paid': paid, 'due': due, 'supplier': supplier['name'], 'items': lines.length});
      return {
        'id': purchaseId, 'number': number, 'subtotal': subtotal, 'discount': discount, 'tax': tax,
        'extra_fee': extraFee, 'total': total, 'paid': paid, 'due': due,
      };
    });
  }

  Future<void> payPurchase({
    required int purchaseId, required int amount, required String accountCode,
    String reference = '', required SessionUser actor,
  }) async {
    if (!actor.can('purchase.payment')) throw PermissionException();
    if (amount <= 0) throw ValidationException('Jumlah pembayaran harus lebih dari nol.');
    if (accountCode != AccountCodes.cash && accountCode != AccountCodes.bank) throw ValidationException('Akun pembayaran tidak valid.');
    final now = Dates.now();
    final dateStr = Dates.dateTime(now);
    await appDb.transaction((tx) async {
      final rows = await tx.query('purchases', where: 'id = ?', whereArgs: [purchaseId], limit: 1);
      if (rows.isEmpty) throw NotFoundException('Pembelian tidak ditemukan.');
      final p = rows.first;
      if (p['status'] != 'posted') throw ValidationException('Pembelian sudah dibatalkan.');
      final due = p['due'] as int;
      if (due <= 0) throw ValidationException('Pembelian ini tidak memiliki hutang.');
      if (amount > due) throw ValidationException('Jumlah pembayaran melebihi sisa hutang ${Money.format(due)}.');
      final number = await NumberService.next(tx, 'payment', now);
      await tx.insert('purchase_payments', {
        'purchase_id': purchaseId, 'supplier_id': p['supplier_id'], 'number': number, 'amount': amount,
        'account_code': accountCode, 'method': accountCode == AccountCodes.cash ? 'cash' : 'transfer',
        'reference': reference.trim(), 'is_initial': 0, 'paid_at': dateStr, 'created_by': actor.user.id,
      });
      await tx.update('purchases', {'paid': (p['paid'] as int) + amount, 'due': due - amount,
        'payment_summary': '${p['payment_summary']}; ${Money.format(amount)}'.trim()}, where: 'id = ?', whereArgs: [purchaseId]);
      if (p['supplier_id'] != null) {
        await tx.rawUpdate('UPDATE suppliers SET payable_balance = MAX(0, payable_balance - ?), updated_at = ? WHERE id = ?',
            [amount, dateStr, p['supplier_id']]);
      }
      await accounting.autoPost(tx, date: dateStr, reference: number, description: 'Pembayaran hutang ${p['number']}',
          sourceType: 'purchase_payment', sourceId: purchaseId, actor: actor, lines: [
        AutoJournalLine(AccountCodes.payable, debit: amount, description: 'Pelunasan hutang ${p['number']}'),
        AutoJournalLine(accountCode, credit: amount, description: 'Pembayaran hutang ${p['number']}'),
      ]);
      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'purchase.paid',
          module: 'purchases', reference: number, after: {'purchase': p['number'], 'amount': amount, 'account': accountCode});
    });
  }

  Future<void> cancelPurchase(int purchaseId, String reason, SessionUser actor) async {
    if (!actor.can('purchase.cancel')) throw PermissionException();
    final now = Dates.dateTime(Dates.now());
    await appDb.transaction((tx) async {
      final rows = await tx.query('purchases', where: 'id = ?', whereArgs: [purchaseId], limit: 1);
      if (rows.isEmpty) throw NotFoundException('Pembelian tidak ditemukan.');
      final p = rows.first;
      if (p['status'] != 'posted') throw ValidationException('Pembelian sudah dibatalkan.');
      final later = await tx.rawQuery('SELECT 1 FROM purchase_payments WHERE purchase_id = ? AND is_initial = 0 LIMIT 1', [purchaseId]);
      if (later.isNotEmpty) throw ValidationException('Pembelian yang sudah dibayar sebagian tidak dapat dibatalkan. Gunakan retur.');
      final details = await tx.query('purchase_details', where: 'purchase_id = ?', whereArgs: [purchaseId]);
      for (final d in details) {
        final returned = d['returned_qty'] as int;
        if (returned > 0) throw ValidationException('Pembelian dengan retur tidak dapat dibatalkan.');
        if (d['stock_effect'] == StockEffects.inventory) {
          await StockEngine.applyMovement(tx, itemId: d['item_id'] as int, date: now,
              documentNo: '${p['number']}-CANCEL', type: StockMoveType.purchaseCancel.code,
              referenceType: 'purchase', referenceId: purchaseId, qtyOut: d['base_qty'] as int,
              costPerBase: d['cost_per_base'] as int, userId: actor.user.id, note: 'Pembatalan ${p['number']}');
        }
      }
      final journals = await tx.query('journals',
          where: "source_type = 'purchase' AND source_id = ? AND status = 'posted'", whereArgs: [purchaseId]);
      for (final j in journals) {
        await accounting.reverseJournal(tx, journalId: j['id'] as int, date: now,
            reason: 'Pembatalan ${p['number']}: ${reason.trim()}', actor: actor);
      }
      final due = p['due'] as int;
      if (due > 0 && p['supplier_id'] != null) {
        await tx.rawUpdate('UPDATE suppliers SET payable_balance = MAX(0, payable_balance - ?), updated_at = ? WHERE id = ?',
            [due, now, p['supplier_id']]);
      }
      await tx.update('purchases', {
        'status': 'cancelled', 'due': 0, 'cancelled_at': now, 'cancelled_by': actor.user.id, 'cancel_reason': reason.trim(),
      }, where: 'id = ?', whereArgs: [purchaseId]);
      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'purchase.cancelled',
          module: 'purchases', reference: p['number'].toString(), before: {'status': 'posted'}, after: {'status': 'cancelled', 'reason': reason.trim()});
    });
  }

  Future<Map<String, dynamic>> returnPurchase({
    required int purchaseId, required List<ReturnItemInput> items, required String accountCode,
    String note = '', required SessionUser actor,
  }) async {
    if (!actor.can('purchase.return')) throw PermissionException();
    if (items.isEmpty) throw ValidationException('Pilih minimal satu item untuk diretur.');
    if (accountCode != AccountCodes.cash && accountCode != AccountCodes.bank) throw ValidationException('Akun pengembalian dana tidak valid.');
    final now = Dates.now();
    final dateStr = Dates.dateTime(now);
    return appDb.transaction((tx) async {
      final rows = await tx.query('purchases', where: 'id = ?', whereArgs: [purchaseId], limit: 1);
      if (rows.isEmpty) throw NotFoundException('Pembelian tidak ditemukan.');
      final p = rows.first;
      if (p['status'] != 'posted') throw ValidationException('Pembelian dibatalkan tidak dapat diretur.');
      final number = await NumberService.next(tx, 'return', now);
      final returnId = await tx.insert('purchase_returns', {
        'number': number, 'purchase_id': purchaseId, 'supplier_id': p['supplier_id'], 'date': dateStr,
        'total': 0, 'net_total': 0, 'tax_total': 0, 'account_code': accountCode,
        'note': note.trim(), 'created_by': actor.user.id, 'created_at': dateStr,
      });
      var totalRefund = 0, netTotal = 0, taxTotal = 0, stockCostTotal = 0;
      for (final it in items) {
        if (it.qty <= 0) continue;
        final drows = await tx.query('purchase_details', where: 'id = ? AND purchase_id = ?', whereArgs: [it.saleDetailId, purchaseId], limit: 1);
        if (drows.isEmpty) throw ValidationException('Detail pembelian tidak ditemukan.');
        final d = drows.first;
        if (d['stock_effect'] != StockEffects.inventory) {
          throw ValidationException('Retur hanya untuk barang persediaan (${d['item_name']}).');
        }
        final remaining = (d['qty'] as int) - (d['returned_qty'] as int);
        if (it.qty > remaining) throw ValidationException('Qty retur ${d['item_name']} melebihi sisa yang dapat diretur ($remaining).');
        final discShare = Money.roundDiv((d['discount'] as int) * it.qty, d['qty'] as int);
        final netAfter = it.qty * (d['price'] as int) - discShare;
        final taxShare = Money.applyRate(netAfter, p['tax_rate'] as int);
        final refund = netAfter + taxShare;
        final baseQty = it.qty * (d['conversion'] as int);
        final cost = d['cost_per_base'] as int;
        await StockEngine.applyMovement(tx, itemId: d['item_id'] as int, date: dateStr, documentNo: number,
            type: StockMoveType.purchaseReturn.code, referenceType: 'purchase_return', referenceId: returnId,
            qtyOut: baseQty, costPerBase: cost, userId: actor.user.id, note: 'Retur pembelian ${p['number']}');
        await tx.insert('purchase_return_details', {
          'return_id': returnId, 'purchase_detail_id': d['id'], 'item_id': d['item_id'], 'item_name': d['item_name'],
          'qty': it.qty, 'base_qty': baseQty, 'price': d['price'], 'total': refund, 'cost_per_base': cost,
        });
        await tx.update('purchase_details', {'returned_qty': (d['returned_qty'] as int) + it.qty}, where: 'id = ?', whereArgs: [d['id']]);
        totalRefund += refund; netTotal += netAfter; taxTotal += taxShare; stockCostTotal += baseQty * cost;
      }
      if (totalRefund == 0) throw ValidationException('Tidak ada item yang diretur.');
      final due = p['due'] as int;
      final apPart = totalRefund < due ? totalRefund : due;
      final refundCash = totalRefund - apPart;
      await tx.update('purchase_returns', {'total': totalRefund, 'net_total': netTotal, 'tax_total': taxTotal}, where: 'id = ?', whereArgs: [returnId]);
      if (apPart > 0) {
        await tx.update('purchases', {'due': due - apPart}, where: 'id = ?', whereArgs: [purchaseId]);
        if (p['supplier_id'] != null) {
          await tx.rawUpdate('UPDATE suppliers SET payable_balance = MAX(0, payable_balance - ?), updated_at = ? WHERE id = ?',
              [apPart, dateStr, p['supplier_id']]);
        }
      }
      final linesJ = <AutoJournalLine>[];
      if (apPart > 0) linesJ.add(AutoJournalLine(AccountCodes.payable, debit: apPart, description: 'Pengurangan hutang retur $number'));
      if (refundCash > 0) linesJ.add(AutoJournalLine(accountCode, debit: refundCash, description: 'Pengembalian dana supplier $number'));
      if (stockCostTotal > 0) linesJ.add(AutoJournalLine(AccountCodes.inventory, credit: stockCostTotal, description: 'Pengurangan persediaan retur $number'));
      if (taxTotal > 0) linesJ.add(AutoJournalLine(AccountCodes.taxIn, credit: taxTotal, description: 'Pengurangan PPN Masukan $number'));
      final diff = totalRefund - stockCostTotal - taxTotal;
      if (diff > 0) {
        linesJ.add(AutoJournalLine('5101', credit: diff, description: 'Selisih retur pembelian $number'));
      } else if (diff < 0) {
        linesJ.add(AutoJournalLine('5101', debit: -diff, description: 'Selisih retur pembelian $number'));
      }
      await accounting.autoPost(tx, date: dateStr, reference: number, description: 'Retur pembelian $number',
          sourceType: 'purchase_return', sourceId: returnId, actor: actor, lines: linesJ);
      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'purchase.returned',
          module: 'purchases', reference: number, after: {'purchase': p['number'], 'refund': totalRefund, 'items': items.length});
      return {'id': returnId, 'number': number, 'total': totalRefund, 'ap_reduction': apPart, 'cash_refund': refundCash};
    });
  }
}
