import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/constants.dart';
import '../core/database.dart';
import '../core/errors.dart';
import '../core/formatters.dart';
import '../core/services.dart';
import '../domain/models.dart';
import 'accounting_repository.dart';

class UnitConversionInput {
  UnitConversionInput({required this.unitId, required this.factor, this.sellPrice = 0});
  final int unitId;
  final int factor;
  final int sellPrice;
}

class ItemComponentInput {
  ItemComponentInput({required this.componentItemId, required this.qty});
  final int componentItemId;
  final int qty;
}

class ItemInput {
  ItemInput({
    this.id, required this.code, this.sku = '', this.barcode = '', required this.name,
    required this.itemTypeId, this.brandId, required this.unitId, this.model = '', this.description = '',
    this.imagePath, this.buyPrice = 0, this.sellPrice = 0, this.wholesalePrice = 0, this.specialPrice = 0,
    this.minStock = 0, this.maxStock = 0, this.location = '', this.isActive = true,
    this.conversions = const [], this.components = const [],
  });
  final int? id;
  final String code, sku, barcode, name, model, description, location;
  final int itemTypeId;
  final int? brandId;
  final int unitId;
  final String? imagePath;
  final int buyPrice, sellPrice, wholesalePrice, specialPrice, minStock, maxStock;
  final bool isActive;
  final List<UnitConversionInput> conversions;
  final List<ItemComponentInput> components;
}

class ItemTypeInput {
  ItemTypeInput({this.id, required this.code, required this.name, this.description = '', this.stockEffect = StockEffects.inventory, this.isActive = true});
  final int? id;
  final String code, name, description, stockEffect;
  final bool isActive;
}

class BrandInput {
  BrandInput({this.id, required this.code, required this.name, this.logoPath, this.description = '', this.isActive = true});
  final int? id;
  final String code, name, description;
  final String? logoPath;
  final bool isActive;
}

class UnitInput {
  UnitInput({this.id, required this.code, required this.name, this.symbol = '', this.description = '', this.isActive = true});
  final int? id;
  final String code, name, symbol, description;
  final bool isActive;
}

class CustomerInput {
  CustomerInput({
    this.id, required this.code, required this.name, this.phone = '', this.whatsapp = '', this.email = '',
    this.address = '', this.city = '', this.province = '', this.postalCode = '', this.npwp = '',
    this.creditLimit = 0, this.notes = '', this.isActive = true,
  });
  final int? id;
  final String code, name, phone, whatsapp, email, address, city, province, postalCode, npwp, notes;
  final int creditLimit;
  final bool isActive;
}

class SupplierInput {
  SupplierInput({
    this.id, required this.code, required this.name, this.contactPerson = '', this.phone = '', this.whatsapp = '',
    this.email = '', this.address = '', this.city = '', this.province = '', this.npwp = '', this.notes = '', this.isActive = true,
  });
  final int? id;
  final String code, name, contactPerson, phone, whatsapp, email, address, city, province, npwp, notes;
  final bool isActive;
}

/// Master data: item, jenis, merk, satuan, pelanggan, supplier, pembayaran piutang.
class MasterRepository {
  MasterRepository(this.appDb, this.accounting);
  final AppDatabase appDb;
  final AccountingRepository accounting;
  DatabaseExecutor get _db => appDb.db;

  // ------------------------------------------------------------------ CODES
  Future<String> nextCode(String table, String prefix, {int pad = 4}) async {
    final rows = await _db.rawQuery('SELECT code FROM $table');
    var max = 0;
    for (final r in rows) {
      final m = RegExp(r'(\d+)$').firstMatch(r['code'].toString());
      if (m != null) {
        final n = int.tryParse(m.group(1)!) ?? 0;
        if (n > max) max = n;
      }
    }
    return '$prefix-${(max + 1).toString().padLeft(pad, '0')}';
  }

  Future<String> nextItemCode() => nextCode('items', 'ITM');
  Future<String> nextCustomerCode() => nextCode('customers', 'CUST');
  Future<String> nextSupplierCode() => nextCode('suppliers', 'SUP');

  // ------------------------------------------------------------------ ITEMS
  Future<List<Map<String, dynamic>>> listItems({
    String search = '', int? typeId, int? brandId, bool activeOnly = false, bool lowOnly = false,
  }) async {
    final where = <String>['1=1'];
    final args = <Object?>[];
    if (search.trim().isNotEmpty) {
      where.add('(i.name LIKE ? OR i.code LIKE ? OR i.sku LIKE ? OR i.barcode LIKE ? OR i.model LIKE ?)');
      final q = '%${search.trim()}%';
      args.addAll([q, q, q, q, q]);
    }
    if (typeId != null) { where.add('i.item_type_id = ?'); args.add(typeId); }
    if (brandId != null) { where.add('i.brand_id = ?'); args.add(brandId); }
    if (activeOnly) where.add('i.is_active = 1');
    final rows = await _db.rawQuery('''
      SELECT i.*, t.name AS type_name, t.code AS type_code, t.stock_effect AS stock_effect,
             b.name AS brand_name, u.name AS unit_name, u.code AS unit_code,
             COALESCE(sb.qty, 0) AS stock_qty, COALESCE(sb.avg_cost, 0) AS avg_cost
      FROM items i
      JOIN item_types t ON t.id = i.item_type_id
      JOIN units u ON u.id = i.unit_id
      LEFT JOIN brands b ON b.id = i.brand_id
      LEFT JOIN stock_balances sb ON sb.item_id = i.id
      WHERE ${where.join(' AND ')}
      ORDER BY i.name COLLATE NOCASE
    ''', args);
    final list = rows.map((r) => Map<String, dynamic>.from(r)).toList();
    if (lowOnly) {
      return list.where((m) => m['stock_effect'] == StockEffects.inventory &&
          (((m['stock_qty'] as int) <= (m['min_stock'] as int) && (m['min_stock'] as int) > 0) || (m['stock_qty'] as int) <= 0)).toList();
    }
    return list;
  }

  Future<Map<String, dynamic>?> itemDetail(int id) async {
    final rows = await _db.rawQuery('''
      SELECT i.*, t.name AS type_name, t.stock_effect AS stock_effect, b.name AS brand_name,
             u.name AS unit_name, COALESCE(sb.qty, 0) AS stock_qty, COALESCE(sb.avg_cost, 0) AS avg_cost
      FROM items i JOIN item_types t ON t.id = i.item_type_id JOIN units u ON u.id = i.unit_id
      LEFT JOIN brands b ON b.id = i.brand_id LEFT JOIN stock_balances sb ON sb.item_id = i.id
      WHERE i.id = ?
    ''', [id]);
    if (rows.isEmpty) return null;
    final conversions = await _db.rawQuery('''
      SELECT uc.*, u.name AS unit_name, u.code AS unit_code FROM unit_conversions uc
      JOIN units u ON u.id = uc.unit_id WHERE uc.item_id = ? ORDER BY uc.id
    ''', [id]);
    final components = await _db.rawQuery('''
      SELECT ic.*, i.name AS component_name, i.code AS component_code, COALESCE(sb.qty, 0) AS stock_qty
      FROM item_components ic JOIN items i ON i.id = ic.component_item_id
      LEFT JOIN stock_balances sb ON sb.item_id = ic.component_item_id WHERE ic.item_id = ?
    ''', [id]);
    final images = await _db.query('item_images', where: 'item_id = ?', whereArgs: [id], orderBy: 'is_primary DESC, id');
    return {
      'item': Map<String, dynamic>.from(rows.first),
      'conversions': conversions.map((e) => Map<String, dynamic>.from(e)).toList(),
      'components': components.map((e) => Map<String, dynamic>.from(e)).toList(),
      'images': images.map((e) => Map<String, dynamic>.from(e)).toList(),
    };
  }

  Future<List<Map<String, dynamic>>> posItems({String search = '', int? typeId}) async {
    final where = <String>['i.is_active = 1'];
    final args = <Object?>[];
    if (search.trim().isNotEmpty) {
      where.add('(i.name LIKE ? OR i.code LIKE ? OR i.sku LIKE ? OR i.barcode = ?)');
      final q = '%${search.trim()}%';
      args.addAll([q, q, q, search.trim()]);
    }
    if (typeId != null) { where.add('i.item_type_id = ?'); args.add(typeId); }
    final rows = await _db.rawQuery('''
      SELECT i.*, t.name AS type_name, t.stock_effect AS stock_effect, b.name AS brand_name,
             u.name AS unit_name, COALESCE(sb.qty, 0) AS stock_qty
      FROM items i JOIN item_types t ON t.id = i.item_type_id JOIN units u ON u.id = i.unit_id
      LEFT JOIN brands b ON b.id = i.brand_id LEFT JOIN stock_balances sb ON sb.item_id = i.id
      WHERE ${where.join(' AND ')} ORDER BY i.name COLLATE NOCASE LIMIT 300
    ''', args);
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  Future<List<Map<String, dynamic>>> itemUnits(int itemId) async {
    final item = await _db.query('items', where: 'id = ?', whereArgs: [itemId], limit: 1);
    if (item.isEmpty) return [];
    final baseUnitId = item.first['unit_id'] as int;
    final basePrice = item.first['sell_price'] as int;
    final baseBuy = item.first['buy_price'] as int;
    final rows = await _db.rawQuery('''
      SELECT u.id AS unit_id, u.name AS unit_name, u.code AS unit_code, 1 AS conversion_qty, 0 AS sell_price
      FROM units u WHERE u.id = ?
      UNION ALL
      SELECT uc.unit_id, u.name, u.code, uc.conversion_qty, uc.sell_price
      FROM unit_conversions uc JOIN units u ON u.id = uc.unit_id WHERE uc.item_id = ?
      ORDER BY conversion_qty
    ''', [baseUnitId, itemId]);
    return rows.map((r) {
      final m = Map<String, dynamic>.from(r);
      final conv = m['conversion_qty'] as int;
      m['final_sell_price'] = (m['sell_price'] as int) > 0 ? m['sell_price'] : basePrice * conv;
      m['final_buy_price'] = baseBuy * conv;
      return m;
    }).toList();
  }

  Future<int> saveItem(ItemInput input, SessionUser actor) async {
    if (!actor.can('item.manage')) throw PermissionException();
    final code = input.code.trim();
    final name = input.name.trim();
    if (code.isEmpty || name.isEmpty) throw ValidationException('Kode dan nama item wajib diisi.');
    if (input.sellPrice < 0 || input.buyPrice < 0 || input.wholesalePrice < 0 || input.specialPrice < 0) {
      throw ValidationException('Harga tidak boleh negatif.');
    }
    if (input.minStock < 0 || input.maxStock < 0) throw ValidationException('Stok minimum/maksimum tidak boleh negatif.');
    final type = await _db.query('item_types', where: 'id = ?', whereArgs: [input.itemTypeId], limit: 1);
    if (type.isEmpty) throw ValidationException('Jenis item tidak valid.');
    final unit = await _db.query('units', where: 'id = ?', whereArgs: [input.unitId], limit: 1);
    if (unit.isEmpty) throw ValidationException('Satuan utama tidak valid.');
    final now = Dates.dateTime(Dates.now());
    final barcode = input.barcode.trim().isEmpty ? null : input.barcode.trim();
    try {
      return await appDb.transaction((tx) async {
        if (barcode != null) {
          final dup = await tx.query('items', columns: ['id'], where: 'barcode = ? AND id != ?', whereArgs: [barcode, input.id ?? -1], limit: 1);
          if (dup.isNotEmpty) throw ValidationException('Barcode "$barcode" sudah dipakai item lain.');
        }
        int itemId;
        if (input.id == null) {
          itemId = await tx.insert('items', {
            'code': code, 'sku': input.sku.trim(), 'barcode': barcode, 'name': name,
            'item_type_id': input.itemTypeId, 'brand_id': input.brandId, 'unit_id': input.unitId,
            'model': input.model.trim(), 'description': input.description.trim(), 'image_path': input.imagePath,
            'buy_price': input.buyPrice, 'sell_price': input.sellPrice, 'wholesale_price': input.wholesalePrice,
            'special_price': input.specialPrice, 'min_stock': input.minStock, 'max_stock': input.maxStock,
            'location': input.location.trim(), 'is_active': input.isActive ? 1 : 0,
            'created_at': now, 'updated_at': now,
          });
          await tx.insert('stock_balances', {'item_id': itemId, 'qty': 0, 'avg_cost': 0, 'updated_at': now});
        } else {
          itemId = input.id!;
          final oldRows = await tx.query('items', where: 'id = ?', whereArgs: [itemId], limit: 1);
          if (oldRows.isEmpty) throw NotFoundException('Item tidak ditemukan.');
          final old = oldRows.first;
          await tx.update('items', {
            'code': code, 'sku': input.sku.trim(), 'barcode': barcode, 'name': name,
            'item_type_id': input.itemTypeId, 'brand_id': input.brandId, 'unit_id': input.unitId,
            'model': input.model.trim(), 'description': input.description.trim(),
            if (input.imagePath != null) 'image_path': input.imagePath,
            'buy_price': input.buyPrice, 'sell_price': input.sellPrice, 'wholesale_price': input.wholesalePrice,
            'special_price': input.specialPrice, 'min_stock': input.minStock, 'max_stock': input.maxStock,
            'location': input.location.trim(), 'is_active': input.isActive ? 1 : 0, 'updated_at': now,
          }, where: 'id = ?', whereArgs: [itemId]);
          for (final field in ['buy_price', 'sell_price', 'wholesale_price', 'special_price']) {
            final oldVal = (old[field] as num?)?.toInt() ?? 0;
            final newVal = switch (field) {
              'buy_price' => input.buyPrice,
              'sell_price' => input.sellPrice,
              'wholesale_price' => input.wholesalePrice,
              _ => input.specialPrice,
            };
            if (oldVal != newVal) {
              await tx.insert('item_price_history', {
                'item_id': itemId, 'field': field, 'old_value': oldVal, 'new_value': newVal,
                'user_id': actor.user.id, 'username': actor.user.username, 'changed_at': now,
              });
            }
          }
          await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'item.updated',
              module: 'items', reference: code, before: {'name': old['name'], 'sell_price': old['sell_price'], 'buy_price': old['buy_price']},
              after: {'name': name, 'sell_price': input.sellPrice, 'buy_price': input.buyPrice});
        }
        // Konversi satuan
        await tx.delete('unit_conversions', where: 'item_id = ?', whereArgs: [itemId]);
        final seenUnits = <int>{input.unitId};
        for (final c in input.conversions) {
          if (!seenUnits.add(c.unitId)) throw ValidationException('Satuan konversi ganda.');
          if (c.factor <= 0) throw ValidationException('Faktor konversi harus lebih dari nol.');
          final exists = await tx.query('units', columns: ['id'], where: 'id = ?', whereArgs: [c.unitId], limit: 1);
          if (exists.isEmpty) throw ValidationException('Satuan konversi tidak valid.');
          await tx.insert('unit_conversions', {
            'item_id': itemId, 'unit_id': c.unitId, 'conversion_qty': c.factor, 'sell_price': c.sellPrice,
          });
        }
        // Komponen paket
        await tx.delete('item_components', where: 'item_id = ?', whereArgs: [itemId]);
        if ((type.first['stock_effect'] as String) == StockEffects.bundle) {
          final seenComp = <int>{};
          for (final c in input.components) {
            if (c.componentItemId == itemId) throw ValidationException('Paket tidak boleh berisi dirinya sendiri.');
            if (!seenComp.add(c.componentItemId)) throw ValidationException('Komponen paket ganda.');
            if (c.qty <= 0) throw ValidationException('Qty komponen harus lebih dari nol.');
            final comp = await tx.rawQuery('''
              SELECT i.id, t.stock_effect FROM items i JOIN item_types t ON t.id = i.item_type_id WHERE i.id = ?
            ''', [c.componentItemId]);
            if (comp.isEmpty) throw ValidationException('Komponen paket tidak ditemukan.');
            if (comp.first['stock_effect'] != StockEffects.inventory) {
              throw ValidationException('Komponen paket harus barang persediaan.');
            }
            await tx.insert('item_components', {'item_id': itemId, 'component_item_id': c.componentItemId, 'qty': c.qty});
          }
        }
        if (input.id == null) {
          await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'item.created',
              module: 'items', reference: code, after: {'name': name, 'sell_price': input.sellPrice, 'buy_price': input.buyPrice});
        }
        return itemId;
      });
    } on DatabaseException catch (e) {
      if (e.toString().contains('UNIQUE')) throw ValidationException('Kode item "$code" sudah dipakai.');
      rethrow;
    }
  }

  Future<void> deleteItem(int id, SessionUser actor) async {
    if (!actor.can('item.manage')) throw PermissionException();
    final rows = await _db.query('items', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return;
    final used = await _db.rawQuery('SELECT 1 FROM sales_details WHERE item_id = ? LIMIT 1', [id]);
    final usedP = await _db.rawQuery('SELECT 1 FROM purchase_details WHERE item_id = ? LIMIT 1', [id]);
    final usedM = await _db.rawQuery('SELECT 1 FROM stock_movements WHERE item_id = ? LIMIT 1', [id]);
    final usedBundle = await _db.rawQuery('SELECT 1 FROM item_components WHERE component_item_id = ? LIMIT 1', [id]);
    if (used.isNotEmpty || usedP.isNotEmpty || usedM.isNotEmpty) {
      throw ValidationException('Item sudah memiliki transaksi/stok. Nonaktifkan item ini sebagai gantinya.');
    }
    if (usedBundle.isNotEmpty) throw ValidationException('Item dipakai sebagai komponen paket lain.');
    await _db.delete('items', where: 'id = ?', whereArgs: [id]);
    await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'item.deleted',
        module: 'items', reference: rows.first['code'].toString(), before: {'name': rows.first['name']});
  }

  Future<void> saveItemImage(int itemId, String relativePath, {bool primary = true, required SessionUser actor}) async {
    if (!actor.can('item.manage')) throw PermissionException();
    await _db.insert('item_images', {
      'item_id': itemId, 'path': relativePath, 'is_primary': primary ? 1 : 0, 'created_at': Dates.dateTime(Dates.now()),
    });
    if (primary) {
      await _db.update('items', {'image_path': relativePath, 'updated_at': Dates.dateTime(Dates.now())}, where: 'id = ?', whereArgs: [itemId]);
    }
  }

  // ------------------------------------------------------------------ SIMPLE MASTERS
  Future<List<Map<String, dynamic>>> listItemTypes({bool activeOnly = false}) async {
    return _db.query('item_types', where: activeOnly ? 'is_active = 1' : null, orderBy: 'id');
  }

  Future<int> saveItemType(ItemTypeInput input, SessionUser actor) async {
    if (!actor.can('master.manage')) throw PermissionException();
    final code = input.code.trim().toUpperCase();
    final name = input.name.trim();
    if (code.isEmpty || name.isEmpty) throw ValidationException('Kode dan nama jenis wajib diisi.');
    if (!StockEffects.labels.containsKey(input.stockEffect)) throw ValidationException('Efek stok tidak valid.');
    try {
      final now = Dates.dateTime(Dates.now());
      if (input.id == null) {
        final id = await _db.insert('item_types', {'code': code, 'name': name, 'description': input.description.trim(),
          'stock_effect': input.stockEffect, 'is_active': input.isActive ? 1 : 0, 'created_at': now});
        await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'item_type.created', module: 'master', reference: code, after: {'name': name});
        return id;
      }
      final old = await _db.query('item_types', where: 'id = ?', whereArgs: [input.id]);
      await _db.update('item_types', {'code': code, 'name': name, 'description': input.description.trim(),
        'stock_effect': input.stockEffect, 'is_active': input.isActive ? 1 : 0}, where: 'id = ?', whereArgs: [input.id]);
      await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'item_type.updated', module: 'master', reference: code, before: old.isEmpty ? null : old.first);
      return input.id!;
    } on DatabaseException catch (e) {
      if (e.toString().contains('UNIQUE')) throw ValidationException('Kode jenis "$code" sudah ada.');
      rethrow;
    }
  }

  Future<void> deleteItemType(int id, SessionUser actor) async {
    if (!actor.can('master.manage')) throw PermissionException();
    final used = await _db.query('items', where: 'item_type_id = ?', whereArgs: [id], limit: 1);
    if (used.isNotEmpty) throw ValidationException('Jenis item masih dipakai item.');
    final rows = await _db.query('item_types', where: 'id = ?', whereArgs: [id]);
    await _db.delete('item_types', where: 'id = ?', whereArgs: [id]);
    await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'item_type.deleted', module: 'master', reference: rows.isEmpty ? '$id' : rows.first['code'].toString());
  }

  Future<List<Map<String, dynamic>>> listBrands({bool activeOnly = false}) async {
    return _db.query('brands', where: activeOnly ? 'is_active = 1' : null, orderBy: 'name COLLATE NOCASE');
  }

  Future<int> saveBrand(BrandInput input, SessionUser actor) async {
    if (!actor.can('master.manage')) throw PermissionException();
    final code = input.code.trim().toUpperCase();
    final name = input.name.trim();
    if (code.isEmpty || name.isEmpty) throw ValidationException('Kode dan nama merk wajib diisi.');
    try {
      if (input.id == null) {
        final id = await _db.insert('brands', {'code': code, 'name': name, 'logo_path': input.logoPath,
          'description': input.description.trim(), 'is_active': input.isActive ? 1 : 0, 'created_at': Dates.dateTime(Dates.now())});
        await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'brand.created', module: 'master', reference: code, after: {'name': name});
        return id;
      }
      final old = await _db.query('brands', where: 'id = ?', whereArgs: [input.id]);
      final values = <String, Object?>{'code': code, 'name': name, 'description': input.description.trim(), 'is_active': input.isActive ? 1 : 0};
      if (input.logoPath != null) values['logo_path'] = input.logoPath;
      await _db.update('brands', values, where: 'id = ?', whereArgs: [input.id]);
      await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'brand.updated', module: 'master', reference: code, before: old.isEmpty ? null : old.first);
      return input.id!;
    } on DatabaseException catch (e) {
      if (e.toString().contains('UNIQUE')) throw ValidationException('Kode merk "$code" sudah ada.');
      rethrow;
    }
  }

  Future<void> deleteBrand(int id, SessionUser actor) async {
    if (!actor.can('master.manage')) throw PermissionException();
    final used = await _db.query('items', where: 'brand_id = ?', whereArgs: [id], limit: 1);
    if (used.isNotEmpty) throw ValidationException('Merk masih dipakai item.');
    await _db.delete('brands', where: 'id = ?', whereArgs: [id]);
    await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'brand.deleted', module: 'master', reference: '$id');
  }

  Future<List<Map<String, dynamic>>> listUnits({bool activeOnly = false}) async {
    return _db.query('units', where: activeOnly ? 'is_active = 1' : null, orderBy: 'name COLLATE NOCASE');
  }

  Future<int> saveUnit(UnitInput input, SessionUser actor) async {
    if (!actor.can('master.manage')) throw PermissionException();
    final code = input.code.trim().toUpperCase();
    final name = input.name.trim();
    if (code.isEmpty || name.isEmpty) throw ValidationException('Kode dan nama satuan wajib diisi.');
    try {
      if (input.id == null) {
        final id = await _db.insert('units', {'code': code, 'name': name, 'symbol': input.symbol.trim(),
          'description': input.description.trim(), 'is_active': input.isActive ? 1 : 0, 'created_at': Dates.dateTime(Dates.now())});
        await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'unit.created', module: 'master', reference: code, after: {'name': name});
        return id;
      }
      final old = await _db.query('units', where: 'id = ?', whereArgs: [input.id]);
      await _db.update('units', {'code': code, 'name': name, 'symbol': input.symbol.trim(),
        'description': input.description.trim(), 'is_active': input.isActive ? 1 : 0}, where: 'id = ?', whereArgs: [input.id]);
      await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'unit.updated', module: 'master', reference: code, before: old.isEmpty ? null : old.first);
      return input.id!;
    } on DatabaseException catch (e) {
      if (e.toString().contains('UNIQUE')) throw ValidationException('Kode satuan "$code" sudah ada.');
      rethrow;
    }
  }

  Future<void> deleteUnit(int id, SessionUser actor) async {
    if (!actor.can('master.manage')) throw PermissionException();
    final usedItem = await _db.query('items', where: 'unit_id = ?', whereArgs: [id], limit: 1);
    final usedConv = await _db.query('unit_conversions', where: 'unit_id = ?', whereArgs: [id], limit: 1);
    if (usedItem.isNotEmpty || usedConv.isNotEmpty) throw ValidationException('Satuan masih dipakai item/konversi.');
    await _db.delete('units', where: 'id = ?', whereArgs: [id]);
    await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'unit.deleted', module: 'master', reference: '$id');
  }

  // ------------------------------------------------------------------ CUSTOMERS
  Future<List<Map<String, dynamic>>> listCustomers({String search = '', bool activeOnly = false}) async {
    final where = <String>['1=1'];
    final args = <Object?>[];
    if (activeOnly) where.add('c.is_active = 1');
    if (search.trim().isNotEmpty) {
      where.add('(c.name LIKE ? OR c.code LIKE ? OR c.phone LIKE ? OR c.email LIKE ?)');
      final q = '%${search.trim()}%';
      args.addAll([q, q, q, q]);
    }
    final rows = await _db.rawQuery('''
      SELECT c.*,
        (SELECT COUNT(*) FROM sales s WHERE s.customer_id = c.id AND s.status = 'posted') AS trx_count,
        COALESCE((SELECT SUM(s.total) FROM sales s WHERE s.customer_id = c.id AND s.status = 'posted'), 0) AS total_sales,
        (SELECT MAX(s.date) FROM sales s WHERE s.customer_id = c.id AND s.status = 'posted') AS last_trx
      FROM customers c WHERE ${where.join(' AND ')} ORDER BY c.name COLLATE NOCASE
    ''', args);
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  Future<int> saveCustomer(CustomerInput input, SessionUser actor) async {
    if (!actor.can('customer.manage')) throw PermissionException();
    final code = input.code.trim().toUpperCase();
    final name = input.name.trim();
    if (code.isEmpty || name.isEmpty) throw ValidationException('Kode dan nama pelanggan wajib diisi.');
    if (input.creditLimit < 0) throw ValidationException('Batas kredit tidak boleh negatif.');
    if (input.email.trim().isNotEmpty && !input.email.contains('@')) throw ValidationException('Email tidak valid.');
    final now = Dates.dateTime(Dates.now());
    try {
      if (input.id == null) {
        final id = await _db.insert('customers', {
          'code': code, 'name': name, 'phone': input.phone.trim(), 'whatsapp': input.whatsapp.trim(),
          'email': input.email.trim(), 'address': input.address.trim(), 'city': input.city.trim(),
          'province': input.province.trim(), 'postal_code': input.postalCode.trim(), 'npwp': input.npwp.trim(),
          'credit_limit': input.creditLimit, 'notes': input.notes.trim(), 'is_active': input.isActive ? 1 : 0,
          'created_at': now, 'updated_at': now,
        });
        await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'customer.created', module: 'customers', reference: code, after: {'name': name});
        return id;
      }
      final old = await _db.query('customers', where: 'id = ?', whereArgs: [input.id]);
      await _db.update('customers', {
        'code': code, 'name': name, 'phone': input.phone.trim(), 'whatsapp': input.whatsapp.trim(),
        'email': input.email.trim(), 'address': input.address.trim(), 'city': input.city.trim(),
        'province': input.province.trim(), 'postal_code': input.postalCode.trim(), 'npwp': input.npwp.trim(),
        'credit_limit': input.creditLimit, 'notes': input.notes.trim(), 'is_active': input.isActive ? 1 : 0, 'updated_at': now,
      }, where: 'id = ?', whereArgs: [input.id]);
      await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'customer.updated', module: 'customers', reference: code, before: old.isEmpty ? null : old.first, after: {'name': name});
      return input.id!;
    } on DatabaseException catch (e) {
      if (e.toString().contains('UNIQUE')) throw ValidationException('Kode pelanggan "$code" sudah ada.');
      rethrow;
    }
  }

  Future<void> deleteCustomer(int id, SessionUser actor) async {
    if (!actor.can('customer.manage')) throw PermissionException();
    final rows = await _db.query('customers', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return;
    if ((rows.first['receivable_balance'] as int) > 0) throw ValidationException('Pelanggan masih memiliki piutang.');
    final used = await _db.rawQuery('SELECT 1 FROM sales WHERE customer_id = ? LIMIT 1', [id]);
    final usedSo = await _db.rawQuery('SELECT 1 FROM sales_orders WHERE customer_id = ? LIMIT 1', [id]);
    final usedU = await _db.rawQuery('SELECT 1 FROM users WHERE customer_id = ? LIMIT 1', [id]);
    if (used.isNotEmpty || usedSo.isNotEmpty || usedU.isNotEmpty) throw ValidationException('Pelanggan memiliki transaksi/pesanan/pengguna. Nonaktifkan saja.');
    await _db.delete('customers', where: 'id = ?', whereArgs: [id]);
    await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'customer.deleted', module: 'customers', reference: rows.first['code'].toString());
  }

  Future<Map<String, dynamic>> customerHistory(int id) async {
    final profile = await _db.query('customers', where: 'id = ?', whereArgs: [id], limit: 1);
    final sales = await _db.query('sales', where: 'customer_id = ?', whereArgs: [id], orderBy: 'date DESC', limit: 100);
    final orders = await _db.query('sales_orders', where: 'customer_id = ?', whereArgs: [id], orderBy: 'date DESC', limit: 100);
    final payments = await _db.query('customer_payments', where: 'customer_id = ?', whereArgs: [id], orderBy: 'date DESC', limit: 100);
    return {
      'profile': profile.isEmpty ? <String, dynamic>{} : Map<String, dynamic>.from(profile.first),
      'sales': sales.map((e) => Map<String, dynamic>.from(e)).toList(),
      'orders': orders.map((e) => Map<String, dynamic>.from(e)).toList(),
      'payments': payments.map((e) => Map<String, dynamic>.from(e)).toList(),
    };
  }

  Future<Map<String, dynamic>> receiveCustomerPayment({
    required int customerId, required int amount, required String accountCode,
    String note = '', int? saleId, required SessionUser actor,
  }) async {
    if (!actor.can('customer.payment')) throw PermissionException();
    if (amount <= 0) throw ValidationException('Jumlah pembayaran harus lebih dari nol.');
    if (accountCode != AccountCodes.cash && accountCode != AccountCodes.bank) throw ValidationException('Akun penerimaan tidak valid.');
    final now = Dates.now();
    final dateStr = Dates.dateTime(now);
    return appDb.transaction((tx) async {
      final rows = await tx.query('customers', where: 'id = ?', whereArgs: [customerId], limit: 1);
      if (rows.isEmpty) throw NotFoundException('Pelanggan tidak ditemukan.');
      final balance = rows.first['receivable_balance'] as int;
      if (balance <= 0) throw ValidationException('Pelanggan tidak memiliki piutang.');
      if (amount > balance) throw ValidationException('Pembayaran melebihi saldo piutang ${Money.format(balance)}.');
      final number = await NumberService.next(tx, 'payment', now);
      await tx.insert('customer_payments', {
        'number': number, 'customer_id': customerId, 'date': dateStr, 'amount': amount,
        'account_code': accountCode, 'note': note.trim(), 'sale_id': saleId,
        'created_by': actor.user.id, 'created_at': dateStr,
      });
      await tx.rawUpdate('UPDATE customers SET receivable_balance = receivable_balance - ?, updated_at = ? WHERE id = ?', [amount, dateStr, customerId]);
      await accounting.autoPost(tx, date: dateStr, reference: number, description: 'Penerimaan piutang ${rows.first['name']}',
          sourceType: 'customer_payment', sourceId: customerId, actor: actor, lines: [
        AutoJournalLine(accountCode, debit: amount, description: 'Penerimaan piutang $number'),
        AutoJournalLine(AccountCodes.receivable, credit: amount, description: 'Pengurangan piutang ${rows.first['name']}'),
      ]);
      await AuditLogger.log(tx, userId: actor.user.id, username: actor.user.username, action: 'customer.payment_received',
          module: 'customers', reference: number, after: {'customer': rows.first['name'], 'amount': amount, 'account': accountCode});
      return {'number': number, 'amount': amount};
    });
  }

  Future<List<Map<String, dynamic>>> customerPayments({int? customerId}) async {
    return _db.rawQuery('''
      SELECT cp.*, c.name AS customer_name FROM customer_payments cp JOIN customers c ON c.id = cp.customer_id
      ${customerId != null ? 'WHERE cp.customer_id = ?' : ''} ORDER BY cp.date DESC, cp.id DESC
    ''', customerId != null ? [customerId] : []);
  }

  // ------------------------------------------------------------------ SUPPLIERS
  Future<List<Map<String, dynamic>>> listSuppliers({String search = '', bool activeOnly = false}) async {
    final where = <String>['1=1'];
    final args = <Object?>[];
    if (activeOnly) where.add('s.is_active = 1');
    if (search.trim().isNotEmpty) {
      where.add('(s.name LIKE ? OR s.code LIKE ? OR s.phone LIKE ? OR s.contact_person LIKE ?)');
      final q = '%${search.trim()}%';
      args.addAll([q, q, q, q]);
    }
    final rows = await _db.rawQuery('''
      SELECT s.*,
        (SELECT COUNT(*) FROM purchases p WHERE p.supplier_id = s.id AND p.status = 'posted') AS trx_count,
        COALESCE((SELECT SUM(p.total) FROM purchases p WHERE p.supplier_id = s.id AND p.status = 'posted'), 0) AS total_purchases,
        (SELECT MAX(p.date) FROM purchases p WHERE p.supplier_id = s.id AND p.status = 'posted') AS last_trx
      FROM suppliers s WHERE ${where.join(' AND ')} ORDER BY s.name COLLATE NOCASE
    ''', args);
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  Future<int> saveSupplier(SupplierInput input, SessionUser actor) async {
    if (!actor.can('supplier.manage')) throw PermissionException();
    final code = input.code.trim().toUpperCase();
    final name = input.name.trim();
    if (code.isEmpty || name.isEmpty) throw ValidationException('Kode dan nama supplier wajib diisi.');
    if (input.email.trim().isNotEmpty && !input.email.contains('@')) throw ValidationException('Email tidak valid.');
    final now = Dates.dateTime(Dates.now());
    try {
      if (input.id == null) {
        final id = await _db.insert('suppliers', {
          'code': code, 'name': name, 'contact_person': input.contactPerson.trim(), 'phone': input.phone.trim(),
          'whatsapp': input.whatsapp.trim(), 'email': input.email.trim(), 'address': input.address.trim(),
          'city': input.city.trim(), 'province': input.province.trim(), 'npwp': input.npwp.trim(),
          'notes': input.notes.trim(), 'is_active': input.isActive ? 1 : 0, 'created_at': now, 'updated_at': now,
        });
        await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'supplier.created', module: 'suppliers', reference: code, after: {'name': name});
        return id;
      }
      final old = await _db.query('suppliers', where: 'id = ?', whereArgs: [input.id]);
      await _db.update('suppliers', {
        'code': code, 'name': name, 'contact_person': input.contactPerson.trim(), 'phone': input.phone.trim(),
        'whatsapp': input.whatsapp.trim(), 'email': input.email.trim(), 'address': input.address.trim(),
        'city': input.city.trim(), 'province': input.province.trim(), 'npwp': input.npwp.trim(),
        'notes': input.notes.trim(), 'is_active': input.isActive ? 1 : 0, 'updated_at': now,
      }, where: 'id = ?', whereArgs: [input.id]);
      await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'supplier.updated', module: 'suppliers', reference: code, before: old.isEmpty ? null : old.first, after: {'name': name});
      return input.id!;
    } on DatabaseException catch (e) {
      if (e.toString().contains('UNIQUE')) throw ValidationException('Kode supplier "$code" sudah ada.');
      rethrow;
    }
  }

  Future<void> deleteSupplier(int id, SessionUser actor) async {
    if (!actor.can('supplier.manage')) throw PermissionException();
    final rows = await _db.query('suppliers', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return;
    if ((rows.first['payable_balance'] as int) > 0) throw ValidationException('Supplier masih memiliki hutang.');
    final used = await _db.rawQuery('SELECT 1 FROM purchases WHERE supplier_id = ? LIMIT 1', [id]);
    final usedPo = await _db.rawQuery('SELECT 1 FROM purchase_orders WHERE supplier_id = ? LIMIT 1', [id]);
    if (used.isNotEmpty || usedPo.isNotEmpty) throw ValidationException('Supplier memiliki transaksi/pesanan. Nonaktifkan saja.');
    await _db.delete('suppliers', where: 'id = ?', whereArgs: [id]);
    await AuditLogger.log(_db, userId: actor.user.id, username: actor.user.username, action: 'supplier.deleted', module: 'suppliers', reference: rows.first['code'].toString());
  }

  Future<Map<String, dynamic>> supplierHistory(int id) async {
    final profile = await _db.query('suppliers', where: 'id = ?', whereArgs: [id], limit: 1);
    final purchases = await _db.query('purchases', where: 'supplier_id = ?', whereArgs: [id], orderBy: 'date DESC', limit: 100);
    final orders = await _db.query('purchase_orders', where: 'supplier_id = ?', whereArgs: [id], orderBy: 'date DESC', limit: 100);
    final payments = await _db.query('purchase_payments', where: 'supplier_id = ?', whereArgs: [id], orderBy: 'paid_at DESC', limit: 100);
    final returns = await _db.query('purchase_returns', where: 'supplier_id = ?', whereArgs: [id], orderBy: 'date DESC', limit: 100);
    return {
      'profile': profile.isEmpty ? <String, dynamic>{} : Map<String, dynamic>.from(profile.first),
      'purchases': purchases.map((e) => Map<String, dynamic>.from(e)).toList(),
      'orders': orders.map((e) => Map<String, dynamic>.from(e)).toList(),
      'payments': payments.map((e) => Map<String, dynamic>.from(e)).toList(),
      'returns': returns.map((e) => Map<String, dynamic>.from(e)).toList(),
    };
  }

  Future<List<Map<String, dynamic>>> supplierPayments({int? supplierId}) async {
    return _db.rawQuery('''
      SELECT pp.*, p.number AS purchase_number, s.name AS supplier_name
      FROM purchase_payments pp JOIN purchases p ON p.id = pp.purchase_id
      LEFT JOIN suppliers s ON s.id = pp.supplier_id
      ${supplierId != null ? 'WHERE pp.supplier_id = ?' : ''} ORDER BY pp.paid_at DESC, pp.id DESC
    ''', supplierId != null ? [supplierId] : []);
  }

  /// Salin file gambar ke folder data client. Mengembalikan path relatif terhadap imagesDir.
  Future<String> storeImage(AppPathsLike paths, String sourcePath, String subDir, String prefix) async {
    final ext = p.extension(sourcePath).toLowerCase();
    final safeExt = ['.png', '.jpg', '.jpeg', '.webp', '.gif', '.bmp'].contains(ext) ? ext : '.png';
    final dir = Directory(p.join(paths.imagesDir, subDir));
    await dir.create(recursive: true);
    final fileName = '${prefix}_${DateTime.now().millisecondsSinceEpoch}$safeExt';
    await File(sourcePath).copy(p.join(dir.path, fileName));
    return p.join(subDir, fileName).replaceAll('\\', '/');
  }
}

/// Abstraksi kecil agar MasterRepository tidak bergantung pada core/app_paths secara langsung.
class AppPathsLike {
  AppPathsLike(this.imagesDir);
  final String imagesDir;
}
