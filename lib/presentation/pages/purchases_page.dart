import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/formatters.dart';
import '../../core/services.dart';
import '../../data/sales_repository.dart' show ReturnItemInput;
import '../../domain/models.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/item_picker.dart';

// ====================================================================== PURCHASES PAGE
class PurchasesPage extends ConsumerStatefulWidget {
  const PurchasesPage({super.key});
  @override
  ConsumerState<PurchasesPage> createState() => _PurchasesPageState();
}

class _PurchasesPageState extends ConsumerState<PurchasesPage> {
  final _from = TextEditingController(text: Dates.date(Dates.startOfMonth(Dates.now())));
  final _to = TextEditingController(text: Dates.today());
  final _search = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _rows = [];
  List<Map<String, dynamic>> _suppliers = [];
  int? _supplierId;
  String? _status;
  bool _loading = true;
  int _page = 1;
  int _pageSize = 20;

  @override
  void initState() { super.initState(); WidgetsBinding.instance.addPostFrameCallback((_) => _init()); }
  @override
  void dispose() { _debounce?.cancel(); _from.dispose(); _to.dispose(); _search.dispose(); super.dispose(); }

  Future<void> _init() async {
    try {
      final sup = await ref.read(masterRepoProvider).listSuppliers();
      if (mounted) setState(() => _suppliers = sup);
    } catch (_) {}
    await _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final rows = await ref.read(purchaseRepoProvider).listPurchases(from: _from.text.trim(), to: _to.text.trim(), search: _search.text, supplierId: _supplierId, status: _status);
      if (mounted) setState(() { _rows = rows; _loading = false; });
    } catch (e) {
      if (mounted) { setState(() => _loading = false); showAppSnack(context, errorText(e), error: true); }
    }
  }

  Future<void> _newPurchase() async {
    final ok = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => const _PurchaseFormDialog());
    if (ok == true) {
      if (mounted) showAppSnack(context, 'Pembelian berhasil dibukukan.');
      await _init();
    }
  }

  Future<void> _detail(int id) async {
    final d = await ref.read(purchaseRepoProvider).purchaseDetail(id);
    if (d == null || !mounted) return;
    await showAppDialog<void>(context: context, title: 'Detail Pembelian', subtitle: '${d['purchase']['number']}', width: 840,
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup')),
        FilledButton.icon(onPressed: () => _printProof(d), icon: const Icon(Icons.print_outlined, size: 17), label: const Text('Cetak Bukti')),
      ],
      child: _PurchaseDetailView(detail: d),
    );
  }

  Future<void> _printProof(Map<String, dynamic> detail) async {
    try {
      final p = detail['purchase'] as Map;
      final details = (detail['details'] as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      final db = ref.read(appDatabaseProvider).db;
      final company = await Settings.getString(db, 'company.name', fallback: kAppName);
      final address = await Settings.getString(db, 'company.address', fallback: '');
      final phone = await Settings.getString(db, 'company.phone', fallback: '');
      final doc = pw.Document();
      pw.Widget row(String a, String b, {bool bold = false}) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text(a, style: pw.TextStyle(fontSize: 9, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        pw.Text(b, style: pw.TextStyle(fontSize: 9, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
      ]);
      doc.addPage(pw.MultiPage(pageFormat: PdfPageFormat.a5, margin: const pw.EdgeInsets.all(24), build: (_) => [
        pw.Center(child: pw.Text(company, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold))),
        if (address.isNotEmpty) pw.Center(child: pw.Text(address, style: const pw.TextStyle(fontSize: 8))),
        if (phone.isNotEmpty) pw.Center(child: pw.Text('Telp: $phone', style: const pw.TextStyle(fontSize: 8))),
        pw.Divider(),
        pw.Center(child: pw.Text('BUKTI PEMBELIAN', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold))),
        pw.SizedBox(height: 8),
        row('Nomor', p['number'].toString()), row('Tanggal', Dates.displayTimeStr(p['date']?.toString())),
        row('Supplier', p['supplier_name'].toString()), row('Pembayaran', p['payment_type'] == 'credit' ? 'Kredit' : 'Tunai'),
        if ((p['due_date'] ?? '').toString().isNotEmpty) row('Jatuh Tempo', Dates.displayStr(p['due_date'].toString())),
        pw.SizedBox(height: 8),
        pw.TableHelper.fromTextArray(
          headers: const ['Item', 'Qty', 'Satuan', 'Harga', 'Diskon', 'Total'],
          data: details.map((d) => [d['item_name'].toString(), '${d['qty']}', d['unit_name'].toString(), Money.format(d['price'] as int), Money.format(d['discount'] as int), Money.format(d['total'] as int)]).toList(),
          headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold), cellStyle: const pw.TextStyle(fontSize: 8),
          headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300), cellAlignments: {1: pw.Alignment.centerRight, 3: pw.Alignment.centerRight, 4: pw.Alignment.centerRight, 5: pw.Alignment.centerRight},
        ),
        pw.SizedBox(height: 8),
        pw.Align(alignment: pw.Alignment.centerRight, child: pw.SizedBox(width: 190, child: pw.Column(children: [
          row('Subtotal', Money.format(p['subtotal'] as int)), row('Diskon', Money.format(-(p['discount'] as int))),
          row('Pajak', Money.format(p['tax'] as int)), if ((p['extra_fee'] as int) > 0) row('Biaya Tambahan', Money.format(p['extra_fee'] as int)),
          pw.Divider(), row('Grand Total', Money.format(p['total'] as int), bold: true), row('Dibayar', Money.format(p['paid'] as int)),
          if ((p['due'] as int) > 0) row('Sisa Hutang', Money.format(p['due'] as int), bold: true),
        ]))),
        if ((p['notes'] ?? '').toString().isNotEmpty) ...[pw.SizedBox(height: 8), pw.Text('Catatan: ${p['notes']}', style: const pw.TextStyle(fontSize: 8))],
      ]));
      await Printing.layoutPdf(onLayout: (_) async => doc.save());
    } catch (e) {
      if (mounted) showAppSnack(context, 'Gagal mencetak bukti pembelian: ${errorText(e)}', error: true);
    }
  }

  Future<void> _pay(Map<String, dynamic> row) async {
    final due = row['due'] as int;
    final amount = TextEditingController(text: Money.plain(due));
    final reference = TextEditingController();
    var account = AccountCodes.cash;
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), title: const Text('Bayar Hutang Pembelian', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${row['number']} · ${row['supplier_name']} · Sisa hutang ${Money.format(due)}', style: TextStyle(fontSize: 12.5, color: ctx.mutedColor)), const SizedBox(height: 12),
        LabeledField(label: 'Jumlah pembayaran', required: true, child: MoneyField(controller: amount)), const SizedBox(height: 12),
        LabeledField(label: 'Sumber dana', child: DropdownButtonFormField<String>(initialValue: account, isExpanded: true, isDense: true, items: const [DropdownMenuItem(value: AccountCodes.cash, child: Text('Kas (1001)', style: TextStyle(fontSize: 13))), DropdownMenuItem(value: AccountCodes.bank, child: Text('Bank (1002)', style: TextStyle(fontSize: 13)))], onChanged: (v) => setSt(() => account = v ?? account))),
        const SizedBox(height: 12), LabeledField(label: 'Referensi', child: TextField(controller: reference, decoration: const InputDecoration(hintText: 'No. bukti transfer / cek'))),
      ])),
      actions: [OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Bayar'))],
    )));
    if (ok == true && mounted) {
      final done = await runGuarded(context, () async => ref.read(purchaseRepoProvider).payPurchase(purchaseId: row['id'] as int, amount: Money.parseOrZero(amount.text), accountCode: account, reference: reference.text, actor: ref.read(sessionProvider).session!), success: 'Pembayaran hutang dibukukan dan dijurnal.');
      if (done) await _load();
    }
    amount.dispose(); reference.dispose();
  }

  Future<void> _cancel(Map<String, dynamic> row) async {
    final reason = await showTextPrompt(context, title: 'Batalkan Pembelian ${row['number']}', label: 'Alasan pembatalan', hint: 'Hanya pembelian tanpa pembayaran lanjutan/retur yang dapat dibatalkan', confirmText: 'Batalkan Pembelian', required: true);
    if (reason == null || reason.isEmpty || !mounted) return;
    final ok = await runGuarded(context, () async => ref.read(purchaseRepoProvider).cancelPurchase(row['id'] as int, reason, ref.read(sessionProvider).session!), success: 'Pembelian ${row['number']} dibatalkan. Stok dan jurnal telah dikembalikan.');
    if (ok) await _load();
  }

  Future<void> _return(Map<String, dynamic> row) async {
    final repo = ref.read(purchaseRepoProvider);
    final d = await repo.purchaseDetail(row['id'] as int);
    if (d == null || !mounted) return;
    final details = (d['details'] as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final controllers = <int, TextEditingController>{};
    var account = AccountCodes.cash;
    final note = TextEditingController();
    String? err;
    final result = await showDialog<Map<String, dynamic>?>(context: context, barrierDismissible: false, builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) => Dialog(
      insetPadding: const EdgeInsets.all(20), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(constraints: BoxConstraints(maxWidth: 760, maxHeight: MediaQuery.of(ctx).size.height * 0.9), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 15, 12, 12), child: Row(children: [const Icon(Icons.keyboard_return, size: 21, color: AppColors.primary), const SizedBox(width: 8), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Retur Pembelian', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)), Text('${d['purchase']['number']} · ${d['purchase']['supplier_name']}', style: TextStyle(fontSize: 12, color: ctx.mutedColor))])), IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close, size: 20))])),
        Divider(height: 1, color: ctx.cardBorder),
        Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 14, 20, 10), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final x in details) Builder(builder: (ctx) {
            if (x['stock_effect'] != StockEffects.inventory) return const SizedBox.shrink();
            final remaining = (x['qty'] as int) - (x['returned_qty'] as int);
            if (remaining <= 0) return Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('${x['item_name']} · sudah diretur semua', style: TextStyle(fontSize: 12, color: ctx.mutedColor)));
            final ctrl = controllers.putIfAbsent(x['id'] as int, () => TextEditingController());
            return Padding(padding: const EdgeInsets.only(bottom: 9), child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(x['item_name'].toString(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                Text('Dibeli ${x['qty']} ${x['unit_name']} · Sudah retur ${x['returned_qty']} · Sisa dapat retur $remaining · Harga ${Money.format(x['price'] as int)}', style: TextStyle(fontSize: 11.5, color: ctx.mutedColor)),
              ])),
              SizedBox(width: 160, child: TextField(controller: ctrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Qty retur (maks $remaining)', isDense: true), style: const TextStyle(fontSize: 12.5))),
            ]));
          }),
          const SizedBox(height: 6),
          TwoCol(children: [
            LabeledField(label: 'Pengembalian dana / pengurang hutang', child: DropdownButtonFormField<String>(initialValue: account, isExpanded: true, isDense: true, items: const [DropdownMenuItem(value: AccountCodes.cash, child: Text('Kas (1001)', style: TextStyle(fontSize: 13))), DropdownMenuItem(value: AccountCodes.bank, child: Text('Bank (1002)', style: TextStyle(fontSize: 13)))], onChanged: (v) => setSt(() => account = v ?? account))),
            LabeledField(label: 'Catatan retur', child: TextField(controller: note)),
          ]),
          if (err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(err!, style: const TextStyle(color: AppColors.danger, fontSize: 12.5))),
          const SizedBox(height: 8),
          Text('Retur mengurangi stok, mengurangi hutang supplier terlebih dahulu, lalu mengembalikan sisa dana ke akun yang dipilih. Jurnal otomatis dibuat.', style: TextStyle(fontSize: 11.5, color: ctx.mutedColor)),
        ]))),
        Divider(height: 1, color: ctx.cardBorder),
        Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 14), child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')), const SizedBox(width: 8),
          FilledButton(onPressed: () {
            final items = <ReturnItemInput>[];
            for (final x in details) {
              final qty = int.tryParse(controllers[x['id']]?.text.trim() ?? '') ?? 0;
              if (qty > 0) items.add(ReturnItemInput(saleDetailId: x['id'] as int, qty: qty));
            }
            if (items.isEmpty) { setSt(() => err = 'Isi qty retur minimal satu item.'); return; }
            Navigator.pop(ctx, {'items': items.map((e) => {'id': e.saleDetailId, 'qty': e.qty}).toList(), 'account': account, 'note': note.text});
          }, child: const Text('Proses Retur')),
        ])),
      ])),
    )));
    if (result != null && mounted) {
      final res = await runGuarded(context, () async {
        final r = await repo.returnPurchase(
          purchaseId: row['id'] as int,
          items: (result['items'] as List).map((e) => ReturnItemInput(saleDetailId: e['id'] as int, qty: e['qty'] as int)).toList(),
          accountCode: result['account'] as String, note: result['note'] as String, actor: ref.read(sessionProvider).session!,
        );
        if (mounted) showAppSnack(context, 'Retur ${r['number']} berhasil. Total retur ${Money.format(r['total'] as int)}.');
      });
      if (res) await _load();
    }
    for (final c in controllers.values) { c.dispose(); }
    note.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    if (!s.can('purchase.view')) return const AccessDenied();
    final paged = pageSlice(_rows, _page, _pageSize);
    final totalPosted = _rows.where((e) => e['status'] == 'posted').fold<int>(0, (a, e) => a + (e['total'] as int));
    return Padding(padding: const EdgeInsets.fromLTRB(24, 20, 24, 20), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: 'Pembelian', subtitle: 'Pembelian barang dari supplier: tunai/kredit, pembayaran hutang, retur, bukti pembelian, dan pengaruh stok.', actions: [
        OutlinedButton.icon(onPressed: () { _search.clear(); setState(() { _supplierId = null; _status = null; _from.text = Dates.date(Dates.startOfMonth(Dates.now())); _to.text = Dates.today(); _page = 1; }); _load(); }, icon: const Icon(Icons.filter_alt_off_outlined, size: 17), label: const Text('Reset Filter')),
        if (s.can('purchase.create')) FilledButton.icon(onPressed: _newPurchase, icon: const Icon(Icons.add_shopping_cart_outlined, size: 18), label: const Text('Buat Pembelian')),
      ]),
      const SizedBox(height: 12),
      AppCard(padding: const EdgeInsets.all(12), child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(width: 132, child: LabeledField(label: 'Dari tanggal', child: DateField(controller: _from, onChanged: (_) { _page = 1; _load(); }))),
        SizedBox(width: 132, child: LabeledField(label: 'Sampai tanggal', child: DateField(controller: _to, onChanged: (_) { _page = 1; _load(); }))),
        SizedBox(width: 220, child: LabeledField(label: 'Cari nomor / supplier', child: SearchField(controller: _search, hint: 'Cari...', onChanged: (_) { _debounce?.cancel(); _debounce = Timer(const Duration(milliseconds: 250), () { _page = 1; _load(); }); }))),
        SizedBox(width: 190, child: DropdownButtonFormField<int?>(
          initialValue: _supplierId, isExpanded: true, isDense: true, decoration: const InputDecoration(labelText: 'Supplier'),
          items: [const DropdownMenuItem<int?>(value: null, child: Text('Semua supplier', style: TextStyle(fontSize: 13))), ..._suppliers.map((e) => DropdownMenuItem<int?>(value: e['id'] as int, child: Text(e['name'].toString(), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))))],
          onChanged: (v) { setState(() => _supplierId = v); _page = 1; _load(); },
        )),
        SizedBox(width: 140, child: DropdownButtonFormField<String?>(
          initialValue: _status, isExpanded: true, isDense: true, decoration: const InputDecoration(labelText: 'Status'),
          items: const [DropdownMenuItem<String?>(value: null, child: Text('Semua', style: TextStyle(fontSize: 13))), DropdownMenuItem<String?>(value: 'posted', child: Text('Posted', style: TextStyle(fontSize: 13))), DropdownMenuItem<String?>(value: 'cancelled', child: Text('Dibatalkan', style: TextStyle(fontSize: 13)))],
          onChanged: (v) { setState(() => _status = v); _page = 1; _load(); },
        )),
        IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh, size: 19)),
      ])),
      Padding(padding: const EdgeInsets.only(top: 8, bottom: 8), child: Text('${_rows.length} pembelian · Total posted ${Money.format(totalPosted)}', style: TextStyle(fontSize: 12, color: context.mutedColor, fontWeight: FontWeight.w600))),
      Expanded(child: AppCard(padding: EdgeInsets.zero, child: Column(children: [
        Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : SingleChildScrollView(child: AppTable(
          minWidth: 1140, emptyText: 'Belum ada transaksi pembelian pada periode ini.',
          columns: const [DataColumn(label: Text('Nomor')), DataColumn(label: Text('Tanggal')), DataColumn(label: Text('Supplier')), DataColumn(label: Text('Total'), numeric: true), DataColumn(label: Text('Dibayar'), numeric: true), DataColumn(label: Text('Sisa Hutang'), numeric: true), DataColumn(label: Text('Status')), DataColumn(label: Text('Aksi'))],
          rows: paged.map((x) {
            final cancelled = x['status'] != 'posted';
            return DataRow(cells: [
              DataCell(Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(x['number'].toString(), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                Text('${x['payment_type'] == 'credit' ? 'Kredit' : 'Tunai'}${(x['due_date'] ?? '').toString().isNotEmpty && (x['due'] as int) > 0 ? ' · JT ${Dates.displayStr(x['due_date'].toString())}' : ''}', style: TextStyle(fontSize: 11, color: context.mutedColor)),
              ])),
              DataCell(Text(Dates.displayTimeStr(x['date']?.toString()), style: const TextStyle(fontSize: 12))),
              DataCell(ConstrainedBox(constraints: const BoxConstraints(maxWidth: 190), child: Text(x['supplier_name'].toString(), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)))),
              DataCell(MoneyText(x['total'] as int, bold: true)),
              DataCell(MoneyText(x['paid'] as int)),
              DataCell(MoneyText(cancelled ? 0 : x['due'] as int, bold: (x['due'] as int) > 0, color: (x['due'] as int) > 0 && !cancelled ? AppColors.danger : null)),
              DataCell(StatusChip(status: cancelled ? 'cancelled' : 'completed', label: cancelled ? 'Dibatalkan' : 'Posted')),
              DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'Detail', onPressed: () => _detail(x['id'] as int), icon: const Icon(Icons.visibility_outlined, size: 17)),
                if (s.can('purchase.payment')) IconButton(tooltip: 'Bayar hutang', onPressed: !cancelled && (x['due'] as int) > 0 ? () => _pay(x) : null, icon: const Icon(Icons.payments_outlined, size: 17, color: AppColors.success)),
                if (s.can('purchase.return')) IconButton(tooltip: 'Retur pembelian', onPressed: !cancelled ? () => _return(x) : null, icon: const Icon(Icons.keyboard_return, size: 17, color: AppColors.warning)),
                if (s.can('purchase.cancel')) IconButton(tooltip: 'Batalkan pembelian', onPressed: !cancelled ? () => _cancel(x) : null, icon: const Icon(Icons.cancel_outlined, size: 17, color: AppColors.danger)),
                IconButton(tooltip: 'Cetak bukti pembelian', onPressed: () async { final d = await ref.read(purchaseRepoProvider).purchaseDetail(x['id'] as int); if (d != null) await _printProof(d); }, icon: const Icon(Icons.print_outlined, size: 17)),
              ])),
            ]);
          }).toList(),
        ))),
        Divider(height: 1, color: context.cardBorder),
        PaginationBar(total: _rows.length, page: _page, pageSize: _pageSize, onPage: (p) => setState(() => _page = p), onPageSize: (ps) => setState(() { _pageSize = ps; _page = 1; })),
      ]))),
    ]));
  }
}

class _PurchaseDetailView extends StatelessWidget {
  const _PurchaseDetailView({required this.detail});
  final Map<String, dynamic> detail;
  @override
  Widget build(BuildContext context) {
    final p = detail['purchase'] as Map;
    final details = (detail['details'] as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final payments = (detail['payments'] as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final returns = (detail['returns'] as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    Widget kv(String k, String v) => Padding(padding: const EdgeInsets.only(bottom: 4), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 110, child: Text(k, style: const TextStyle(fontSize: 12, color: AppColors.slate))), Expanded(child: Text(v, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)))]));
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [kv('Nomor', p['number'].toString()), kv('Tanggal', Dates.displayTimeStr(p['date']?.toString())), kv('Supplier', p['supplier_name'].toString()), kv('Catatan', (p['notes'] ?? '').toString().isEmpty ? '-' : p['notes'].toString())])),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [kv('Pembayaran', p['payment_type'] == 'credit' ? 'Kredit' : 'Tunai'), kv('Jatuh Tempo', (p['due_date'] ?? '').toString().isEmpty ? '-' : Dates.displayStr(p['due_date'].toString())), kv('Status', p['status'] == 'posted' ? 'Posted' : 'Dibatalkan'), if ((p['cancel_reason'] ?? '').toString().isNotEmpty) kv('Alasan batal', p['cancel_reason'].toString())])),
      ]),
      const SizedBox(height: 8),
      AppTable(minWidth: 700, columns: const [DataColumn(label: Text('Item')), DataColumn(label: Text('Qty'), numeric: true), DataColumn(label: Text('Harga'), numeric: true), DataColumn(label: Text('Diskon'), numeric: true), DataColumn(label: Text('Total'), numeric: true), DataColumn(label: Text('Retur'), numeric: true)], rows: details.map((d) => DataRow(cells: [
        DataCell(Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [Text(d['item_name'].toString(), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)), Text('${d['item_code']} · ${StockEffects.labels[d['stock_effect']] ?? d['stock_effect']}', style: TextStyle(fontSize: 11, color: context.mutedColor))])),
        DataCell(Text('${d['qty']} ${d['unit_name']}')),
        DataCell(MoneyText(d['price'] as int)),
        DataCell(MoneyText(d['discount'] as int)),
        DataCell(MoneyText(d['total'] as int, bold: true)),
        DataCell(Text('${d['returned_qty']}')),
      ])).toList()),
      const SizedBox(height: 12),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Pembayaran', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)), const SizedBox(height: 4),
          if (payments.isEmpty) Text('-', style: TextStyle(fontSize: 12, color: context.mutedColor))
          else for (final pay in payments) Padding(padding: const EdgeInsets.only(bottom: 5), child: Row(children: [Expanded(child: Text('${pay['number']} · ${pay['method'] == 'cash' ? 'Kas' : 'Bank'}${(pay['reference'] ?? '').toString().isNotEmpty ? ' · ${pay['reference']}' : ''}', style: const TextStyle(fontSize: 12.5))), MoneyText(pay['amount'] as int, size: 12.5, bold: true)])),
          if (returns.isNotEmpty) ...[
            const SizedBox(height: 8), const Text('Retur Pembelian', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)), const SizedBox(height: 4),
            for (final r in returns) Padding(padding: const EdgeInsets.only(bottom: 5), child: Row(children: [Expanded(child: Text('${r['number']} · ${Dates.displayTimeStr(r['date']?.toString())}', style: const TextStyle(fontSize: 12.5))), MoneyText(r['total'] as int, size: 12.5, bold: true)])),
          ],
        ])),
        const SizedBox(width: 24),
        SizedBox(width: 280, child: Column(children: [
          Row(children: [const Expanded(child: Text('Subtotal', style: TextStyle(fontSize: 12.5))), MoneyText(p['subtotal'] as int, size: 12.5)]),
          Row(children: [const Expanded(child: Text('Diskon', style: TextStyle(fontSize: 12.5))), MoneyText(-(p['discount'] as int), size: 12.5)]),
          Row(children: [Expanded(child: Text('Pajak (${((p['tax_rate'] as int) / 100).toStringAsFixed(2)}%)', style: const TextStyle(fontSize: 12.5))), MoneyText(p['tax'] as int, size: 12.5)]),
          if ((p['extra_fee'] as int) > 0) Row(children: [const Expanded(child: Text('Biaya tambahan', style: TextStyle(fontSize: 12.5))), MoneyText(p['extra_fee'] as int, size: 12.5)]),
          Divider(color: context.cardBorder),
          Row(children: [const Expanded(child: Text('Grand Total', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800))), MoneyText(p['total'] as int, size: 14.5, bold: true)]),
          Row(children: [const Expanded(child: Text('Dibayar', style: TextStyle(fontSize: 12.5))), MoneyText(p['paid'] as int, size: 12.5)]),
          Row(children: [const Expanded(child: Text('Sisa Hutang', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.danger))), MoneyText(p['due'] as int, size: 12.5, bold: true)]),
        ])),
      ]),
    ]);
  }
}

// ====================================================================== PURCHASE FORM DIALOG
class _PUnit { _PUnit(this.id, this.name, this.conv, this.isBase); final int id; final String name; final int conv; final bool isBase; }
class _PLine {
  _PLine({required this.itemId, required this.name, required this.code, required this.units, required this.baseUnitId, required this.buyPrice, required this.qty, required this.price, required this.discount, this.orderDetailId, this.maxQty});
  final int itemId; final String name, code; final List<_PUnit> units; final int baseUnitId, buyPrice;
  int unitSel = 0, qty, price, discount;
  final int? orderDetailId; final int? maxQty;
  _PUnit get unit => units.firstWhere((u) => (u.isBase ? 0 : u.id) == unitSel, orElse: () => units.first);
  int get unitId => unit.isBase ? baseUnitId : unit.id;
  int get subtotal => qty * price - discount;
}

class _PurchaseFormDialog extends ConsumerStatefulWidget {
  const _PurchaseFormDialog();
  @override
  ConsumerState<_PurchaseFormDialog> createState() => _PurchaseFormDialogState();
}

class _PurchaseFormDialogState extends ConsumerState<_PurchaseFormDialog> {
  List<Map<String, dynamic>> _suppliers = [];
  final List<_PLine> _lines = [];
  int? _supplierId;
  String _paymentType = 'cash';
  String _account = AccountCodes.cash;
  final _taxPct = TextEditingController(text: '0');
  final _billDisc = TextEditingController();
  final _extraFeeCtrl = TextEditingController();
  final _paid = TextEditingController();
  final _dueDate = TextEditingController(text: Dates.addDays(30));
  final _notes = TextEditingController();
  final _reference = TextEditingController();
  int? _poId;
  String? _poNumber;
  bool _loading = true, _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final s = await ref.read(masterRepoProvider).listSuppliers(activeOnly: true);
        if (mounted) setState(() { _suppliers = s; _loading = false; });
      } catch (_) { if (mounted) setState(() => _loading = false); }
    });
  }

  @override
  void dispose() { for (final c in [_taxPct, _billDisc, _extraFeeCtrl, _paid, _dueDate, _notes, _reference]) { c.dispose(); } super.dispose(); }

  int get _taxBp => ((double.tryParse(_taxPct.text.replaceAll(',', '.')) ?? 0) * 100).round().clamp(0, 10000);
  int get _subtotal => _lines.fold(0, (a, l) => a + l.qty * l.price);
  int get _lineDiscount => _lines.fold(0, (a, l) => a + l.discount);
  int get _billDiscount => Money.parseOrZero(_billDisc.text);
  int get _tax => Money.applyRate(_subtotal - _lineDiscount, _taxBp);
  int get _extraFee => Money.parseOrZero(_extraFeeCtrl.text);
  int get _total => _subtotal - _lineDiscount + _tax + _extraFee;
  int get _paidAmount => _paymentType == 'cash' ? _total : (Money.parseOrZero(_paid.text) > _total ? _total : Money.parseOrZero(_paid.text));

  Future<void> _addItem() async {
    final picked = await showItemPicker(context, ref, title: 'Pilih Item Pembelian', allowedEffects: const {StockEffects.inventory, StockEffects.nonInventory});
    if (picked == null || !mounted) return;
    final baseUnitId = picked['unit_id'] as int;
    final units = <_PUnit>[_PUnit(baseUnitId, picked['unit_name'].toString(), 1, true)];
    for (final c in (picked['conversions'] as List).cast<Map>()) {
      units.add(_PUnit(c['unit_id'] as int, c['unit_name']?.toString() ?? 'Satuan', c['conversion_qty'] as int, false));
    }
    final buy = picked['buy_price'] as int? ?? 0;
    setState(() => _lines.add(_PLine(itemId: picked['id'] as int, name: picked['name'].toString(), code: picked['code'].toString(), units: units, baseUnitId: baseUnitId, buyPrice: buy, qty: 1, price: buy, discount: 0)));
  }

  Future<void> _pullFromPo() async {
    final repo = ref.read(orderRepoProvider);
    final all = (await repo.listPurchaseOrders()).where((o) => [PurchaseOrderStatus.approved, PurchaseOrderStatus.sent, PurchaseOrderStatus.partial].contains(o['status'])).toList();
    if (!mounted) return;
    if (all.isEmpty) { showAppSnack(context, 'Tidak ada Purchase Order berstatus Disetujui / Dikirim / Sebagian Diterima.', warning: true); return; }
    final picked = await showAppDialog<Map<String, dynamic>>(context: context, title: 'Ambil dari Pesanan Pembelian', subtitle: 'Item dan qty mengikuti sisa yang belum diterima. Penerimaan sebagian didukung.', width: 640,
      actions: [OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
      child: Column(mainAxisSize: MainAxisSize.min, children: all.map((o) {
        final total = o['total_qty'] as int? ?? 0; final recv = o['received_qty'] as int? ?? 0;
        return ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: const CircleAvatar(radius: 15, backgroundColor: AppColors.primary, child: Icon(Icons.assignment_outlined, size: 16, color: AppColors.primary)),
          title: Text(o['number'].toString(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          subtitle: Text('${o['supplier_name']} · ${PurchaseOrderStatus.labels[o['status']]} · Diterima $recv / $total', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
          trailing: MoneyText(o['total'] as int, bold: true, size: 12.5),
          onTap: () => Navigator.pop(context, o));
      }).toList()),
    );
    if (picked == null || !mounted) return;
    final detail = await repo.purchaseOrderDetail(picked['id'] as int);
    if (detail == null || !mounted) return;
    final order = Map<String, dynamic>.from(detail['order'] as Map);
    final details = (detail['details'] as List).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final master = ref.read(masterRepoProvider);
    final newLines = <_PLine>[];
    for (final d in details) {
      final remaining = (d['qty'] as int) - (d['received_qty'] as int);
      if (remaining <= 0) continue;
      final item = await master.itemDetail(d['item_id'] as int);
      if (item == null) continue;
      final it = Map<String, dynamic>.from(item['item'] as Map);
      final baseUnitId = it['unit_id'] as int;
      final units = <_PUnit>[_PUnit(baseUnitId, it['unit_name'].toString(), 1, true)];
      for (final c in (item['conversions'] as List).cast<Map>()) {
        units.add(_PUnit(c['unit_id'] as int, c['unit_name']?.toString() ?? 'Satuan', c['conversion_qty'] as int, false));
      }
      final unitId = d['unit_id'] as int;
      final isBase = unitId == baseUnitId;
      final conv = d['conversion'] as int? ?? 1;
      final line = _PLine(
        itemId: d['item_id'] as int, name: d['item_name'].toString(), code: it['code'].toString(), units: units, baseUnitId: baseUnitId,
        buyPrice: it['buy_price'] as int? ?? 0, qty: remaining, price: d['price'] as int,
        discount: (d['discount'] as int) == 0 ? 0 : Money.roundDiv((d['discount'] as int) * remaining, d['qty'] as int),
        orderDetailId: d['id'] as int, maxQty: remaining,
      );
      line.unitSel = isBase ? 0 : unitId;
      if (isBase && conv != 1) line.unitSel = 0;
      newLines.add(line);
    }
    if (!mounted) return;
    setState(() {
      _poId = order['id'] as int; _poNumber = order['number'].toString();
      _supplierId = order['supplier_id'] as int?;
      _taxPct.text = (((order['tax_rate'] as int? ?? 0) / 100).toStringAsFixed(2)).replaceFirst(RegExp(r'\.?0+$'), '');
      _notes.text = (order['notes'] ?? '').toString();
      _lines
        ..clear()
        ..addAll(newLines);
    });
    if (newLines.isEmpty) showAppSnack(context, 'Semua item pada PO ini sudah diterima.', warning: true);
  }

  Future<void> _submit() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() { _error = null; _saving = true; });
    try {
      if (_supplierId == null) throw Exception('Pilih supplier terlebih dahulu.');
      if (_lines.isEmpty) throw Exception('Tambahkan minimal satu item.');
      for (final l in _lines) {
        if (l.qty <= 0) throw Exception('Qty ${l.name} harus lebih dari nol.');
        if (l.maxQty != null && l.qty > l.maxQty!) throw Exception('Qty ${l.name} melebihi sisa pesanan (${l.maxQty}).');
        if (l.discount < 0 || l.discount > l.qty * l.price) throw Exception('Diskon ${l.name} tidak valid.');
      }
      if (_taxBp < 0 || _taxBp > 10000) throw Exception('Tarif pajak tidak valid.');
      if (_billDiscount < 0 || _billDiscount > _subtotal - _lineDiscount) throw Exception('Diskon keseluruhan tidak valid.');
      if (_paymentType == 'credit' && DateTime.tryParse(_dueDate.text.trim()) == null) throw Exception('Tanggal jatuh tempo tidak valid.');
      final res = await ref.read(purchaseRepoProvider).createPurchase(PurchaseRequest(
        lines: _lines.map((l) => PurchaseLineRequest(itemId: l.itemId, unitId: l.unitId, qty: l.qty, price: l.price, discount: l.discount, orderDetailId: l.orderDetailId)).toList(),
        supplierId: _supplierId, paymentType: _paymentType, paidAmount: _paymentType == 'cash' ? 0 : Money.parseOrZero(_paid.text),
        billDiscount: _billDiscount, taxRateBp: _taxBp, extraFee: _extraFee, dueDate: _paymentType == 'credit' ? _dueDate.text.trim() : null,
        notes: _notes.text, accountCode: _account, purchaseOrderId: _poId, reference: _reference.text,
      ), ref.read(sessionProvider).session!);
      if (!mounted) return;
      Navigator.pop(context, true);
      debugPrint('Pembelian tersimpan: ${res['number']}');
    } catch (e) {
      if (mounted) { setState(() { _saving = false; _error = errorText(e); }); showAppSnack(context, errorText(e), error: true); }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(18), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 1080, maxHeight: MediaQuery.of(context).size.height * 0.94),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(20, 14, 12, 12), child: Row(children: [
            const Icon(Icons.add_shopping_cart_outlined, size: 21, color: AppColors.primary), const SizedBox(width: 8),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Buat Pembelian', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
              if (_poNumber != null) Text('Dari Purchase Order $_poNumber · penerimaan sebagian didukung', style: TextStyle(fontSize: 12, color: context.mutedColor)),
            ])),
            OutlinedButton.icon(onPressed: _loading ? null : _pullFromPo, icon: const Icon(Icons.assignment_outlined, size: 17), label: const Text('Ambil dari Pesanan Pembelian')),
            const SizedBox(width: 8), IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, size: 20)),
          ])),
          Divider(height: 1, color: context.cardBorder),
          if (_loading) const SizedBox(height: 260, child: Center(child: CircularProgressIndicator()))
          else Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 14, 20, 10), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 10, runSpacing: 10, children: [
              SizedBox(width: 270, child: LabeledField(label: 'Supplier', required: true, child: DropdownButtonFormField<int>(initialValue: _supplierId, isExpanded: true, isDense: true, hint: const Text('Pilih supplier', style: TextStyle(fontSize: 13)), items: _suppliers.map((s) => DropdownMenuItem<int>(value: s['id'] as int, child: Text(s['name'].toString(), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))).toList(), onChanged: (v) => setState(() => _supplierId = v)))),
              SizedBox(width: 180, child: LabeledField(label: 'Jenis pembayaran', child: DropdownButtonFormField<String>(initialValue: _paymentType, isExpanded: true, isDense: true, items: const [DropdownMenuItem(value: 'cash', child: Text('Tunai', style: TextStyle(fontSize: 13))), DropdownMenuItem(value: 'credit', child: Text('Kredit / Hutang', style: TextStyle(fontSize: 13)))], onChanged: (v) => setState(() => _paymentType = v ?? 'cash')))),
              SizedBox(width: 170, child: LabeledField(label: 'Akun kas / bank', child: DropdownButtonFormField<String>(initialValue: _account, isExpanded: true, isDense: true, items: const [DropdownMenuItem(value: AccountCodes.cash, child: Text('Kas (1001)', style: TextStyle(fontSize: 13))), DropdownMenuItem(value: AccountCodes.bank, child: Text('Bank (1002)', style: TextStyle(fontSize: 13)))], onChanged: (v) => setState(() => _account = v ?? _account)))),
              if (_paymentType == 'credit') SizedBox(width: 150, child: LabeledField(label: 'Jatuh tempo', child: DateField(controller: _dueDate))),
              SizedBox(width: 150, child: LabeledField(label: 'Referensi', child: TextField(controller: _reference, style: const TextStyle(fontSize: 13), decoration: const InputDecoration(hintText: 'No. faktur supplier')))),
            ]),
            const SizedBox(height: 12),
            Row(children: [const Text('Item Pembelian', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)), const Spacer(), OutlinedButton.icon(onPressed: _addItem, icon: const Icon(Icons.add, size: 16), label: const Text('Tambah Item'))]),
            const SizedBox(height: 6),
            if (_lines.isEmpty) Container(padding: const EdgeInsets.symmetric(vertical: 20), decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(9)), child: const EmptyState(icon: Icons.playlist_add, title: 'Belum ada item', message: 'Klik Tambah Item atau ambil dari Purchase Order.')),
            for (var i = 0; i < _lines.length; i++) _lineRow(i),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: context.softBg.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(10), border: Border.all(color: context.cardBorder)),
              child: Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.end, children: [
                SizedBox(width: 100, child: LabeledField(label: 'Pajak (%)', child: TextField(controller: _taxPct, keyboardType: const TextInputType.numberWithOptions(decimal: true), style: const TextStyle(fontSize: 13), onChanged: (_) => setState(() {})))),
                SizedBox(width: 150, child: LabeledField(label: 'Diskon keseluruhan', child: MoneyField(controller: _billDisc, onChanged: (_) => setState(() {})))),
                SizedBox(width: 140, child: LabeledField(label: 'Biaya tambahan', child: MoneyField(controller: _extraFeeCtrl, onChanged: (_) => setState(() {})))),
                if (_paymentType == 'credit') SizedBox(width: 160, child: LabeledField(label: 'Uang muka / DP', child: MoneyField(controller: _paid, onChanged: (_) => setState(() {})))),
                SizedBox(width: 280, child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('Subtotal ${Money.format(_subtotal)} · Diskon ${Money.format(_lineDiscount + _billDiscount)}', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
                  Text('Pajak ${Money.format(_tax)} · Biaya ${Money.format(_extraFee)}', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
                  Row(mainAxisSize: MainAxisSize.min, children: [const Text('Grand Total  ', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)), MoneyText(_total, size: 17, bold: true, color: AppColors.primary)]),
                  Text('Dibayar ${Money.format(_paidAmount)} · Sisa hutang ${Money.format(_total - _paidAmount)}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _total - _paidAmount > 0 ? AppColors.danger : AppColors.success)),
                ])),
                SizedBox(width: double.infinity, child: LabeledField(label: 'Catatan', child: TextField(controller: _notes, style: const TextStyle(fontSize: 13), maxLines: 2))),
              ]),
            ),
            if (_error != null) Container(margin: const EdgeInsets.only(top: 10), padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(8)), child: Row(children: [const Icon(Icons.error_outline, size: 16, color: AppColors.danger), const SizedBox(width: 7), Expanded(child: Text(_error!, style: const TextStyle(fontSize: 12.5, color: AppColors.danger)))])),
          ]))),
          Divider(height: 1, color: context.cardBorder),
          Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 14), child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            OutlinedButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Batal')), const SizedBox(width: 8),
            FilledButton.icon(onPressed: _loading || _saving ? null : _submit, icon: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save_outlined, size: 18), label: Text(_saving ? 'Menyimpan...' : 'Simpan Pembelian')),
          ])),
        ]),
      ),
    );
  }

  Widget _lineRow(int i) {
    final l = _lines[i];
    return Container(
      margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(color: context.softBg.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(9), border: Border.all(color: context.cardBorder)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('${l.name} (${l.code})${l.maxQty != null ? ' · sisa PO ${l.maxQty} ${l.unit.name}' : ''}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800))),
          Text(Money.format(l.subtotal), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.primary)),
          IconButton(tooltip: 'Hapus', onPressed: () => setState(() => _lines.removeAt(i)), icon: const Icon(Icons.close, size: 17, color: AppColors.danger)),
        ]),
        Row(children: [
          SizedBox(width: 105, child: DropdownButtonFormField<int>(initialValue: l.unitSel, isExpanded: true, isDense: true, decoration: const InputDecoration(labelText: 'Satuan'), items: l.units.map((u) => DropdownMenuItem(value: u.isBase ? 0 : u.id, child: Text(u.name, style: const TextStyle(fontSize: 12.5)))).toList(), onChanged: (v) => setState(() { l.unitSel = v ?? 0; l.price = l.buyPrice * l.unit.conv; }))),
          const SizedBox(width: 8),
          SizedBox(width: 70, child: LabeledField(label: 'Qty', child: TextFormField(initialValue: '${l.qty}', keyboardType: TextInputType.number, style: const TextStyle(fontSize: 13), onChanged: (v) => setState(() => l.qty = int.tryParse(v.trim()) ?? 0)))),
          const SizedBox(width: 8),
          SizedBox(width: 150, child: LabeledField(label: 'Harga beli / ${l.unit.name}', child: TextFormField(initialValue: l.price > 0 && l.price % 100 == 0 ? '${l.price ~/ 100}' : Money.plain(l.price), keyboardType: const TextInputType.numberWithOptions(decimal: true), style: const TextStyle(fontSize: 13), onChanged: (v) => setState(() => l.price = Money.parseOrZero(v))))),
          const SizedBox(width: 8),
          SizedBox(width: 130, child: LabeledField(label: 'Diskon item', child: TextFormField(initialValue: l.discount > 0 ? Money.plain(l.discount) : '', keyboardType: const TextInputType.numberWithOptions(decimal: true), style: const TextStyle(fontSize: 13), decoration: const InputDecoration(hintText: '0'), onChanged: (v) => setState(() => l.discount = Money.parseOrZero(v))))),
        ]),
      ]),
    );
  }
}
