import 'dart:convert';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/constants.dart';
import '../core/database.dart';
import '../core/errors.dart';
import '../core/formatters.dart';
import '../core/services.dart';
import '../domain/models.dart';
import 'accounting_repository.dart';
import 'inventory_repository.dart';

class ReturnItemInput {
  ReturnItemInput({required this.saleDetailId, required this.qty});
  final int saleDetailId;
  final int qty;
}

class _ResolvedSaleLine {
  _ResolvedSaleLine({
    required this.item, required this.stockEffect, required this.unitId, required this.unitName,
    required this.qty, required this.conversion, required this.price, required this.lineDiscount,
    required this.notes, required this.orderDetailId,
  });
  final Map<String, dynamic> item;
  final String stockEffect;
  final int unitId;
  final String unitName;
  final int qty;
  final int conversion;
  final int price;
  final int lineDiscount;
  final String notes;
  final int? orderDetailId;
  int extraDiscount = 0;
  int get itemId => item['id'] as int;
  int get baseQty => qty * conversion;
  int get gross => qty * price;
  int get discount => lineDiscount + extraDiscount;
  int get net => gross - discount;
}

/// Modul penjualan/POS: transaksi atomik, pembayaran, retur, pembatalan, hold, shift.
class SalesRepository {
  SalesRepository(this.appDb, this.accounting);
  final AppDatabase appDb;
  final AccountingRepository accounting;

  DatabaseExecutor get _db => appDb.db;

  Future<List<Map<String, dynamic>>> listSales({
    String? from, String? to, String search = '', int? userId, String? status,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    if (from != null && from.isNotEmpty) { where.add('date(s.date) >= ?'); args.add(from); }
    if (to != null && to.isNotEmpty) { where.add('date(s.date) <= ?'); args.add(to); }
    if (userId != null) { where.add('s.user_id = ?'); args.add(userId); }
    if (status != null && status.isNotEmpty) { where.add('s.status = ?'); args.add(status); }
    if (search.trim().isNotEmpty) {
      where.add('(s.number LIKE ? OR s.customer_name LIKE ? OR s.notes LIKE ?)');
      final q = '%${search.trim()}%';
      args.addAll([q, q, q]);
    }
    final rows = await _db.rawQuery('''
      SELECT s.*, COALESCE((SELECT SUM(sd.qty) FROM sales_details sd WHERE sd.sale_id = s.id), 0) AS total_qty,
             COALESCE((SELECT SUM(sr.total) FROM sales_returns sr WHERE sr.sale_id = s.id), 0) AS returned_total
      FROM sales s ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ORDER BY s.date DESC, s.id DESC
    ''', args);
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  Future<Map<String, dynamic>?> saleDetail(int id) async {
    final rows = await _db.rawQuery('''
      SELECT s.*, c.phone AS customer_phone, c.address AS customer_address, c.code AS customer_code
      FROM sales s LEFT JOIN customers c ON c.id = s.customer_id WHERE s.id = ?
    ''', [id]);
    if (rows.isEmpty) return null;
    final details = await _db.query('sales_details', where: 'sale_id = ?', whereArgs: [id], orderBy: 'id');
    final payments = await _db.query('sales_payments', where: 'sale_id = ?', whereArgs: [id], orderBy: 'id');
    final returns = await _db.query('sales_returns', where: 'sale_id = ?', whereArgs: [id], orderBy: 'id');
    return {
      'sale': Map<String, dynamic>.from(rows.first),
      'details': details.map((e) => Map<String, dynamic>.from(e)).toList(),
      'payments': payments.map((e) => Map<String, dynamic>.from(e)).toList(),
      'returns': returns.map((e) => Map<String, dynamic>.from(e)).toList(),
    };
  }

  Future<List<_ResolvedSaleLine>> _resolveLines(DatabaseExecutor tx, List<SaleLineRequest> lines, SaleRequest req) async {
    if (lines.isEmpty) throw ValidationException('Keranjang masih kosong.');
    final result = <_ResolvedSaleLine>[];
    for (final l in lines) {
      if (l.qty <= 0) throw ValidationException('Qty item harus lebih dari nol.');
      if (l.price < 0) throw ValidationException('Harga tidak boleh negatif.');
      final rows = await tx.rawQuery('''
        SELECT i.*, t.stock_effect AS stock_effect, u.name AS unit_name
        FROM items i JOIN item_types t ON t.id = i.item_type_id JOIN units u ON u.id = i.unit_id
        WHERE i.id = ?
      ''', [l.itemId]);
      if (rows.isEmpty) throw NotFoundException('Item tidak ditemukan.');
      final item = Map<String, dynamic>.from(rows.first);
      if ((item['is_active'] as int) != 1) throw ValidationException('Item ${item['name']} tidak aktif.');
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
      if (l.discount < 0 || l.discount > l.qty * l.price) {
        throw ValidationException('Diskon item ${item['name']} tidak valid.');
      }
      result.add(_ResolvedSaleLine(
        item: item, stockEffect: item['stock_effect'] as String, unitId: l.unitId, unitName: unitName,
        qty: l.qty, conversion: conversion, price: l.price, lineDiscount: l.discount,
        notes: l.notes, orderDetailId: l.orderDetailId,
      ));
    }
    final hasDiscount = result.any((l) => l.lineDiscount > 0) || req.billDiscount > 0;
    if (hasDiscount) {
      // Diskon diizinkan bila aktor punya sales.discount; pemeriksaan aktor dilakukan pemanggil.
    }
    final netBase = result.fold<int>(0, (s, l) => s + (l.gross - l.lineDiscount));
    if (req.billDiscount < 0) throw ValidationException('Diskon tidak boleh negatif.');
    if (req.billDiscount > netBase) throw ValidationException('Diskon keseluruhan melebihi subtotal.');
    if (netBase > 0 && req.billDiscount > 0) {
      var allocated = 0;
      for (var i = 0; i < result.length; i++) {
        final l = result[i];
        final share = i == result.length - 1
            ? req.billDiscount - allocated
            : Money.roundDiv(req.billDiscount * (l.gross - l.lineDiscount), netBase);
        final capped = share.clamp(0, l.gross - l.lineDiscount);
        l.extraDiscount = capped;
        allocated += capped;
      }
    }
    return result;
  }

  Future<Map<String, dynamic>> createSale(SaleRequest req, SessionUser actor) async {
    if (!actor.can('sales.create')) throw PermissionException();
    final now = Dates.now();
    final dateStr = Dates.dateTime(now);
    if (req.taxRateBp < 0 || req.extraFee < 0) throw ValidationException('Pajak/biaya tambahan tidak valid.');
    if (req.taxRateBp > 10000) throw ValidationException('Tarif pajak tidak valid.');
    final hasDiscount = (req.billDiscount > 0) || req.lines.any((l) => l.discount > 0);
    if (hasDiscount && !actor.can('sales.discount')) {
      throw PermissionException('Anda tidak memiliki izin memberi diskon.');
    }
    return appDb.transaction((tx) async {
      final lines = await _resolveLines(tx, req.lines, req);
      final subtotal = lines.fold<int>(0, (s, l) => s + l.gross);
      final discount = lines.fold<int>(0, (s, l) => s + l.discount);
      final netTotal = subtotal - discount;
      final tax = Money.applyRate(netTotal, req.taxRateBp);
      final extraFee = req.extraFee;
      final total = netTotal + tax + extraFee;
      if (total < 0) throw ValidationException('Total transaksi tidak valid.');

      // Pelanggan
      Map<String, dynamic>? customer;
      if (req.customerId != null) {
        final c = await tx.query('customers', where: 'id = ?', whereArgs: [req.customerId], limit: 1);
        if (c.isEmpty) throw NotFoundException('Pelanggan tidak ditemukan.');
        customer = Map<String, dynamic>.from(c.first);
      }

      // Tenders: non-kredit lebih dulu, sisanya kredit (piutang).
      if (req.tenders.isEmpty && total > 0) throw ValidationException('Metode pembayaran wajib diisi.');
      for (final t in req.tenders) {
        if (t.amount < 0) throw ValidationException('Jumlah pembayaran tidak boleh negatif.');
        if (!PaymentMethods.all.containsKey(t.method)) throw ValidationException('Metode pembayaran tidak dikenal.');
      }
      final nonCredit = req.tenders.where((t) => t.method != PaymentMethods.credit).toList();
      final creditTender = req.tenders.where((t) => t.method == PaymentMethods.credit).fold<int>(0, (s, t) => s + t.amount);
      final nonCreditTotal = nonCredit.fold<int>(0, (s, t) => s + t.amount);
      var remaining = total;
      final alloc = <({String method, int amount, String accountCode, String reference})>[];
      for (final t in nonCredit) {
        if (remaining <= 0) break;
        final applied = t.amount < remaining ? t.amount : remaining;
        if (applied <= 0) continue;
        alloc.add((method: t.method, amount: applied, accountCode: PaymentMethods.accountCode(t.method), reference: t.reference));
        remaining -= applied;
      }
      final change = nonCreditTotal > total ? nonCreditTotal - total : 0;
      var due = 0;
      if (remaining > 0) {
        if (creditTender < remaining) {
          throw ValidationException('Pembayaran kurang ${Money.format(remaining - creditTender)}.');
        }
        if (customer == null) throw ValidationException('Penjualan kredit wajib memilih pelanggan.');
        final limit = (customer['credit_limit'] as int?) ?? 0;
        final currentAr = (customer['receivable_balance'] as int?) ?? 0;
        if (limit > 0 && currentAr + remaining > limit) {
          throw ValidationException('Melebihi batas kredit pelanggan (sisa limit ${Money.format(limit - currentAr)}).');
        }
        due = remaining;
        alloc.add((method: PaymentMethods.credit, amount: due, accountCode: AccountCodes.receivable, reference: ''));
        remaining = 0;
      }
      final paid = total - due;

      // Validasi shift (opsional).
      if (req.shiftId != null) {
        final sh = await tx.query('cashier_shifts', where: 'id = ?', whereArgs: [req.shiftId], limit: 1);
        if (sh.isEmpty || sh.first['status'] != 'open') throw ValidationException('Shift kasir tidak aktif.');
        if (sh.first['user_id'] != actor.user.id) throw PermissionException('Shift milik pengguna lain.');
      }

      final number = await NumberService.next(tx, 'sale', now);
      int? saleOrderId;
      final orderIds = <int>{};
      final saleId = await tx.insert('sales', {
        'number': number, 'date': dateStr, 'user_id': actor.user.id, 'cashier_name': actor.user.fullName.isNotEmpty ? actor.user.fullName : actor.user.username,
        'customer_id': req.customerId, 'customer_name': customer?['name'] ?? 'Pelanggan Umum',
        'shift_id': req.shiftId, 'subtotal': subtotal, 'discount': discount, 'tax_rate': req.taxRateBp,
        'tax': tax, 'extra_fee': extraFee, 'total': total, 'paid': paid, 'change': change, 'due': due,
        'payment_summary': alloc.map((a) => '${PaymentMethods.label(a.method)}: ${Money.format(a.amount)}').join('; '),
        'notes': req.notes.trim(), 'status': 'posted', 'sale_order_id': req.saleOrderId, 'created_at': dateStr,
      });

      var totalCogs = 0;
      for (final l in lines) {
        final item = l.item;
        final itemName = item['name'] as String;
        var cogs = 0;
        var costPerBase = 0;
        final components = <({int itemId, int qty, int cost})>[];
        if (l.stockEffect == StockEffects.inventory) {
          final bal = await StockEngine.ensureBalance(tx, l.itemId);
          costPerBase = bal['avg_cost'] as int;
          await StockEngine.applyMovement(tx, itemId: l.itemId, date: dateStr, documentNo: number,
              type: StockMoveType.sale.code, referenceType: 'sale', referenceId: saleId,
              qtyOut: l.baseQty, costPerBase: costPerBase, userId: actor.user.id,
              note: 'Penjualan $number');
          cogs = l.baseQty * costPerBase;
        } else if (l.stockEffect == StockEffects.bundle) {
          final comps = await tx.query('item_components', where: 'item_id = ?', whereArgs: [l.itemId]);
          if (comps.isEmpty) throw ValidationException('Paket $itemName belum memiliki komponen.');
          for (final c in comps) {
            final compId = c['component_item_id'] as int;
            final need = (c['qty'] as int) * l.baseQty;
            final bal = await StockEngine.ensureBalance(tx, compId);
            final compAvg = bal['avg_cost'] as int;
            await StockEngine.applyMovement(tx, itemId: compId, date: dateStr, documentNo: number,
                type: StockMoveType.sale.code, referenceType: 'sale', referenceId: saleId,
                qtyOut: need, costPerBase: compAvg, userId: actor.user.id,
                note: 'Komponen paket $itemName ($number)');
            cogs += need * compAvg;
            components.add((itemId: compId, qty: need, cost: compAvg));
          }
        }
        final detailId = await tx.insert('sales_details', {
          'sale_id': saleId, 'item_id': l.itemId, 'item_code': item['code'], 'item_name': itemName,
          'stock_effect': l.stockEffect, 'unit_id': l.unitId, 'unit_name': l.unitName, 'qty': l.qty,
          'conversion': l.conversion, 'base_qty': l.baseQty, 'price': l.price, 'subtotal': l.gross,
          'discount': l.discount, 'total': l.net, 'cost_per_base': costPerBase, 'cogs': cogs,
          'returned_qty': 0, 'notes': l.notes, 'sale_order_detail_id': l.orderDetailId,
        });
        for (final c in components) {
          await tx.insert('sale_line_components', {
            'sale_detail_id': detailId, 'component_item_id': c.itemId, 'qty': c.qty, 'cost_per_base': c.cost,
          });
        }
        totalCogs += cogs;
        if (l.orderDetailId != null) {
          final od = await tx.rawQuery('''
            SELECT d.*, o.status AS order_status, o.id AS order_id FROM sales_order_details d
            JOIN sales_orders o ON o.id = d.order_id WHERE d.id = ?
          ''', [l.orderDetailId]);
          if (od.isEmpty) throw ValidationException('Detail Sales Order tidak ditemukan.');
          final odr = od.first;
          if (![SalesOrderStatus.approved, SalesOrderStatus.processing, SalesOrderStatus.partial].contains(odr['order_status'])) {
            throw ValidationException('Sales Order tidak dalam status yang dapat dipenuhi.');
          }
          final newFulfilled = (odr['fulfilled_qty'] as int) + l.qty;
          if (newFulfilled > (odr['qty'] as int)) {
            throw ValidationException('Qty melebihi sisa pesanan untuk $itemName.');
          }
          await tx.update('sales_order_details', {'fulfilled_qty': newFulfilled}, where: 'id = ?', whereArgs: [l.orderDetailId]);
          orderIds.add(odr['order_id'] as int);
        }
      }
      for (final orderId in orderIds) {
        final ods = await tx.query('sales_order_details', where: 'order_id = ?', whereArgs: [orderId]);
        final complete = ods.isNotEmpty && ods.every((d) => (d['fulfilled_qty'] as int) >= (d['qty'] as int));
        await tx.update('sales_orders', {
          'status': complete ? SalesOrderStatus.completed : SalesOrderStatus.partial,
          'updated_at': Dates.dateTime(Dates.now()),
        }, where: 'id = ?', whereArgs: [orderId]);
      }
      if (orderIds.length == 1) {
        saleOrderId = orderIds.first;
        await tx.update('sales', {'sale_order_id': saleOrderId}, where: 'id = ?', whereArgs: [saleId]);
      }

      var cashApplied = 0;
      for (final a in alloc) {
        await tx.insert('sales_payments', {
          'sale_id': saleId, 'method': a.method, 'account_code': a.accountCode, 'amount': a.amount,
          'reference': a.reference, 'is_initial': 1, 'paid_at': dateStr, 'created_by': actor.user.id,
        });
        if (a.method == PaymentMethods.cash) cashApplied += a.amount;
      }
      if (due > 0) {
        await tx.rawUpdate('UPDATE customers SET receivable_balance = receivable_balance + ?, updated_at = ? WHERE id = ?',
            [due, dateStr, req.customerId]);
      }
      if (req.shiftId != null) {
        await tx.insert('cashier_shift_transactions', {
          'shift_id': req.shiftId, 'sale_id': saleId, 'amount': cashApplied, 'created_at': dateStr,
        });
      }

      // Jurnal otomatis: pendapatan, pajak, biaya tambahan, HPP.
      final jLines = <AutoJournalLine>[];
      for (final a in alloc) {
        jLines.add(AutoJournalLine(a.accountCode, debit: a.amount, description: 'Pembayaran ${PaymentMethods.label(a.method)} $number'));
      }
      if (netTotal > 0) jLines.add(AutoJournalLine(AccountCodes.sales, credit: netTotal, description: 'Penjualan $number'));
      if (tax > 0) jLines.add(AutoJournalLine(AccountCodes.taxOut, credit: tax, description: 'PPN Keluaran $number'));
      if (extraFee > 0) jLines.add(AutoJournalLine(AccountCodes.otherIncome, credit: extraFee, description: 'Biaya tambahan $number'));
      if (totalCogs > 0) {
        jLines.add(AutoJournalLine(AccountCodes.cogs, debit: totalCogs, description: 'HPP $number'));
        jLines.add(AutoJournalLine(AccountCodes.inventory, credit: totalCogs, description: 'Pengurangan persediaan $number'));
      }
      if (jLines.any((l) => l.debit > 0 || l.credit > 0)) {
        await accounting.autoPost(tx, date: dateStr, reference: number, description: 'Penjualan $number',
            sourceType: 'sale', sourceId: saleId, actor: actor, lines: jLines);
      }
      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'sale.created',
          module: 'sales', reference: number,
          after: {'total': total, 'paid': paid, 'due': due, 'change': change, 'items': lines.length, 'customer': customer?['name'] ?? 'Pelanggan Umum'});
      return {
        'id': saleId, 'number': number, 'subtotal': subtotal, 'discount': discount, 'tax': tax,
        'extra_fee': extraFee, 'total': total, 'paid': paid, 'change': change, 'due': due,
      };
    });
  }

  Future<void> cancelSale(int saleId, String reason, SessionUser actor) async {
    if (!actor.can('sales.cancel')) throw PermissionException();
    await appDb.transaction((tx) async {
      final rows = await tx.query('sales', where: 'id = ?', whereArgs: [saleId], limit: 1);
      if (rows.isEmpty) throw NotFoundException('Penjualan tidak ditemukan.');
      final sale = rows.first;
      if (sale['status'] != 'posted') throw ValidationException('Penjualan sudah dibatalkan.');
      final details = await tx.query('sales_details', where: 'sale_id = ?', whereArgs: [saleId]);
      final now = Dates.dateTime(Dates.now());
      for (final d in details) {
        final effect = d['stock_effect'] as String;
        final itemName = d['item_name'] as String;
        if (effect == StockEffects.inventory) {
          await StockEngine.applyMovement(tx, itemId: d['item_id'] as int, date: now,
              documentNo: '${sale['number']}-CANCEL', type: StockMoveType.saleCancel.code,
              referenceType: 'sale', referenceId: saleId, qtyIn: d['base_qty'] as int,
              costPerBase: d['cost_per_base'] as int, userId: actor.user.id,
              note: 'Pembatalan ${sale['number']}');
        } else if (effect == StockEffects.bundle) {
          final comps = await tx.query('sale_line_components', where: 'sale_detail_id = ?', whereArgs: [d['id']]);
          for (final c in comps) {
            await StockEngine.applyMovement(tx, itemId: c['component_item_id'] as int, date: now,
                documentNo: '${sale['number']}-CANCEL', type: StockMoveType.saleCancel.code,
                referenceType: 'sale', referenceId: saleId, qtyIn: c['qty'] as int,
                costPerBase: c['cost_per_base'] as int, userId: actor.user.id,
                note: 'Pembatalan komponen paket $itemName');
          }
        }
      }
      final journals = await tx.query('journals',
          where: "source_type = 'sale' AND source_id = ? AND status = 'posted'", whereArgs: [saleId]);
      for (final j in journals) {
        await accounting.reverseJournal(tx, journalId: j['id'] as int, date: now,
            reason: 'Pembatalan ${sale['number']}: ${reason.trim()}', actor: actor);
      }
      final due = sale['due'] as int;
      if (due > 0 && sale['customer_id'] != null) {
        await tx.rawUpdate('UPDATE customers SET receivable_balance = MAX(0, receivable_balance - ?), updated_at = ? WHERE id = ?',
            [due, now, sale['customer_id']]);
      }
      await tx.update('sales', {
        'status': 'cancelled', 'due': 0, 'cancelled_at': now, 'cancelled_by': actor.user.id,
        'cancel_reason': reason.trim(),
      }, where: 'id = ?', whereArgs: [saleId]);
      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'sale.cancelled',
          module: 'sales', reference: sale['number'].toString(), before: {'status': 'posted', 'due': due},
          after: {'status': 'cancelled', 'reason': reason.trim()});
    });
  }

  Future<Map<String, dynamic>> returnSale({
    required int saleId,
    required List<ReturnItemInput> items,
    required String accountCode,
    String note = '',
    required SessionUser actor,
  }) async {
    if (!actor.can('sales.return')) throw PermissionException();
    if (items.isEmpty) throw ValidationException('Pilih minimal satu item untuk diretur.');
    if (accountCode != AccountCodes.cash && accountCode != AccountCodes.bank) {
      throw ValidationException('Akun pengembalian dana tidak valid.');
    }
    final now = Dates.now();
    final dateStr = Dates.dateTime(now);
    return appDb.transaction((tx) async {
      final srows = await tx.query('sales', where: 'id = ?', whereArgs: [saleId], limit: 1);
      if (srows.isEmpty) throw NotFoundException('Penjualan tidak ditemukan.');
      final sale = srows.first;
      if (sale['status'] != 'posted') throw ValidationException('Penjualan dibatalkan tidak dapat diretur.');
      final number = await NumberService.next(tx, 'return', now);
      final returnId = await tx.insert('sales_returns', {
        'number': number, 'sale_id': saleId, 'customer_id': sale['customer_id'], 'date': dateStr,
        'total': 0, 'account_code': accountCode, 'note': note.trim(), 'created_by': actor.user.id, 'created_at': dateStr,
      });
      var totalRefund = 0, totalNet = 0, totalTax = 0, totalCogsRev = 0;
      for (final it in items) {
        if (it.qty <= 0) continue;
        final drows = await tx.query('sales_details', where: 'id = ? AND sale_id = ?', whereArgs: [it.saleDetailId, saleId], limit: 1);
        if (drows.isEmpty) throw ValidationException('Detail penjualan tidak ditemukan.');
        final d = drows.first;
        final remaining = (d['qty'] as int) - (d['returned_qty'] as int);
        if (it.qty > remaining) throw ValidationException('Qty retur ${d['item_name']} melebihi sisa yang dapat diretur ($remaining).');
        final discShare = Money.roundDiv((d['discount'] as int) * it.qty, d['qty'] as int);
        final netAfter = it.qty * (d['price'] as int) - discShare;
        final taxShare = Money.applyRate(netAfter, sale['tax_rate'] as int);
        final refund = netAfter + taxShare;
        final conversion = d['conversion'] as int;
        final baseQty = it.qty * conversion;
        final effect = d['stock_effect'] as String;
        var cogsRev = 0;
        if (effect == StockEffects.inventory) {
          final cost = d['cost_per_base'] as int;
          await StockEngine.applyMovement(tx, itemId: d['item_id'] as int, date: dateStr, documentNo: number,
              type: StockMoveType.saleReturn.code, referenceType: 'sale_return', referenceId: returnId,
              qtyIn: baseQty, costPerBase: cost, userId: actor.user.id, note: 'Retur ${sale['number']}');
          cogsRev = baseQty * cost;
        } else if (effect == StockEffects.bundle) {
          final comps = await tx.query('sale_line_components', where: 'sale_detail_id = ?', whereArgs: [d['id']]);
          for (final c in comps) {
            final compQty = Money.roundDiv((c['qty'] as int) * it.qty, d['qty'] as int);
            if (compQty <= 0) continue;
            final cCost = c['cost_per_base'] as int;
            await StockEngine.applyMovement(tx, itemId: c['component_item_id'] as int, date: dateStr, documentNo: number,
                type: StockMoveType.saleReturn.code, referenceType: 'sale_return', referenceId: returnId,
                qtyIn: compQty, costPerBase: cCost, userId: actor.user.id, note: 'Retur komponen paket ${d['item_name']}');
            cogsRev += compQty * cCost;
          }
        }
        await tx.insert('sales_return_details', {
          'return_id': returnId, 'sale_detail_id': d['id'], 'item_id': d['item_id'], 'item_name': d['item_name'],
          'qty': it.qty, 'base_qty': baseQty, 'price': d['price'], 'total': refund,
          'cost_per_base': d['cost_per_base'], 'cogs': cogsRev,
        });
        await tx.update('sales_details', {'returned_qty': (d['returned_qty'] as int) + it.qty},
            where: 'id = ?', whereArgs: [d['id']]);
        totalRefund += refund; totalNet += netAfter; totalTax += taxShare;
        totalCogsRev += cogsRev;
      }
      if (totalRefund == 0 && totalCogsRev == 0) throw ValidationException('Tidak ada item yang diretur.');
      await tx.update('sales_returns', {'total': totalRefund}, where: 'id = ?', whereArgs: [returnId]);
      final lines = <AutoJournalLine>[];
      if (totalNet > 0) lines.add(AutoJournalLine(AccountCodes.salesReturn, debit: totalNet, description: 'Retur penjualan $number'));
      if (totalTax > 0) lines.add(AutoJournalLine(AccountCodes.taxOut, debit: totalTax, description: 'Pengurangan PPN Keluaran $number'));
      if (totalRefund > 0) lines.add(AutoJournalLine(accountCode, credit: totalRefund, description: 'Pengembalian dana retur $number'));
      if (totalCogsRev > 0) {
        lines.add(AutoJournalLine(AccountCodes.inventory, debit: totalCogsRev, description: 'Persediaan retur $number'));
        lines.add(AutoJournalLine(AccountCodes.cogs, credit: totalCogsRev, description: 'Pembalikan HPP retur $number'));
      }
      if (lines.isNotEmpty) {
        await accounting.autoPost(tx, date: dateStr, reference: number, description: 'Retur penjualan $number',
            sourceType: 'sale_return', sourceId: returnId, actor: actor, lines: lines);
      }
      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'sale.returned',
          module: 'sales', reference: number, after: {'sale': sale['number'], 'refund': totalRefund, 'items': items.length});
      return {'id': returnId, 'number': number, 'total': totalRefund};
    });
  }

  // ------------------------------------------------------------------ HOLD
  Future<List<Map<String, dynamic>>> listHeld(int userId, {bool all = false}) async {
    final rows = await _db.query('held_sales', where: all ? null : 'user_id = ?', whereArgs: all ? null : [userId], orderBy: 'created_at DESC');
    return rows.map((r) {
      final m = Map<String, dynamic>.from(r);
      try {
        m['data'] = jsonDecode(r['payload'] as String);
      } catch (_) {
        m['data'] = null;
      }
      return m;
    }).toList();
  }

  Future<int> saveHeld({required String label, required Map<String, dynamic> data, required SessionUser actor}) async {
    if (!actor.can('pos.use') && !actor.can('sales.create')) throw PermissionException();
    return _db.insert('held_sales', {
      'label': label.trim().isEmpty ? 'Transaksi hold' : label.trim(),
      'payload': jsonEncode(data), 'user_id': actor.user.id, 'created_at': Dates.dateTime(Dates.now()),
    });
  }

  Future<void> deleteHeld(int id) async {
    await _db.delete('held_sales', where: 'id = ?', whereArgs: [id]);
  }

  // ------------------------------------------------------------------ SHIFT
  Future<Map<String, dynamic>?> currentShift(int userId) async {
    final rows = await _db.query('cashier_shifts', where: "user_id = ? AND status = 'open'", whereArgs: [userId], orderBy: 'id DESC', limit: 1);
    return rows.isEmpty ? null : Map<String, dynamic>.from(rows.first);
  }

  Future<int> openShift({required int openingCash, required SessionUser actor}) async {
    if (!actor.can('sales.shift')) throw PermissionException();
    if (openingCash < 0) throw ValidationException('Modal awal tidak boleh negatif.');
    return appDb.transaction((tx) async {
      final open = await tx.query('cashier_shifts', where: "user_id = ? AND status = 'open'", whereArgs: [actor.user.id], limit: 1);
      if (open.isNotEmpty) throw ValidationException('Masih ada shift terbuka. Tutup shift terlebih dahulu.');
      final id = await tx.insert('cashier_shifts', {
        'user_id': actor.user.id, 'username': actor.user.username, 'opened_at': Dates.dateTime(Dates.now()),
        'opening_cash': openingCash, 'status': 'open',
      });
      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'shift.opened',
          module: 'cashier', reference: 'SHIFT-$id', after: {'opening_cash': openingCash});
      return id;
    });
  }

  Future<Map<String, dynamic>> closeShift({required int shiftId, required int countedCash, String notes = '', required SessionUser actor}) async {
    if (!actor.can('sales.shift')) throw PermissionException();
    if (countedCash < 0) throw ValidationException('Kas akhir tidak boleh negatif.');
    return appDb.transaction((tx) async {
      final rows = await tx.query('cashier_shifts', where: 'id = ?', whereArgs: [shiftId], limit: 1);
      if (rows.isEmpty) throw NotFoundException('Shift tidak ditemukan.');
      final sh = rows.first;
      if (sh['status'] != 'open') throw ValidationException('Shift sudah ditutup.');
      if (sh['user_id'] != actor.user.id && !actor.can('sales.view_all')) throw PermissionException('Shift milik pengguna lain.');
      final totalRow = await tx.rawQuery('SELECT COALESCE(SUM(amount), 0) AS s FROM cashier_shift_transactions WHERE shift_id = ?', [shiftId]);
      final cashSales = (totalRow.first['s'] as num?)?.toInt() ?? 0;
      final expected = (sh['opening_cash'] as int) + cashSales;
      final diff = countedCash - expected;
      final now = Dates.dateTime(Dates.now());
      await tx.update('cashier_shifts', {
        'closed_at': now, 'closing_cash': countedCash, 'expected_cash': expected, 'difference': diff,
        'notes': notes.trim(), 'status': 'closed',
      }, where: 'id = ?', whereArgs: [shiftId]);
      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'shift.closed',
          module: 'cashier', reference: 'SHIFT-$shiftId', after: {'expected': expected, 'counted': countedCash, 'difference': diff});
      return {'shift_id': shiftId, 'opening_cash': sh['opening_cash'], 'cash_sales': cashSales, 'expected_cash': expected, 'counted_cash': countedCash, 'difference': diff};
    });
  }

  Future<List<Map<String, dynamic>>> shifts({int? userId, int limit = 50}) async {
    return _db.query('cashier_shifts', where: userId != null ? 'user_id = ?' : null, whereArgs: userId != null ? [userId] : null,
        orderBy: 'id DESC', limit: limit);
  }

  Future<Map<String, dynamic>> shiftSummary(int shiftId) async {
    final rows = await _db.query('cashier_shifts', where: 'id = ?', whereArgs: [shiftId], limit: 1);
    final shift = rows.isEmpty ? <String, dynamic>{} : Map<String, dynamic>.from(rows.first);
    final agg = await _db.rawQuery('''
      SELECT COUNT(*) AS trx_count, COALESCE(SUM(s.total), 0) AS total_sales, COALESCE(SUM(s.paid), 0) AS total_paid
      FROM sales s JOIN cashier_shift_transactions t ON t.sale_id = s.id
      WHERE t.shift_id = ? AND s.status = 'posted'
    ''', [shiftId]);
    final byMethod = await _db.rawQuery('''
      SELECT p.method, COALESCE(SUM(p.amount), 0) AS amount FROM sales_payments p
      JOIN cashier_shift_transactions t ON t.sale_id = p.sale_id
      JOIN sales s ON s.id = p.sale_id
      WHERE t.shift_id = ? AND s.status = 'posted' GROUP BY p.method
    ''', [shiftId]);
    return {'shift': shift, ...Map<String, dynamic>.from(agg.first), 'by_method': byMethod.map((e) => Map<String, dynamic>.from(e)).toList()};
  }
}
