import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/export_service.dart';
import '../../core/formatters.dart';
import '../../data/inventory_repository.dart';
import '../../domain/models.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/item_picker.dart';

// ====================================================================== INVENTORY PAGE
class InventoryPage extends ConsumerStatefulWidget {
  const InventoryPage({super.key});
  @override
  ConsumerState<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends ConsumerState<InventoryPage> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _rows = [];
  int _totalItems = 0;
  bool _lowOnly = false;
  bool _loading = true;
  int _page = 1;
  final int _pageSize = 20;
  int _stockValue = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() { _debounce?.cancel(); _search.dispose(); super.dispose(); }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final inv = ref.read(inventoryRepoProvider);
      final all = await inv.stockBalances(search: _search.text);
      final rows = _lowOnly ? all.where((m) => (m['is_low'] as bool) || (m['is_out'] as bool)).toList() : all;
      final value = all.fold<int>(0, (a, m) => a + ((m['qty'] as int) * (m['avg_cost'] as int)));
      if (!mounted) return;
      setState(() { _rows = rows; _totalItems = all.length; _stockValue = value; _loading = false; });
    } catch (e) {
      if (mounted) { setState(() => _loading = false); showAppSnack(context, errorText(e), error: true); }
    }
  }

  void _onSearch(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () { _page = 1; _load(); });
  }

  Future<void> _export(bool pdf) async {
    if (_rows.isEmpty) { showAppSnack(context, 'Tidak ada data untuk diekspor.', warning: true); return; }
    final company = ref.read(sessionProvider).database?.name ?? kAppName;
    await runGuarded(context, () async {
      final table = ReportTable(
        title: 'Nilai Persediaan', subtitle: company,
        columns: const ['Kode', 'Nama Item', 'Satuan', 'Stok', 'Min Stok', 'HPP Rata-rata', 'Nilai Persediaan', 'Status'],
        rows: _rows.map((m) => [m['code'].toString(), m['name'].toString(), m['unit_name'].toString(), '${m['qty']}', '${m['min_stock']}', Money.plain(m['avg_cost'] as int), Money.plain((m['qty'] as int) * (m['avg_cost'] as int)), (m['is_out'] as bool) ? 'Habis' : ((m['is_low'] as bool) ? 'Menipis' : 'Aman')]).toList(),
        numericColumns: const {3, 4, 5, 6},
        footer: 'Total nilai persediaan: ${Money.format(_stockValue)}',
      );
      final path = pdf ? await ExportService.saveReportPdf(table, companyName: company) : await ExportService.saveReportExcel(table);
      if (path != null && mounted) showAppSnack(context, '${pdf ? 'PDF' : 'Excel'} disimpan: $path');
    });
  }

  Future<void> _showAdjustments() async {
    final inv = ref.read(inventoryRepoProvider);
    final list = await inv.adjustments(limit: 100);
    if (!mounted) return;
    await showAppDialog<void>(
      context: context, title: 'Riwayat Penyesuaian Stok', subtitle: 'Semua stok awal, koreksi, dan opname yang telah dibukukan.', width: 780,
      actions: [OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
      child: list.isEmpty
          ? const EmptyState(icon: Icons.tune, title: 'Belum ada penyesuaian stok')
          : Column(mainAxisSize: MainAxisSize.min, children: list.map((a) {
              final isOpname = a['type'] == AdjustmentTypes.opname;
              return ListTile(
                dense: true, contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(radius: 15, backgroundColor: AppColors.primary.withValues(alpha: 0.1), child: Icon(isOpname ? Icons.fact_check_outlined : Icons.tune, size: 16, color: AppColors.primary)),
                title: Text('${a['number']} · ${AdjustmentTypes.labels[a['type']] ?? a['type']}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                subtitle: Text('${Dates.displayTimeStr(a['date']?.toString())}${(a['reference'] ?? '').toString().isNotEmpty ? ' · Ref: ${a['reference']}' : ''}${(a['note'] ?? '').toString().isNotEmpty ? '\n${a['note']}' : ''}', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
                trailing: MoneyText(a['total_cost'] as int, bold: true, size: 12),
                onTap: () async {
                  final details = await inv.adjustmentDetails(a['id'] as int);
                  if (!mounted) return;
                  await showAppDialog<void>(
                    context: context, title: 'Detail ${a['number']}', width: 720,
                    actions: [OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
                    child: AppTable(minWidth: 620, columns: const [DataColumn(label: Text('Item')), DataColumn(label: Text('Qty'), numeric: true), DataColumn(label: Text('Satuan')), DataColumn(label: Text('System'), numeric: true), DataColumn(label: Text('Dihitung'), numeric: true), DataColumn(label: Text('Selisih'), numeric: true), DataColumn(label: Text('HPP'), numeric: true)], rows: details.map((d) => DataRow(cells: [
                      DataCell(Text(d['item_name'].toString(), style: const TextStyle(fontWeight: FontWeight.w600))),
                      DataCell(Text('${d['qty']}')), DataCell(Text(d['unit_name'].toString())),
                      DataCell(Text('${d['system_qty']}')), DataCell(Text('${d['counted_qty']}')),
                      DataCell(Text('${d['diff_qty'] > 0 ? '+' : ''}${d['diff_qty']}', style: TextStyle(color: (d['diff_qty'] as int) < 0 ? AppColors.danger : null, fontWeight: FontWeight.w700))),
                      DataCell(MoneyText(d['cost_per_base'] as int)),
                    ])).toList()),
                  );
                },
              );
            }).toList()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    if (!s.can('inventory.view') && !s.can('inventory.adjust')) return const AccessDenied();
    final lowCount = _rows.where((m) => (m['is_low'] as bool) && !(m['is_out'] as bool)).length;
    final outCount = _rows.where((m) => m['is_out'] as bool).length;
    final paged = pageSlice(_rows, _page, _pageSize);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PageHeader(title: 'Stok / Inventory', subtitle: 'Saldo stok aktual, nilai persediaan (average cost), dan peringatan stok menipis.', actions: [
          OutlinedButton.icon(onPressed: _showAdjustments, icon: const Icon(Icons.history, size: 17), label: const Text('Riwayat Penyesuaian')),
          OutlinedButton.icon(onPressed: () => _export(false), icon: const Icon(Icons.table_view_outlined, size: 17), label: const Text('Export Excel')),
          OutlinedButton.icon(onPressed: () => _export(true), icon: const Icon(Icons.picture_as_pdf_outlined, size: 17), label: const Text('Export PDF')),
          if (s.can('inventory.adjust')) FilledButton.icon(onPressed: () => context.go('/app/stock-in'), icon: const Icon(Icons.add_box_outlined, size: 18), label: const Text('Tambah Stok')),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: StatCard(title: 'Jumlah SKU Aktif', value: '$_totalItems', icon: Icons.inventory_2_outlined, color: AppColors.primary)),
          const SizedBox(width: 10),
          Expanded(child: StatCard(title: 'Nilai Persediaan', value: Money.format(_stockValue), icon: Icons.account_balance_wallet_outlined, color: AppColors.primary)),
          const SizedBox(width: 10),
          Expanded(child: StatCard(title: 'Stok Menipis', value: '$lowCount', icon: Icons.warning_amber_rounded, color: AppColors.warning)),
          const SizedBox(width: 10),
          Expanded(child: StatCard(title: 'Stok Habis', value: '$outCount', icon: Icons.error_outline, color: AppColors.danger)),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SearchField(controller: _search, hint: 'Cari nama, kode, barcode...', width: 300, onChanged: _onSearch),
          FilterChip(label: const Text('Hanya stok menipis / habis'), selected: _lowOnly, onSelected: (v) { setState(() { _lowOnly = v; _page = 1; }); _load(); }),
          IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh, size: 19)),
        ]),
        const SizedBox(height: 10),
        Expanded(child: AppCard(padding: EdgeInsets.zero, child: Column(children: [
          Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : SingleChildScrollView(child: AppTable(
            minWidth: 980, emptyText: 'Belum ada barang persediaan.',
            columns: const [DataColumn(label: Text('Item')), DataColumn(label: Text('Jenis')), DataColumn(label: Text('Lokasi')), DataColumn(label: Text('Stok'), numeric: true), DataColumn(label: Text('Min / Max'), numeric: true), DataColumn(label: Text('HPP Rata-rata'), numeric: true), DataColumn(label: Text('Nilai'), numeric: true), DataColumn(label: Text('Status'))],
            rows: paged.map((m) {
              final out = m['is_out'] as bool; final low = m['is_low'] as bool;
              return DataRow(cells: [
                DataCell(Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ConstrainedBox(constraints: const BoxConstraints(maxWidth: 250), child: Text(m['name'].toString(), overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5))),
                  Text('${m['code']}${(m['location'] ?? '').toString().isNotEmpty ? ' · ${m['location']}' : ''}', style: TextStyle(fontSize: 11, color: context.mutedColor)),
                ])),
                DataCell(Text(m['type_name'].toString())),
                DataCell(Text((m['location'] ?? '').toString().isEmpty ? '-' : m['location'].toString())),
                DataCell(Text('${Qty.format(m['qty'] as int)} ${m['unit_name']}', style: TextStyle(fontWeight: FontWeight.w800, color: out ? AppColors.danger : (low ? AppColors.warning : null)))),
                DataCell(Text('${m['min_stock']} / ${m['max_stock']}')),
                DataCell(MoneyText(m['avg_cost'] as int)),
                DataCell(MoneyText((m['qty'] as int) * (m['avg_cost'] as int), bold: true)),
                DataCell(StatusChip(status: out ? 'cancelled' : (low ? 'pending' : 'ok'), label: out ? 'Habis' : (low ? 'Menipis' : 'Aman'))),
              ]);
            }).toList(),
          ))),
          Divider(height: 1, color: context.cardBorder),
          PaginationBar(total: _rows.length, page: _page, pageSize: _pageSize, onPage: (p) => setState(() => _page = p)),
        ]))),
      ]),
    );
  }
}

// ====================================================================== STOCK CARD PAGE
class StockCardPage extends ConsumerStatefulWidget {
  const StockCardPage({super.key, this.initialItemId});
  final int? initialItemId;
  @override
  ConsumerState<StockCardPage> createState() => _StockCardPageState();
}

class _StockCardPageState extends ConsumerState<StockCardPage> {
  final _from = TextEditingController(text: Dates.date(Dates.startOfMonth(Dates.now())));
  final _to = TextEditingController(text: Dates.today());
  final _ref = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _moves = [];
  int? _itemId;
  String? _type;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _itemId = widget.initialItemId;
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() { _debounce?.cancel(); _from.dispose(); _to.dispose(); _ref.dispose(); super.dispose(); }

  Future<void> _init() async {
    try {
      final items = await ref.read(masterRepoProvider).listItems();
      if (!mounted) return;
      final inv = items.where((m) => m['stock_effect'] == StockEffects.inventory).toList();
      setState(() { _items = inv; _itemId ??= inv.isNotEmpty ? inv.first['id'] as int : null; });
      await _load();
    } catch (e) {
      if (mounted) { setState(() => _loading = false); showAppSnack(context, errorText(e), error: true); }
    }
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final rows = _itemId == null ? <Map<String, dynamic>>[] : await ref.read(inventoryRepoProvider).stockMovements(
        itemId: _itemId, from: _from.text.trim().isEmpty ? null : _from.text.trim(), to: _to.text.trim().isEmpty ? null : _to.text.trim(), type: _type, reference: _ref.text,
      );
      if (mounted) setState(() { _moves = rows; _loading = false; });
    } catch (e) {
      if (mounted) { setState(() => _loading = false); showAppSnack(context, errorText(e), error: true); }
    }
  }

  Future<void> _export(bool pdf) async {
    if (_itemId == null || _moves.isEmpty) { showAppSnack(context, 'Pilih item dengan data pergerakan untuk diekspor.', warning: true); return; }
    final item = _items.firstWhere((e) => e['id'] == _itemId);
    final company = ref.read(sessionProvider).database?.name ?? kAppName;
    await runGuarded(context, () async {
      final table = ReportTable(
        title: 'Kartu Stok - ${item['name']}',
        subtitle: '$company · Periode ${_from.text} s/d ${_to.text}',
        columns: const ['Tanggal', 'Nomor Dokumen', 'Jenis', 'Keterangan', 'Masuk', 'Keluar', 'Saldo', 'HPP / Unit', 'Nilai'],
        rows: _moves.map((m) => [
          Dates.displayTimeStr(m['date']?.toString()), m['document_no'].toString(), StockMoveType.labelOf(m['type'].toString()),
          (m['note'] ?? '').toString().isEmpty ? '-' : m['note'].toString(),
          (m['qty_in'] as int) > 0 ? '${m['qty_in']}' : '-', (m['qty_out'] as int) > 0 ? '${m['qty_out']}' : '-',
          '${m['balance']}', Money.plain(m['cost_per_base'] as int), Money.plain(m['value_change'] as int),
        ]).toList(),
        numericColumns: const {4, 5, 6, 7, 8},
      );
      final path = pdf ? await ExportService.saveReportPdf(table, companyName: company) : await ExportService.saveReportExcel(table);
      if (path != null && mounted) showAppSnack(context, '${pdf ? 'PDF' : 'Excel'} disimpan: $path');
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    if (!s.can('stockcard.view') && !s.can('inventory.view')) return const AccessDenied();
    final item = _items.where((e) => e['id'] == _itemId).firstOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PageHeader(title: 'Kartu Stok', subtitle: 'Riwayat pergerakan stok per item: stok masuk, stok keluar, saldo berjalan, dan nilai persediaan.', actions: [
          OutlinedButton.icon(onPressed: () => _export(false), icon: const Icon(Icons.table_view_outlined, size: 17), label: const Text('Export Excel')),
          OutlinedButton.icon(onPressed: () => _export(true), icon: const Icon(Icons.picture_as_pdf_outlined, size: 17), label: const Text('Export PDF')),
        ]),
        const SizedBox(height: 12),
        AppCard(padding: const EdgeInsets.all(12), child: Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(width: 290, child: DropdownButtonFormField<int>(
            initialValue: _itemId, isExpanded: true, isDense: true, decoration: const InputDecoration(labelText: 'Item'),
            items: _items.map((m) => DropdownMenuItem<int>(value: m['id'] as int, child: Text('${m['code']} - ${m['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)))).toList(),
            onChanged: (v) { setState(() => _itemId = v); _load(); },
          )),
          SizedBox(width: 132, child: LabeledField(label: 'Dari tanggal', child: DateField(controller: _from, onChanged: (_) => _load()))),
          SizedBox(width: 132, child: LabeledField(label: 'Sampai tanggal', child: DateField(controller: _to, onChanged: (_) => _load()))),
          SizedBox(width: 170, child: DropdownButtonFormField<String?>(
            initialValue: _type, isExpanded: true, isDense: true, decoration: const InputDecoration(labelText: 'Jenis transaksi'),
            items: [const DropdownMenuItem<String?>(value: null, child: Text('Semua jenis', style: TextStyle(fontSize: 12.5))), ...StockMoveType.values.map((t) => DropdownMenuItem<String?>(value: t.code, child: Text(t.label, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5))))],
            onChanged: (v) { setState(() => _type = v); _load(); },
          )),
          SizedBox(width: 190, child: LabeledField(label: 'Referensi / keterangan', child: TextField(controller: _ref, style: const TextStyle(fontSize: 12.5), decoration: const InputDecoration(hintText: 'Cari referensi...'), onChanged: (_) { _debounce?.cancel(); _debounce = Timer(const Duration(milliseconds: 300), _load); }))),
          IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh, size: 19)),
        ])),
        if (item != null) Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 2),
          child: Row(children: [
            Expanded(child: Text('${item['name']} · ${item['code']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800))),
            Text('Mutasi: ${_moves.length} baris · Stok saat ini: ${Qty.format(item['stock_qty'] as int)} ${item['unit_name']}', style: TextStyle(fontSize: 12, color: context.mutedColor)),
          ]),
        ),
        const SizedBox(height: 8),
        Expanded(child: AppCard(padding: EdgeInsets.zero, child: _itemId == null
            ? const EmptyState(icon: Icons.inventory_2_outlined, title: 'Belum ada barang persediaan', message: 'Tambahkan item bertipe Barang Persediaan terlebih dahulu.')
            : _loading ? const Center(child: CircularProgressIndicator()) : SingleChildScrollView(child: AppTable(
                minWidth: 980, emptyText: 'Tidak ada pergerakan stok pada filter ini.',
                columns: const [DataColumn(label: Text('Tanggal')), DataColumn(label: Text('Nomor Dokumen')), DataColumn(label: Text('Jenis')), DataColumn(label: Text('Keterangan')), DataColumn(label: Text('Masuk'), numeric: true), DataColumn(label: Text('Keluar'), numeric: true), DataColumn(label: Text('Saldo'), numeric: true), DataColumn(label: Text('HPP / Unit'), numeric: true), DataColumn(label: Text('Nilai'), numeric: true)],
                rows: _moves.reversed.map((m) => DataRow(cells: [
                  DataCell(Text(Dates.displayTimeStr(m['date']?.toString()), style: const TextStyle(fontSize: 12))),
                  DataCell(Text(m['document_no'].toString(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
                  DataCell(Text(StockMoveType.labelOf(m['type'].toString()), style: const TextStyle(fontSize: 12))),
                  DataCell(ConstrainedBox(constraints: const BoxConstraints(maxWidth: 240), child: Text((m['note'] ?? '').toString().isEmpty ? '-' : m['note'].toString(), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)))),
                  DataCell(Text((m['qty_in'] as int) > 0 ? '+${m['qty_in']}' : '-', style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.w700))),
                  DataCell(Text((m['qty_out'] as int) > 0 ? '-${m['qty_out']}' : '-', style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700))),
                  DataCell(Text('${m['balance']}', style: const TextStyle(fontWeight: FontWeight.w800))),
                  DataCell(MoneyText(m['cost_per_base'] as int)),
                  DataCell(MoneyText(m['value_change'] as int)),
                ])).toList(),
              )))),
      ]),
    );
  }
}

// ====================================================================== STOCK IN / ADJUSTMENT PAGE
class _AdjUnit {
  _AdjUnit(this.unitId, this.name, this.conversion, this.isBase);
  final int unitId; final String name; final int conversion; final bool isBase;
}

class _AdjLine {
  _AdjLine({required this.itemId, required this.name, required this.code, required this.systemQty, required this.unitName, required this.units, required this.qty, required this.cost})
      : costCtrl = TextEditingController(text: cost > 0 ? (cost % 100 == 0 ? '${cost ~/ 100}' : Money.plain(cost)) : '');
  final int itemId; final String name, code, unitName; final int systemQty;
  final List<_AdjUnit> units;
  final TextEditingController costCtrl;
  int unitId = 0;
  int qty;
  int cost;
  bool get isBase => unitId == 0;
  _AdjUnit get unit => units.firstWhere((u) => u.unitId == unitId, orElse: () => units.first);
  void dispose() => costCtrl.dispose();
}

class StockInPage extends ConsumerStatefulWidget {
  const StockInPage({super.key, this.initialType = AdjustmentTypes.opening});
  final String initialType;
  @override
  ConsumerState<StockInPage> createState() => _StockInPageState();
}

class _StockInPageState extends ConsumerState<StockInPage> {
  late String _type = widget.initialType;

  @override
  void didUpdateWidget(covariant StockInPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialType != widget.initialType) setState(() => _type = widget.initialType);
  }
  final _date = TextEditingController(text: Dates.today());
  final _ref = TextEditingController();
  final _note = TextEditingController();
  final List<_AdjLine> _lines = [];
  List<Map<String, dynamic>> _recent = [];
  bool _saving = false, _loadingRecent = true;
  String? _error;

  @override
  void initState() { super.initState(); WidgetsBinding.instance.addPostFrameCallback((_) => _loadRecent()); }
  @override
  void dispose() {
    for (final l in _lines) { l.dispose(); }
    _date.dispose(); _ref.dispose(); _note.dispose(); super.dispose();
  }

  Future<void> _loadRecent() async {
    try {
      final r = await ref.read(inventoryRepoProvider).adjustments(limit: 30);
      if (mounted) setState(() { _recent = r; _loadingRecent = false; });
    } catch (_) { if (mounted) setState(() => _loadingRecent = false); }
  }

  bool get _isOpname => _type == AdjustmentTypes.opname;
  bool get _isOut => _type == AdjustmentTypes.damaged || _type == AdjustmentTypes.lost;
  bool get _showCost => !_isOpname && !_isOut;

  Future<void> _addItem() async {
    final picked = await showItemPicker(context, ref, title: 'Pilih Item untuk Penyesuaian Stok', inventoryOnly: true, excludedIds: _lines.map((e) => e.itemId).toSet());
    if (picked == null || !mounted) return;
    final units = <_AdjUnit>[_AdjUnit(0, picked['unit_name'].toString(), 1, true)];
    for (final c in (picked['conversions'] as List).cast<Map>()) {
      units.add(_AdjUnit(c['unit_id'] as int, c['unit_name']?.toString() ?? 'Satuan', c['conversion_qty'] as int, false));
    }
    setState(() {
      final line = _AdjLine(itemId: picked['id'] as int, name: picked['name'].toString(), code: picked['code'].toString(), systemQty: picked['stock_qty'] as int? ?? 0, unitName: picked['unit_name'].toString(), units: units, qty: 1, cost: picked['buy_price'] as int? ?? 0);
      _lines.add(line);
    });
  }

  Future<void> _submit() async {
    if (_saving) return;
    setState(() { _error = null; _saving = true; });
    try {
      if (_lines.isEmpty) throw Exception('Tambahkan minimal satu item.');
      if (_note.text.trim().isEmpty) throw Exception('Alasan / keterangan penyesuaian wajib diisi.');
      final dt = DateTime.tryParse(_date.text.trim());
      if (dt == null) throw Exception('Tanggal tidak valid (format yyyy-MM-dd).');
      final dateStr = '${Dates.date(dt)} ${Dates.time(Dates.now())}:00';
      final req = StockAdjustmentRequest(
        type: _type, date: dateStr, reference: _ref.text.trim(), note: _note.text.trim(),
        lines: _lines.map((l) {
          final u = l.unit;
          return StockAdjustmentInput(
            itemId: l.itemId, itemName: l.name, unitId: u.unitId > 0 ? u.unitId : l.units.first.unitId,
            unitName: u.name, conversion: u.conversion, qty: l.qty,
            countedQty: _isOpname ? l.qty : null,
            costPerBase: _showCost ? l.cost : null,
            note: _type == AdjustmentTypes.opname ? 'Stok fisik: ${l.qty} ${u.name}' : '',
          );
        }).toList(),
      );
      final number = await ref.read(inventoryRepoProvider).postAdjustment(req, ref.read(sessionProvider).session!);
      if (!mounted) return;
      for (final l in _lines) { l.dispose(); }
      setState(() { _saving = false; _lines.clear(); _ref.clear(); _note.clear(); });
      showAppSnack(context, 'Penyesuaian stok $number berhasil dibukukan.');
      await _loadRecent();
    } catch (e) {
      if (mounted) { setState(() { _saving = false; _error = errorText(e); }); showAppSnack(context, errorText(e), error: true); }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    if (!s.can('inventory.adjust')) return const AccessDenied();
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const PageHeader(title: 'Tambah Stok / Penyesuaian', subtitle: 'Posting stok awal, koreksi, barang ditemukan/rusak/hilang, atau hasil stok opname. Semua tercatat di kartu stok, jurnal, dan audit log.'),
        const SizedBox(height: 12),
        Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 3, child: AppCard(padding: EdgeInsets.zero, child: Column(children: [
            Expanded(child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: 10, runSpacing: 10, children: [
                SizedBox(width: 210, child: LabeledField(label: 'Jenis penyesuaian', required: true, child: DropdownButtonFormField<String>(initialValue: _type, isExpanded: true, isDense: true, items: AdjustmentTypes.labels.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))).toList(), onChanged: (v) { setState(() { _type = v ?? _type; for (final l in _lines) { if (!_showCost && l.cost < 0) l.cost = 0; } }); }))),
                SizedBox(width: 150, child: LabeledField(label: 'Tanggal', required: true, child: DateField(controller: _date))),
                SizedBox(width: 190, child: LabeledField(label: 'Referensi', child: TextField(controller: _ref, style: const TextStyle(fontSize: 13), decoration: const InputDecoration(hintText: 'No. dokumen / surat jalan')))),
                SizedBox(width: 260, child: LabeledField(label: 'Alasan / keterangan', required: true, child: TextField(controller: _note, style: const TextStyle(fontSize: 13), decoration: const InputDecoration(hintText: 'Contoh: stok awal periode, opname akhir bulan')))),
              ]),
              const SizedBox(height: 12),
              Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(8)), child: Row(children: [
                const Icon(Icons.info_outline, size: 17, color: AppColors.primary), const SizedBox(width: 8),
                Expanded(child: Text(switch (_type) {
                  AdjustmentTypes.opening => 'Stok awal menambah stok dan dijurnal sebagai Persediaan (debit) lawan Modal (kredit). Isi jumlah fisik yang ada.',
                  AdjustmentTypes.opname => 'Isi jumlah fisik hasil hitung. Sistem menghitung selisih terhadap stok sistem dan menyesuaikan stok secara otomatis.',
                  AdjustmentTypes.damaged || AdjustmentTypes.lost => 'Barang rusak/hilang mengurangi stok dan dijurnal sebagai selisih persediaan (5101).',
                  _ => 'Penambahan stok akan menambah persediaan dan dijurnal lawan Selisih Persediaan (5101) atau Modal untuk stok awal.',
                }, style: TextStyle(fontSize: 12, color: context.mutedColor))),
              ])),
              const SizedBox(height: 12),
              Row(children: [
                const Text('Item Penyesuaian', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                const Spacer(),
                OutlinedButton.icon(onPressed: _addItem, icon: const Icon(Icons.add, size: 16), label: const Text('Tambah Item')),
              ]),
              const SizedBox(height: 8),
              if (_lines.isEmpty) Container(padding: const EdgeInsets.symmetric(vertical: 24), decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(9)), child: const EmptyState(icon: Icons.playlist_add, title: 'Belum ada item', message: 'Klik Tambah Item untuk memilih barang persediaan.')),
              for (var i = 0; i < _lines.length; i++) _buildLine(i, _lines[i]),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 12.5))),
            ]))),
            Divider(height: 1, color: context.cardBorder),
            Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 12), child: Row(children: [
              Expanded(child: Text('${_lines.length} item · Total nilai estimasi ${Money.format(_lines.fold<int>(0, (a, l) => a + (_showCost ? l.qty * l.unit.conversion * l.cost : (_isOpname ? 0 : l.qty * l.unit.conversion * 0))))}', style: TextStyle(fontSize: 12, color: context.mutedColor))),
              OutlinedButton(onPressed: _saving || _lines.isEmpty ? null : () => setState(() { for (final l in _lines) { l.dispose(); } _lines.clear(); _error = null; }), child: const Text('Kosongkan')),
              const SizedBox(width: 8),
              FilledButton.icon(onPressed: _saving ? null : _submit, icon: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save_outlined, size: 18), label: Text(_saving ? 'Menyimpan...' : 'Posting Penyesuaian')),
            ])),
          ]))),
          const SizedBox(width: 12),
          Expanded(flex: 2, child: AppCard(padding: EdgeInsets.zero, title: null, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.fromLTRB(14, 14, 8, 6), child: Row(children: [const Expanded(child: Text('Penyesuaian Terbaru', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800))), IconButton(onPressed: _loadRecent, icon: const Icon(Icons.refresh, size: 18))])),
            Expanded(child: _loadingRecent ? const Center(child: CircularProgressIndicator()) : _recent.isEmpty ? const EmptyState(icon: Icons.tune, title: 'Belum ada penyesuaian') : ListView.separated(padding: const EdgeInsets.fromLTRB(14, 0, 14, 12), itemCount: _recent.length, separatorBuilder: (_, _) => Divider(height: 14, color: context.cardBorder), itemBuilder: (_, i) {
              final a = _recent[i];
              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(a['number'].toString(), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
                  Text(AdjustmentTypes.labels[a['type']] ?? a['type'].toString(), style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
                  Text('${Dates.displayTimeStr(a['date']?.toString())}${(a['note'] ?? '').toString().isNotEmpty ? ' · ${a['note']}' : ''}', style: TextStyle(fontSize: 11, color: context.mutedColor), maxLines: 2, overflow: TextOverflow.ellipsis),
                ])),
                MoneyText(a['total_cost'] as int, size: 12, bold: true),
              ]);
            })),
          ]))),
        ])),
      ]),
    );
  }

  Widget _buildLine(int i, _AdjLine l) {
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: context.softBg.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(9), border: Border.all(color: context.cardBorder)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${l.name} (${l.code})', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
            Text('Stok sistem: ${Qty.format(l.systemQty)} ${l.unitName}${_isOpname ? ' · Stok fisik akan dicatat ${l.qty} ${l.unit.name}' : ''}', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
          ])),
          IconButton(tooltip: 'Hapus baris', onPressed: () => setState(() { _lines[i].dispose(); _lines.removeAt(i); }), icon: const Icon(Icons.close, size: 17, color: AppColors.danger)),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          SizedBox(width: 110, child: DropdownButtonFormField<int>(initialValue: l.unitId, isExpanded: true, isDense: true, decoration: const InputDecoration(labelText: 'Satuan'), items: l.units.map((u) => DropdownMenuItem(value: u.isBase ? 0 : u.unitId, child: Text(u.name, style: const TextStyle(fontSize: 12.5)))).toList(), onChanged: (v) => setState(() { l.unitId = v ?? 0; if (_showCost) l.cost = _showCost ? ((_type == AdjustmentTypes.correction && l.unit.conversion > 1) ? l.cost : l.cost) : 0; }))),
          const SizedBox(width: 8),
          SizedBox(width: 100, child: LabeledField(label: _isOpname ? 'Stok fisik' : 'Qty', child: TextFormField(initialValue: '${l.qty}', keyboardType: TextInputType.number, style: const TextStyle(fontSize: 13), decoration: const InputDecoration(hintText: '0'), onChanged: (v) => l.qty = int.tryParse(v.trim()) ?? 0))),
          if (_showCost) ...[
            const SizedBox(width: 8),
            Expanded(child: LabeledField(label: 'HPP / ${l.unit.name}', child: MoneyField(controller: l.costCtrl, onChanged: (v) => l.cost = v))),
          ],
          if (_isOpname) ...[
            const SizedBox(width: 8),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Selisih', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)), const SizedBox(height: 5),
              Padding(padding: const EdgeInsets.symmetric(vertical: 11), child: Builder(builder: (ctx) {
                final diff = l.qty * l.unit.conversion - l.systemQty;
                return Text('${diff > 0 ? '+' : ''}${Qty.format(diff)} ${l.unitName}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: diff == 0 ? ctx.mutedColor : (diff > 0 ? AppColors.success : AppColors.danger)));
              })),
            ])),
          ],
        ]),
      ]),
    );
  }
}
