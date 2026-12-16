import 'package:bcrypt/bcrypt.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'constants.dart';
import 'formatters.dart';

/// Seeder database baru: role, permission, akun default, COA, pengaturan,
/// printer, dan akun Superadmin (admin/admin, wajib ganti password).
Future<void> seedDatabase(Database db) async {
  final now = Dates.dateTime(Dates.now());

  // Roles
  for (final entry in {
    Permissions.superadmin: 'Akses penuh ke seluruh fitur aplikasi.',
    Permissions.kasir: 'Operasional kasir, penjualan, dan shift.',
    Permissions.manager: 'Operasional, pembelian, laporan, dan persetujuan.',
    Permissions.pelanggan: 'Portal pelanggan: profil, riwayat, tagihan.',
  }.entries) {
    await db.insert('roles', {
      'name': entry.key,
      'description': entry.value,
      'is_system': 1,
      'created_at': now,
    });
  }
  final roles = {
    for (final r in await db.query('roles')) r['name'] as String: r['id'] as int,
  };

  // Permissions + role_permissions
  final groups = {
    'dashboard.view': 'Dashboard',
    'pos.use': 'Penjualan', 'sales.view': 'Penjualan', 'sales.view_all': 'Penjualan',
    'sales.create': 'Penjualan', 'sales.cancel': 'Penjualan', 'sales.return': 'Penjualan',
    'sales.discount': 'Penjualan', 'sales.reprint': 'Penjualan', 'sales.shift': 'Penjualan',
    'purchase.view': 'Pembelian', 'purchase.create': 'Pembelian', 'purchase.edit': 'Pembelian',
    'purchase.cancel': 'Pembelian', 'purchase.payment': 'Pembelian', 'purchase.return': 'Pembelian',
    'item.view': 'Master', 'item.manage': 'Master', 'master.manage': 'Master',
    'inventory.view': 'Persediaan', 'inventory.adjust': 'Persediaan', 'stockcard.view': 'Persediaan',
    'customer.view': 'Kontak', 'customer.manage': 'Kontak', 'customer.payment': 'Kontak',
    'supplier.view': 'Kontak', 'supplier.manage': 'Kontak', 'supplier.payment': 'Kontak',
    'so.view': 'Pesanan', 'so.manage': 'Pesanan', 'po.view': 'Pesanan', 'po.manage': 'Pesanan',
    'accounting.view': 'Akuntansi', 'accounting.post': 'Akuntansi', 'accounting.manage': 'Akuntansi',
    'report.view': 'Laporan', 'report.export': 'Laporan',
    'user.manage': 'Sistem', 'role.manage': 'Sistem', 'settings.manage': 'Sistem',
    'printer.manage': 'Sistem', 'backup.manage': 'Sistem', 'audit.view': 'Sistem',
    'database.manage': 'Sistem', 'portal.view': 'Sistem',
  };
  final permIds = <String, int>{};
  for (final p in Permissions.all.entries) {
    final id = await db.insert('permissions', {
      'code': p.key,
      'name': p.value,
      'group_name': groups[p.key] ?? 'Umum',
    });
    permIds[p.key] = id;
  }
  for (final roleName in Permissions.roles) {
    for (final code in Permissions.defaultsFor(roleName)) {
      await db.insert('role_permissions', {
        'role_id': roles[roleName],
        'permission_id': permIds[code],
      });
    }
  }

  // Default admin: admin / admin, wajib ganti password.
  await db.insert('users', {
    'username': 'admin',
    'password_hash': BCrypt.hashpw('admin', BCrypt.gensalt(logRounds: 10)),
    'full_name': 'Super Administrator',
    'role_id': roles[Permissions.superadmin],
    'is_active': 1,
    'must_change_password': 1,
    'created_at': now,
    'updated_at': now,
  });

  // Item types
  await db.insert('item_types', {
    'code': 'INV', 'name': 'Barang Persediaan',
    'description': 'Barang yang stoknya dicatat dan dikurangi saat terjual.',
    'stock_effect': StockEffects.inventory, 'is_active': 1, 'created_at': now,
  });
  await db.insert('item_types', {
    'code': 'NONINV', 'name': 'Barang Non-Persediaan',
    'description': 'Barang tanpa pencatatan stok.',
    'stock_effect': StockEffects.nonInventory, 'is_active': 1, 'created_at': now,
  });
  await db.insert('item_types', {
    'code': 'JASA', 'name': 'Jasa',
    'description': 'Layanan; tidak mengurangi stok.',
    'stock_effect': StockEffects.service, 'is_active': 1, 'created_at': now,
  });
  await db.insert('item_types', {
    'code': 'BUNDLE', 'name': 'Paket / Bundle',
    'description': 'Paket berisi komponen; mengurangi stok komponen.',
    'stock_effect': StockEffects.bundle, 'is_active': 1, 'created_at': now,
  });

  // Units
  const units = [
    ('PCS', 'Piece', 'pcs'),
    ('BOX', 'Box', 'box'),
    ('DUS', 'Dus', 'dus'),
    ('KG', 'Kilogram', 'kg'),
    ('GRAM', 'Gram', 'g'),
    ('LITER', 'Liter', 'l'),
    ('METER', 'Meter', 'm'),
    ('PACK', 'Pack', 'pack'),
    ('SET', 'Set', 'set'),
  ];
  for (final u in units) {
    await db.insert('units', {
      'code': u.$1, 'name': u.$2, 'symbol': u.$3, 'description': '', 'is_active': 1, 'created_at': now,
    });
  }

  // Chart of Accounts
  const accounts = [
    (AccountCodes.cash, 'Kas', 'asset', 'Aset Lancar', 'debit', 1),
    (AccountCodes.bank, 'Bank', 'asset', 'Aset Lancar', 'debit', 1),
    (AccountCodes.receivable, 'Piutang Usaha', 'asset', 'Aset Lancar', 'debit', 0),
    (AccountCodes.inventory, 'Persediaan', 'asset', 'Aset Lancar', 'debit', 0),
    (AccountCodes.taxIn, 'PPN Masukan', 'asset', 'Aset Lancar', 'debit', 0),
    (AccountCodes.payable, 'Hutang Usaha', 'liability', 'Kewajiban Jangka Pendek', 'credit', 0),
    (AccountCodes.taxOut, 'PPN Keluaran', 'liability', 'Kewajiban Jangka Pendek', 'credit', 0),
    (AccountCodes.capital, 'Modal', 'equity', 'Ekuitas', 'credit', 0),
    (AccountCodes.retainedEarnings, 'Laba Ditahan', 'equity', 'Ekuitas', 'credit', 0),
    (AccountCodes.sales, 'Penjualan', 'revenue', 'Pendapatan', 'credit', 0),
    (AccountCodes.salesReturn, 'Retur Penjualan', 'revenue', 'Kontra Pendapatan', 'debit', 0),
    (AccountCodes.otherIncome, 'Pendapatan Lain-lain', 'revenue', 'Pendapatan Lain', 'credit', 0),
    (AccountCodes.cogs, 'Harga Pokok Penjualan', 'expense', 'HPP', 'debit', 0),
    ('5101', 'Selisih Persediaan', 'expense', 'HPP', 'debit', 0),
    (AccountCodes.operatingExpense, 'Beban Operasional', 'expense', 'Beban Operasional', 'debit', 0),
    ('6002', 'Beban Listrik', 'expense', 'Beban Operasional', 'debit', 0),
    ('6003', 'Beban Gaji', 'expense', 'Beban Operasional', 'debit', 0),
  ];
  for (final a in accounts) {
    await db.insert('accounts', {
      'code': a.$1, 'name': a.$2, 'type': a.$3, 'category': a.$4,
      'normal_balance': a.$5, 'is_cash': a.$6, 'is_active': 1, 'created_at': now,
    });
  }
  await db.insert('cash_accounts', {
    'account_id': (await db.query('accounts', where: 'code = ?', whereArgs: [AccountCodes.cash])).first['id'],
    'name': 'Kas Toko', 'is_default': 1,
  });
  await db.insert('cash_accounts', {
    'account_id': (await db.query('accounts', where: 'code = ?', whereArgs: [AccountCodes.bank])).first['id'],
    'name': 'Rekening Bank', 'is_default': 0,
  });

  // Walk-in customer and general supplier.
  await db.insert('customers', {
    'code': 'CUST-0001', 'name': 'Pelanggan Umum', 'is_active': 1,
    'created_at': now, 'updated_at': now,
  });
  await db.insert('suppliers', {
    'code': 'SUP-0001', 'name': 'Supplier Umum', 'is_active': 1,
    'created_at': now, 'updated_at': now,
  });

  // Settings
  final year = Dates.now().year;
  final settings = <String, (String, String)>{
    'company.name': (kAppName, 'perusahaan'),
    'company.address': ('', 'perusahaan'),
    'company.phone': ('', 'perusahaan'),
    'company.email': ('', 'perusahaan'),
    'company.logo': ('', 'perusahaan'),
    'company.npwp': ('', 'perusahaan'),
    'company.website': ('', 'perusahaan'),
    'company.receipt_footer': ('Terima kasih telah berbelanja', 'perusahaan'),
    'format.sale': ('INV-{yyyyMMdd}-{seq:4}', 'transaksi'),
    'format.purchase': ('PUR-{yyyyMMdd}-{seq:4}', 'transaksi'),
    'format.so': ('SO-{yyyyMMdd}-{seq:4}', 'transaksi'),
    'format.po': ('PO-{yyyyMMdd}-{seq:4}', 'transaksi'),
    'format.journal': ('JRN-{yyyyMMdd}-{seq:4}', 'transaksi'),
    'format.return': ('RTR-{yyyyMMdd}-{seq:4}', 'transaksi'),
    'format.payment': ('PAY-{yyyyMMdd}-{seq:4}', 'transaksi'),
    'format.adjustment': ('ADJ-{yyyyMMdd}-{seq:4}', 'transaksi'),
    'format.opname': ('OPN-{yyyyMMdd}-{seq:4}', 'transaksi'),
    'period.reset': ('daily', 'transaksi'),
    'tax.default_rate': ('0', 'transaksi'),
    'discount.default_percent': ('0', 'transaksi'),
    'currency': ('Rp', 'transaksi'),
    'decimal_places': ('0', 'transaksi'),
    'stock.allow_negative': ('0', 'stok'),
    'stock.costing': ('average', 'stok'),
    'stock.min_default': ('0', 'stok'),
    'stock.low_stock_alert': ('1', 'stok'),
    'session.timeout_minutes': ('30', 'keamanan'),
    'login.max_attempts': ('5', 'keamanan'),
    'backup.auto_enabled': ('0', 'backup'),
    'backup.auto_dir': ('', 'backup'),
    'backup.interval_days': ('1', 'backup'),
    'backup.last_auto': ('', 'backup'),
    'theme.mode': ('light', 'tampilan'),
    'fiscal.year': (year.toString(), 'akuntansi'),
  };
  for (final e in settings.entries) {
    await db.insert('settings', {
      'key': e.key, 'value': e.value.$1, 'group_name': e.value.$2, 'updated_at': now,
    });
  }

  // Fiscal period tahun berjalan.
  await db.insert('fiscal_periods', {
    'name': 'Tahun Buku $year',
    'start_date': '$year-01-01',
    'end_date': '$year-12-31',
    'status': 'open',
  });

  // Printer default.
  await db.insert('printer_settings', {'id': 1, 'updated_at': now});

  await db.insert('audit_logs', {
    'username': 'system',
    'action': 'database.created',
    'module': 'database',
    'reference': 'seed',
    'after_value': 'Database baru diinisialisasi',
    'created_at': now,
  });
}
