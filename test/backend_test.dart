import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:acapos/core/app_paths.dart';
import 'package:acapos/core/constants.dart';
import 'package:acapos/core/database.dart';
import 'package:acapos/core/errors.dart';
import 'package:acapos/core/export_service.dart';
import 'package:acapos/core/formatters.dart';
import 'package:acapos/core/printer_service.dart';
import 'package:acapos/core/services.dart';
import 'package:acapos/data/accounting_repository.dart';
import 'package:acapos/data/auth_repository.dart';
import 'package:acapos/data/backup_repository.dart';
import 'package:acapos/data/database_manager.dart';
import 'package:acapos/data/inventory_repository.dart';
import 'package:acapos/data/master_repository.dart';
import 'package:acapos/data/order_repository.dart';
import 'package:acapos/data/purchase_repository.dart';
import 'package:acapos/data/report_repository.dart';
import 'package:acapos/data/sales_repository.dart';
import 'package:acapos/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class Env {
  late Directory temp;
  late AppPaths paths;
  late DatabaseManager manager;
  late DatabaseInfo info;
  late AppDatabase appDb;
  late AccountingRepository accounting;
  late AuthRepository auth;
  late MasterRepository master;
  late InventoryRepository inventory;
  late SalesRepository sales;
  late PurchaseRepository purchase;
  late OrderRepository orders;
  late ReportRepository reports;
  late BackupRepository backup;
  late SessionUser admin;
  late int typeInventoryId, typeServiceId, typeBundleId, unitPcsId, unitBoxId;

  Future<void> init({String name = 'Toko Uji'}) async {
    sqfliteFfiInit();
    temp = Directory.systemTemp.createTempSync('acapos_test_');
    paths = AppPaths(temp.path);
    manager = DatabaseManager(paths);
    info = await manager.createDatabase(name);
    appDb = AppDatabase();
    await appDb.open(info.path);
    _wire();
    admin = await auth.login('admin', 'admin');
    typeInventoryId = (await appDb.db.query('item_types', where: "stock_effect = 'inventory'")).first['id'] as int;
    typeServiceId = (await appDb.db.query('item_types', where: "stock_effect = 'service'")).first['id'] as int;
    typeBundleId = (await appDb.db.query('item_types', where: "stock_effect = 'bundle'")).first['id'] as int;
    unitPcsId = (await appDb.db.query('units', where: "code = 'PCS'")).first['id'] as int;
    unitBoxId = (await appDb.db.query('units', where: "code = 'BOX'")).first['id'] as int;
  }

  void _wire() {
    accounting = AccountingRepository(appDb);
    auth = AuthRepository(appDb);
    master = MasterRepository(appDb, accounting);
    inventory = InventoryRepository(appDb, accounting);
    sales = SalesRepository(appDb, accounting);
    purchase = PurchaseRepository(appDb, accounting);
    orders = OrderRepository(appDb);
    reports = ReportRepository(appDb, inventory);
    backup = BackupRepository(appDb, manager, paths);
  }

  Future<void> dispose() async {
    await appDb.close();
    try { await temp.delete(recursive: true); } catch (_) {}
  }

  Future<int> createItem({
    String code = 'A1', String name = 'Item A', int sell = 1000000, int buy = 800000,
    int sellBox = 12000000, int minStock = 0,
  }) {
    return master.saveItem(ItemInput(
      code: code, name: name, itemTypeId: typeInventoryId, unitId: unitPcsId,
      buyPrice: buy, sellPrice: sell, minStock: minStock,
      conversions: [UnitConversionInput(unitId: unitBoxId, factor: 12, sellPrice: sellBox)],
    ), admin);
  }

  Future<Map<String, dynamic>> stock(int itemId) async {
    final rows = await appDb.db.query('stock_balances', where: 'item_id = ?', whereArgs: [itemId]);
    return rows.isEmpty ? {'qty': 0, 'avg_cost': 0} : Map<String, dynamic>.from(rows.first);
  }

  Future<void> openingStock(int itemId, int qty, int cost) async {
    await inventory.postAdjustment(StockAdjustmentRequest(
      type: AdjustmentTypes.opening, date: Dates.dateTime(Dates.now()),
      lines: [StockAdjustmentInput(itemId: itemId, itemName: '', unitId: unitPcsId, unitName: 'PCS', conversion: 1, qty: qty, costPerBase: cost)],
    ), admin);
  }

  Future<void> assertBalanced() async {
    final tb = await reports.buildReport('trial_balance', from: '2000-01-01', to: '2099-12-31');
    expect(tb.footer, contains('SEIMBANG'), reason: 'Neraca saldo harus seimbang');
    final bs = await reports.buildReport('balance_sheet', to: '2099-12-31');
    expect(bs.footer, contains('SEIMBANG'), reason: 'Neraca harus seimbang: ${bs.footer}');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Env env;
  setUp(() async { env = Env(); await env.init(); });
  tearDown(() async { await env.dispose(); });

  test('multi-database: database baru terisolasi, admin sendiri, valid, dan siap dipakai', () async {
    final infoB = await env.manager.createDatabase('Toko B');
    final dbB = AppDatabase();
    await dbB.open(infoB.path);
    expect(await dbB.integrityCheck(), 'ok');
    final accB = AccountingRepository(dbB);
    final authB = AuthRepository(dbB);
    final masterB = MasterRepository(dbB, accB);
    final adminB = await authB.login('admin', 'admin');
    expect(adminB.user.mustChangePassword, isTrue);
    final typeId = (await dbB.db.query('item_types', where: "stock_effect = 'inventory'")).first['id'] as int;
    final unitId = (await dbB.db.query('units', where: "code = 'PCS'")).first['id'] as int;
    final accA = env.accounting;
    final masterA = MasterRepository(env.appDb, accA);
    await masterA.saveItem(ItemInput(code: 'ONLY-A', name: 'Hanya A', itemTypeId: env.typeInventoryId, unitId: env.unitPcsId), env.admin);
    await masterB.saveItem(ItemInput(code: 'ONLY-B', name: 'Hanya B', itemTypeId: typeId, unitId: unitId), adminB);
    final listA = await masterA.listItems();
    final listB = await masterB.listItems();
    expect(listA.map((e) => e['code']), ['ONLY-A']);
    expect(listB.map((e) => e['code']), ['ONLY-B']);
    // User database A tidak bisa login ke database B dengan password yang sudah diubah hanya di A.
    await authB.changeOwnPassword(actor: adminB, oldPassword: 'admin', newPassword: 'rahasiaB');
    final authA = env.auth;
    await authA.changeOwnPassword(actor: env.admin, oldPassword: 'admin', newPassword: 'rahasiaA');
    await expectLater(authB.login('admin', 'rahasiaA'), throwsA(isA<AuthException>()));
    expect((await authA.login('admin', 'rahasiaA')).user.roleName, Permissions.superadmin);
    // Nomor transaksi mulai dari 1 di masing-masing database.
    final saleA = await env.sales.createSale(SaleRequest(lines: [SaleLineRequest(itemId: (await env.master.saveItem(ItemInput(code: 'SVC-A', name: 'Jasa A', itemTypeId: env.typeServiceId, unitId: env.unitPcsId, sellPrice: 500000), env.admin)), unitId: env.unitPcsId, qty: 1, price: 500000)], tenders: [Tender(method: 'cash', amount: 500000)]), env.admin);
    expect(saleA['number'], startsWith('INV-'));
    expect(saleA['number'], endsWith('-0001'));
    final validation = await env.manager.validateDatabase(env.info.id);
    expect(validation.ok, isTrue, reason: validation.message);
    expect((await env.manager.list()).length, 2);
    await dbB.close();
  });

  test('login: password salah, ganti password wajib, permission granular, dan penguncian', () async {
    await expectLater(env.auth.login('admin', 'salah'), throwsA(isA<AuthException>()));
    final s = await env.auth.login('admin', 'admin');
    expect(s.permissions.length, Permissions.all.length);
    expect(s.user.mustChangePassword, isTrue);
    await env.auth.changeOwnPassword(actor: s, oldPassword: 'admin', newPassword: 'admin123');
    await expectLater(env.auth.login('admin', 'admin'), throwsA(isA<AuthException>()));
    final s2 = await env.auth.login('admin', 'admin123');
    expect(s2.user.mustChangePassword, isFalse);
    final roles = await env.auth.listRoles();
    final kasirRole = roles.firstWhere((r) => r['name'] == Permissions.kasir)['id'] as int;
    final userId = await env.auth.saveUser(username: 'kasir1', fullName: 'Kasir Satu', roleId: kasirRole, password: 'kasir123', actor: env.admin);
    final kasir = await env.auth.login('kasir1', 'kasir123');
    expect(kasir.can('sales.create'), isTrue);
    expect(kasir.can('sales.discount'), isFalse);
    expect(kasir.can('item.manage'), isFalse);
    // Override permission: izinkan diskon.
    final perms = await env.auth.listPermissions();
    final discId = perms.firstWhere((p) => p['code'] == 'sales.discount')['id'] as int;
    await env.auth.setUserPermissions(userId: userId, overrides: {discId: 'allow'}, actor: env.admin);
    final kasir2 = await env.auth.login('kasir1', 'kasir123');
    expect(kasir2.can('sales.discount'), isTrue);
    // Role permission: kasir tidak bisa mengelola item.
    await expectLater(env.master.saveItem(ItemInput(code: 'X', name: 'X', itemTypeId: env.typeInventoryId, unitId: env.unitPcsId), kasir2), throwsA(isA<PermissionException>()));
    // Kunci setelah 5 percobaan gagal.
    for (var i = 0; i < 5; i++) {
      try { await env.auth.login('kasir1', 'salah'); } catch (_) {}
    }
    await expectLater(env.auth.login('kasir1', 'kasir123'), throwsA(isA<AuthException>()));
    final hist = await env.auth.loginHistory();
    expect(hist.where((h) => h['success'] == 1).length, greaterThanOrEqualTo(2));
  });

  test('stok awal, penjualan tunai dengan konversi BOX, HPP, jurnal, struk, dan retur', () async {
    final itemId = await env.createItem();
    await env.openingStock(itemId, 24, 800000);
    expect((await env.stock(itemId))['qty'], 24);
    expect((await env.stock(itemId))['avg_cost'], 800000);
    // Jurnal stok awal: Dr Persediaan / Cr Modal.
    final invAcc = await env.accounting.accountByCode(env.appDb.db, AccountCodes.inventory);
    var ledger = await env.reports.buildReport('ledger', from: '2000-01-01', to: '2099-12-31', accountId: invAcc['id'] as int);
    expect(ledger.rows.last.last, '192000.00');
    final beforeCount = (await env.sales.listSales()).length;
    final res = await env.sales.createSale(SaleRequest(
      lines: [SaleLineRequest(itemId: itemId, unitId: env.unitBoxId, qty: 1, price: 12000000)],
      tenders: [Tender(method: PaymentMethods.cash, amount: 15000000)],
    ), env.admin);
    expect(res['subtotal'], 12000000);
    expect(res['total'], 12000000);
    expect(res['change'], 3000000);
    expect(res['due'], 0);
    expect((await env.stock(itemId))['qty'], 12, reason: '1 BOX = 12 PCS');
    final detail = (await env.sales.saleDetail(res['id'] as int))!;
    final d = detail['details'][0] as Map<String, dynamic>;
    expect(d['base_qty'], 12);
    expect(d['cogs'], 9600000);
    expect((await env.sales.listSales()).length, beforeCount + 1);
    await env.assertBalanced();
    // Jurnal penjualan: Kas bertambah 12.000.000; pendapatan 12.000.000; HPP 9.600.000.
    final cashAcc = await env.accounting.accountByCode(env.appDb.db, AccountCodes.cash);
    final cashLedger = await env.reports.buildReport('ledger', from: '2000-01-01', to: '2099-12-31', accountId: cashAcc['id'] as int);
    expect(cashLedger.rows.last.last, '120000.00');
    final inc = await env.reports.buildReport('income_statement', from: '2000-01-01', to: '2099-12-31');
    expect(inc.footer, contains('24.000'));
    // Struk: preview, ESC/POS dengan cutter & drawer, PDF.
    final cfg = await PrinterService(env.appDb, env.paths).config();
    final layout = ReceiptService.buildLayout(sale: detail['sale'] as Map<String, dynamic>, details: (detail['details'] as List).cast<Map<String, dynamic>>(), payments: (detail['payments'] as List).cast<Map<String, dynamic>>(), company: await Settings.all(env.appDb.db), config: PrinterConfig({...cfg.values, 'cash_drawer': 'on', 'auto_cutter': 'on', 'show_qr': 1, 'show_barcode': 1}), openDrawer: true);
    final text = layout.lines.map((l) => l.text).join('\n');
    expect(text, contains('GRAND TOTAL'));
    expect(text, contains('Kembalian'));
    expect(text, contains('Tunai'));
    final bytes = ReceiptService.escPos(layout);
    expect(_containsSeq(bytes, [0x1D, 0x56, 0x42, 0x00]), isTrue, reason: 'Perintah auto cutter');
    expect(_containsSeq(bytes, [0x1B, 0x70, 0x00, 0x19, 0xFA]), isTrue, reason: 'Perintah cash drawer');
    final pdf = await ReceiptService.pdf(layout);
    expect(latin1.decode(pdf.sublist(0, 4)), '%PDF');
    // Cetak ulang tidak membuat transaksi baru.
    final again = await env.sales.saleDetail(res['id'] as int);
    expect(again!['sale']['number'], res['number']);
    expect((await env.sales.listSales()).length, beforeCount + 1);
    // Retur 1 BOX (satuan pada detail penjualan); stok kembali 12 PCS.
    final ret = await env.sales.returnSale(saleId: res['id'] as int, items: [ReturnItemInput(saleDetailId: d['id'] as int, qty: 1)], accountCode: AccountCodes.cash, note: 'rusak', actor: env.admin);
    expect(ret['total'], 12000000);
    expect((await env.stock(itemId))['qty'], 24);
    await expectLater(env.sales.returnSale(saleId: res['id'] as int, items: [ReturnItemInput(saleDetailId: d['id'] as int, qty: 1)], accountCode: AccountCodes.cash, actor: env.admin), throwsA(isA<ValidationException>()));
    await env.assertBalanced();
  });

  test('penjualan: diskon, pajak, biaya tambahan, split payment, pembatalan, stok minus ditolak atomik', () async {
    final itemId = await env.createItem();
    await env.openingStock(itemId, 10, 800000);
    final res = await env.sales.createSale(SaleRequest(
      lines: [SaleLineRequest(itemId: itemId, unitId: env.unitPcsId, qty: 2, price: 1000000, discount: 100000)],
      billDiscount: 50000, taxRateBp: 1100, extraFee: 50000,
      tenders: [Tender(method: PaymentMethods.transfer, amount: 1000000), Tender(method: PaymentMethods.cash, amount: 1500000)],
    ), env.admin);
    // net = 2.000.000 - 100.000 - 50.000 = 1.850.000; tax 11% = 203.500; extra 50.000 → total 2.103.500
    expect(res['discount'], 150000);
    expect(res['tax'], 203500);
    expect(res['total'], 2103500);
    expect(res['change'], 396500);
    expect(res['due'], 0);
    expect((await env.stock(itemId))['qty'], 8);
    final detail = (await env.sales.saleDetail(res['id'] as int))!;
    final details = (detail['details'] as List).cast<Map<String, dynamic>>();
    expect(details.fold<int>(0, (s, d) => s + (d['total'] as int)), 1850000);
    final pays = (detail['payments'] as List).cast<Map<String, dynamic>>();
    expect(pays.fold<int>(0, (s, p) => s + (p['amount'] as int)), 2103500);
    await env.assertBalanced();
    // Kurang bayar ditolak, stok tidak berubah.
    await expectLater(env.sales.createSale(SaleRequest(
      lines: [SaleLineRequest(itemId: itemId, unitId: env.unitPcsId, qty: 1, price: 1000000)],
      tenders: [Tender(method: PaymentMethods.cash, amount: 500000)],
    ), env.admin), throwsA(isA<ValidationException>()));
    expect((await env.stock(itemId))['qty'], 8);
    expect((await env.sales.listSales()).length, 1);
    // Stok tidak cukup → gagal atomik, tidak ada transaksi tersimpan.
    await expectLater(env.sales.createSale(SaleRequest(
      lines: [SaleLineRequest(itemId: itemId, unitId: env.unitPcsId, qty: 99, price: 1000000)],
      tenders: [Tender(method: PaymentMethods.cash, amount: 99000000)],
    ), env.admin), throwsA(isA<InsufficientStockException>()));
    expect((await env.sales.listSales()).length, 1);
    expect((await env.stock(itemId))['qty'], 8);
    // Pembatalan: stok kembali, jurnal dibalik, status cancelled.
    await env.sales.cancelSale(res['id'] as int, 'salah input', env.admin);
    expect((await env.stock(itemId))['qty'], 10);
    final after = (await env.sales.saleDetail(res['id'] as int))!;
    expect(after['sale']['status'], 'cancelled');
    await env.assertBalanced();
    final inc = await env.reports.buildReport('income_statement', from: '2000-01-01', to: '2099-12-31');
    expect(inc.footer, contains('Rp 0'));
    // Pajak default 11% tersimpan di pengaturan; tidak mempengaruhi transaksi yang sudah dibukukan.
  });

  test('penjualan kredit, batas kredit, penerimaan piutang, dan laporan piutang', () async {
    final itemId = await env.createItem();
    await env.openingStock(itemId, 10, 800000);
    final custId = await env.master.saveCustomer(CustomerInput(code: 'C-001', name: 'PT Pelanggan', phone: '0812', creditLimit: 3000000), env.admin);
    // Melebihi batas kredit ditolak.
    await expectLater(env.sales.createSale(SaleRequest(
      lines: [SaleLineRequest(itemId: itemId, unitId: env.unitPcsId, qty: 4, price: 1000000)],
      customerId: custId, tenders: [Tender(method: PaymentMethods.credit, amount: 4000000)],
    ), env.admin), throwsA(isA<ValidationException>()));
    // Kredit tanpa pelanggan ditolak.
    await expectLater(env.sales.createSale(SaleRequest(
      lines: [SaleLineRequest(itemId: itemId, unitId: env.unitPcsId, qty: 1, price: 1000000)],
      tenders: [Tender(method: PaymentMethods.credit, amount: 1000000)],
    ), env.admin), throwsA(isA<ValidationException>()));
    final res = await env.sales.createSale(SaleRequest(
      lines: [SaleLineRequest(itemId: itemId, unitId: env.unitPcsId, qty: 3, price: 1000000)],
      customerId: custId, tenders: [Tender(method: PaymentMethods.cash, amount: 500000), Tender(method: PaymentMethods.credit, amount: 2500000)],
    ), env.admin);
    expect(res['due'], 2500000);
    expect(res['paid'], 500000);
    var customer = (await env.master.listCustomers(search: 'C-001')).first;
    expect(customer['receivable_balance'], 2500000);
    await env.assertBalanced();
    // Terima pembayaran sebagian via bank.
    final pay = await env.master.receiveCustomerPayment(customerId: custId, amount: 1000000, accountCode: AccountCodes.bank, note: 'cicilan', actor: env.admin);
    expect(pay['number'], startsWith('PAY-'));
    customer = (await env.master.listCustomers(search: 'C-001')).first;
    expect(customer['receivable_balance'], 1500000);
    await expectLater(env.master.receiveCustomerPayment(customerId: custId, amount: 2000000, accountCode: AccountCodes.cash, actor: env.admin), throwsA(isA<ValidationException>()));
    await env.assertBalanced();
    final ar = await env.reports.buildReport('ar');
    expect(ar.footer, contains('15.000'));
    final bankAcc = await env.accounting.accountByCode(env.appDb.db, AccountCodes.bank);
    final ledger = await env.reports.buildReport('ledger', from: '2000-01-01', to: '2099-12-31', accountId: bankAcc['id'] as int);
    expect(ledger.rows.last.last, '10000.00');
    final history = await env.master.customerHistory(custId);
    expect((history['payments'] as List).length, 1);
    expect((history['sales'] as List).length, 1);
  });

  test('pembelian kredit, pembayaran hutang, retur pembelian, dan pembelian tunai', () async {
    final itemId = await env.createItem(code: 'B1', name: 'Item B', sell: 700000, buy: 500000);
    final supId = await env.master.saveSupplier(SupplierInput(code: 'S-001', name: 'PT Supplier', phone: '021'), env.admin);
    final res = await env.purchase.createPurchase(PurchaseRequest(
      lines: [PurchaseLineRequest(itemId: itemId, unitId: env.unitPcsId, qty: 10, price: 500000)],
      supplierId: supId, paymentType: 'credit', paidAmount: 1000000, taxRateBp: 1100, accountCode: AccountCodes.cash,
    ), env.admin);
    // subtotal 5.000.000; tax 550.000; total 5.550.000; paid 1.000.000; due 4.550.000
    expect(res['total'], 5550000);
    expect(res['due'], 4550000);
    expect(res['paid'], 1000000);
    expect((await env.stock(itemId))['qty'], 10);
    expect((await env.stock(itemId))['avg_cost'], 500000);
    var sup = (await env.master.listSuppliers(search: 'S-001')).first;
    expect(sup['payable_balance'], 4550000);
    await env.assertBalanced();
    // Bayar hutang.
    await env.purchase.payPurchase(purchaseId: res['id'] as int, amount: 1550000, accountCode: AccountCodes.bank, reference: 'TRX1', actor: env.admin);
    sup = (await env.master.listSuppliers(search: 'S-001')).first;
    expect(sup['payable_balance'], 3000000);
    await expectLater(env.purchase.payPurchase(purchaseId: res['id'] as int, amount: 99999999, accountCode: AccountCodes.cash, actor: env.admin), throwsA(isA<ValidationException>()));
    // Retur 2 PCS: net 1.000.000 + tax 110.000 = 1.110.000, mengurangi hutang.
    final detail = (await env.purchase.purchaseDetail(res['id'] as int))!;
    final pd = (detail['details'] as List).cast<Map<String, dynamic>>().first;
    final ret = await env.purchase.returnPurchase(purchaseId: res['id'] as int, items: [ReturnItemInput(saleDetailId: pd['id'] as int, qty: 2)], accountCode: AccountCodes.cash, note: 'cacat', actor: env.admin);
    expect(ret['total'], 1110000);
    expect(ret['ap_reduction'], 1110000);
    expect(ret['cash_refund'], 0);
    expect((await env.stock(itemId))['qty'], 8);
    sup = (await env.master.listSuppliers(search: 'S-001')).first;
    expect(sup['payable_balance'], 1890000);
    final pAfter = (await env.purchase.purchaseDetail(res['id'] as int))!['purchase'] as Map<String, dynamic>;
    expect(pAfter['due'], 1890000);
    // Pembelian yang sudah dibayar sebagian tidak dapat dibatalkan.
    await expectLater(env.purchase.cancelPurchase(res['id'] as int, 'batal', env.admin), throwsA(isA<ValidationException>()));
    await env.assertBalanced();
    // Pembelian tunai 1 BOX = 12 PCS @ 9.000.000 (biaya per PCS 750.000) → avg cost berubah.
    final cashBuy = await env.purchase.createPurchase(PurchaseRequest(
      lines: [PurchaseLineRequest(itemId: itemId, unitId: env.unitBoxId, qty: 1, price: 9000000)],
      supplierId: supId, paymentType: 'cash', paidAmount: 9000000, accountCode: AccountCodes.cash,
    ), env.admin);
    expect(cashBuy['due'], 0);
    final st = await env.stock(itemId);
    expect(st['qty'], 20);
    // avg = (8*500.000 + 12*750.000)/20 = 650.000
    expect(st['avg_cost'], 650000);
    // Batalkan pembelian tunai → stok & jurnal kembali.
    await env.purchase.cancelPurchase(cashBuy['id'] as int, 'batal beli', env.admin);
    expect((await env.stock(itemId))['qty'], 8);
    await env.assertBalanced();
  });

  test('Sales Order & Purchase Order: status, partial fulfillment, dan validasi sisa', () async {
    final itemId = await env.createItem(code: 'C1', name: 'Item C', sell: 1000000, buy: 600000);
    await env.openingStock(itemId, 100, 600000);
    final custId = await env.master.saveCustomer(CustomerInput(code: 'C-002', name: 'CV Maju'), env.admin);
    final soId = await env.orders.saveSalesOrder(req: OrderRequest(
      partnerId: custId, taxRateBp: 0,
      lines: [OrderLineRequest(itemId: itemId, unitId: env.unitPcsId, qty: 10, price: 1000000, discount: 0)],
    ), actor: env.admin);
    await env.orders.setSalesOrderStatus(soId, SalesOrderStatus.pending, env.admin);
    await env.orders.setSalesOrderStatus(soId, SalesOrderStatus.approved, env.admin);
    await env.orders.setSalesOrderStatus(soId, SalesOrderStatus.processing, env.admin);
    var order = (await env.orders.salesOrderDetail(soId))!;
    final od = (order['details'] as List).first as Map<String, dynamic>;
    final sale1 = await env.sales.createSale(SaleRequest(
      customerId: custId, saleOrderId: soId,
      lines: [SaleLineRequest(itemId: itemId, unitId: env.unitPcsId, qty: 6, price: 1000000, orderDetailId: od['id'] as int)],
      tenders: [Tender(method: PaymentMethods.cash, amount: 6000000)],
    ), env.admin);
    expect(sale1['total'], 6000000);
    order = (await env.orders.salesOrderDetail(soId))!;
    expect(order['order']['status'], SalesOrderStatus.partial);
    expect((order['details'] as List).first['fulfilled_qty'], 6);
    expect((await env.sales.listSales()).first['sale_order_id'], soId);
    // Melebihi sisa pesanan ditolak atomik.
    await expectLater(env.sales.createSale(SaleRequest(
      customerId: custId,
      lines: [SaleLineRequest(itemId: itemId, unitId: env.unitPcsId, qty: 5, price: 1000000, orderDetailId: od['id'] as int)],
      tenders: [Tender(method: PaymentMethods.cash, amount: 5000000)],
    ), env.admin), throwsA(isA<ValidationException>()));
    expect((await env.stock(itemId))['qty'], 94);
    final sale2 = await env.sales.createSale(SaleRequest(
      customerId: custId,
      lines: [SaleLineRequest(itemId: itemId, unitId: env.unitPcsId, qty: 4, price: 1000000, orderDetailId: od['id'] as int)],
      tenders: [Tender(method: PaymentMethods.cash, amount: 4000000)],
    ), env.admin);
    expect(sale2['total'], 4000000);
    order = (await env.orders.salesOrderDetail(soId))!;
    expect(order['order']['status'], SalesOrderStatus.completed);
    expect((order['details'] as List).first['fulfilled_qty'], 10);
    // PO: 10 unit, terima 7 lalu 3.
    final supId = await env.master.saveSupplier(SupplierInput(code: 'S-002', name: 'PT Kirim'), env.admin);
    final poId = await env.orders.savePurchaseOrder(req: OrderRequest(
      partnerId: supId, lines: [OrderLineRequest(itemId: itemId, unitId: env.unitPcsId, qty: 10, price: 600000)],
    ), actor: env.admin);
    await env.orders.setPurchaseOrderStatus(poId, PurchaseOrderStatus.pending, env.admin);
    await env.orders.setPurchaseOrderStatus(poId, PurchaseOrderStatus.approved, env.admin);
    await env.orders.setPurchaseOrderStatus(poId, PurchaseOrderStatus.sent, env.admin);
    final po = (await env.orders.purchaseOrderDetail(poId))!;
    final pod = (po['details'] as List).first as Map<String, dynamic>;
    await env.purchase.createPurchase(PurchaseRequest(
      supplierId: supId, paymentType: 'cash', paidAmount: 4200000, purchaseOrderId: poId,
      lines: [PurchaseLineRequest(itemId: itemId, unitId: env.unitPcsId, qty: 7, price: 600000, orderDetailId: pod['id'] as int)],
    ), env.admin);
    var po2 = (await env.orders.purchaseOrderDetail(poId))!;
    expect(po2['order']['status'], PurchaseOrderStatus.partial);
    expect((po2['details'] as List).first['received_qty'], 7);
    expect((await env.stock(itemId))['qty'], 97);
    await env.purchase.createPurchase(PurchaseRequest(
      supplierId: supId, paymentType: 'cash', paidAmount: 1800000,
      lines: [PurchaseLineRequest(itemId: itemId, unitId: env.unitPcsId, qty: 3, price: 600000, orderDetailId: pod['id'] as int)],
    ), env.admin);
    po2 = (await env.orders.purchaseOrderDetail(poId))!;
    expect(po2['order']['status'], PurchaseOrderStatus.completed);
    expect((po2['details'] as List).first['received_qty'], 10);
    await env.assertBalanced();
  });

  test('stok opname, kartu stok, dan jurnal penyesuaian', () async {
    final itemId = await env.createItem(code: 'D1', name: 'Item D', sell: 1000000, buy: 400000, minStock: 5);
    await env.openingStock(itemId, 20, 400000);
    // Opname: sistem 20, fisik 17 → keluar 3.
    final no = await env.inventory.postAdjustment(StockAdjustmentRequest(
      type: AdjustmentTypes.opname, date: Dates.dateTime(Dates.now()), note: 'opname akhir bulan',
      lines: [StockAdjustmentInput(itemId: itemId, itemName: 'Item D', unitId: env.unitPcsId, unitName: 'PCS', conversion: 1, qty: 0, countedQty: 17)],
    ), env.admin);
    expect(no, startsWith('OPN-'));
    expect((await env.stock(itemId))['qty'], 17);
    // Barang rusak 2.
    await env.inventory.postAdjustment(StockAdjustmentRequest(
      type: AdjustmentTypes.damaged, date: Dates.dateTime(Dates.now()), reference: 'RUSAK-1',
      lines: [StockAdjustmentInput(itemId: itemId, itemName: 'Item D', unitId: env.unitPcsId, unitName: 'PCS', conversion: 1, qty: 2)],
    ), env.admin);
    expect((await env.stock(itemId))['qty'], 15);
    final movs = await env.inventory.stockMovements(itemId: itemId);
    expect(movs.length, 3);
    expect(movs.last['balance'], 15);
    expect(movs.last['qty_out'], 2);
    expect(movs.last['cost_per_base'], 400000);
    final serialized = jsonEncode(movs.map((m) => {'no': m['document_no'], 'no_': null}).toList());
    expect(serialized, contains('OPN-'));
    final opnames = await env.appDb.db.query('stock_opnames');
    expect(opnames.length, 1);
    final adj = await env.inventory.adjustments();
    expect(adj.length, 3);
    await env.assertBalanced();
    // Stok menipis/habis terdeteksi.
    final low = await env.inventory.lowStock();
    expect(low.any((e) => e['item_id'] == itemId), isFalse);
    await env.inventory.postAdjustment(StockAdjustmentRequest(
      type: AdjustmentTypes.lost, date: Dates.dateTime(Dates.now()),
      lines: [StockAdjustmentInput(itemId: itemId, itemName: 'Item D', unitId: env.unitPcsId, unitName: 'PCS', conversion: 1, qty: 15)],
    ), env.admin);
    final low2 = await env.inventory.lowStock();
    expect(low2.any((e) => e['item_id'] == itemId && e['is_out'] == true), isTrue);
    await env.assertBalanced();
  });

  test('paket/bundle mengurangi stok komponen; jasa tidak mengurangi stok', () async {
    final compA = await env.createItem(code: 'K1', name: 'Kopi', sell: 500000, buy: 300000);
    final compB = await env.createItem(code: 'K2', name: 'Susu', sell: 400000, buy: 250000);
    await env.openingStock(compA, 10, 300000);
    await env.openingStock(compB, 20, 250000);
    final bundleId = await env.master.saveItem(ItemInput(
      code: 'PAKET1', name: 'Paket Kopi Susu', itemTypeId: env.typeBundleId, unitId: env.unitPcsId, sellPrice: 800000,
      components: [ItemComponentInput(componentItemId: compA, qty: 1), ItemComponentInput(componentItemId: compB, qty: 2)],
    ), env.admin);
    final serviceId = await env.master.saveItem(ItemInput(code: 'JASA1', name: 'Jasa Racik', itemTypeId: env.typeServiceId, unitId: env.unitPcsId, sellPrice: 200000), env.admin);
    final res = await env.sales.createSale(SaleRequest(
      lines: [
        SaleLineRequest(itemId: bundleId, unitId: env.unitPcsId, qty: 3, price: 800000),
        SaleLineRequest(itemId: serviceId, unitId: env.unitPcsId, qty: 1, price: 200000),
      ],
      tenders: [Tender(method: PaymentMethods.cash, amount: 2600000)],
    ), env.admin);
    expect(res['total'], 2600000);
    expect((await env.stock(compA))['qty'], 7);
    expect((await env.stock(compB))['qty'], 14);
    final detail = (await env.sales.saleDetail(res['id'] as int))!;
    final bd = (detail['details'] as List).cast<Map<String, dynamic>>().firstWhere((d) => d['item_id'] == bundleId);
    expect(bd['cogs'], 3 * (300000 + 2 * 250000));
    await env.assertBalanced();
    // Retur 1 paket mengembalikan komponen.
    await env.sales.returnSale(saleId: res['id'] as int, items: [ReturnItemInput(saleDetailId: bd['id'] as int, qty: 1)], accountCode: AccountCodes.cash, actor: env.admin);
    expect((await env.stock(compA))['qty'], 8);
    expect((await env.stock(compB))['qty'], 16);
    await env.assertBalanced();
  });

  test('backup dan restore lengkap: snapshot SQLite + data pendukung, validasi, dan rollback', () async {
    final itemId = await env.createItem(code: 'A1', name: 'Sebelum Backup');
    await env.openingStock(itemId, 5, 800000);
    final dataDir = Directory(env.paths.imagesDir(env.info.id));
    await dataDir.create(recursive: true);
    await File('${dataDir.path}/logo_test.txt').writeAsString('gambar-pendukung');
    final bak = await env.backup.backup(env.info, type: 'manual');
    expect(File(bak.path).existsSync(), isTrue);
    expect(bak.path.endsWith('.acaposbak'), isTrue);
    expect(bak.sizeBytes, greaterThan(0));
    final validation = await env.backup.validateBackupFile(bak.path);
    expect(validation.valid, isTrue, reason: validation.message);
    expect(validation.dataFiles.containsKey('images/logo_test.txt'), isTrue);
    // Ubah data setelah backup.
    await env.master.saveItem(ItemInput(code: 'A2', name: 'Sesudah Backup', itemTypeId: env.typeInventoryId, unitId: env.unitPcsId), env.admin);
    expect((await env.master.listItems()).length, 2);
    // Restore ke database aktif.
    final result = await env.backup.restoreArchive(
      backupPath: bak.path, target: env.info, wasActive: true,
      closeDb: env.appDb.close, reopenDb: () => env.appDb.open(env.info.path), actor: env.admin,
    );
    expect(result.message, contains('berhasil'));
    expect(File(result.backupPreRestore).existsSync(), isTrue);
    final items = await env.master.listItems();
    expect(items.length, 1);
    expect(items.first['code'], 'A1');
    expect((await env.stock(itemId))['qty'], 5);
    expect(File('${dataDir.path}/logo_test.txt').readAsStringSync(), 'gambar-pendukung');
    expect((await env.accounting.accounts()).isNotEmpty, isTrue);
    final logs = await env.backup.logs();
    expect(logs.any((l) => l['type'] == 'restore'), isTrue);
    await env.assertBalanced();
    // File rusak ditolak.
    final badFile = File('${env.paths.tempDir}/rusak.acaposbak')..writeAsStringSync('bukan backup');
    final bad = await env.backup.validateBackupFile(badFile.path);
    expect(bad.valid, isFalse);
  });

  test('ekspor PDF/Excel, laporan laba rugi & arus kas, serta audit log', () async {
    final itemId = await env.createItem();
    await env.openingStock(itemId, 10, 800000);
    await env.sales.createSale(SaleRequest(
      lines: [SaleLineRequest(itemId: itemId, unitId: env.unitPcsId, qty: 2, price: 1000000)],
      tenders: [Tender(method: PaymentMethods.cash, amount: 2000000)],
    ), env.admin);
    for (final type in kReportTypes.keys) {
      final table = await env.reports.buildReport(type, from: Dates.date(Dates.startOfMonth(Dates.now())), to: Dates.today());
      expect(table.columns.isNotEmpty, isTrue, reason: type);
      if (type == 'ledger') continue;
      final xlsx = ExportService.reportExcel(table);
      expect(xlsx.length, greaterThan(100), reason: 'Excel $type');
      final rows = ExportService.parseExcelRows(xlsx);
      expect(rows.first.first, table.title, reason: 'Judul Excel $type');
    }
    final profit = await env.reports.buildReport('profit', from: '2000-01-01', to: '2099-12-31');
    expect(profit.footer, contains('4.000')); // laba kotor = 2.000.000 - 1.600.000 = 400.000
    final cf = await env.reports.buildReport('cash_flow', from: '2000-01-01', to: '2099-12-31');
    expect(cf.footer, contains('20.000')); // kas akhir 2.000.000
    final csv = ExportService.reportExcel(await env.reports.buildReport('sales', from: '2000-01-01', to: '2099-12-31'));
    expect(ExportService.parseExcelRows(csv).any((r) => r.first.startsWith('INV-')), isTrue);
    final pdf = await ExportService.reportPdf(await env.reports.buildReport('income_statement', from: '2000-01-01', to: '2099-12-31'), companyName: 'Toko Uji');
    expect(latin1.decode(pdf.sublist(0, 4)), '%PDF');
    final audits = await env.auth.auditLogs();
    expect(audits.any((a) => a['action'] == 'sale.created'), isTrue);
    expect(audits.any((a) => a['action'] == 'inventory.adjusted'), isTrue);
    final dash = await env.reports.dashboard(from: Dates.today(), to: Dates.today());
    expect(dash['sales_total'], 2000000);
    expect(dash['gross_profit'], 400000);
    expect(dash['stock_qty'], 8);
    expect((dash['chart'] as List).length, 1);
  });
}

bool _containsSeq(Uint8List data, List<int> seq) {
  for (var i = 0; i + seq.length <= data.length; i++) {
    var ok = true;
    for (var j = 0; j < seq.length; j++) {
      if (data[i + j] != seq[j]) { ok = false; break; }
    }
    if (ok) return true;
  }
  return false;
}
