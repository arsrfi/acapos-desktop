/// Konstanta global ACAPOS.
library;

const String kAppName = 'ACAPOS';
const String kAppLongName = 'Advanced Cashier & Accounting Point of Sales';
const String kAppVersion = '1.0.0';
const int kSchemaVersion = 1;

/// Semua nilai uang disimpan dalam satuan sen (integer). Qty dalam satuan dasar (integer).
/// Pajak/diskon persentase disimpan dalam basis poin (1% = 100 bp).
const int kBpDivisor = 10000;

abstract class AccountCodes {
  static const cash = '1001';
  static const bank = '1002';
  static const receivable = '1201';
  static const inventory = '1301';
  static const taxIn = '1401';
  static const payable = '2001';
  static const taxOut = '2101';
  static const capital = '3001';
  static const retainedEarnings = '3101';
  static const sales = '4001';
  static const salesReturn = '4101';
  static const otherIncome = '4201';
  static const cogs = '5001';
  static const operatingExpense = '6001';
  static const electricityExpense = '6002';
  static const salaryExpense = '6003';
}

class Permissions {
  static const all = <String, String>{
    'dashboard.view': 'Lihat dashboard',
    'pos.use': 'Gunakan kasir (POS)',
    'sales.view': 'Lihat penjualan',
    'sales.view_all': 'Lihat semua penjualan',
    'sales.create': 'Buat penjualan',
    'sales.cancel': 'Batalkan penjualan',
    'sales.return': 'Retur penjualan',
    'sales.discount': 'Beri diskon penjualan',
    'sales.reprint': 'Cetak ulang struk',
    'sales.shift': 'Buka/tutup shift kasir',
    'purchase.view': 'Lihat pembelian',
    'purchase.create': 'Buat pembelian',
    'purchase.edit': 'Ubah draft pembelian',
    'purchase.cancel': 'Batalkan pembelian',
    'purchase.payment': 'Bayar hutang pembelian',
    'purchase.return': 'Retur pembelian',
    'item.view': 'Lihat item',
    'item.manage': 'Kelola item',
    'master.manage': 'Kelola jenis, merk, satuan',
    'inventory.view': 'Lihat stok',
    'inventory.adjust': 'Sesuaikan stok',
    'stockcard.view': 'Lihat kartu stok',
    'customer.view': 'Lihat pelanggan',
    'customer.manage': 'Kelola pelanggan',
    'customer.payment': 'Terima pembayaran piutang',
    'supplier.view': 'Lihat supplier',
    'supplier.manage': 'Kelola supplier',
    'supplier.payment': 'Bayar hutang supplier',
    'so.view': 'Lihat sales order',
    'so.manage': 'Kelola sales order',
    'po.view': 'Lihat purchase order',
    'po.manage': 'Kelola purchase order',
    'accounting.view': 'Lihat akuntansi',
    'accounting.post': 'Posting jurnal',
    'accounting.manage': 'Kelola chart of accounts',
    'report.view': 'Lihat laporan',
    'report.export': 'Ekspor laporan',
    'user.manage': 'Kelola pengguna',
    'role.manage': 'Kelola role & permission',
    'settings.manage': 'Kelola pengaturan',
    'printer.manage': 'Kelola printer',
    'backup.manage': 'Backup & restore',
    'audit.view': 'Lihat audit log',
    'database.manage': 'Kelola database',
    'portal.view': 'Portal pelanggan',
  };

  static const superadmin = 'Superadmin';
  static const kasir = 'Kasir';
  static const manager = 'Manager';
  static const pelanggan = 'Pelanggan';

  static const roles = [superadmin, kasir, manager, pelanggan];

  static Set<String> defaultsFor(String role) {
    switch (role) {
      case superadmin:
        return all.keys.toSet();
      case manager:
        return {
          'dashboard.view', 'pos.use', 'sales.view', 'sales.view_all', 'sales.create',
          'sales.cancel', 'sales.return', 'sales.discount', 'sales.reprint', 'sales.shift',
          'purchase.view', 'purchase.create', 'purchase.edit', 'purchase.cancel',
          'purchase.payment', 'purchase.return', 'item.view', 'item.manage', 'master.manage',
          'inventory.view', 'inventory.adjust', 'stockcard.view', 'customer.view',
          'customer.manage', 'customer.payment', 'supplier.view', 'supplier.manage',
          'supplier.payment', 'so.view', 'so.manage', 'po.view', 'po.manage',
          'accounting.view', 'accounting.post', 'report.view', 'report.export', 'audit.view',
        };
      case kasir:
        return {
          'dashboard.view', 'pos.use', 'sales.view', 'sales.create', 'sales.reprint',
          'sales.shift', 'item.view', 'inventory.view', 'customer.view', 'so.view',
          'report.view', 'printer.manage',
        };
      case pelanggan:
        return {'portal.view'};
      default:
        return {};
    }
  }
}

class PaymentMethods {
  static const cash = 'cash';
  static const transfer = 'transfer';
  static const qris = 'qris';
  static const debit = 'debit';
  static const credit = 'credit';
  static const ewallet = 'ewallet';

  static const all = <String, String>{
    cash: 'Tunai',
    transfer: 'Transfer Bank',
    qris: 'QRIS',
    debit: 'Kartu Debit',
    credit: 'Kredit / Piutang',
    ewallet: 'E-Wallet',
  };

  static const nonCredit = [cash, transfer, qris, debit, ewallet];

  static String label(String method) => all[method] ?? method;

  /// Akun kas/bank untuk metode pembayaran.
  static String accountCode(String method) => method == cash ? AccountCodes.cash : AccountCodes.bank;
}

class StockEffects {
  static const inventory = 'inventory';
  static const nonInventory = 'non_inventory';
  static const service = 'service';
  static const bundle = 'bundle';

  static const labels = <String, String>{
    inventory: 'Barang Persediaan',
    nonInventory: 'Barang Non-Persediaan',
    service: 'Jasa',
    bundle: 'Paket / Bundle',
  };
}

class AdjustmentTypes {
  static const opening = 'opening';
  static const correction = 'correction';
  static const found = 'found';
  static const damaged = 'damaged';
  static const lost = 'lost';
  static const opname = 'opname';

  static const labels = <String, String>{
    opening: 'Stok Awal',
    correction: 'Koreksi Stok',
    found: 'Barang Ditemukan',
    damaged: 'Barang Rusak',
    lost: 'Barang Hilang',
    opname: 'Hasil Stok Opname',
  };
}

enum StockMoveType {
  opening('opening', 'Stok Awal'),
  purchase('purchase', 'Pembelian'),
  sale('sale', 'Penjualan'),
  saleReturn('sale_return', 'Retur Penjualan'),
  saleCancel('sale_cancel', 'Pembatalan Penjualan'),
  purchaseReturn('purchase_return', 'Retur Pembelian'),
  purchaseCancel('purchase_cancel', 'Pembatalan Pembelian'),
  adjustment('adjustment', 'Penyesuaian'),
  opname('opname', 'Stok Opname');

  const StockMoveType(this.code, this.label);
  final String code;
  final String label;

  static String labelOf(String code) =>
      StockMoveType.values.where((e) => e.code == code).map((e) => e.label).firstOrNull ?? code;
}

class SalesOrderStatus {
  static const draft = 'draft';
  static const pending = 'pending';
  static const approved = 'approved';
  static const processing = 'processing';
  static const partial = 'partial';
  static const completed = 'completed';
  static const cancelled = 'cancelled';

  static const labels = <String, String>{
    draft: 'Draft',
    pending: 'Menunggu Persetujuan',
    approved: 'Disetujui',
    processing: 'Diproses',
    partial: 'Sebagian Dipenuhi',
    completed: 'Selesai',
    cancelled: 'Dibatalkan',
  };
}

class PurchaseOrderStatus {
  static const draft = 'draft';
  static const pending = 'pending';
  static const approved = 'approved';
  static const sent = 'sent';
  static const partial = 'partial';
  static const completed = 'completed';
  static const cancelled = 'cancelled';

  static const labels = <String, String>{
    draft: 'Draft',
    pending: 'Menunggu Persetujuan',
    approved: 'Disetujui',
    sent: 'Dikirim ke Supplier',
    partial: 'Sebagian Diterima',
    completed: 'Selesai',
    cancelled: 'Dibatalkan',
  };
}
