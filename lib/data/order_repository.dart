import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/constants.dart';
import '../core/database.dart';
import '../core/errors.dart';
import '../core/formatters.dart';
import '../core/services.dart';
import '../domain/models.dart';

class _ResolvedOrderLine {
  _ResolvedOrderLine({required this.item, required this.unitId, required this.unitName, required this.qty,
    required this.conversion, required this.price, required this.discount});
  final Map<String, dynamic> item;
  final int unitId;
  final String unitName;
  final int qty, conversion, price, discount;
  int get gross => qty * price;
  int get total => gross - discount;
}

/// Sales Order & Purchase Order dengan dukungan pemenuhan sebagian.
class OrderRepository {
  OrderRepository(this.appDb);
  final AppDatabase appDb;
  DatabaseExecutor get _db => appDb.db;

  Future<List<_ResolvedOrderLine>> _resolve(DatabaseExecutor tx, List<OrderLineRequest> lines) async {
    if (lines.isEmpty) throw ValidationException('Minimal satu item harus diisi.');
    final result = <_ResolvedOrderLine>[];
    for (final l in lines) {
      if (l.qty <= 0) throw ValidationException('Qty harus lebih dari nol.');
      if (l.price < 0) throw ValidationException('Harga tidak boleh negatif.');
      final rows = await tx.rawQuery('''
        SELECT i.*, t.stock_effect AS stock_effect, u.name AS unit_name FROM items i
        JOIN item_types t ON t.id = i.item_type_id JOIN units u ON u.id = i.unit_id WHERE i.id = ?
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
        if (conv.isEmpty) throw ValidationException('Satuan tidak valid untuk ${item['name']}.');
        conversion = conv.first['conversion_qty'] as int;
        unitName = conv.first['unit_name'] as String;
      }
      if (l.discount < 0 || l.discount > l.qty * l.price) throw ValidationException('Diskon item ${item['name']} tidak valid.');
      result.add(_ResolvedOrderLine(item: item, unitId: l.unitId, unitName: unitName, qty: l.qty,
          conversion: conversion, price: l.price, discount: l.discount));
    }
    return result;
  }

  ({int subtotal, int discount, int tax, int total}) _totals(List<_ResolvedOrderLine> lines, int taxRateBp, int billDiscount) {
    final subtotal = lines.fold<int>(0, (s, l) => s + l.gross);
    final lineDiscount = lines.fold<int>(0, (s, l) => s + l.discount);
    if (billDiscount < 0 || billDiscount > subtotal - lineDiscount) throw ValidationException('Diskon keseluruhan tidak valid.');
    final discount = lineDiscount + billDiscount;
    final tax = Money.applyRate(subtotal - discount, taxRateBp);
    return (subtotal: subtotal, discount: discount, tax: tax, total: subtotal - discount + tax);
  }

  // ================================================================== SALES ORDERS
  Future<List<Map<String, dynamic>>> listSalesOrders({String search = '', String status = ''}) async {
    final where = <String>['1=1'];
    final args = <Object?>[];
    if (status.isNotEmpty) { where.add('o.status = ?'); args.add(status); }
    if (search.trim().isNotEmpty) {
      where.add('(o.number LIKE ? OR o.customer_name LIKE ? OR o.notes LIKE ?)');
      final q = '%${search.trim()}%'; args.addAll([q, q, q]);
    }
    final rows = await _db.rawQuery('''
      SELECT o.*, COALESCE((SELECT SUM(d.qty) FROM sales_order_details d WHERE d.order_id = o.id), 0) AS total_qty,
             COALESCE((SELECT SUM(d.fulfilled_qty) FROM sales_order_details d WHERE d.order_id = o.id), 0) AS fulfilled_qty
      FROM sales_orders o WHERE ${where.join(' AND ')} ORDER BY o.date DESC, o.id DESC
    ''', args);
    return rows.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>?> salesOrderDetail(int id) async {
    final rows = await _db.query('sales_orders', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    final details = await _db.query('sales_order_details', where: 'order_id = ?', whereArgs: [id], orderBy: 'id');
    return {'order': Map<String, dynamic>.from(rows.first), 'details': details.map((e) => Map<String, dynamic>.from(e)).toList()};
  }

  Future<int> saveSalesOrder({int? id, required OrderRequest req, required SessionUser actor}) async {
    if (!actor.can('so.manage')) throw PermissionException();
    if (req.taxRateBp < 0 || req.taxRateBp > 10000) throw ValidationException('Tarif pajak tidak valid.');
    final now = Dates.now();
    final dateStr = Dates.dateTime(now);
    return appDb.transaction((tx) async {
      if (id != null) {
        final old = await tx.query('sales_orders', where: 'id = ?', whereArgs: [id], limit: 1);
        if (old.isEmpty) throw NotFoundException('Sales Order tidak ditemukan.');
        if (old.first['status'] != SalesOrderStatus.draft) throw ValidationException('Hanya Sales Order draft yang dapat diubah.');
      }
      final lines = await _resolve(tx, req.lines);
      final t = _totals(lines, req.taxRateBp, req.billDiscount);
      String customerName = 'Pelanggan Umum';
      if (req.partnerId != null) {
        final c = await tx.query('customers', where: 'id = ?', whereArgs: [req.partnerId], limit: 1);
        if (c.isEmpty) throw NotFoundException('Pelanggan tidak ditemukan.');
        customerName = c.first['name'] as String;
      }
      int orderId;
      if (id == null) {
        final number = await NumberService.next(tx, 'so', now);
        orderId = await tx.insert('sales_orders', {
          'number': number, 'date': dateStr, 'customer_id': req.partnerId, 'customer_name': customerName,
          'status': SalesOrderStatus.draft, 'subtotal': t.subtotal, 'discount': t.discount,
          'tax_rate': req.taxRateBp, 'tax': t.tax, 'total': t.total, 'delivery_date': req.deliveryDate,
          'notes': req.notes.trim(), 'created_by': actor.user.id, 'created_at': dateStr, 'updated_at': dateStr,
        });
        await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'sales_order.created', module: 'sales_orders', reference: number, after: {'total': t.total, 'customer': customerName});
      } else {
        orderId = id;
        await tx.update('sales_orders', {
          'customer_id': req.partnerId, 'customer_name': customerName, 'subtotal': t.subtotal,
          'discount': t.discount, 'tax_rate': req.taxRateBp, 'tax': t.tax, 'total': t.total,
          'delivery_date': req.deliveryDate, 'notes': req.notes.trim(), 'updated_at': dateStr,
        }, where: 'id = ?', whereArgs: [orderId]);
        await tx.delete('sales_order_details', where: 'order_id = ?', whereArgs: [orderId]);
        await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'sales_order.updated', module: 'sales_orders', reference: 'SO#$orderId', after: {'total': t.total});
      }
      for (final l in lines) {
        await tx.insert('sales_order_details', {
          'order_id': orderId, 'item_id': l.item['id'], 'item_name': l.item['name'], 'unit_id': l.unitId,
          'unit_name': l.unitName, 'qty': l.qty, 'fulfilled_qty': 0, 'conversion': l.conversion,
          'price': l.price, 'discount': l.discount, 'subtotal': l.total,
        });
      }
      return orderId;
    });
  }

  Future<void> setSalesOrderStatus(int id, String newStatus, SessionUser actor) async {
    if (!actor.can('so.manage')) throw PermissionException();
    await appDb.transaction((tx) async {
      final rows = await tx.query('sales_orders', where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) throw NotFoundException('Sales Order tidak ditemukan.');
      final old = rows.first['status'] as String;
      final allowed = <String, List<String>>{
        SalesOrderStatus.draft: [SalesOrderStatus.pending, SalesOrderStatus.cancelled],
        SalesOrderStatus.pending: [SalesOrderStatus.approved, SalesOrderStatus.cancelled],
        SalesOrderStatus.approved: [SalesOrderStatus.processing, SalesOrderStatus.cancelled],
        SalesOrderStatus.processing: [SalesOrderStatus.cancelled],
        SalesOrderStatus.partial: [SalesOrderStatus.cancelled],
        SalesOrderStatus.completed: [],
        SalesOrderStatus.cancelled: [],
      };
      if (!(allowed[old] ?? []).contains(newStatus)) {
        throw ValidationException('Status tidak dapat diubah dari ${SalesOrderStatus.labels[old]} ke ${SalesOrderStatus.labels[newStatus]}.');
      }
      if (newStatus == SalesOrderStatus.cancelled) {
        final fulfilled = await tx.rawQuery('SELECT COALESCE(SUM(fulfilled_qty), 0) AS q FROM sales_order_details WHERE order_id = ?', [id]);
        if (((fulfilled.first['q'] as num?) ?? 0) > 0) {
          throw ValidationException('Pesanan sudah terpenuhi sebagian. Batalkan penjualannya terlebih dahulu.');
        }
      }
      await tx.update('sales_orders', {'status': newStatus, 'updated_at': Dates.dateTime(Dates.now())}, where: 'id = ?', whereArgs: [id]);
      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'sales_order.status_changed',
          module: 'sales_orders', reference: rows.first['number'].toString(), before: {'status': old}, after: {'status': newStatus});
    });
  }

  Future<void> deleteSalesOrder(int id, SessionUser actor) async {
    if (!actor.can('so.manage')) throw PermissionException();
    final rows = await _db.query('sales_orders', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return;
    if (rows.first['status'] != SalesOrderStatus.draft) throw ValidationException('Hanya draft yang dapat dihapus. Batalkan pesanan untuk status lain.');
    await _db.delete('sales_orders', where: 'id = ?', whereArgs: [id]);
    await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'sales_order.deleted', module: 'sales_orders', reference: rows.first['number'].toString());
  }

  // ================================================================== PURCHASE ORDERS
  Future<List<Map<String, dynamic>>> listPurchaseOrders({String search = '', String status = ''}) async {
    final where = <String>['1=1'];
    final args = <Object?>[];
    if (status.isNotEmpty) { where.add('o.status = ?'); args.add(status); }
    if (search.trim().isNotEmpty) {
      where.add('(o.number LIKE ? OR o.supplier_name LIKE ? OR o.notes LIKE ?)');
      final q = '%${search.trim()}%'; args.addAll([q, q, q]);
    }
    final rows = await _db.rawQuery('''
      SELECT o.*, COALESCE((SELECT SUM(d.qty) FROM purchase_order_details d WHERE d.order_id = o.id), 0) AS total_qty,
             COALESCE((SELECT SUM(d.received_qty) FROM purchase_order_details d WHERE d.order_id = o.id), 0) AS received_qty
      FROM purchase_orders o WHERE ${where.join(' AND ')} ORDER BY o.date DESC, o.id DESC
    ''', args);
    return rows.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>?> purchaseOrderDetail(int id) async {
    final rows = await _db.query('purchase_orders', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    final details = await _db.query('purchase_order_details', where: 'order_id = ?', whereArgs: [id], orderBy: 'id');
    return {'order': Map<String, dynamic>.from(rows.first), 'details': details.map((e) => Map<String, dynamic>.from(e)).toList()};
  }

  Future<int> savePurchaseOrder({int? id, required OrderRequest req, required SessionUser actor}) async {
    if (!actor.can('po.manage')) throw PermissionException();
    if (req.taxRateBp < 0 || req.taxRateBp > 10000) throw ValidationException('Tarif pajak tidak valid.');
    final now = Dates.now();
    final dateStr = Dates.dateTime(now);
    return appDb.transaction((tx) async {
      if (id != null) {
        final old = await tx.query('purchase_orders', where: 'id = ?', whereArgs: [id], limit: 1);
        if (old.isEmpty) throw NotFoundException('Purchase Order tidak ditemukan.');
        if (old.first['status'] != PurchaseOrderStatus.draft) throw ValidationException('Hanya Purchase Order draft yang dapat diubah.');
      }
      final lines = await _resolve(tx, req.lines);
      final t = _totals(lines, req.taxRateBp, req.billDiscount);
      String supplierName = 'Supplier Umum';
      if (req.partnerId != null) {
        final s = await tx.query('suppliers', where: 'id = ?', whereArgs: [req.partnerId], limit: 1);
        if (s.isEmpty) throw NotFoundException('Supplier tidak ditemukan.');
        supplierName = s.first['name'] as String;
      }
      int orderId;
      if (id == null) {
        final number = await NumberService.next(tx, 'po', now);
        orderId = await tx.insert('purchase_orders', {
          'number': number, 'date': dateStr, 'supplier_id': req.partnerId, 'supplier_name': supplierName,
          'status': PurchaseOrderStatus.draft, 'subtotal': t.subtotal, 'discount': t.discount,
          'tax_rate': req.taxRateBp, 'tax': t.tax, 'total': t.total, 'expected_date': req.deliveryDate,
          'notes': req.notes.trim(), 'created_by': actor.user.id, 'created_at': dateStr, 'updated_at': dateStr,
        });
        await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'purchase_order.created', module: 'purchase_orders', reference: number, after: {'total': t.total, 'supplier': supplierName});
      } else {
        orderId = id;
        await tx.update('purchase_orders', {
          'supplier_id': req.partnerId, 'supplier_name': supplierName, 'subtotal': t.subtotal,
          'discount': t.discount, 'tax_rate': req.taxRateBp, 'tax': t.tax, 'total': t.total,
          'expected_date': req.deliveryDate, 'notes': req.notes.trim(), 'updated_at': dateStr,
        }, where: 'id = ?', whereArgs: [orderId]);
        await tx.delete('purchase_order_details', where: 'order_id = ?', whereArgs: [orderId]);
        await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'purchase_order.updated', module: 'purchase_orders', reference: 'PO#$orderId', after: {'total': t.total});
      }
      for (final l in lines) {
        await tx.insert('purchase_order_details', {
          'order_id': orderId, 'item_id': l.item['id'], 'item_name': l.item['name'], 'unit_id': l.unitId,
          'unit_name': l.unitName, 'qty': l.qty, 'received_qty': 0, 'conversion': l.conversion,
          'price': l.price, 'discount': l.discount, 'subtotal': l.total,
        });
      }
      return orderId;
    });
  }

  Future<void> setPurchaseOrderStatus(int id, String newStatus, SessionUser actor) async {
    if (!actor.can('po.manage')) throw PermissionException();
    await appDb.transaction((tx) async {
      final rows = await tx.query('purchase_orders', where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) throw NotFoundException('Purchase Order tidak ditemukan.');
      final old = rows.first['status'] as String;
      final allowed = <String, List<String>>{
        PurchaseOrderStatus.draft: [PurchaseOrderStatus.pending, PurchaseOrderStatus.cancelled],
        PurchaseOrderStatus.pending: [PurchaseOrderStatus.approved, PurchaseOrderStatus.cancelled],
        PurchaseOrderStatus.approved: [PurchaseOrderStatus.sent, PurchaseOrderStatus.cancelled],
        PurchaseOrderStatus.sent: [PurchaseOrderStatus.cancelled],
        PurchaseOrderStatus.partial: [PurchaseOrderStatus.cancelled],
        PurchaseOrderStatus.completed: [],
        PurchaseOrderStatus.cancelled: [],
      };
      if (!(allowed[old] ?? []).contains(newStatus)) {
        throw ValidationException('Status tidak dapat diubah dari ${PurchaseOrderStatus.labels[old]} ke ${PurchaseOrderStatus.labels[newStatus]}.');
      }
      if (newStatus == PurchaseOrderStatus.cancelled) {
        final recv = await tx.rawQuery('SELECT COALESCE(SUM(received_qty), 0) AS q FROM purchase_order_details WHERE order_id = ?', [id]);
        if (((recv.first['q'] as num?) ?? 0) > 0) throw ValidationException('Pesanan sudah diterima sebagian. Batalkan pembeliannya terlebih dahulu.');
      }
      await tx.update('purchase_orders', {'status': newStatus, 'updated_at': Dates.dateTime(Dates.now())}, where: 'id = ?', whereArgs: [id]);
      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'purchase_order.status_changed',
          module: 'purchase_orders', reference: rows.first['number'].toString(), before: {'status': old}, after: {'status': newStatus});
    });
  }

  Future<void> deletePurchaseOrder(int id, SessionUser actor) async {
    if (!actor.can('po.manage')) throw PermissionException();
    final rows = await _db.query('purchase_orders', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return;
    if (rows.first['status'] != PurchaseOrderStatus.draft) throw ValidationException('Hanya draft yang dapat dihapus.');
    await _db.delete('purchase_orders', where: 'id = ?', whereArgs: [id]);
    await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'purchase_order.deleted', module: 'purchase_orders', reference: rows.first['number'].toString());
  }
}
