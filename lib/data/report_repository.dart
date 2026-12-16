import '../core/database.dart';
import '../core/formatters.dart';
import '../domain/models.dart';
import 'inventory_repository.dart';

const Map<String, String> kReportTypes = {
  'sales': 'Laporan Penjualan',
  'purchases': 'Laporan Pembelian',
  'profit': 'Analisis Keuntungan per Item',
  'inventory': 'Nilai Persediaan',
  'stock_min': 'Stok Menipis & Habis',
  'ar': 'Laporan Piutang Pelanggan',
  'ap': 'Laporan Hutang Supplier',
  'journal': 'Jurnal Umum',
  'ledger': 'Buku Besar',
  'trial_balance': 'Neraca Saldo',
  'income_statement': 'Laporan Laba Rugi',
  'balance_sheet': 'Neraca',
  'cash_flow': 'Laporan Arus Kas',
  'revenue_recap': 'Rekap Pendapatan',
  'expense_recap': 'Rekap Biaya',
};

const Set<String> kAccountingReports = {
  'ar', 'ap', 'journal', 'ledger', 'trial_balance', 'income_statement', 'balance_sheet',
  'cash_flow', 'revenue_recap', 'expense_recap', 'inventory', 'purchases', 'profit',
};

/// Laporan operasional dan akuntansi. Semua angka berasal dari jurnal & transaksi aktual.
class ReportRepository {
  ReportRepository(this.appDb, this.inventory);
  final AppDatabase appDb;
  final InventoryRepository inventory;

  Future<Map<String, dynamic>> dashboard({required String from, required String to}) async {
    final db = appDb.db;
    Future<int> scalar(String sql, [List<Object?>? args]) async {
      final r = await db.rawQuery(sql, args);
      return ((r.first.values.first as num?) ?? 0).toInt();
    }

    final salesTotal = await scalar("SELECT COALESCE(SUM(total), 0) FROM sales WHERE status = 'posted' AND date(date) BETWEEN ? AND ?", [from, to]);
    final salesNet = await scalar("SELECT COALESCE(SUM(total - tax - extra_fee), 0) FROM sales WHERE status = 'posted' AND date(date) BETWEEN ? AND ?", [from, to]);
    final purchasesTotal = await scalar("SELECT COALESCE(SUM(total), 0) FROM purchases WHERE status = 'posted' AND date(date) BETWEEN ? AND ?", [from, to]);
    final cogs = await scalar('''
      SELECT COALESCE(SUM(d.cogs), 0) FROM sales_details d JOIN sales s ON s.id = d.sale_id
      WHERE s.status = 'posted' AND date(s.date) BETWEEN ? AND ?
    ''', [from, to]);
    final salesCount = await scalar("SELECT COUNT(*) FROM sales WHERE status = 'posted' AND date(date) BETWEEN ? AND ?", [from, to]);
    final purchaseCount = await scalar("SELECT COUNT(*) FROM purchases WHERE status = 'posted' AND date(date) BETWEEN ? AND ?", [from, to]);
    final itemCount = await scalar('SELECT COUNT(*) FROM items WHERE is_active = 1');
    final customerCount = await scalar('SELECT COUNT(*) FROM customers WHERE is_active = 1');
    final supplierCount = await scalar('SELECT COUNT(*) FROM suppliers WHERE is_active = 1');
    final stockQty = await scalar("SELECT COALESCE(SUM(sb.qty), 0) FROM stock_balances sb JOIN items i ON i.id = sb.item_id JOIN item_types t ON t.id = i.item_type_id WHERE i.is_active = 1 AND t.stock_effect = 'inventory'");
    final stockValue = await scalar("SELECT COALESCE(SUM(sb.qty * sb.avg_cost), 0) FROM stock_balances sb JOIN items i ON i.id = sb.item_id JOIN item_types t ON t.id = i.item_type_id WHERE i.is_active = 1 AND t.stock_effect = 'inventory'");
    final receivable = await scalar('SELECT COALESCE(SUM(receivable_balance), 0) FROM customers');
    final payable = await scalar('SELECT COALESCE(SUM(payable_balance), 0) FROM suppliers');
    final lowStock = await inventory.lowStock();
    final outStock = lowStock.where((e) => e['is_out'] as bool).toList();
    final recentSales = (await db.rawQuery("SELECT * FROM sales WHERE status = 'posted' ORDER BY date DESC, id DESC LIMIT 8")).map((e) => Map<String, dynamic>.from(e)).toList();
    final recentPurchases = (await db.rawQuery("SELECT * FROM purchases WHERE status = 'posted' ORDER BY date DESC, id DESC LIMIT 8")).map((e) => Map<String, dynamic>.from(e)).toList();
    // Deret tanggal lengkap dihitung di Dart (lebih andal untuk rentang panjang).
    final start = DateTime.tryParse(from) ?? Dates.startOfDay(Dates.now());
    final end = DateTime.tryParse(to) ?? Dates.startOfDay(Dates.now());
    final mapRows = await db.rawQuery('''
      SELECT date(s.date) AS day, SUM(s.total) AS sales,
        (SELECT COALESCE(SUM(p.total), 0) FROM purchases p WHERE p.status = 'posted' AND date(p.date) = date(s.date)) AS purchases
      FROM sales s WHERE s.status = 'posted' AND date(s.date) BETWEEN ? AND ? GROUP BY date(s.date)
    ''', [from, to]);
    final profitRows = await db.rawQuery('''
      SELECT date(s.date) AS day, SUM(d.total - d.cogs) AS profit FROM sales_details d JOIN sales s ON s.id = d.sale_id
      WHERE s.status = 'posted' AND date(s.date) BETWEEN ? AND ? GROUP BY date(s.date)
    ''', [from, to]);
    final salesByDay = {for (final r in mapRows) r['day'].toString(): (r['sales'] as num).toInt()};
    final purchasesByDay = {for (final r in mapRows) r['day'].toString(): (r['purchases'] as num).toInt()};
    final profitByDay = {for (final r in profitRows) r['day'].toString(): (r['profit'] as num).toInt()};
    final chartData = <Map<String, dynamic>>[];
    var cursor = Dates.startOfDay(start);
    final last = Dates.startOfDay(end);
    while (!cursor.isAfter(last) && chartData.length < 62) {
      final ds = Dates.date(cursor);
      chartData.add({'day': ds, 'sales': salesByDay[ds] ?? 0, 'purchases': purchasesByDay[ds] ?? 0, 'profit': profitByDay[ds] ?? 0});
      cursor = cursor.add(const Duration(days: 1));
    }
    return {
      'sales_total': salesTotal, 'sales_net': salesNet, 'purchases_total': purchasesTotal,
      'gross_profit': salesNet - cogs, 'cogs': cogs, 'sales_count': salesCount, 'purchase_count': purchaseCount,
      'item_count': itemCount, 'customer_count': customerCount, 'supplier_count': supplierCount,
      'stock_qty': stockQty, 'stock_value': stockValue, 'receivable': receivable, 'payable': payable,
      'low_stock': lowStock, 'out_stock': outStock, 'low_stock_count': lowStock.length, 'out_stock_count': outStock.length,
      'recent_sales': recentSales, 'recent_purchases': recentPurchases, 'chart': chartData,
      'from': from, 'to': to,
    };
  }

  Future<Map<String, dynamic>> _signedBalances({String? from, String? to}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (from != null) { where.add('date(j.date) >= ?'); args.add(from); }
    if (to != null) { where.add('date(j.date) <= ?'); args.add(to); }
    final filter = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    final rows = await appDb.db.rawQuery('''
      SELECT a.id, a.code, a.name, a.type, a.category, a.normal_balance, a.is_cash,
             COALESCE(jd.debit, 0) AS debit, COALESCE(jd.credit, 0) AS credit
      FROM accounts a LEFT JOIN (
        SELECT jd.account_id, SUM(jd.debit) AS debit, SUM(jd.credit) AS credit
        FROM journal_details jd JOIN journals j ON j.id = jd.journal_id
        $filter GROUP BY jd.account_id
      ) jd ON jd.account_id = a.id
      ORDER BY a.code
    ''', args);
    final accounts = rows.map((r) {
      final m = Map<String, dynamic>.from(r);
      m['debit'] = (m['debit'] as num).toInt();
      m['credit'] = (m['credit'] as num).toInt();
      m['net_debit'] = (m['debit'] as int) - (m['credit'] as int);
      return m;
    }).toList();
    var totalDebit = 0, totalCredit = 0;
    for (final a in accounts) {
      totalDebit += a['debit'] as int;
      totalCredit += a['credit'] as int;
    }
    return {'accounts': accounts, 'total_debit': totalDebit, 'total_credit': totalCredit};
  }

  Future<ReportTable> buildReport(String type, {String? from, String? to, int? accountId, int? itemId}) async {
    final f = from ?? Dates.date(Dates.startOfMonth(Dates.now()));
    final t = to ?? Dates.today();
    final subtitle = 'Periode ${Dates.displayStr(f)} s/d ${Dates.displayStr(t)}';
    switch (type) {
      case 'sales':
        return _salesReport(f, t, subtitle);
      case 'purchases':
        return _purchasesReport(f, t, subtitle);
      case 'profit':
        return _profitReport(f, t, subtitle);
      case 'inventory':
        return _inventoryReport(subtitle);
      case 'stock_min':
        return _stockMinReport();
      case 'journal':
        return _journalReport(f, t, subtitle);
      case 'ledger':
        return _ledgerReport(accountId, f, t, subtitle);
      case 'trial_balance':
        return _trialBalance(f, t, subtitle);
      case 'income_statement':
        return _incomeStatement(f, t, subtitle);
      case 'balance_sheet':
        return _balanceSheet(t);
      case 'cash_flow':
        return _cashFlow(f, t, subtitle);
      case 'ar':
        return _receivablesReport();
      case 'ap':
        return _payablesReport();
      case 'revenue_recap':
        return _recapReport(true, f, t, subtitle);
      case 'expense_recap':
        return _recapReport(false, f, t, subtitle);
      default:
        return _salesReport(f, t, subtitle);
    }
  }

  Future<ReportTable> _salesReport(String f, String t, String subtitle) async {
    final rows = await appDb.db.rawQuery('''
      SELECT number, date, customer_name, cashier_name, total, paid, due, status FROM sales
      WHERE date(date) BETWEEN ? AND ? ORDER BY date, id
    ''', [f, t]);
    var total = 0, paid = 0, due = 0;
    final data = <List<String>>[];
    for (final r in rows) {
      final isPosted = r['status'] == 'posted';
      total += isPosted ? r['total'] as int : 0;
      paid += isPosted ? r['paid'] as int : 0;
      due += isPosted ? r['due'] as int : 0;
      data.add([
        r['number'].toString(), Dates.displayStr(r['date'].toString()), r['customer_name'].toString(),
        r['cashier_name'].toString(), Money.plain(r['total'] as int), Money.plain(r['paid'] as int),
        Money.plain(isPosted ? r['due'] as int : 0), isPosted ? 'Posted' : 'Dibatalkan',
      ]);
    }
    return ReportTable(title: kReportTypes['sales']!, subtitle: subtitle,
        columns: ['No. Transaksi', 'Tanggal', 'Pelanggan', 'Kasir', 'Total', 'Dibayar', 'Piutang', 'Status'],
        rows: data, numericColumns: {4, 5, 6},
        footer: 'Total: ${Money.format(total)} | Dibayar: ${Money.format(paid)} | Piutang: ${Money.format(due)}');
  }

  Future<ReportTable> _purchasesReport(String f, String t, String subtitle) async {
    final rows = await appDb.db.rawQuery('''
      SELECT number, date, supplier_name, payment_type, total, paid, due, status FROM purchases
      WHERE date(date) BETWEEN ? AND ? ORDER BY date, id
    ''', [f, t]);
    var total = 0, due = 0;
    final data = <List<String>>[];
    for (final r in rows) {
      final isPosted = r['status'] == 'posted';
      total += isPosted ? r['total'] as int : 0;
      due += isPosted ? r['due'] as int : 0;
      data.add([
        r['number'].toString(), Dates.displayStr(r['date'].toString()), r['supplier_name'].toString(),
        r['payment_type'] == 'cash' ? 'Tunai' : 'Kredit', Money.plain(r['total'] as int),
        Money.plain(r['paid'] as int), Money.plain(isPosted ? r['due'] as int : 0), isPosted ? 'Posted' : 'Dibatalkan',
      ]);
    }
    return ReportTable(title: kReportTypes['purchases']!, subtitle: subtitle,
        columns: ['No. Pembelian', 'Tanggal', 'Supplier', 'Tipe', 'Total', 'Dibayar', 'Hutang', 'Status'],
        rows: data, numericColumns: {4, 5, 6}, footer: 'Total: ${Money.format(total)} | Sisa hutang: ${Money.format(due)}');
  }

  Future<ReportTable> _profitReport(String f, String t, String subtitle) async {
    final rows = await appDb.db.rawQuery('''
      SELECT d.item_code, d.item_name, SUM(d.qty) AS qty, SUM(d.total) AS revenue,
             SUM(d.cogs) AS cogs, COALESCE(SUM(sr.ret), 0) AS ret
      FROM sales_details d JOIN sales s ON s.id = d.sale_id
      LEFT JOIN (SELECT sale_detail_id, SUM(total) AS ret FROM sales_return_details GROUP BY sale_detail_id) sr ON sr.sale_detail_id = d.id
      WHERE s.status = 'posted' AND date(s.date) BETWEEN ? AND ?
      GROUP BY d.item_id, d.item_code, d.item_name ORDER BY revenue DESC
    ''', [f, t]);
    var rev = 0, cogs = 0;
    final data = <List<String>>[];
    for (final r in rows) {
      final netRev = (r['revenue'] as int) - (r['ret'] as int);
      final c = r['cogs'] as int;
      rev += netRev; cogs += c;
      data.add([r['item_code'].toString(), r['item_name'].toString(), Qty.format(r['qty'] as int),
        Money.plain(netRev), Money.plain(c), Money.plain(netRev - c)]);
    }
    final profit = rev - cogs;
    final margin = rev > 0 ? ((profit * 10000) / rev).round() : 0;
    return ReportTable(title: kReportTypes['profit']!, subtitle: subtitle,
        columns: ['Kode', 'Nama Item', 'Qty Terjual', 'Pendapatan Bersih', 'HPP', 'Laba Kotor'],
        rows: data, numericColumns: {2, 3, 4, 5},
        footer: 'Pendapatan bersih: ${Money.format(rev)} | HPP: ${Money.format(cogs)} | Laba kotor: ${Money.format(profit)} (${(margin / 100).toStringAsFixed(2)}%)');
  }

  Future<ReportTable> _inventoryReport(String subtitle) async {
    final rows = await inventory.stockBalances();
    final data = rows.map((m) => [
      m['code'].toString(), m['name'].toString(), m['unit_name'].toString(), Qty.format(m['qty'] as int),
      Money.plain(m['avg_cost'] as int), Money.plain(m['value'] as int),
      m['location'].toString().isEmpty ? '-' : m['location'].toString(),
    ]).toList();
    final total = rows.fold<int>(0, (s, m) => s + (m['value'] as int));
    return ReportTable(title: 'Laporan Nilai Persediaan', subtitle: 'Per ${Dates.displayStr(Dates.today())}',
        columns: ['Kode', 'Nama Item', 'Satuan', 'Qty', 'Harga Rata-rata', 'Nilai Persediaan', 'Lokasi'],
        rows: data, numericColumns: {3, 4, 5}, footer: 'Total nilai persediaan: ${Money.format(total)}');
  }

  Future<ReportTable> _stockMinReport() async {
    final rows = await inventory.lowStock();
    final data = rows.map((m) => [
      m['code'].toString(), m['name'].toString(), m['unit_name'].toString(), Qty.format(m['qty'] as int),
      Qty.format(m['min_stock'] as int), (m['is_out'] as bool) ? 'Habis' : 'Menipis',
    ]).toList();
    return ReportTable(title: 'Laporan Stok Menipis & Habis', subtitle: 'Per ${Dates.displayStr(Dates.today())}',
        columns: ['Kode', 'Nama Item', 'Satuan', 'Stok', 'Stok Minimum', 'Status'], rows: data, numericColumns: {3, 4});
  }

  Future<ReportTable> _journalReport(String f, String t, String subtitle) async {
    final rows = await appDb.db.rawQuery('''
      SELECT j.number, j.date, j.reference, j.description AS jdesc, j.username, j.status,
             a.code AS acc_code, a.name AS acc_name, jd.description AS ddesc, jd.debit, jd.credit
      FROM journals j JOIN journal_details jd ON jd.journal_id = j.id JOIN accounts a ON a.id = jd.account_id
      WHERE date(j.date) BETWEEN ? AND ? ORDER BY j.date, j.id, jd.id
    ''', [f, t]);
    var debit = 0, credit = 0;
    final data = <List<String>>[];
    for (final r in rows) {
      debit += r['debit'] as int; credit += r['credit'] as int;
      data.add([Dates.displayStr(r['date'].toString()), r['number'].toString(), r['reference'].toString(),
        '${r['acc_code']} - ${r['acc_name']}', (r['ddesc'] ?? r['jdesc'] ?? '').toString(),
        Money.plain(r['debit'] as int), Money.plain(r['credit'] as int), r['status'] == 'reversed' ? 'Dibalik' : 'Posted']);
    }
    return ReportTable(title: kReportTypes['journal']!, subtitle: subtitle,
        columns: ['Tanggal', 'No. Jurnal', 'Referensi', 'Akun', 'Keterangan', 'Debit', 'Kredit', 'Status'],
        rows: data, numericColumns: {5, 6}, footer: 'Total debit: ${Money.format(debit)} | Total kredit: ${Money.format(credit)}');
  }

  Future<ReportTable> _ledgerReport(int? accountId, String f, String t, String subtitle) async {
    final accounts = await appDb.db.query('accounts', orderBy: 'code');
    final acc = accounts.where((a) => a['id'] == accountId).firstOrNull ?? (accounts.isEmpty ? null : accounts.first);
    if (acc == null) return ReportTable(title: kReportTypes['ledger']!, subtitle: subtitle, columns: const ['Keterangan'], rows: const []);
    final openingRow = await appDb.db.rawQuery('''
      SELECT COALESCE(SUM(jd.debit - jd.credit), 0) AS bal FROM journal_details jd JOIN journals j ON j.id = jd.journal_id
      WHERE jd.account_id = ? AND date(j.date) < ?
    ''', [acc['id'], f]);
    var running = (openingRow.first['bal'] as num).toInt();
    final opening = running;
    final data = <List<String>>[['', '', 'Saldo awal', '0', '0', Money.plain(running)]];
    final rows = await appDb.db.rawQuery('''
      SELECT j.date, j.number, j.description AS jdesc, jd.description AS ddesc, jd.debit, jd.credit
      FROM journal_details jd JOIN journals j ON j.id = jd.journal_id
      WHERE jd.account_id = ? AND date(j.date) BETWEEN ? AND ? ORDER BY j.date, j.id, jd.id
    ''', [acc['id'], f, t]);
    var dSum = 0, cSum = 0;
    for (final r in rows) {
      final d = r['debit'] as int, c = r['credit'] as int;
      dSum += d; cSum += c; running += d - c;
      data.add([Dates.displayStr(r['date'].toString()), r['number'].toString(),
        (r['ddesc'] ?? r['jdesc'] ?? '').toString(), Money.plain(d), Money.plain(c), Money.plain(running)]);
    }
    return ReportTable(title: 'Buku Besar - ${acc['code']} ${acc['name']}', subtitle: subtitle,
        columns: ['Tanggal', 'No. Jurnal', 'Keterangan', 'Debit', 'Kredit', 'Saldo'],
        rows: data, numericColumns: {3, 4, 5},
        footer: 'Saldo awal: ${Money.format(opening)} | Mutasi debit: ${Money.format(dSum)} | Mutasi kredit: ${Money.format(cSum)} | Saldo akhir: ${Money.format(running)}');
  }

  Future<ReportTable> _trialBalance(String f, String t, String subtitle) async {
    final res = await _signedBalances(from: f, to: t);
    final accounts = res['accounts'] as List<Map<String, dynamic>>;
    var debitSum = 0, creditSum = 0;
    final data = <List<String>>[];
    for (final a in accounts) {
      final net = a['net_debit'] as int;
      final d = net > 0 ? net : 0;
      final c = net < 0 ? -net : 0;
      debitSum += d; creditSum += c;
      data.add([a['code'].toString(), a['name'].toString(), Money.plain(d), Money.plain(c)]);
    }
    return ReportTable(title: kReportTypes['trial_balance']!, subtitle: subtitle,
        columns: ['Kode Akun', 'Nama Akun', 'Debit', 'Kredit'], rows: data, numericColumns: {2, 3},
        footer: 'Total debit: ${Money.format(debitSum)} | Total kredit: ${Money.format(creditSum)} | ${debitSum == creditSum ? 'SEIMBANG' : 'TIDAK SEIMBANG'}');
  }

  Future<ReportTable> _incomeStatement(String f, String t, String subtitle) async {
    final res = await _signedBalances(from: f, to: t);
    final accounts = (res['accounts'] as List<Map<String, dynamic>>);
    var revenueTotal = 0, expenseTotal = 0;
    final data = <List<String>>[];
    data.add(['PENDAPATAN', '']);
    for (final a in accounts.where((a) => a['type'] == 'revenue')) {
      final v = -(a['net_debit'] as int);
      revenueTotal += v;
      data.add(['  ${a['code']} - ${a['name']}', Money.plain(v)]);
    }
    data.add(['Total Pendapatan', Money.plain(revenueTotal)]);
    data.add(['BEBAN', '']);
    for (final a in accounts.where((a) => a['type'] == 'expense')) {
      final v = a['net_debit'] as int;
      expenseTotal += v;
      data.add(['  ${a['code']} - ${a['name']}', Money.plain(v)]);
    }
    data.add(['Total Beban', Money.plain(expenseTotal)]);
    final profit = revenueTotal - expenseTotal;
    data.add(['LABA (RUGI) BERSIH', Money.plain(profit)]);
    return ReportTable(title: kReportTypes['income_statement']!, subtitle: subtitle,
        columns: ['Keterangan', 'Jumlah'], rows: data, numericColumns: {1},
        footer: 'Laba bersih: ${Money.format(profit)}');
  }

  Future<ReportTable> _balanceSheet(String asOf) async {
    final res = await _signedBalances(to: asOf);
    final accounts = res['accounts'] as List<Map<String, dynamic>>;
    var asset = 0, liability = 0, equity = 0, revenue = 0, expense = 0;
    final data = <List<String>>[];
    data.add(['ASET', '']);
    for (final a in accounts.where((a) => a['type'] == 'asset')) {
      final v = a['net_debit'] as int;
      if (v != 0) data.add(['  ${a['code']} - ${a['name']}', Money.plain(v)]);
      asset += v;
    }
    data.add(['Total Aset', Money.plain(asset)]);
    data.add(['KEWAJIBAN', '']);
    for (final a in accounts.where((a) => a['type'] == 'liability')) {
      final v = -(a['net_debit'] as int);
      if (v != 0) data.add(['  ${a['code']} - ${a['name']}', Money.plain(v)]);
      liability += v;
    }
    data.add(['Total Kewajiban', Money.plain(liability)]);
    data.add(['EKUITAS', '']);
    for (final a in accounts.where((a) => a['type'] == 'equity')) {
      final v = -(a['net_debit'] as int);
      if (v != 0) data.add(['  ${a['code']} - ${a['name']}', Money.plain(v)]);
      equity += v;
    }
    for (final a in accounts.where((a) => a['type'] == 'revenue')) {
      revenue += -(a['net_debit'] as int);
    }
    for (final a in accounts.where((a) => a['type'] == 'expense')) {
      expense += a['net_debit'] as int;
    }
    final earnings = revenue - expense;
    if (earnings != 0) data.add(['  Laba Periode Berjalan', Money.plain(earnings)]);
    final totalEquity = equity + earnings;
    data.add(['Total Ekuitas', Money.plain(totalEquity)]);
    final passiva = liability + totalEquity;
    data.add(['TOTAL KEWAJIBAN + EKUITAS', Money.plain(passiva)]);
    return ReportTable(title: kReportTypes['balance_sheet']!, subtitle: 'Per ${Dates.displayStr(asOf)}',
        columns: ['Keterangan', 'Jumlah'], rows: data, numericColumns: {1},
        footer: 'Total Aset: ${Money.format(asset)} | Kewajiban + Ekuitas: ${Money.format(passiva)} | ${asset == passiva ? 'SEIMBANG' : 'TIDAK SEIMBANG'}');
  }

  Future<ReportTable> _cashFlow(String f, String t, String subtitle) async {
    final db = appDb.db;
    final cashIds = (await db.rawQuery('SELECT id FROM accounts WHERE is_cash = 1')).map((r) => r['id'] as int).toSet();
    final openingRow = await db.rawQuery('''
      SELECT COALESCE(SUM(jd.debit - jd.credit), 0) AS bal FROM journal_details jd JOIN journals j ON j.id = jd.journal_id
      WHERE date(j.date) < ? AND jd.account_id IN (${cashIds.isEmpty ? '-1' : cashIds.join(',')})
    ''', [f]);
    var opening = (openingRow.first['bal'] as num).toInt();
    final journals = await db.rawQuery('''
      SELECT * FROM journals WHERE date(date) BETWEEN ? AND ? ORDER BY date, id
    ''', [f, t]);
    final data = <List<String>>[['', '', 'Saldo kas & bank awal', 'Saldo Awal', Money.plain(opening)]];
    var operating = 0, investing = 0, financing = 0;
    for (final j in journals) {
      final details = await db.rawQuery('''
        SELECT jd.debit, jd.credit, a.type, a.is_cash FROM journal_details jd JOIN accounts a ON a.id = jd.account_id WHERE jd.journal_id = ?
      ''', [j['id']]);
      var delta = 0;
      var hasPl = false, hasEquity = false, hasNonCashAsset = false;
      for (final d in details) {
        final type = d['type'] as String;
        if ((d['is_cash'] as int) == 1) {
          delta += (d['debit'] as int) - (d['credit'] as int);
        } else if (type == 'revenue' || type == 'expense') {
          hasPl = true;
        } else if (type == 'equity') {
          hasEquity = true;
        } else if (type == 'asset') {
          hasNonCashAsset = true;
        }
      }
      if (delta == 0) continue;
      final st = j['source_type'] as String;
      String category;
      if (st == 'manual') {
        if (hasPl) {
          category = 'Operasi';
          operating += delta;
        } else if (hasEquity && !hasNonCashAsset) {
          category = 'Pendanaan';
          financing += delta;
        } else if (hasNonCashAsset) {
          category = 'Investasi';
          investing += delta;
        } else {
          category = 'Operasi';
          operating += delta;
        }
      } else {
        category = 'Operasi';
        operating += delta;
      }
      data.add([Dates.displayStr(j['date'].toString()), j['number'].toString(), j['description'].toString(), category, Money.plain(delta)]);
    }
    final net = operating + investing + financing;
    final closing = opening + net;
    data.add(['', '', 'Kas bersih dari aktivitas operasi', 'Operasi', Money.plain(operating)]);
    data.add(['', '', 'Kas bersih dari aktivitas investasi', 'Investasi', Money.plain(investing)]);
    data.add(['', '', 'Kas bersih dari aktivitas pendanaan', 'Pendanaan', Money.plain(financing)]);
    data.add(['', '', 'Kenaikan (penurunan) kas bersih', '', Money.plain(net)]);
    data.add(['', '', 'Saldo kas & bank akhir', '', Money.plain(closing)]);
    return ReportTable(title: kReportTypes['cash_flow']!, subtitle: subtitle,
        columns: ['Tanggal', 'No. Jurnal', 'Keterangan', 'Aktivitas', 'Jumlah'], rows: data, numericColumns: {4},
        footer: 'Saldo awal: ${Money.format(opening)} | Kas akhir: ${Money.format(closing)}');
  }

  Future<ReportTable> _receivablesReport() async {
    final rows = await db_rows("SELECT code, name, phone, credit_limit, receivable_balance FROM customers WHERE receivable_balance > 0 ORDER BY receivable_balance DESC");
    var total = 0;
    final data = rows.map((r) {
      total += r['receivable_balance'] as int;
      return [r['code'].toString(), r['name'].toString(), (r['phone'] ?? '').toString(),
        Money.plain(r['credit_limit'] as int), Money.plain(r['receivable_balance'] as int)];
    }).toList();
    return ReportTable(title: kReportTypes['ar']!, subtitle: 'Per ${Dates.displayStr(Dates.today())}',
        columns: ['Kode', 'Pelanggan', 'Telepon', 'Batas Kredit', 'Saldo Piutang'], rows: data, numericColumns: {3, 4},
        footer: 'Total piutang: ${Money.format(total)}');
  }

  Future<ReportTable> _payablesReport() async {
    final rows = await db_rows("SELECT code, name, phone, payable_balance FROM suppliers WHERE payable_balance > 0 ORDER BY payable_balance DESC");
    var total = 0;
    final data = rows.map((r) {
      total += r['payable_balance'] as int;
      return [r['code'].toString(), r['name'].toString(), (r['phone'] ?? '').toString(), Money.plain(r['payable_balance'] as int)];
    }).toList();
    return ReportTable(title: kReportTypes['ap']!, subtitle: 'Per ${Dates.displayStr(Dates.today())}',
        columns: ['Kode', 'Supplier', 'Telepon', 'Saldo Hutang'], rows: data, numericColumns: {3},
        footer: 'Total hutang: ${Money.format(total)}');
  }

  Future<ReportTable> _recapReport(bool revenue, String f, String t, String subtitle) async {
    final res = await _signedBalances(from: f, to: t);
    final type = revenue ? 'revenue' : 'expense';
    final accounts = (res['accounts'] as List<Map<String, dynamic>>).where((a) => a['type'] == type).toList();
    var total = 0;
    final data = <List<String>>[];
    for (final a in accounts) {
      final v = revenue ? -(a['net_debit'] as int) : a['net_debit'] as int;
      total += v;
      data.add([a['code'].toString(), a['name'].toString(), a['category'].toString(), Money.plain(v)]);
    }
    return ReportTable(title: revenue ? kReportTypes['revenue_recap']! : kReportTypes['expense_recap']!, subtitle: subtitle,
        columns: ['Kode Akun', 'Nama Akun', 'Kategori', 'Jumlah'], rows: data, numericColumns: {3},
        footer: 'Total: ${Money.format(total)}');
  }

  Future<List<Map<String, dynamic>>> db_rows(String sql, [List<Object?>? args]) async {
    final rows = await appDb.db.rawQuery(sql, args);
    return rows.map((e) => Map<String, dynamic>.from(e)).toList();
  }
}
