import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/export_service.dart';
import '../../core/formatters.dart';
import '../../core/services.dart';
import '../../domain/models.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/item_picker.dart';

// ====================================================================== SALES ORDERS PAGE
class SalesOrdersPage extends ConsumerWidget {
  const SalesOrdersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    if (!s.can('so.view') && !s.can('so.manage')) return const AccessDenied();
    return const _OrderManagementView(isSales: true);
  }
}

// ====================================================================== PURCHASE ORDERS PAGE
class PurchaseOrdersPage extends ConsumerWidget {
  const PurchaseOrdersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    if (!s.can('po.view') && !s.can('po.manage')) return const AccessDenied();
    return const _OrderManagementView(isSales: false);
  }
}

class _OrderManagementView extends ConsumerStatefulWidget {
  const _OrderManagementView({required this.isSales});
  final bool isSales;

  @override
  ConsumerState<_OrderManagementView> createState() => _OrderManagementViewState();
}

class _OrderManagementViewState extends ConsumerState<_OrderManagementView> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _rows = [];
  String _status = '';
  bool _loading = true;
  int _page = 1;
  int _pageSize = 20;

  bool get _isSales => widget.isSales;
  Map<String, String> get _statusLabels => _isSales ? SalesOrderStatus.labels : PurchaseOrderStatus.labels;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final repo = ref.read(orderRepoProvider);
      final rows = _isSales
          ? await repo.listSalesOrders(search: _search.text, status: _status)
          : await repo.listPurchaseOrders(search: _search.text, status: _status);
      if (mounted) setState(() { _rows = rows; _loading = false; });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppSnack(context, errorText(e), error: true);
      }
    }
  }

  List<(String, String, IconData, bool)> _allowedActions(String status) {
    if (_isSales) {
      return switch (status) {
        SalesOrderStatus.draft => [
          (SalesOrderStatus.pending, 'Ajukan Persetujuan', Icons.send_outlined, false),
          (SalesOrderStatus.cancelled, 'Batalkan Pesanan', Icons.cancel_outlined, true),
        ],
        SalesOrderStatus.pending => [
          (SalesOrderStatus.approved, 'Setujui Sales Order', Icons.verified_outlined, false),
          (SalesOrderStatus.cancelled, 'Tolak / Batalkan', Icons.cancel_outlined, true),
        ],
        SalesOrderStatus.approved => [
          (SalesOrderStatus.processing, 'Tandai Sedang Diproses', Icons.inventory_outlined, false),
          (SalesOrderStatus.cancelled, 'Batalkan Pesanan', Icons.cancel_outlined, true),
        ],
        SalesOrderStatus.processing || SalesOrderStatus.partial => [
          (SalesOrderStatus.cancelled, 'Batalkan Pesanan', Icons.cancel_outlined, true),
        ],
        _ => [],
      };
    } else {
      return switch (status) {
        PurchaseOrderStatus.draft => [
          (PurchaseOrderStatus.pending, 'Ajukan Persetujuan', Icons.send_outlined, false),
          (PurchaseOrderStatus.cancelled, 'Batalkan PO', Icons.cancel_outlined, true),
        ],
        PurchaseOrderStatus.pending => [
          (PurchaseOrderStatus.approved, 'Setujui Purchase Order', Icons.verified_outlined, false),
          (PurchaseOrderStatus.cancelled, 'Tolak / Batalkan', Icons.cancel_outlined, true),
        ],
        PurchaseOrderStatus.approved => [
          (PurchaseOrderStatus.sent, 'Tandai Dikirim ke Supplier', Icons.local_shipping_outlined, false),
          (PurchaseOrderStatus.cancelled, 'Batalkan PO', Icons.cancel_outlined, true),
        ],
        PurchaseOrderStatus.sent || PurchaseOrderStatus.partial => [
          (PurchaseOrderStatus.cancelled, 'Batalkan PO', Icons.cancel_outlined, true),
        ],
        _ => [],
      };
    }
  }

  Future<void> _openForm({int? orderId}) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _OrderFormDialog(isSales: _isSales, orderId: orderId),
    );
    if (saved == true && mounted) {
      showAppSnack(context, orderId == null
          ? (_isSales ? 'Sales Order berhasil dibuat sebagai Draft.' : 'Purchase Order berhasil dibuat sebagai Draft.')
          : 'Draft pesanan berhasil diperbarui.');
      await _load();
    }
  }

  Future<void> _changeStatus(Map<String, dynamic> row, String newStatus, String actionLabel, bool danger) async {
    if (danger) {
      final ok = await showConfirmDialog(
        context,
        title: '$actionLabel (${row['number']})?',
        message: 'Status pesanan akan diubah menjadi "${_statusLabels[newStatus] ?? newStatus}". Tindakan ini tercatat pada audit log.',
        confirmText: actionLabel,
        danger: true,
      );
      if (!ok || !mounted) return;
    }
    final actor = ref.read(sessionProvider).session!;
    final repo = ref.read(orderRepoProvider);
    final ok = await runGuarded(context, () async {
      if (_isSales) {
        await repo.setSalesOrderStatus(row['id'] as int, newStatus, actor);
      } else {
        await repo.setPurchaseOrderStatus(row['id'] as int, newStatus, actor);
      }
    }, success: 'Status ${row['number']} diubah ke ${_statusLabels[newStatus] ?? newStatus}.');
    if (ok) await _load();
  }

  Future<void> _deleteDraft(Map<String, dynamic> row) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Hapus Draft ${row['number']}?',
      message: 'Draft pesanan yang dihapus tidak dapat dikembalikan.',
      confirmText: 'Hapus Draft',
      danger: true,
    );
    if (!ok || !mounted) return;
    final actor = ref.read(sessionProvider).session!;
    final repo = ref.read(orderRepoProvider);
    final done = await runGuarded(context, () async {
      if (_isSales) {
        await repo.deleteSalesOrder(row['id'] as int, actor);
      } else {
        await repo.deletePurchaseOrder(row['id'] as int, actor);
      }
    }, success: 'Draft ${row['number']} berhasil dihapus.');
    if (done) await _load();
  }

  Future<void> _showDetail(int id) async {
    final repo = ref.read(orderRepoProvider);
    final d = _isSales ? await repo.salesOrderDetail(id) : await repo.purchaseOrderDetail(id);
    if (d == null || !mounted) return;
    final order = d['order'] as Map<String, dynamic>;
    final s = ref.read(sessionProvider);
    final canManage = _isSales ? s.can('so.manage') : s.can('po.manage');
    final status = order['status'].toString();
    final canConvert = _isSales
        ? ([SalesOrderStatus.approved, SalesOrderStatus.processing, SalesOrderStatus.partial].contains(status) && s.can('pos.use'))
        : ([PurchaseOrderStatus.approved, PurchaseOrderStatus.sent, PurchaseOrderStatus.partial].contains(status) && s.can('purchase.create'));

    await showAppDialog<void>(
      context: context,
      title: _isSales ? 'Detail Pesanan Penjualan' : 'Detail Pesanan Pembelian',
      subtitle: '${order['number']} · ${_statusLabels[status] ?? status}',
      width: 880,
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup')),
        if (status == 'draft' && canManage)
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              _openForm(orderId: id);
            },
            icon: const Icon(Icons.edit_outlined, size: 17),
            label: const Text('Edit Draft'),
          ),
        if (canConvert)
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              context.go(_isSales ? '/app/pos' : '/app/purchases');
              showAppSnack(
                context,
                _isSales
                    ? 'Klik tombol "Ambil dari Pesanan Penjualan" di halaman POS untuk memenuhi SO ${order['number']}.'
                    : 'Klik "Buat Pembelian" lalu "Ambil dari Pesanan Pembelian" untuk menerima PO ${order['number']}.',
              );
            },
            icon: Icon(_isSales ? Icons.point_of_sale_outlined : Icons.add_shopping_cart_outlined, size: 17),
            label: Text(_isSales ? 'Penuhi di POS' : 'Terima di Pembelian'),
          ),
        FilledButton.icon(
          onPressed: () => _printOrderPdf(d),
          icon: const Icon(Icons.print_outlined, size: 17),
          label: const Text('Cetak Dokumen'),
        ),
      ],
      child: _OrderDetailBody(isSales: _isSales, detail: d),
    );
  }

  Future<void> _printOrderPdf(Map<String, dynamic> detail) async {
    try {
      final o = detail['order'] as Map<String, dynamic>;
      final details = (detail['details'] as List).cast<Map<String, dynamic>>();
      final db = ref.read(appDatabaseProvider).db;
      final company = await Settings.getString(db, 'company.name', fallback: kAppName);
      final address = await Settings.getString(db, 'company.address', fallback: '');
      final phone = await Settings.getString(db, 'company.phone', fallback: '');
      final partnerLabel = _isSales ? 'Pelanggan' : 'Supplier';
      final partnerName = (_isSales ? o['customer_name'] : o['supplier_name']).toString();
      final dateFieldLabel = _isSales ? 'Tgl. Pengiriman' : 'Estimasi Tiba';
      final targetDate = (_isSales ? o['delivery_date'] : o['expected_date'])?.toString() ?? '';
      final doneKey = _isSales ? 'fulfilled_qty' : 'received_qty';
      final doneHeader = _isSales ? 'Terpenuhi' : 'Diterima';

      final doc = pw.Document(title: '${o['number']}');
      pw.Widget kv(String a, String b, {bool bold = false}) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 2),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text(a, style: pw.TextStyle(fontSize: 9, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
          pw.Text(b, style: pw.TextStyle(fontSize: 9, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        ]),
      );

      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => [
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(company, style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: PdfColors.blueGrey900)),
              if (address.isNotEmpty) pw.Text(address, style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
              if (phone.isNotEmpty) pw.Text('Telp: $phone', style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
            ]),
            pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
              pw.Text(_isSales ? 'SALES ORDER' : 'PURCHASE ORDER', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.blue800)),
              pw.Text(o['number'].toString(), style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
              pw.Text('Status: ${_statusLabels[o['status']] ?? o['status']}', style: const pw.TextStyle(fontSize: 8.5)),
            ]),
          ]),
          pw.SizedBox(height: 10),
          pw.Divider(color: PdfColors.grey400),
          pw.SizedBox(height: 6),
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Text('$partnerLabel: $partnerName', style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
            pw.Text('Tanggal: ${Dates.displayTimeStr(o['date']?.toString())}${targetDate.isNotEmpty ? '   |   $dateFieldLabel: ${Dates.displayStr(targetDate)}' : ''}', style: const pw.TextStyle(fontSize: 9)),
          ]),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            headers: ['Item', 'Qty', doneHeader, 'Sisa', 'Satuan', 'Harga', 'Diskon', 'Subtotal'],
            data: details.map((d) {
              final q = d['qty'] as int;
              final f = d[doneKey] as int;
              return [
                d['item_name'].toString(),
                Qty.format(q),
                Qty.format(f),
                Qty.format(q - f < 0 ? 0 : q - f),
                d['unit_name'].toString(),
                Money.format(d['price'] as int),
                Money.format(d['discount'] as int),
                Money.format(d['subtotal'] as int),
              ];
            }).toList(),
            headerStyle: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey800),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellAlignments: {
              1: pw.Alignment.centerRight,
              2: pw.Alignment.centerRight,
              3: pw.Alignment.centerRight,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.centerRight,
              7: pw.Alignment.centerRight,
            },
          ),
          pw.SizedBox(height: 12),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.SizedBox(
              width: 220,
              child: pw.Column(children: [
                kv('Subtotal', Money.format(o['subtotal'] as int)),
                kv('Diskon', Money.format(-(o['discount'] as int))),
                kv('Pajak (${((o['tax_rate'] as int) / 100).toStringAsFixed(2)}%)', Money.format(o['tax'] as int)),
                pw.Divider(color: PdfColors.grey400),
                kv('Total Pesanan', Money.format(o['total'] as int), bold: true),
              ]),
            ),
          ),
          if ((o['notes'] ?? '').toString().trim().isNotEmpty) ...[
            pw.SizedBox(height: 12),
            pw.Text('Catatan: ${o['notes']}', style: const pw.TextStyle(fontSize: 8.5)),
          ],
        ],
      ));
      await Printing.layoutPdf(name: o['number'].toString(), onLayout: (_) async => doc.save());
    } catch (e) {
      if (mounted) showAppSnack(context, 'Gagal mencetak dokumen: ${errorText(e)}', error: true);
    }
  }

  Future<void> _exportExcel() async {
    if (_rows.isEmpty) {
      showAppSnack(context, 'Tidak ada data pesanan untuk diekspor.', warning: true);
      return;
    }
    await runGuarded(context, () async {
      final partnerCol = _isSales ? 'Pelanggan' : 'Supplier';
      final partnerKey = _isSales ? 'customer_name' : 'supplier_name';
      final targetCol = _isSales ? 'Tgl Pengiriman' : 'Estimasi Tiba';
      final targetKey = _isSales ? 'delivery_date' : 'expected_date';
      final doneCol = _isSales ? 'Qty Terpenuhi' : 'Qty Diterima';
      final doneKey = _isSales ? 'fulfilled_qty' : 'received_qty';

      final table = ReportTable(
        title: _isSales ? 'Daftar Pesanan Penjualan (Sales Order)' : 'Daftar Pesanan Pembelian (Purchase Order)',
        subtitle: 'Dicetak ${Dates.displayTime(Dates.now())}',
        columns: ['Nomor', 'Tanggal', partnerCol, targetCol, 'Total Qty', doneCol, 'Total Nilai', 'Status'],
        numericColumns: const {4, 5, 6},
        rows: _rows.map((r) => [
          r['number'].toString(),
          Dates.displayTimeStr(r['date']?.toString()),
          (r[partnerKey] ?? '-').toString(),
          Dates.displayStr(r[targetKey]?.toString()),
          '${r['total_qty'] ?? 0}',
          '${r[doneKey] ?? 0}',
          Money.plain(r['total'] as int),
          _statusLabels[r['status']] ?? r['status'].toString(),
        ]).toList(),
      );
      final saved = await ExportService.saveReportExcel(table);
      if (saved != null && mounted) showAppSnack(context, 'File Excel disimpan: $saved');
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final canManage = _isSales ? s.can('so.manage') : s.can('po.manage');
    final paged = pageSlice(_rows, _page, _pageSize);
    final activeTotal = _rows
        .where((r) => r['status'] != 'cancelled')
        .fold<int>(0, (sum, r) => sum + (r['total'] as int));
    final openCount = _rows
        .where((r) => !['completed', 'cancelled'].contains(r['status']))
        .length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PageHeader(
          title: _isSales ? 'Pesanan Penjualan (Sales Order)' : 'Pesanan Pembelian (Purchase Order)',
          subtitle: _isSales
              ? 'Kelola pesanan pelanggan dari Draft hingga Persetujuan dan tarik langsung ke POS dengan dukungan pemenuhan sebagian (partial fulfillment).'
              : 'Kelola pemesanan barang ke supplier, lacak pengiriman, dan tarik langsung ke Pembelian dengan dukungan penerimaan sebagian.',
          actions: [
            OutlinedButton.icon(
              onPressed: _exportExcel,
              icon: const Icon(Icons.table_view_outlined, size: 17),
              label: const Text('Export Excel'),
            ),
            if (_isSales && s.can('pos.use'))
              OutlinedButton.icon(
                onPressed: () => context.go('/app/pos'),
                icon: const Icon(Icons.point_of_sale_outlined, size: 17),
                label: const Text('Buka POS'),
              ),
            if (!_isSales && s.can('purchase.view'))
              OutlinedButton.icon(
                onPressed: () => context.go('/app/purchases'),
                icon: const Icon(Icons.local_shipping_outlined, size: 17),
                label: const Text('Buka Pembelian'),
              ),
            if (canManage)
              FilledButton.icon(
                onPressed: () => _openForm(),
                icon: const Icon(Icons.add, size: 18),
                label: Text(_isSales ? 'Buat Sales Order' : 'Buat Purchase Order'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        AppCard(
          padding: const EdgeInsets.all(12),
          child: Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SearchField(
              controller: _search,
              width: 290,
              hint: _isSales ? 'Cari nomor SO, pelanggan, catatan...' : 'Cari nomor PO, supplier, catatan...',
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 240), () {
                  _page = 1;
                  _load();
                });
              },
            ),
            SizedBox(
              width: 215,
              child: DropdownButtonFormField<String>(
                initialValue: _status,
                isExpanded: true,
                isDense: true,
                decoration: const InputDecoration(labelText: 'Filter Status'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Semua Status', style: TextStyle(fontSize: 13))),
                  ..._statusLabels.entries.map((e) => DropdownMenuItem(
                        value: e.key,
                        child: Text(e.value, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                      )),
                ],
                onChanged: (v) {
                  setState(() {
                    _status = v ?? '';
                    _page = 1;
                  });
                  _load();
                },
              ),
            ),
            IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh, size: 19)),
            const SizedBox(width: 6),
            Text(
              '${_rows.length} pesanan · $openCount aktif · Nilai ${Money.format(activeTotal)}',
              style: TextStyle(fontSize: 12, color: context.mutedColor, fontWeight: FontWeight.w600),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: AppCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : SingleChildScrollView(
                        child: AppTable(
                          minWidth: 1120,
                          emptyText: _isSales
                              ? 'Belum ada Pesanan Penjualan (Sales Order).'
                              : 'Belum ada Pesanan Pembelian (Purchase Order).',
                          columns: [
                            DataColumn(label: Text(_isSales ? 'Nomor SO' : 'Nomor PO')),
                            const DataColumn(label: Text('Tanggal')),
                            DataColumn(label: Text(_isSales ? 'Pelanggan' : 'Supplier')),
                            DataColumn(label: Text(_isSales ? 'Pengiriman' : 'Estimasi Tiba')),
                            DataColumn(label: Text(_isSales ? 'Pemenuhan' : 'Penerimaan')),
                            const DataColumn(label: Text('Total'), numeric: true),
                            const DataColumn(label: Text('Status')),
                            const DataColumn(label: Text('Aksi')),
                          ],
                          rows: paged.map((r) {
                            final status = r['status'].toString();
                            final totalQty = (r['total_qty'] as num?)?.toInt() ?? 0;
                            final doneQty = (r[_isSales ? 'fulfilled_qty' : 'received_qty'] as num?)?.toInt() ?? 0;
                            final remQty = totalQty - doneQty < 0 ? 0 : totalQty - doneQty;
                            final ratio = totalQty <= 0 ? 0.0 : (doneQty / totalQty).clamp(0.0, 1.0);
                            final partner = (r[_isSales ? 'customer_name' : 'supplier_name'] ?? '-').toString();
                            final targetDate = r[_isSales ? 'delivery_date' : 'expected_date']?.toString();
                            final actions = _allowedActions(status);

                            return DataRow(cells: [
                              DataCell(Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(r['number'].toString(), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                                  if ((r['notes'] ?? '').toString().trim().isNotEmpty)
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(maxWidth: 190),
                                      child: Text(r['notes'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: context.mutedColor)),
                                    ),
                                ],
                              )),
                              DataCell(Text(Dates.displayTimeStr(r['date']?.toString()), style: const TextStyle(fontSize: 12))),
                              DataCell(ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 200),
                                child: Text(partner, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                              )),
                              DataCell(Text((targetDate == null || targetDate.isEmpty) ? '-' : Dates.displayStr(targetDate), style: const TextStyle(fontSize: 12))),
                              DataCell(SizedBox(
                                width: 145,
                                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text('${Qty.format(doneQty)} / ${Qty.format(totalQty)} (Sisa ${Qty.format(remQty)})', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 4),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      value: ratio,
                                      minHeight: 5,
                                      backgroundColor: context.softBg,
                                      valueColor: AlwaysStoppedAnimation<Color>(ratio >= 1.0 ? AppColors.success : AppColors.primary),
                                    ),
                                  ),
                                ]),
                              )),
                              DataCell(MoneyText(r['total'] as int, bold: true)),
                              DataCell(StatusChip(status: status, label: _statusLabels[status] ?? status)),
                              DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                                IconButton(
                                  tooltip: 'Detail & Cetak',
                                  onPressed: () => _showDetail(r['id'] as int),
                                  icon: const Icon(Icons.visibility_outlined, size: 17),
                                ),
                                if (canManage && status == 'draft')
                                  IconButton(
                                    tooltip: 'Edit Draft',
                                    onPressed: () => _openForm(orderId: r['id'] as int),
                                    icon: const Icon(Icons.edit_outlined, size: 17),
                                  ),
                                if (canManage && (actions.isNotEmpty || status == 'draft'))
                                  PopupMenuButton<String>(
                                    tooltip: 'Ubah Status / Tindakan',
                                    icon: const Icon(Icons.more_vert, size: 18),
                                    onSelected: (val) {
                                      if (val == '__delete__') {
                                        _deleteDraft(r);
                                      } else {
                                        final act = actions.firstWhere((a) => a.$1 == val);
                                        _changeStatus(r, act.$1, act.$2, act.$4);
                                      }
                                    },
                                    itemBuilder: (_) => [
                                      for (final act in actions)
                                        PopupMenuItem<String>(
                                          value: act.$1,
                                          child: Row(children: [
                                            Icon(act.$3, size: 17, color: act.$4 ? AppColors.danger : AppColors.primary),
                                            const SizedBox(width: 8),
                                            Text(act.$2, style: TextStyle(fontSize: 12.5, color: act.$4 ? AppColors.danger : null, fontWeight: FontWeight.w600)),
                                          ]),
                                        ),
                                      if (status == 'draft') ...[
                                        const PopupMenuDivider(),
                                        const PopupMenuItem<String>(
                                          value: '__delete__',
                                          child: Row(children: [
                                            Icon(Icons.delete_outline, size: 17, color: AppColors.danger),
                                            SizedBox(width: 8),
                                            Text('Hapus Draft', style: TextStyle(fontSize: 12.5, color: AppColors.danger, fontWeight: FontWeight.w600)),
                                          ]),
                                        ),
                                      ],
                                    ],
                                  ),
                              ])),
                            ]);
                          }).toList(),
                        ),
                      ),
              ),
              Divider(height: 1, color: context.cardBorder),
              PaginationBar(
                total: _rows.length,
                page: _page,
                pageSize: _pageSize,
                onPage: (p) => setState(() => _page = p),
                onPageSize: (ps) => setState(() {
                  _pageSize = ps;
                  _page = 1;
                }),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

// ====================================================================== DETAIL BODY
class _OrderDetailBody extends StatelessWidget {
  const _OrderDetailBody({required this.isSales, required this.detail});
  final bool isSales;
  final Map<String, dynamic> detail;

  @override
  Widget build(BuildContext context) {
    final o = detail['order'] as Map<String, dynamic>;
    final lines = (detail['details'] as List).cast<Map<String, dynamic>>();
    final labels = isSales ? SalesOrderStatus.labels : PurchaseOrderStatus.labels;
    final doneKey = isSales ? 'fulfilled_qty' : 'received_qty';
    final targetDate = (o[isSales ? 'delivery_date' : 'expected_date'] ?? '').toString();

    Widget kv(String k, String v) => Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 130, child: Text(k, style: const TextStyle(fontSize: 12, color: AppColors.slate))),
        Expanded(child: Text(v, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
      ]),
    );

    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(10)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            kv('Nomor Dokumen', o['number'].toString()),
            kv('Tanggal', Dates.displayTimeStr(o['date']?.toString())),
            kv(isSales ? 'Pelanggan' : 'Supplier', (o[isSales ? 'customer_name' : 'supplier_name'] ?? '-').toString()),
          ])),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            kv('Status', labels[o['status']] ?? o['status'].toString()),
            kv(isSales ? 'Tgl. Pengiriman' : 'Estimasi Tiba', targetDate.isEmpty ? '-' : Dates.displayStr(targetDate)),
            kv('Catatan', (o['notes'] ?? '').toString().trim().isEmpty ? '-' : o['notes'].toString()),
          ])),
        ]),
      ),
      const SizedBox(height: 12),
      AppTable(
        minWidth: 760,
        columns: [
          const DataColumn(label: Text('Item')),
          const DataColumn(label: Text('Qty Pesanan'), numeric: true),
          DataColumn(label: Text(isSales ? 'Terpenuhi' : 'Diterima'), numeric: true),
          const DataColumn(label: Text('Sisa'), numeric: true),
          const DataColumn(label: Text('Harga'), numeric: true),
          const DataColumn(label: Text('Diskon'), numeric: true),
          const DataColumn(label: Text('Subtotal'), numeric: true),
        ],
        rows: lines.map((d) {
          final qty = d['qty'] as int;
          final done = d[doneKey] as int;
          final rem = qty - done < 0 ? 0 : qty - done;
          return DataRow(cells: [
            DataCell(Text(d['item_name'].toString(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5))),
            DataCell(Text('${Qty.format(qty)} ${d['unit_name']}')),
            DataCell(Text('${Qty.format(done)} ${d['unit_name']}', style: TextStyle(color: done > 0 ? AppColors.success : null, fontWeight: FontWeight.w600))),
            DataCell(Text('${Qty.format(rem)} ${d['unit_name']}', style: TextStyle(color: rem > 0 ? AppColors.warning : AppColors.success, fontWeight: FontWeight.w700))),
            DataCell(MoneyText(d['price'] as int)),
            DataCell(MoneyText(d['discount'] as int)),
            DataCell(MoneyText(d['subtotal'] as int, bold: true)),
          ]);
        }).toList(),
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerRight,
        child: SizedBox(
          width: 290,
          child: Column(children: [
            Row(children: [const Expanded(child: Text('Subtotal', style: TextStyle(fontSize: 12.5))), MoneyText(o['subtotal'] as int, size: 12.5)]),
            const SizedBox(height: 3),
            Row(children: [const Expanded(child: Text('Total Diskon', style: TextStyle(fontSize: 12.5))), MoneyText(-(o['discount'] as int), size: 12.5)]),
            const SizedBox(height: 3),
            Row(children: [
              Expanded(child: Text('Pajak (${((o['tax_rate'] as int) / 100).toStringAsFixed(2)}%)', style: const TextStyle(fontSize: 12.5))),
              MoneyText(o['tax'] as int, size: 12.5),
            ]),
            Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Divider(color: context.cardBorder)),
            Row(children: [
              const Expanded(child: Text('Grand Total', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800))),
              MoneyText(o['total'] as int, size: 15.5, bold: true, color: AppColors.primary),
            ]),
          ]),
        ),
      ),
    ]);
  }
}

// ====================================================================== ORDER FORM DIALOG
class _OrderUnitOpt {
  _OrderUnitOpt({required this.id, required this.name, required this.conversion, required this.defaultPrice});
  final int id;
  final String name;
  final int conversion;
  final int defaultPrice;
}

class _OrderLineEdit {
  _OrderLineEdit({
    required this.itemId,
    required this.code,
    required this.name,
    required this.units,
    required this.unitId,
    required this.qty,
    required this.price,
    this.discount = 0,
  })  : qtyCtrl = TextEditingController(text: '$qty'),
        priceCtrl = TextEditingController(text: price > 0 ? (price % 100 == 0 ? '${price ~/ 100}' : Money.plain(price)) : '0'),
        discCtrl = TextEditingController(text: discount > 0 ? (discount % 100 == 0 ? '${discount ~/ 100}' : Money.plain(discount)) : '');

  final int itemId;
  final String code;
  final String name;
  final List<_OrderUnitOpt> units;
  int unitId;
  int qty;
  int price;
  int discount;
  final TextEditingController qtyCtrl;
  final TextEditingController priceCtrl;
  final TextEditingController discCtrl;

  _OrderUnitOpt get currentUnit => units.firstWhere((u) => u.id == unitId, orElse: () => units.first);
  int get subtotal => qty * price - discount;

  void dispose() {
    qtyCtrl.dispose();
    priceCtrl.dispose();
    discCtrl.dispose();
  }
}

class _OrderFormDialog extends ConsumerStatefulWidget {
  const _OrderFormDialog({required this.isSales, this.orderId});
  final bool isSales;
  final int? orderId;

  @override
  ConsumerState<_OrderFormDialog> createState() => _OrderFormDialogState();
}

class _OrderFormDialogState extends ConsumerState<_OrderFormDialog> {
  List<Map<String, dynamic>> _partners = [];
  final List<_OrderLineEdit> _lines = [];
  int? _partnerId;
  final _deliveryDate = TextEditingController(text: Dates.addDays(3));
  final _taxPct = TextEditingController(text: '0');
  final _billDisc = TextEditingController();
  final _notes = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  bool get _isSales => widget.isSales;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _deliveryDate.dispose();
    _taxPct.dispose();
    _billDisc.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<List<_OrderUnitOpt>> _loadUnitsForItem(int itemId) async {
    final raw = await ref.read(masterRepoProvider).itemUnits(itemId);
    return raw.map((u) => _OrderUnitOpt(
      id: u['unit_id'] as int,
      name: u['unit_name'].toString(),
      conversion: u['conversion_qty'] as int,
      defaultPrice: (u[_isSales ? 'final_sell_price' : 'final_buy_price'] as num?)?.toInt() ?? 0,
    )).toList();
  }

  Future<void> _init() async {
    try {
      final master = ref.read(masterRepoProvider);
      final db = ref.read(appDatabaseProvider).db;
      final partners = _isSales
          ? await master.listCustomers(activeOnly: true)
          : await master.listSuppliers(activeOnly: true);
      final defaultTaxBp = await Settings.getInt(db, 'tax.default_rate', fallback: 0);
      if (!mounted) return;

      if (widget.orderId != null) {
        final repo = ref.read(orderRepoProvider);
        final detail = _isSales
            ? await repo.salesOrderDetail(widget.orderId!)
            : await repo.purchaseOrderDetail(widget.orderId!);
        if (detail != null) {
          final o = detail['order'] as Map<String, dynamic>;
          final dList = (detail['details'] as List).cast<Map<String, dynamic>>();
          _partnerId = o[_isSales ? 'customer_id' : 'supplier_id'] as int?;
          final targetDate = (o[_isSales ? 'delivery_date' : 'expected_date'] ?? '').toString();
          _deliveryDate.text = targetDate;
          final taxBp = (o['tax_rate'] as int?) ?? 0;
          _taxPct.text = (taxBp / 100).toStringAsFixed(taxBp % 100 == 0 ? 0 : 2);
          _notes.text = (o['notes'] ?? '').toString();

          var sumLineDisc = 0;
          for (final d in dList) {
            final itemId = d['item_id'] as int;
            final units = await _loadUnitsForItem(itemId);
            final itemDetail = await master.itemDetail(itemId);
            final code = (itemDetail?['item'] as Map?)?['code']?.toString() ?? 'ITM-$itemId';
            final disc = d['discount'] as int;
            sumLineDisc += disc;
            _lines.add(_OrderLineEdit(
              itemId: itemId,
              code: code,
              name: d['item_name'].toString(),
              units: units.isEmpty
                  ? [_OrderUnitOpt(id: d['unit_id'] as int, name: d['unit_name'].toString(), conversion: d['conversion'] as int? ?? 1, defaultPrice: d['price'] as int)]
                  : units,
              unitId: d['unit_id'] as int,
              qty: d['qty'] as int,
              price: d['price'] as int,
              discount: disc,
            ));
          }
          final extraBillDisc = ((o['discount'] as int?) ?? 0) - sumLineDisc;
          if (extraBillDisc > 0) {
            _billDisc.text = extraBillDisc % 100 == 0 ? '${extraBillDisc ~/ 100}' : Money.plain(extraBillDisc);
          }
        }
      } else {
        _taxPct.text = (defaultTaxBp / 100).toStringAsFixed(defaultTaxBp % 100 == 0 ? 0 : 2);
        if (!_isSales && partners.isNotEmpty) {
          _partnerId = partners.first['id'] as int;
        }
      }

      if (mounted) {
        setState(() {
          _partners = partners;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = errorText(e);
        });
      }
    }
  }

  int get _taxBp => ((double.tryParse(_taxPct.text.replaceAll(',', '.')) ?? 0) * 100).round().clamp(0, 10000);
  int get _subtotal => _lines.fold(0, (s, l) => s + l.qty * l.price);
  int get _lineDiscount => _lines.fold(0, (s, l) => s + l.discount);
  int get _billDiscount => Money.parseOrZero(_billDisc.text);
  int get _totalDiscount => _lineDiscount + _billDiscount;
  int get _tax => Money.applyRate((_subtotal - _totalDiscount) < 0 ? 0 : (_subtotal - _totalDiscount), _taxBp);
  int get _grandTotal => (_subtotal - _totalDiscount) + _tax;

  Future<void> _addItem() async {
    final picked = await showItemPicker(
      context,
      ref,
      title: _isSales ? 'Pilih Item Sales Order' : 'Pilih Item Purchase Order',
      allowedEffects: _isSales ? null : const {StockEffects.inventory, StockEffects.nonInventory},
    );
    if (picked == null || !mounted) return;
    final itemId = picked['id'] as int;
    final units = await _loadUnitsForItem(itemId);
    if (!mounted) return;
    final firstUnit = units.isNotEmpty
        ? units.first
        : _OrderUnitOpt(
            id: picked['unit_id'] as int,
            name: picked['unit_name'].toString(),
            conversion: 1,
            defaultPrice: picked[_isSales ? 'sell_price' : 'buy_price'] as int? ?? 0,
          );
    setState(() {
      _lines.add(_OrderLineEdit(
        itemId: itemId,
        code: picked['code'].toString(),
        name: picked['name'].toString(),
        units: units.isNotEmpty ? units : [firstUnit],
        unitId: firstUnit.id,
        qty: 1,
        price: firstUnit.defaultPrice,
      ));
    });
  }

  Future<void> _submit() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      if (!_isSales && _partnerId == null) {
        throw Exception('Pilih supplier terlebih dahulu.');
      }
      if (_lines.isEmpty) {
        throw Exception('Tambahkan minimal satu item pesanan.');
      }
      for (final l in _lines) {
        if (l.qty <= 0) throw Exception('Qty item ${l.name} harus lebih dari nol.');
        if (l.price < 0) throw Exception('Harga item ${l.name} tidak boleh negatif.');
        if (l.discount < 0 || l.discount > l.qty * l.price) {
          throw Exception('Diskon item ${l.name} melebihi subtotal baris.');
        }
      }
      if (_billDiscount < 0 || _billDiscount > _subtotal - _lineDiscount) {
        throw Exception('Diskon keseluruhan tidak valid.');
      }
      final targetDate = _deliveryDate.text.trim();
      if (targetDate.isNotEmpty && DateTime.tryParse(targetDate) == null) {
        throw Exception('Format tanggal tidak valid (gunakan yyyy-MM-dd).');
      }

      final req = OrderRequest(
        partnerId: _partnerId,
        deliveryDate: targetDate.isEmpty ? null : targetDate,
        taxRateBp: _taxBp,
        billDiscount: _billDiscount,
        notes: _notes.text,
        lines: _lines
            .map((l) => OrderLineRequest(
                  itemId: l.itemId,
                  unitId: l.unitId,
                  qty: l.qty,
                  price: l.price,
                  discount: l.discount,
                ))
            .toList(),
      );
      final actor = ref.read(sessionProvider).session!;
      final repo = ref.read(orderRepoProvider);
      if (_isSales) {
        await repo.saveSalesOrder(id: widget.orderId, req: req, actor: actor);
      } else {
        await repo.savePurchaseOrder(id: widget.orderId, req: req, actor: actor);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = errorText(e);
        });
        showAppSnack(context, errorText(e), error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.orderId == null
        ? (_isSales ? 'Buat Sales Order Baru' : 'Buat Purchase Order Baru')
        : (_isSales ? 'Edit Draft Sales Order' : 'Edit Draft Purchase Order');

    return Dialog(
      insetPadding: const EdgeInsets.all(18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 1020, maxHeight: MediaQuery.of(context).size.height * 0.92),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 12),
            child: Row(children: [
              Icon(_isSales ? Icons.assignment_outlined : Icons.assignment_return_outlined, size: 21, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800))),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, size: 20)),
            ]),
          ),
          Divider(height: 1, color: context.cardBorder),
          if (_loading)
            const SizedBox(height: 260, child: Center(child: CircularProgressIndicator()))
          else
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Wrap(spacing: 12, runSpacing: 12, children: [
                    SizedBox(
                      width: 310,
                      child: LabeledField(
                        label: _isSales ? 'Pelanggan' : 'Supplier',
                        required: !_isSales,
                        child: DropdownButtonFormField<int?>(
                          initialValue: _partnerId,
                          isExpanded: true,
                          isDense: true,
                          items: [
                            if (_isSales)
                              const DropdownMenuItem<int?>(value: null, child: Text('Pelanggan Umum', style: TextStyle(fontSize: 13))),
                            ..._partners.map((p) => DropdownMenuItem<int?>(
                                  value: p['id'] as int,
                                  child: Text('${p['name']} (${p['code']})', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                                )),
                          ],
                          onChanged: (v) => setState(() => _partnerId = v),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 175,
                      child: LabeledField(
                        label: _isSales ? 'Tanggal pengiriman' : 'Estimasi kedatangan',
                        child: DateField(controller: _deliveryDate),
                      ),
                    ),
                    SizedBox(
                      width: 120,
                      child: LabeledField(
                        label: 'Pajak (%)',
                        child: TextField(
                          controller: _taxPct,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          style: const TextStyle(fontSize: 13),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 175,
                      child: LabeledField(
                        label: 'Diskon keseluruhan',
                        child: MoneyField(controller: _billDisc, onChanged: (_) => setState(() {})),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  Row(children: [
                    const Text('Daftar Item Pesanan', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                    const Spacer(),
                    OutlinedButton.icon(
                      onPressed: _addItem,
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Tambah Item'),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  if (_lines.isEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 22),
                      decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(9)),
                      child: const EmptyState(
                        icon: Icons.playlist_add,
                        title: 'Belum ada item pesanan',
                        message: 'Klik Tambah Item untuk memasukkan barang ke dalam pesanan.',
                      ),
                    ),
                  for (var i = 0; i < _lines.length; i++) _buildLineRow(i),
                  const SizedBox(height: 10),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: LabeledField(
                        label: 'Catatan pesanan',
                        child: TextField(
                          controller: _notes,
                          maxLines: 3,
                          style: const TextStyle(fontSize: 13),
                          decoration: InputDecoration(
                            hintText: _isSales ? 'Instruksi pengiriman atau kesepakatan pelanggan...' : 'Catatan pemesanan untuk supplier...',
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 18),
                    Container(
                      width: 290,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: context.softBg.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: context.cardBorder),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(children: [const Expanded(child: Text('Subtotal', style: TextStyle(fontSize: 12.5))), MoneyText(_subtotal, size: 12.5)]),
                        const SizedBox(height: 4),
                        Row(children: [const Expanded(child: Text('Total Diskon', style: TextStyle(fontSize: 12.5))), MoneyText(-_totalDiscount, size: 12.5)]),
                        const SizedBox(height: 4),
                        Row(children: [const Expanded(child: Text('Pajak', style: TextStyle(fontSize: 12.5))), MoneyText(_tax, size: 12.5)]),
                        Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Divider(color: context.cardBorder)),
                        Row(children: [
                          const Expanded(child: Text('Total Pesanan', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800))),
                          MoneyText(_grandTotal, size: 16.5, bold: true, color: AppColors.primary),
                        ]),
                      ]),
                    ),
                  ]),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 12.5)),
                    ),
                ]),
              ),
            ),
          Divider(height: 1, color: context.cardBorder),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              OutlinedButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Batal')),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _loading || _saving ? null : _submit,
                icon: _saving
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.save_outlined, size: 18),
                label: Text(_saving ? 'Menyimpan...' : 'Simpan Draft Pesanan'),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _buildLineRow(int index) {
    final l = _lines[index];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: context.softBg.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: context.cardBorder),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('${l.name} (${l.code})', style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w800))),
          MoneyText(l.subtotal, bold: true, color: AppColors.primary),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Hapus baris',
            onPressed: () => setState(() {
              _lines[index].dispose();
              _lines.removeAt(index);
            }),
            icon: const Icon(Icons.close, size: 17, color: AppColors.danger),
          ),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          SizedBox(
            width: 130,
            child: LabeledField(
              label: 'Satuan',
              child: DropdownButtonFormField<int>(
                initialValue: l.units.any((u) => u.id == l.unitId) ? l.unitId : l.units.first.id,
                isExpanded: true,
                isDense: true,
                items: l.units
                    .map((u) => DropdownMenuItem<int>(
                          value: u.id,
                          child: Text(u.conversion > 1 ? '${u.name} (x${u.conversion})' : u.name, style: const TextStyle(fontSize: 12.5)),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  setState(() {
                    l.unitId = v;
                    l.price = l.currentUnit.defaultPrice;
                    l.priceCtrl.text = l.price % 100 == 0 ? '${l.price ~/ 100}' : Money.plain(l.price);
                  });
                },
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 90,
            child: LabeledField(
              label: 'Qty',
              child: TextField(
                controller: l.qtyCtrl,
                keyboardType: TextInputType.number,
                style: const TextStyle(fontSize: 13),
                onChanged: (v) => setState(() => l.qty = int.tryParse(v.trim()) ?? 0),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: LabeledField(
              label: 'Harga / ${l.currentUnit.name}',
              child: MoneyField(
                controller: l.priceCtrl,
                onChanged: (v) => setState(() => l.price = v),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: LabeledField(
              label: 'Diskon baris',
              child: MoneyField(
                controller: l.discCtrl,
                onChanged: (v) => setState(() => l.discount = v),
              ),
            ),
          ),
        ]),
      ]),
    );
  }
}

