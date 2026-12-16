import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/export_service.dart';
import '../../core/formatters.dart';
import '../../data/inventory_repository.dart';
import '../../data/master_repository.dart';
import '../../domain/models.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

// ====================================================================== ITEMS PAGE
class ItemsPage extends ConsumerStatefulWidget {
  const ItemsPage({super.key});
  @override
  ConsumerState<ItemsPage> createState() => _ItemsPageState();
}

class _ItemsPageState extends ConsumerState<ItemsPage> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _types = [];
  List<Map<String, dynamic>> _brands = [];
  int? _typeFilter, _brandFilter;
  String _stockFilter = 'all';
  String _statusFilter = 'all';
  bool _loading = true;
  bool _busy = false;
  int _page = 1;
  int _pageSize = 20;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final master = ref.read(masterRepoProvider);
      final types = await master.listItemTypes();
      final brands = await master.listBrands();
      if (mounted) setState(() { _types = types; _brands = brands; });
      await _load();
    } catch (e) {
      if (mounted) { setState(() => _loading = false); showAppSnack(context, errorText(e), error: true); }
    }
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final list = await ref.read(masterRepoProvider).listItems(search: _search.text, typeId: _typeFilter, brandId: _brandFilter);
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (e) {
      if (mounted) { setState(() => _loading = false); showAppSnack(context, errorText(e), error: true); }
    }
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () { setState(() => _page = 1); _load(); });
  }

  String get _companyName => ref.read(sessionProvider).database?.name ?? kAppName;
  String _img(Object? rel) => resolveItemImage(ref.read(appPathsProvider), ref.read(sessionProvider).database?.id ?? '', rel as String?);

  Future<void> _exportExcel() async {
    if (_items.isEmpty) { showAppSnack(context, 'Tidak ada data untuk diekspor.', warning: true); return; }
    await runGuarded(context, () async {
      final table = ReportTable(title: 'Daftar Item', subtitle: _companyName, columns: const [
        'Kode', 'Nama', 'SKU', 'Barcode', 'Jenis', 'Merk', 'Satuan', 'Harga Beli', 'Harga Jual', 'Harga Grosir', 'Stok', 'Min Stok', 'Status',
      ], rows: _items.map((m) => [
        m['code'].toString(), m['name'].toString(), (m['sku'] ?? '').toString(), (m['barcode'] ?? '').toString(),
        (m['type_name'] ?? '').toString(), (m['brand_name'] ?? '-').toString(), (m['unit_name'] ?? '').toString(),
        Money.plain(m['buy_price'] as int), Money.plain(m['sell_price'] as int), Money.plain(m['wholesale_price'] as int),
        '${m['stock_qty']}', '${m['min_stock']}', (m['is_active'] as int) == 1 ? 'Aktif' : 'Nonaktif',
      ]).toList(), numericColumns: {7, 8, 9, 10, 11});
      final path = await ExportService.saveReportExcel(table, fileName: 'Daftar_Item');
      if (path != null && mounted) showAppSnack(context, 'Excel disimpan: $path');
    });
  }

  Future<void> _exportPdf() async {
    if (_items.isEmpty) { showAppSnack(context, 'Tidak ada data untuk diekspor.', warning: true); return; }
    await runGuarded(context, () async {
      final table = ReportTable(title: 'Daftar Item', subtitle: _companyName, columns: const ['Kode', 'Nama Item', 'Jenis', 'Merk', 'Satuan', 'Harga Beli', 'Harga Jual', 'Stok', 'Status'],
        rows: _items.map((m) => [m['code'].toString(), m['name'].toString(), (m['type_name'] ?? '').toString(), (m['brand_name'] ?? '-').toString(), (m['unit_name'] ?? '').toString(), Money.plain(m['buy_price'] as int), Money.plain(m['sell_price'] as int), '${m['stock_qty']}', (m['is_active'] as int) == 1 ? 'Aktif' : 'Nonaktif']).toList(),
        numericColumns: {5, 6, 7});
      final path = await ExportService.saveReportPdf(table, companyName: _companyName, fileName: 'Daftar_Item');
      if (path != null && mounted) showAppSnack(context, 'PDF disimpan: $path');
    });
  }

  Future<void> _importExcel() async {
    final master = ref.read(masterRepoProvider);
    final actor = ref.read(sessionProvider).session!;
    final picked = await ExportService.pickFile(extensions: ['xlsx']);
    if (picked == null || picked.bytes == null || !mounted) return;
    setState(() => _busy = true);
    int okCount = 0; int stockCount = 0; final errors = <String>[];
    try {
      final rows = ExportService.parseExcelRows(picked.bytes!);
      if (rows.length < 2) throw Exception('File Excel kosong atau hanya berisi header.');
      final types = await master.listItemTypes();
      final brands = await master.listBrands();
      final units = await master.listUnits();
      // Header: Kode | Nama | Jenis | Merk | Satuan | Harga Beli | Harga Jual | Barcode | Stok Awal | Minimum Stok
      for (var i = 1; i < rows.length; i++) {
        final r = rows[i];
        String cell(int idx) => idx < r.length ? r[idx].trim() : '';
        final code = cell(0); final name = cell(1);
        if (code.isEmpty && name.isEmpty) continue;
        try {
          if (code.isEmpty || name.isEmpty) throw Exception('Kode dan nama wajib diisi');
          var typeId = types.firstWhere((t) => (t['code'].toString().toLowerCase() == cell(2).toLowerCase() || t['name'].toString().toLowerCase() == cell(2).toLowerCase()), orElse: () => types.first)['id'] as int;
          if (cell(2).isEmpty) typeId = types.firstWhere((t) => t['stock_effect'] == StockEffects.inventory)['id'] as int;
          int? brandId;
          if (cell(3).isNotEmpty) {
            final b = brands.where((b) => b['code'].toString().toLowerCase() == cell(3).toLowerCase() || b['name'].toString().toLowerCase() == cell(3).toLowerCase()).toList();
            if (b.isEmpty) throw Exception('Merk "${cell(3)}" tidak ditemukan');
            brandId = b.first['id'] as int;
          }
          final uCode = cell(4).isEmpty ? 'PCS' : cell(4);
          final u = units.where((u) => u['code'].toString().toLowerCase() == uCode.toLowerCase() || u['name'].toString().toLowerCase() == uCode.toLowerCase()).toList();
          if (u.isEmpty) throw Exception('Satuan "$uCode" tidak ditemukan');
          final buy = Money.parseOrZero(cell(5)); final sell = Money.parseOrZero(cell(6)); final stock = Qty.parseOrZero(cell(8)); final minStock = Qty.parseOrZero(cell(9));
          final id = await master.saveItem(ItemInput(
            code: code, name: name, itemTypeId: typeId, brandId: brandId, unitId: u.first['id'] as int,
            buyPrice: buy, sellPrice: sell, barcode: cell(7), minStock: minStock, isActive: true,
          ), actor);
          okCount++;
          if (stock > 0) {
            await ref.read(inventoryRepoProvider).postAdjustment(StockAdjustmentRequest(
              type: AdjustmentTypes.opening, date: Dates.dateTime(Dates.now()), reference: 'IMPORT-${picked.name}',
              note: 'Stok awal dari import Excel',
              lines: [StockAdjustmentInput(itemId: id, itemName: name, unitId: u.first['id'] as int, unitName: u.first['name'].toString(), conversion: 1, qty: stock, costPerBase: buy)],
            ), actor);
            stockCount++;
          }
        } catch (e) {
          errors.add('Baris ${i + 1}: ${errorText(e)}');
        }
      }
    } catch (e) {
      errors.add(errorText(e));
    }
    if (mounted) setState(() => _busy = false);
    await _load();
    if (!mounted) return;
    await showAppDialog<void>(context: context, title: 'Hasil Import Item', width: 600,
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [const Icon(Icons.check_circle_outline, color: AppColors.success, size: 22), const SizedBox(width: 8), Text('$okCount item berhasil diimpor, $stockCount stok awal diposting.', style: const TextStyle(fontWeight: FontWeight.w700))]),
        const SizedBox(height: 8),
        Text('Kolom: Kode | Nama | Jenis | Merk | Satuan | Harga Beli | Harga Jual | Barcode | Stok Awal | Minimum Stok. Harga dalam Rupiah.', style: TextStyle(fontSize: 12, color: context.mutedColor)),
        if (errors.isNotEmpty) ...[
          const SizedBox(height: 12), const Text('Baris yang dilewati:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
          const SizedBox(height: 4), Container(width: double.infinity, padding: const EdgeInsets.all(9), decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(8)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: errors.take(15).map((e) => Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(e, style: const TextStyle(fontSize: 12, color: AppColors.danger)))).toList())),
          if (errors.length > 15) Text('... dan ${errors.length - 15} baris lain.', style: const TextStyle(fontSize: 11.5)),
        ],
      ]),
    );
  }

  Future<void> _delete(Map<String, dynamic> m) async {
    final ok = await showConfirmDialog(context, title: 'Hapus Item "${m['name']}"?', message: 'Item hanya dapat dihapus jika belum memiliki transaksi, stok, atau dipakai sebagai komponen paket. Jika sudah dipakai, nonaktifkan item ini.', confirmText: 'Hapus', danger: true);
    if (!ok || !mounted) return;
    final done = await runGuarded(context, () async => ref.read(masterRepoProvider).deleteItem(m['id'] as int, ref.read(sessionProvider).session!), success: 'Item dihapus.');
    if (done) await _load();
  }

  String _stockState(Map<String, dynamic> m) {
    if (m['stock_effect'] != StockEffects.inventory) return 'nonstock';
    final qty = m['stock_qty'] as int;
    final min = (m['min_stock'] as int?) ?? 0;
    if (qty <= 0) return 'out';
    if (qty <= min) return 'low';
    return 'safe';
  }

  List<Map<String, dynamic>> get _filtered => _items.where((m) {
    final state = _stockState(m);
    final active = (m['is_active'] as int) == 1;
    if (_stockFilter != 'all' && state != _stockFilter) return false;
    if (_statusFilter == 'active' && !active) return false;
    if (_statusFilter == 'inactive' && active) return false;
    return true;
  }).toList();

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    if (!s.can('item.view') && !s.can('item.manage')) return const AccessDenied();
    final filtered = _filtered;
    final paged = pageSlice(filtered, _page, _pageSize);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PageHeader(title: 'Master Item', subtitle: 'Kelola barang, jasa, dan paket beserta harga, satuan, konversi, dan stok minimum.', actions: [
          OutlinedButton.icon(onPressed: _busy ? null : _importExcel, icon: const Icon(Icons.upload_file_outlined, size: 17), label: const Text('Import Excel')),
          OutlinedButton.icon(onPressed: _busy ? null : _exportExcel, icon: const Icon(Icons.table_view_outlined, size: 17), label: const Text('Export Excel')),
          OutlinedButton.icon(onPressed: _busy ? null : _exportPdf, icon: const Icon(Icons.picture_as_pdf_outlined, size: 17), label: const Text('Export PDF')),
          if (s.can('item.manage')) FilledButton.icon(onPressed: _busy ? null : () async { final ok = await showItemFormDialog(context, ref); if (ok == true) await _load(); }, icon: const Icon(Icons.add, size: 18), label: const Text('Tambah Item')),
        ]),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SearchField(controller: _search, hint: 'Cari kode, nama, SKU, barcode...', width: 300, onChanged: _onSearchChanged),
          SizedBox(width: 190, child: DropdownButtonFormField<int?>(
            initialValue: _typeFilter, isExpanded: true, isDense: true,
            decoration: const InputDecoration(labelText: 'Jenis item'),
            items: [const DropdownMenuItem<int?>(value: null, child: Text('Semua jenis', style: TextStyle(fontSize: 13))), ..._types.map((t) => DropdownMenuItem<int?>(value: t['id'] as int, child: Text(t['name'].toString(), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))))],
            onChanged: (v) { setState(() { _typeFilter = v; _page = 1; }); _load(); },
          )),
          SizedBox(width: 170, child: DropdownButtonFormField<int?>(
            initialValue: _brandFilter, isExpanded: true, isDense: true,
            decoration: const InputDecoration(labelText: 'Merk'),
            items: [const DropdownMenuItem<int?>(value: null, child: Text('Semua merk', style: TextStyle(fontSize: 13))), ..._brands.map((b) => DropdownMenuItem<int?>(value: b['id'] as int, child: Text(b['name'].toString(), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))))],
            onChanged: (v) { setState(() { _brandFilter = v; _page = 1; }); _load(); },
          )),
          SizedBox(width: 160, child: DropdownButtonFormField<String>(
            initialValue: _stockFilter, isExpanded: true, isDense: true,
            decoration: const InputDecoration(labelText: 'Status stok'),
            items: const [
              DropdownMenuItem(value: 'all', child: Text('Semua stok', style: TextStyle(fontSize: 13))),
              DropdownMenuItem(value: 'safe', child: Text('Aman', style: TextStyle(fontSize: 13))),
              DropdownMenuItem(value: 'low', child: Text('Menipis', style: TextStyle(fontSize: 13))),
              DropdownMenuItem(value: 'out', child: Text('Habis', style: TextStyle(fontSize: 13))),
              DropdownMenuItem(value: 'nonstock', child: Text('Jasa / Paket', style: TextStyle(fontSize: 13))),
            ],
            onChanged: (v) => setState(() { _stockFilter = v ?? 'all'; _page = 1; }),
          )),
          SizedBox(width: 160, child: DropdownButtonFormField<String>(
            initialValue: _statusFilter, isExpanded: true, isDense: true,
            decoration: const InputDecoration(labelText: 'Status item'),
            items: const [
              DropdownMenuItem(value: 'all', child: Text('Semua status', style: TextStyle(fontSize: 13))),
              DropdownMenuItem(value: 'active', child: Text('Aktif', style: TextStyle(fontSize: 13))),
              DropdownMenuItem(value: 'inactive', child: Text('Nonaktif', style: TextStyle(fontSize: 13))),
            ],
            onChanged: (v) => setState(() { _statusFilter = v ?? 'all'; _page = 1; }),
          )),
          if (_busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh, size: 19)),
        ]),
        const SizedBox(height: 12),
        Expanded(child: AppCard(padding: EdgeInsets.zero, child: Column(children: [
          Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : SingleChildScrollView(child: AppTable(
            minWidth: 1080, emptyText: 'Belum ada item. Klik Tambah Item atau import Excel.',
            columns: const [DataColumn(label: Text('Item')), DataColumn(label: Text('Jenis')), DataColumn(label: Text('Merk')), DataColumn(label: Text('Satuan')), DataColumn(label: Text('Harga Beli'), numeric: true), DataColumn(label: Text('Harga Jual'), numeric: true), DataColumn(label: Text('Stok'), numeric: true), DataColumn(label: Text('Status')), DataColumn(label: Text('Aksi'))],
            rows: paged.map((m) {
              final active = (m['is_active'] as int) == 1;
              return DataRow(cells: [
                DataCell(ConstrainedBox(constraints: const BoxConstraints(maxWidth: 280), child: Row(mainAxisSize: MainAxisSize.min, children: [ItemThumb(path: _img(m['image_path']), size: 34, radius: 7), const SizedBox(width: 9), Flexible(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(m['name'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                  Text('${m['code']}${(m['barcode'] ?? '').toString().isNotEmpty ? ' · ${m['barcode']}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: context.mutedColor)),
                ]))]))),
                DataCell(Text(m['type_name'].toString())),
                DataCell(Text((m['brand_name'] ?? '-').toString())),
                DataCell(Text(m['unit_name'].toString())),
                DataCell(MoneyText(m['buy_price'] as int)),
                DataCell(MoneyText(m['sell_price'] as int, bold: true)),
                DataCell(Builder(builder: (ctx) {
                  final state = _stockState(m);
                  final color = switch (state) { 'out' => AppColors.danger, 'low' => AppColors.warning, 'safe' => AppColors.success, _ => ctx.mutedColor };
                  return Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Text(state == 'nonstock' ? '—' : '${m['stock_qty']} ${m['unit_code']}', style: TextStyle(fontWeight: FontWeight.w700, color: state == 'out' ? AppColors.danger : (state == 'low' ? AppColors.warning : null))),
                  ]);
                })),
                DataCell(StatusChip(status: active ? 'ok' : 'draft', label: active ? 'Aktif' : 'Nonaktif')),
                DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(tooltip: 'Edit', onPressed: s.can('item.manage') ? () async { final ok = await showItemFormDialog(context, ref, itemId: m['id'] as int); if (ok == true) await _load(); } : null, icon: const Icon(Icons.edit_outlined, size: 17)),
                  IconButton(tooltip: 'Hapus', onPressed: s.can('item.manage') ? () => _delete(m) : null, icon: const Icon(Icons.delete_outline, size: 17, color: AppColors.danger)),
                ])),
              ]);
            }).toList(),
          ))),
          Divider(height: 1, color: context.cardBorder),
          PaginationBar(total: filtered.length, page: _page, pageSize: _pageSize, onPage: (p) => setState(() => _page = p), onPageSize: (ps) => setState(() { _pageSize = ps; _page = 1; })),
        ]))),
      ]),
    );
  }
}

// ====================================================================== ITEM FORM DIALOG
Future<bool?> showItemFormDialog(BuildContext context, WidgetRef ref, {int? itemId}) async {
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 900, maxHeight: MediaQuery.of(ctx).size.height * 0.92),
        child: _ItemFormDialog(itemId: itemId),
      ),
    ),
  );
  if (ok == true && context.mounted) showAppSnack(context, itemId == null ? 'Item berhasil ditambahkan.' : 'Item berhasil diperbarui.');
  return ok;
}

class _ConvRow {
  _ConvRow({this.unitId, this.factor = 1, this.sellPrice = 0, TextEditingController? factorCtrl, TextEditingController? priceCtrl})
      : factorCtrl = factorCtrl ?? TextEditingController(text: '$factor'),
        priceCtrl = priceCtrl ?? TextEditingController();
  int? unitId;
  int factor;
  int sellPrice;
  TextEditingController factorCtrl;
  TextEditingController priceCtrl;
  void dispose() { factorCtrl.dispose(); priceCtrl.dispose(); }
}

class _CompRow {
  _CompRow({this.componentId, this.qty = 1});
  int? componentId;
  int qty;
}

class _ItemFormDialog extends ConsumerStatefulWidget {
  const _ItemFormDialog({this.itemId});
  final int? itemId;
  @override
  ConsumerState<_ItemFormDialog> createState() => _ItemFormDialogState();
}

class _ItemFormDialogState extends ConsumerState<_ItemFormDialog> {
  final _code = TextEditingController(), _name = TextEditingController(), _sku = TextEditingController(), _barcode = TextEditingController(), _model = TextEditingController(), _desc = TextEditingController(), _location = TextEditingController();
  final _buy = TextEditingController(), _sell = TextEditingController(), _wholesale = TextEditingController(), _special = TextEditingController(), _minStock = TextEditingController(), _maxStock = TextEditingController();
  List<Map<String, dynamic>> _types = [], _brands = [], _units = [], _allItems = [];
  int? _typeId, _brandId, _unitId;
  bool _active = true;
  bool _loading = true, _saving = false;
  String? _error;
  String? _imageRel;
  Uint8List? _pickedBytes;
  final List<_ConvRow> _convs = [];
  final List<_CompRow> _comps = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    for (final c in _convs) { c.dispose(); }
    for (final c in [_code, _name, _sku, _barcode, _model, _desc, _location, _buy, _sell, _wholesale, _special, _minStock, _maxStock]) { c.dispose(); }
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final master = ref.read(masterRepoProvider);
      final types = await master.listItemTypes();
      final brands = await master.listBrands();
      final units = await master.listUnits();
      final all = await master.listItems();
      if (!mounted) return;
      setState(() { _types = types; _brands = brands; _units = units; _allItems = all; });
      if (widget.itemId != null) {
        final d = await master.itemDetail(widget.itemId!);
        if (d != null) {
          final it = Map<String, dynamic>.from(d['item'] as Map);
          _code.text = it['code'].toString(); _name.text = it['name'].toString(); _sku.text = (it['sku'] ?? '').toString(); _barcode.text = (it['barcode'] ?? '').toString();
          _model.text = (it['model'] ?? '').toString(); _desc.text = (it['description'] ?? '').toString(); _location.text = (it['location'] ?? '').toString();
          _buy.text = _rupiahInput(it['buy_price'] as int); _sell.text = _rupiahInput(it['sell_price'] as int); _wholesale.text = _rupiahInput(it['wholesale_price'] as int); _special.text = _rupiahInput(it['special_price'] as int);
          _minStock.text = '${it['min_stock']}'; _maxStock.text = '${it['max_stock']}';
          _typeId = it['item_type_id'] as int; _brandId = it['brand_id'] as int?; _unitId = it['unit_id'] as int; _active = (it['is_active'] as int) == 1; _imageRel = it['image_path'] as String?;
          for (final c in (d['conversions'] as List).cast<Map<String, dynamic>>()) {
            final row = _ConvRow(unitId: c['unit_id'] as int, factor: c['conversion_qty'] as int, sellPrice: c['sell_price'] as int);
            row.factorCtrl = TextEditingController(text: '${row.factor}');
            row.priceCtrl = TextEditingController(text: row.sellPrice > 0 ? _rupiahInput(row.sellPrice) : '');
            _convs.add(row);
          }
          for (final c in (d['components'] as List).cast<Map<String, dynamic>>()) {
            _comps.add(_CompRow(componentId: c['component_item_id'] as int, qty: c['qty'] as int));
          }
        }
      } else {
        _code.text = await master.nextItemCode();
        _typeId = types.firstWhere((t) => t['stock_effect'] == StockEffects.inventory, orElse: () => types.first)['id'] as int;
        _unitId = units.where((u) => u['code'] == 'PCS').isNotEmpty ? units.firstWhere((u) => u['code'] == 'PCS')['id'] as int : units.first['id'] as int;
      }
      if (mounted) { setState(() { _loading = false; }); }
    } catch (e) {
      if (mounted) { setState(() { _loading = false; _error = errorText(e); }); }
    }
  }

  String _rupiahInput(int cents) => cents % 100 == 0 ? (cents ~/ 100).toString() : (cents / 100).toStringAsFixed(2);

  bool get _isBundle {
    final t = _types.where((e) => e['id'] == _typeId).toList();
    return t.isNotEmpty && t.first['stock_effect'] == StockEffects.bundle;
  }

  Future<void> _pickImage() async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: false, withData: true);
      if (res == null || res.files.isEmpty) return;
      final f = res.files.first;
      final session = ref.read(sessionProvider);
      final dbId = session.database?.id ?? '';
      final paths = ref.read(appPathsProvider);
      if (f.path == null) return;
      final rel = await ref.read(masterRepoProvider).storeImage(AppPathsLike(paths.imagesDir(dbId)), f.path!, 'items', widget.itemId != null ? 'item_${widget.itemId}' : 'item_new');
      if (!mounted) return;
      setState(() { _imageRel = rel; _pickedBytes = f.bytes; });
    } catch (e) {
      if (mounted) showAppSnack(context, 'Gagal memilih gambar: ${errorText(e)}', error: true);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final actor = ref.read(sessionProvider).session!;
    FocusScope.of(context).unfocus();
    setState(() { _error = null; _saving = true; });
    try {
      if (_unitId == null) throw Exception('Pilih satuan utama.');
      final conversions = <UnitConversionInput>[];
      for (final c in _convs) {
        if (c.unitId == null) continue;
        final f = int.tryParse(c.factorCtrl.text.trim()) ?? 0;
        if (f <= 0) throw Exception('Faktor konversi harus lebih dari nol.');
        conversions.add(UnitConversionInput(unitId: c.unitId!, factor: f, sellPrice: Money.parseOrZero(c.priceCtrl.text)));
      }
      final components = <ItemComponentInput>[];
      if (_isBundle) {
        for (final c in _comps) {
          if (c.componentId == null) continue;
          if (c.qty <= 0) throw Exception('Qty komponen harus lebih dari nol.');
          components.add(ItemComponentInput(componentItemId: c.componentId!, qty: c.qty));
        }
        if (components.isEmpty) throw Exception('Paket harus memiliki minimal satu komponen.');
      }
      final id = await ref.read(masterRepoProvider).saveItem(ItemInput(
        id: widget.itemId, code: _code.text, sku: _sku.text, barcode: _barcode.text, name: _name.text,
        itemTypeId: _typeId!, brandId: _brandId, unitId: _unitId!, model: _model.text, description: _desc.text,
        imagePath: _imageRel, buyPrice: Money.parseOrZero(_buy.text), sellPrice: Money.parseOrZero(_sell.text),
        wholesalePrice: Money.parseOrZero(_wholesale.text), specialPrice: Money.parseOrZero(_special.text),
        minStock: int.tryParse(_minStock.text.trim()) ?? 0, maxStock: int.tryParse(_maxStock.text.trim()) ?? 0,
        location: _location.text, isActive: _active, conversions: conversions, components: components,
      ), actor);
      if (id > 0 && mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) { setState(() { _saving = false; _error = errorText(e); }); showAppSnack(context, errorText(e), error: true); }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 15, 12, 12),
        child: Row(children: [
          Icon(widget.itemId == null ? Icons.add_box_outlined : Icons.edit_outlined, size: 21, color: AppColors.primary), const SizedBox(width: 8),
          Expanded(child: Text(widget.itemId == null ? 'Tambah Item' : 'Edit Item', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800))),
          IconButton(icon: const Icon(Icons.close, size: 20), onPressed: () => Navigator.pop(context)),
        ]),
      ),
      Divider(height: 1, color: context.cardBorder),
      if (_loading) const SizedBox(height: 260, child: Center(child: CircularProgressIndicator()))
      else Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _FormSection(title: 'Informasi Dasar'),
        TwoCol(children: [
          LabeledField(label: 'Kode item', required: true, child: TextField(controller: _code, decoration: const InputDecoration(hintText: 'ITM-0001'))),
          LabeledField(label: 'Nama item', required: true, child: TextField(controller: _name, decoration: const InputDecoration(hintText: 'Nama lengkap item'))),
          LabeledField(label: 'SKU', child: TextField(controller: _sku, decoration: const InputDecoration(hintText: 'Opsional'))),
          LabeledField(label: 'Barcode', child: TextField(controller: _barcode, decoration: const InputDecoration(hintText: 'Scan / ketik barcode'))),
          LabeledField(label: 'Jenis item', required: true, child: DropdownButtonFormField<int>(initialValue: _typeId, isExpanded: true, items: _types.map((t) => DropdownMenuItem<int>(value: t['id'] as int, child: Text('${t['name']} · ${StockEffects.labels[t['stock_effect']]}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)))).toList(), onChanged: (v) => setState(() => _typeId = v))),
          LabeledField(label: 'Merk', child: DropdownButtonFormField<int?>(initialValue: _brandId, isExpanded: true, items: [const DropdownMenuItem<int?>(value: null, child: Text('Tanpa merk', style: TextStyle(fontSize: 13))), ..._brands.map((b) => DropdownMenuItem<int?>(value: b['id'] as int, child: Text(b['name'].toString(), style: const TextStyle(fontSize: 13))))], onChanged: (v) => setState(() => _brandId = v))),
          LabeledField(label: 'Satuan utama', required: true, child: DropdownButtonFormField<int>(initialValue: _unitId, isExpanded: true, items: _units.map((u) => DropdownMenuItem<int>(value: u['id'] as int, child: Text('${u['name']} (${u['code']})', style: const TextStyle(fontSize: 13)))).toList(), onChanged: (v) => setState(() => _unitId = v))),
          LabeledField(label: 'Model', child: TextField(controller: _model)),
          LabeledField(label: 'Lokasi penyimpanan', child: TextField(controller: _location, decoration: const InputDecoration(hintText: 'Rak / gudang'))),
          LabeledField(label: 'Status', child: Row(children: [Switch(value: _active, onChanged: (v) => setState(() => _active = v)), const SizedBox(width: 6), Text(_active ? 'Aktif' : 'Nonaktif', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))])),
          LabeledField(label: 'Deskripsi', child: TextField(controller: _desc, maxLines: 2)),
        ]),
        const SizedBox(height: 16),
        const _FormSection(title: 'Harga & Stok'),
        TwoCol(children: [
          LabeledField(label: 'Harga beli', child: MoneyField(controller: _buy)),
          LabeledField(label: 'Harga jual', child: MoneyField(controller: _sell)),
          LabeledField(label: 'Harga grosir', child: MoneyField(controller: _wholesale)),
          LabeledField(label: 'Harga khusus', child: MoneyField(controller: _special)),
          LabeledField(label: 'Minimum stok', child: TextField(controller: _minStock, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: '0'))),
          LabeledField(label: 'Maksimum stok', child: TextField(controller: _maxStock, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: '0'))),
        ]),
        const SizedBox(height: 16),
        const _FormSection(title: 'Gambar Item'),
        Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(width: 92, height: 92, color: context.softBg, child: _pickedBytes != null
                ? Image.memory(_pickedBytes!, fit: BoxFit.cover)
                : (_imageRel != null && _imageRel!.isNotEmpty
                    ? Image.file(File(resolveItemImage(ref.read(appPathsProvider), ref.read(sessionProvider).database?.id ?? '', _imageRel)), fit: BoxFit.cover, errorBuilder: (_, _, _) => Icon(Icons.image_outlined, color: context.mutedColor, size: 34))
                    : Icon(Icons.image_outlined, color: context.mutedColor, size: 34))),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('File gambar disimpan lokal di folder data client; database hanya menyimpan path-nya.', style: TextStyle(fontSize: 12, color: context.mutedColor)),
            const SizedBox(height: 8),
            Row(children: [
              OutlinedButton.icon(onPressed: _pickImage, icon: const Icon(Icons.upload_outlined, size: 16), label: Text(_imageRel == null ? 'Pilih Gambar' : 'Ganti Gambar')),
              if (_imageRel != null) ...[const SizedBox(width: 6), TextButton(onPressed: () => setState(() { _imageRel = null; _pickedBytes = null; }), style: TextButton.styleFrom(foregroundColor: AppColors.danger), child: const Text('Hapus Gambar'))],
            ]),
          ])),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          const Expanded(child: _FormSection(title: 'Konversi Satuan')),
          TextButton.icon(onPressed: () { final row = _ConvRow(factorCtrl: TextEditingController(text: '1'), priceCtrl: TextEditingController()); setState(() => _convs.add(row)); }, icon: const Icon(Icons.add, size: 16), label: const Text('Tambah Konversi')),
        ]),
        if (_convs.isEmpty) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('Belum ada konversi. Contoh: 1 BOX = 12 PCS. Saat item dijual dalam BOX, stok berkurang 12 PCS.', style: TextStyle(fontSize: 12, color: context.mutedColor))),
        for (final c in _convs)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              const Text('1 ', style: TextStyle(fontSize: 13)),
              SizedBox(width: 170, child: DropdownButtonFormField<int>(initialValue: c.unitId, isExpanded: true, isDense: true, hint: const Text('Pilih satuan', style: TextStyle(fontSize: 12.5)), items: _units.where((u) => u['id'] != _unitId).map((u) => DropdownMenuItem<int>(value: u['id'] as int, child: Text(u['name'].toString(), style: const TextStyle(fontSize: 12.5)))).toList(), onChanged: (v) => setState(() => c.unitId = v))),
              const SizedBox(width: 8), const Text('=', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(width: 8), SizedBox(width: 90, child: TextField(controller: c.factorCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: 'Faktor'), style: const TextStyle(fontSize: 13))),
              const SizedBox(width: 6), Text(_units.where((u) => u['id'] == _unitId).map((u) => u['name'].toString()).firstOrNull ?? '', style: TextStyle(fontSize: 12.5, color: context.mutedColor)),
              const SizedBox(width: 10), Expanded(child: MoneyField(controller: c.priceCtrl, hint: 'Harga jual opsional')),
              IconButton(onPressed: () { setState(() { _convs.remove(c); c.dispose(); }); }, icon: const Icon(Icons.close, size: 17, color: AppColors.danger)),
            ]),
          ),
        if (_isBundle) ...[
          const SizedBox(height: 10),
          Row(children: [
            const Expanded(child: _FormSection(title: 'Komponen Paket')),
            TextButton.icon(onPressed: () => setState(() => _comps.add(_CompRow())), icon: const Icon(Icons.add, size: 16), label: const Text('Tambah Komponen')),
          ]),
          if (_comps.isEmpty) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('Paket wajib memiliki komponen barang persediaan. Penjualan paket akan mengurangi stok setiap komponen.', style: TextStyle(fontSize: 12, color: context.mutedColor))),
          for (final c in _comps)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(child: DropdownButtonFormField<int>(initialValue: c.componentId, isExpanded: true, isDense: true, hint: const Text('Pilih barang persediaan', style: TextStyle(fontSize: 12.5)), items: _allItems.where((i) => i['stock_effect'] == StockEffects.inventory && i['id'] != widget.itemId).map((i) => DropdownMenuItem<int>(value: i['id'] as int, child: Text('${i['code']} - ${i['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)))).toList(), onChanged: (v) => setState(() => c.componentId = v))),
                const SizedBox(width: 10), SizedBox(width: 86, child: TextFormField(initialValue: '${c.qty}', keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Qty'), onChanged: (v) => c.qty = int.tryParse(v.trim()) ?? 0)),
                IconButton(onPressed: () => setState(() => _comps.remove(c)), icon: const Icon(Icons.close, size: 17, color: AppColors.danger)),
              ]),
            ),
        ],
        if (_error != null) Container(margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(8)), child: Row(children: [const Icon(Icons.error_outline, size: 16, color: AppColors.danger), const SizedBox(width: 7), Expanded(child: Text(_error!, style: const TextStyle(fontSize: 12.5, color: AppColors.danger)))])),
      ]))),
      Divider(height: 1, color: context.cardBorder),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
        child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          OutlinedButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Batal')),
          const SizedBox(width: 8),
          FilledButton.icon(onPressed: _loading || _saving ? null : _save, icon: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save_outlined, size: 18), label: Text(_saving ? 'Menyimpan...' : 'Simpan Item')),
        ]),
      ),
    ]);
  }
}

class _FormSection extends StatelessWidget {
  const _FormSection({required this.title});
  final String title;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(children: [
      Container(width: 3, height: 14, decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(2))),
      const SizedBox(width: 7),
      Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
      const SizedBox(width: 10),
      Expanded(child: Divider(color: context.cardBorder)),
    ]),
  );
}

// ====================================================================== ITEM TYPES PAGE
class ItemTypesPage extends ConsumerStatefulWidget {
  const ItemTypesPage({super.key});
  @override
  ConsumerState<ItemTypesPage> createState() => _ItemTypesPageState();
}

class _ItemTypesPageState extends ConsumerState<ItemTypesPage> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  Future<void> _load() async {
    setState(() => _loading = true);
    try { final r = await ref.read(masterRepoProvider).listItemTypes(); if (mounted) setState(() { _rows = r; _loading = false; }); } catch (e) { if (mounted) { setState(() => _loading = false); showAppSnack(context, errorText(e), error: true); } }
  }
  @override
  void initState() { super.initState(); WidgetsBinding.instance.addPostFrameCallback((_) => _load()); }

  Future<void> _form([Map<String, dynamic>? r]) async {
    final code = TextEditingController(text: r?['code']?.toString() ?? ''); final name = TextEditingController(text: r?['name']?.toString() ?? ''); final desc = TextEditingController(text: r?['description']?.toString() ?? '');
    var effect = r?['stock_effect']?.toString() ?? StockEffects.inventory; var active = r == null ? true : (r['is_active'] as int) == 1;
    final saved = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), title: Text(r == null ? 'Tambah Jenis Item' : 'Edit Jenis Item', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      content: SizedBox(width: 440, child: Column(mainAxisSize: MainAxisSize.min, children: [
        TwoCol(children: [LabeledField(label: 'Kode', required: true, child: TextField(controller: code)), LabeledField(label: 'Nama jenis', required: true, child: TextField(controller: name))]),
        const SizedBox(height: 12),
        LabeledField(label: 'Perilaku stok', child: DropdownButtonFormField<String>(initialValue: effect, isExpanded: true, items: StockEffects.labels.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value, style: const TextStyle(fontSize: 13)))).toList(), onChanged: (v) => setSt(() => effect = v ?? effect))),
        const SizedBox(height: 12), LabeledField(label: 'Deskripsi', child: TextField(controller: desc, maxLines: 2)), const SizedBox(height: 8),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Aktif', style: TextStyle(fontSize: 13)), value: active, onChanged: (v) => setSt(() => active = v)),
      ])),
      actions: [OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan'))],
    )));
    if (saved == true && mounted) {
      final ok = await runGuarded(context, () async => ref.read(masterRepoProvider).saveItemType(ItemTypeInput(id: r?['id'] as int?, code: code.text, name: name.text, description: desc.text, stockEffect: effect, isActive: active), ref.read(sessionProvider).session!), success: 'Jenis item disimpan.');
      if (ok) await _load();
    }
    code.dispose(); name.dispose(); desc.dispose();
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    final ok = await showConfirmDialog(context, title: 'Hapus Jenis "${r['name']}"?', message: 'Jenis yang masih dipakai item tidak dapat dihapus.', confirmText: 'Hapus', danger: true);
    if (ok == true && mounted) { final done = await runGuarded(context, () async => ref.read(masterRepoProvider).deleteItemType(r['id'] as int, ref.read(sessionProvider).session!), success: 'Jenis item dihapus.'); if (done) await _load(); }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    if (!s.can('item.view') && !s.can('master.manage')) return const AccessDenied();
    return Padding(padding: const EdgeInsets.fromLTRB(24, 20, 24, 20), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: 'Jenis Item', subtitle: 'Barang persediaan, non-persediaan, jasa, dan paket. Perilaku stok menentukan pengurangan stok saat penjualan.', actions: [if (s.can('master.manage')) FilledButton.icon(onPressed: () => _form(), icon: const Icon(Icons.add, size: 18), label: const Text('Tambah Jenis'))]),
      const SizedBox(height: 14),
      Expanded(child: AppCard(padding: EdgeInsets.zero, child: _loading ? const Center(child: CircularProgressIndicator()) : SingleChildScrollView(child: AppTable(minWidth: 820, columns: const [DataColumn(label: Text('Kode')), DataColumn(label: Text('Nama Jenis')), DataColumn(label: Text('Perilaku Stok')), DataColumn(label: Text('Deskripsi')), DataColumn(label: Text('Status')), DataColumn(label: Text('Aksi'))], rows: _rows.map((r) => DataRow(cells: [
        DataCell(Text(r['code'].toString(), style: const TextStyle(fontWeight: FontWeight.w700))), DataCell(Text(r['name'].toString())),
        DataCell(StatusChip(status: 'draft', label: StockEffects.labels[r['stock_effect']] ?? r['stock_effect'].toString(), color: AppColors.primary)),
        DataCell(ConstrainedBox(constraints: const BoxConstraints(maxWidth: 320), child: Text(r['description'].toString().isEmpty ? '-' : r['description'].toString(), overflow: TextOverflow.ellipsis))),
        DataCell(StatusChip(status: (r['is_active'] as int) == 1 ? 'ok' : 'draft', label: (r['is_active'] as int) == 1 ? 'Aktif' : 'Nonaktif')),
        DataCell(Row(mainAxisSize: MainAxisSize.min, children: [IconButton(onPressed: s.can('master.manage') ? () => _form(r) : null, icon: const Icon(Icons.edit_outlined, size: 17)), IconButton(onPressed: s.can('master.manage') ? () => _delete(r) : null, icon: const Icon(Icons.delete_outline, size: 17, color: AppColors.danger))])),
      ])).toList()))))
    ]));
  }
}

// ====================================================================== BRANDS PAGE
class BrandsPage extends ConsumerStatefulWidget {
  const BrandsPage({super.key});
  @override
  ConsumerState<BrandsPage> createState() => _BrandsPageState();
}

class _BrandsPageState extends ConsumerState<BrandsPage> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  Future<void> _load() async {
    setState(() => _loading = true);
    try { final r = await ref.read(masterRepoProvider).listBrands(); if (mounted) setState(() { _rows = r; _loading = false; }); } catch (e) { if (mounted) { setState(() => _loading = false); showAppSnack(context, errorText(e), error: true); } }
  }
  @override
  void initState() { super.initState(); WidgetsBinding.instance.addPostFrameCallback((_) => _load()); }

  Future<void> _form([Map<String, dynamic>? r]) async {
    final code = TextEditingController(text: r?['code']?.toString() ?? ''); final name = TextEditingController(text: r?['name']?.toString() ?? ''); final desc = TextEditingController(text: r?['description']?.toString() ?? '');
    var active = r == null ? true : (r['is_active'] as int) == 1; String? logoRel = r?['logo_path'] as String?; Uint8List? pickedBytes;
    Future<void> pickLogo(StateSetter setSt) async {
      final res = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: false, withData: true);
      if (res == null || res.files.isEmpty || res.files.first.path == null) return;
      final f = res.files.first;
      final dbId = ref.read(sessionProvider).database?.id ?? '';
      final rel = await ref.read(masterRepoProvider).storeImage(AppPathsLike(ref.read(appPathsProvider).imagesDir(dbId)), f.path!, 'brands', 'brand');
      setSt(() { logoRel = rel; pickedBytes = f.bytes; });
    }
    final saved = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), title: Text(r == null ? 'Tambah Merk' : 'Edit Merk', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      content: SizedBox(width: 440, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TwoCol(children: [LabeledField(label: 'Kode merk', required: true, child: TextField(controller: code)), LabeledField(label: 'Nama merk', required: true, child: TextField(controller: name))]),
        const SizedBox(height: 12), LabeledField(label: 'Deskripsi', child: TextField(controller: desc, maxLines: 2)), const SizedBox(height: 12),
        Row(children: [
          ClipRRect(borderRadius: BorderRadius.circular(8), child: Container(width: 58, height: 58, color: ctx.softBg, child: pickedBytes != null ? Image.memory(pickedBytes!, fit: BoxFit.cover) : (logoRel != null && logoRel!.isNotEmpty ? Image.file(File(resolveItemImage(ref.read(appPathsProvider), ref.read(sessionProvider).database?.id ?? '', logoRel)), fit: BoxFit.contain, errorBuilder: (_, _, _) => const Icon(Icons.image_outlined)) : const Icon(Icons.image_outlined, color: AppColors.slate)))),
          const SizedBox(width: 10), OutlinedButton.icon(onPressed: () => pickLogo(setSt), icon: const Icon(Icons.upload_outlined, size: 16), label: Text(logoRel == null ? 'Pilih Logo' : 'Ganti Logo')),
        ]),
        const SizedBox(height: 8), SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Aktif', style: TextStyle(fontSize: 13)), value: active, onChanged: (v) => setSt(() => active = v)),
      ])),
      actions: [OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan'))],
    )));
    if (saved == true && mounted) {
      final ok = await runGuarded(context, () async => ref.read(masterRepoProvider).saveBrand(BrandInput(id: r?['id'] as int?, code: code.text, name: name.text, description: desc.text, logoPath: logoRel, isActive: active), ref.read(sessionProvider).session!), success: 'Merk disimpan.');
      if (ok) await _load();
    }
    code.dispose(); name.dispose(); desc.dispose();
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    final ok = await showConfirmDialog(context, title: 'Hapus Merk "${r['name']}"?', message: 'Merk yang masih dipakai item tidak dapat dihapus.', confirmText: 'Hapus', danger: true);
    if (ok == true && mounted) { final done = await runGuarded(context, () async => ref.read(masterRepoProvider).deleteBrand(r['id'] as int, ref.read(sessionProvider).session!), success: 'Merk dihapus.'); if (done) await _load(); }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    if (!s.can('item.view') && !s.can('master.manage')) return const AccessDenied();
    return Padding(padding: const EdgeInsets.fromLTRB(24, 20, 24, 20), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: 'Merk Item', subtitle: 'Daftar merek / produsen untuk klasifikasi dan pencarian item.', actions: [if (s.can('master.manage')) FilledButton.icon(onPressed: () => _form(), icon: const Icon(Icons.add, size: 18), label: const Text('Tambah Merk'))]),
      const SizedBox(height: 14),
      Expanded(child: AppCard(padding: EdgeInsets.zero, child: _loading ? const Center(child: CircularProgressIndicator()) : SingleChildScrollView(child: AppTable(minWidth: 760, columns: const [DataColumn(label: Text('Logo')), DataColumn(label: Text('Kode')), DataColumn(label: Text('Nama Merk')), DataColumn(label: Text('Deskripsi')), DataColumn(label: Text('Status')), DataColumn(label: Text('Aksi'))], rows: _rows.map((r) => DataRow(cells: [
        DataCell(ItemThumb(path: resolveItemImage(ref.read(appPathsProvider), ref.read(sessionProvider).database?.id ?? '', r['logo_path'] as String?), size: 34, radius: 7, fallbackIcon: Icons.sell_outlined)), DataCell(Text(r['code'].toString(), style: const TextStyle(fontWeight: FontWeight.w700))), DataCell(Text(r['name'].toString())),
        DataCell(ConstrainedBox(constraints: const BoxConstraints(maxWidth: 320), child: Text(r['description'].toString().isEmpty ? '-' : r['description'].toString(), overflow: TextOverflow.ellipsis))),
        DataCell(StatusChip(status: (r['is_active'] as int) == 1 ? 'ok' : 'draft', label: (r['is_active'] as int) == 1 ? 'Aktif' : 'Nonaktif')),
        DataCell(Row(mainAxisSize: MainAxisSize.min, children: [IconButton(onPressed: s.can('master.manage') ? () => _form(r) : null, icon: const Icon(Icons.edit_outlined, size: 17)), IconButton(onPressed: s.can('master.manage') ? () => _delete(r) : null, icon: const Icon(Icons.delete_outline, size: 17, color: AppColors.danger))])),
      ])).toList()))))
    ]));
  }
}

// ====================================================================== UNITS PAGE
class UnitsPage extends ConsumerStatefulWidget {
  const UnitsPage({super.key});
  @override
  ConsumerState<UnitsPage> createState() => _UnitsPageState();
}

class _UnitsPageState extends ConsumerState<UnitsPage> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  Future<void> _load() async {
    setState(() => _loading = true);
    try { final r = await ref.read(masterRepoProvider).listUnits(); if (mounted) setState(() { _rows = r; _loading = false; }); } catch (e) { if (mounted) { setState(() => _loading = false); showAppSnack(context, errorText(e), error: true); } }
  }
  @override
  void initState() { super.initState(); WidgetsBinding.instance.addPostFrameCallback((_) => _load()); }

  Future<void> _form([Map<String, dynamic>? r]) async {
    final code = TextEditingController(text: r?['code']?.toString() ?? ''); final name = TextEditingController(text: r?['name']?.toString() ?? ''); final symbol = TextEditingController(text: r?['symbol']?.toString() ?? ''); final desc = TextEditingController(text: r?['description']?.toString() ?? '');
    var active = r == null ? true : (r['is_active'] as int) == 1;
    final saved = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), title: Text(r == null ? 'Tambah Satuan' : 'Edit Satuan', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      content: SizedBox(width: 440, child: Column(mainAxisSize: MainAxisSize.min, children: [
        TwoCol(children: [LabeledField(label: 'Kode satuan', required: true, hint: 'PCS, BOX, KG...', child: TextField(controller: code)), LabeledField(label: 'Nama satuan', required: true, child: TextField(controller: name))]),
        const SizedBox(height: 12), TwoCol(children: [LabeledField(label: 'Simbol', hint: 'pcs / kg', child: TextField(controller: symbol)), LabeledField(label: 'Deskripsi', child: TextField(controller: desc))]),
        const SizedBox(height: 8), SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Aktif', style: TextStyle(fontSize: 13)), value: active, onChanged: (v) => setSt(() => active = v)),
      ])),
      actions: [OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan'))],
    )));
    if (saved == true && mounted) {
      final ok = await runGuarded(context, () async => ref.read(masterRepoProvider).saveUnit(UnitInput(id: r?['id'] as int?, code: code.text, name: name.text, symbol: symbol.text, description: desc.text, isActive: active), ref.read(sessionProvider).session!), success: 'Satuan disimpan.');
      if (ok) await _load();
    }
    code.dispose(); name.dispose(); symbol.dispose(); desc.dispose();
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    final ok = await showConfirmDialog(context, title: 'Hapus Satuan "${r['name']}"?', message: 'Satuan yang dipakai item atau konversi tidak dapat dihapus.', confirmText: 'Hapus', danger: true);
    if (ok == true && mounted) { final done = await runGuarded(context, () async => ref.read(masterRepoProvider).deleteUnit(r['id'] as int, ref.read(sessionProvider).session!), success: 'Satuan dihapus.'); if (done) await _load(); }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    if (!s.can('item.view') && !s.can('master.manage')) return const AccessDenied();
    return Padding(padding: const EdgeInsets.fromLTRB(24, 20, 24, 20), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: 'Satuan', subtitle: 'Satuan dasar dan satuan alternatif. Konversi (mis. 1 BOX = 12 PCS) diatur per item.', actions: [if (s.can('master.manage')) FilledButton.icon(onPressed: () => _form(), icon: const Icon(Icons.add, size: 18), label: const Text('Tambah Satuan'))]),
      const SizedBox(height: 14),
      Expanded(child: AppCard(padding: EdgeInsets.zero, child: _loading ? const Center(child: CircularProgressIndicator()) : SingleChildScrollView(child: AppTable(minWidth: 700, columns: const [DataColumn(label: Text('Kode')), DataColumn(label: Text('Nama Satuan')), DataColumn(label: Text('Simbol')), DataColumn(label: Text('Deskripsi')), DataColumn(label: Text('Status')), DataColumn(label: Text('Aksi'))], rows: _rows.map((r) => DataRow(cells: [
        DataCell(Text(r['code'].toString(), style: const TextStyle(fontWeight: FontWeight.w700))), DataCell(Text(r['name'].toString())), DataCell(Text(r['symbol'].toString().isEmpty ? '-' : r['symbol'].toString())), DataCell(Text(r['description'].toString().isEmpty ? '-' : r['description'].toString())),
        DataCell(StatusChip(status: (r['is_active'] as int) == 1 ? 'ok' : 'draft', label: (r['is_active'] as int) == 1 ? 'Aktif' : 'Nonaktif')),
        DataCell(Row(mainAxisSize: MainAxisSize.min, children: [IconButton(onPressed: s.can('master.manage') ? () => _form(r) : null, icon: const Icon(Icons.edit_outlined, size: 17)), IconButton(onPressed: s.can('master.manage') ? () => _delete(r) : null, icon: const Icon(Icons.delete_outline, size: 17, color: AppColors.danger))])),
      ])).toList()))))
    ]));
  }
}
