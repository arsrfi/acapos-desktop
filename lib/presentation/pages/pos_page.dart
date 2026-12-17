import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/formatters.dart';
import '../../core/services.dart';
import '../../domain/models.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/item_picker.dart';
import '../widgets/receipt_dialog.dart';

String _moneyInput(int cents) => cents % 100 == 0 ? (cents ~/ 100).toString() : (cents / 100).toStringAsFixed(2);

class PosPage extends ConsumerStatefulWidget {
  const PosPage({super.key});
  @override
  ConsumerState<PosPage> createState() => _PosPageState();
}

class _PosPageState extends ConsumerState<PosPage> {
  final _searchCtrl = TextEditingController();
  final _qtyEntryCtrl = TextEditingController(text: '1');
  final _searchFocus = FocusNode();
  Timer? _debounce;
  int _searchSeq = 0;
  int _selectedCartIdx = -1;

  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _types = [];
  final Map<int, List<Map<String, dynamic>>> _unitCache = {};
  int? _typeFilter;
  bool _itemsLoading = true;
  bool _initializing = true;
  bool _allowNegative = false;

  final List<CartLine> _cart = [];
  int? _customerId;
  String _customerName = 'Pelanggan Umum';
  int _taxRateBp = 0;
  int _billDiscount = 0;
  int _extraFee = 0;
  String _notes = '';
  int? _saleOrderId;
  int? _shiftId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _qtyEntryCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final db = ref.read(appDatabaseProvider).db;
      final tax = await Settings.getInt(db, 'tax.default_rate', fallback: 0);
      final neg = await Settings.getBool(db, 'stock.allow_negative', fallback: false);
      final types = await ref.read(masterRepoProvider).listItemTypes(activeOnly: true);
      final shift = await ref.read(salesRepoProvider).currentShift(ref.read(sessionProvider).session!.user.id);
      if (!mounted) return;
      setState(() {
        _taxRateBp = tax; _allowNegative = neg; _types = types;
        _shiftId = shift?['id'] as int?; _initializing = false;
      });
      await _loadItems();
    } catch (e) {
      if (mounted) { setState(() => _initializing = false); showAppSnack(context, errorText(e), error: true); }
    }
  }

  Future<void> _loadItems() async {
    final seq = ++_searchSeq;
    if (mounted) setState(() => _itemsLoading = true);
    try {
      final list = await ref.read(masterRepoProvider).posItems(search: _searchCtrl.text, typeId: _typeFilter);
      if (mounted && seq == _searchSeq) setState(() { _items = list; _itemsLoading = false; });
    } catch (e) {
      if (mounted && seq == _searchSeq) { setState(() => _itemsLoading = false); showAppSnack(context, errorText(e), error: true); }
    }
  }

  void _onSearchChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), _loadItems);
  }

  Future<void> _onSearchSubmitted(String v) async {
    final q = v.trim();
    if (q.isEmpty) return;
    final found = await ref.read(masterRepoProvider).posItems(search: q);
    final exact = found.where((e) => (e['barcode'] ?? '').toString().toLowerCase() == q.toLowerCase()).toList();
    if (exact.isNotEmpty) {
      await _addItem(exact.first);
    } else if (found.length == 1) {
      await _addItem(found.first);
    } else {
      await _loadItems();
      return;
    }
    if (!mounted) return;
    _searchCtrl.clear();
    await _loadItems();
    _searchFocus.requestFocus();
  }

  Future<void> _addItem(Map<String, dynamic> item, {int? overrideQty}) async {
    final itemId = item['id'] as int;
    final effect = item['stock_effect'] as String;
    final addQty = overrideQty ?? (int.tryParse(_qtyEntryCtrl.text.trim()) ?? 1).clamp(1, 999999);
    if (effect == StockEffects.inventory && (item['stock_qty'] as int) < addQty && !_allowNegative) {
      showAppSnack(context, 'Stok ${item['name']} tidak mencukupi (tersedia ${item['stock_qty']}).', error: true);
      return;
    }
    if (!_unitCache.containsKey(itemId)) {
      _unitCache[itemId] = await ref.read(masterRepoProvider).itemUnits(itemId);
    }
    final units = _unitCache[itemId] ?? [];
    if (units.isEmpty) { showAppSnack(context, 'Satuan item tidak ditemukan.', error: true); return; }
    final base = units.first;
    final price = item['sell_price'] as int;
    final idx = _cart.indexWhere((l) => l.itemId == itemId && l.unitId == base['unit_id'] && l.price == price && l.discount == 0 && l.notes.isEmpty && l.orderDetailId == null);
    setState(() {
      if (idx >= 0) {
        _cart[idx].qty += addQty;
        _selectedCartIdx = idx;
      } else {
        _cart.add(CartLine(
          itemId: itemId, code: item['code'] as String, name: item['name'] as String, stockEffect: effect,
          unitId: base['unit_id'] as int, unitName: base['unit_name'] as String, qty: addQty,
          conversion: 1, price: price, availableStock: item['stock_qty'] as int,
          imagePath: item['image_path'] as String?,
        ));
        _selectedCartIdx = _cart.length - 1;
      }
      _qtyEntryCtrl.text = '1';
    });
  }

  int get _subtotal => _cart.fold(0, (s, l) => s + l.gross);
  int get _lineDiscounts => _cart.fold(0, (s, l) => s + l.discount);
  int get _netTotal => _subtotal - _lineDiscounts - _billDiscount;
  int get _tax => Money.applyRate(_netTotal < 0 ? 0 : _netTotal, _taxRateBp);
  int get _total => _netTotal + _tax + _extraFee;

  Future<List<Map<String, dynamic>>> _unitsFor(int itemId) async {
    if (!_unitCache.containsKey(itemId)) _unitCache[itemId] = await ref.read(masterRepoProvider).itemUnits(itemId);
    return _unitCache[itemId]!;
  }

  Future<void> _editLine(int index) async {
    final line = _cart[index];
    final units = await _unitsFor(line.itemId);
    if (!mounted) return;
    final qtyCtrl = TextEditingController(text: '${line.qty}');
    final priceCtrl = TextEditingController(text: _moneyInput(line.price));
    final discCtrl = TextEditingController(text: _moneyInput(line.discount));
    final notesCtrl = TextEditingController(text: line.notes);
    var unitId = line.unitId;
    String? err;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Text(line.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800), maxLines: 2, overflow: TextOverflow.ellipsis),
          content: SizedBox(width: 440, child: Column(mainAxisSize: MainAxisSize.min, children: [
            TwoCol(children: [
              LabeledField(label: 'Satuan', child: DropdownButtonFormField<int>(
                initialValue: unitId, isExpanded: true,
                items: units.map((u) => DropdownMenuItem<int>(value: u['unit_id'] as int, child: Text('${u['unit_name']} (x${u['conversion_qty']})', style: const TextStyle(fontSize: 13)))).toList(),
                onChanged: (v) {
                  if (v == null) return;
                  setSt(() {
                    unitId = v;
                    final u = units.firstWhere((e) => e['unit_id'] == v);
                    priceCtrl.text = _moneyInput(u['final_sell_price'] as int);
                  });
                },
              )),
              LabeledField(label: 'Qty', child: TextField(controller: qtyCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: '1'))),
            ]),
            const SizedBox(height: 12),
            TwoCol(children: [
              LabeledField(label: 'Harga jual', child: MoneyField(controller: priceCtrl)),
              LabeledField(label: 'Diskon item', child: MoneyField(controller: discCtrl)),
            ]),
            const SizedBox(height: 12),
            LabeledField(label: 'Catatan item', child: TextField(controller: notesCtrl, decoration: const InputDecoration(hintText: 'Opsional'))),
            if ((line.maxQty ?? 0) > 0) Padding(padding: const EdgeInsets.only(top: 9), child: Row(children: [const Icon(Icons.info_outline, size: 15, color: AppColors.primary), const SizedBox(width: 5), Text('Sisa pesanan maksimal: ${line.maxQty} ${line.unitName}', style: const TextStyle(fontSize: 12))])),
            if (err != null) Padding(padding: const EdgeInsets.only(top: 9), child: Text(err!, style: const TextStyle(color: AppColors.danger, fontSize: 12.5))),
          ])),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(onPressed: () {
              final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
              final price = Money.parseOrZero(priceCtrl.text);
              final disc = Money.parseOrZero(discCtrl.text);
              if (qty <= 0) { setSt(() => err = 'Qty harus lebih dari nol.'); return; }
              if (line.maxQty != null && qty > line.maxQty!) { setSt(() => err = 'Qty melebihi sisa pesanan (${line.maxQty}).'); return; }
              if (price < 0 || disc < 0 || disc > qty * price) { setSt(() => err = 'Harga/diskon tidak valid.'); return; }
              final u = units.firstWhere((e) => e['unit_id'] == unitId, orElse: () => units.first);
              final updated = line.copyWith(qty: qty, price: price, discount: disc, unitId: unitId, unitName: u['unit_name'] as String, conversion: u['conversion_qty'] as int)
                ..notes = notesCtrl.text.trim();
              setState(() => _cart[index] = updated);
              Navigator.pop(ctx, true);
            }, child: const Text('Simpan')),
          ],
        );
      }),
    );
    qtyCtrl.dispose(); priceCtrl.dispose(); discCtrl.dispose(); notesCtrl.dispose();
    if (saved != true) return;
  }

  void _changeQty(int index, int delta) {
    final line = _cart[index];
    final next = line.qty + delta;
    if (next <= 0) { setState(() => _cart.removeAt(index)); return; }
    if (delta > 0 && line.maxQty != null && next > line.maxQty!) {
      showAppSnack(context, 'Qty melebihi sisa pesanan (${line.maxQty}).', error: true);
      return;
    }
    setState(() => line.qty = next);
  }

  void _clearCart() {
    setState(() {
      _cart.clear(); _billDiscount = 0; _extraFee = 0; _notes = ''; _saleOrderId = null;
      _customerId = null; _customerName = 'Pelanggan Umum'; _selectedCartIdx = -1;
      _qtyEntryCtrl.text = '1';
    });
  }

  Future<void> _clearWithConfirm() async {
    if (_cart.isEmpty) return;
    final ok = await showConfirmDialog(context, title: 'Kosongkan Keranjang?', message: 'Semua item dan pengaturan pembayaran pada keranjang akan dihapus.', confirmText: 'Kosongkan', danger: true);
    if (ok) _clearCart();
  }

  Future<void> _pickCustomer() async {
    final list = await ref.read(masterRepoProvider).listCustomers(activeOnly: true);
    if (!mounted) return;
    final search = TextEditingController();
    final selected = await showAppDialog<int>(
      context: context, title: 'Pilih Pelanggan', width: 560,
      actions: [OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
      child: StatefulBuilder(builder: (ctx, setSt) {
        final filtered = list.where((c) => search.text.trim().isEmpty || '${c['name']} ${c['code']} ${c['phone']}'.toLowerCase().contains(search.text.trim().toLowerCase())).toList();
        return Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: search, autofocus: true, onChanged: (_) => setSt(() {}), decoration: const InputDecoration(hintText: 'Cari nama / kode / telepon pelanggan', prefixIcon: Icon(Icons.search, size: 18))),
          const SizedBox(height: 10),
          Flexible(child: SizedBox(height: 330, child: ListView(shrinkWrap: true, children: [
            ListTile(dense: true, leading: const CircleAvatar(radius: 15, child: Icon(Icons.person_outline, size: 17)), title: const Text('Pelanggan Umum', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)), subtitle: Text('Transaksi tanpa akun pelanggan', style: TextStyle(fontSize: 11.5, color: ctx.mutedColor)), onTap: () => Navigator.pop(ctx, -1)),
            const Divider(),
            for (final c in filtered)
              ListTile(
                dense: true,
                leading: CircleAvatar(radius: 15, backgroundColor: AppColors.primary.withValues(alpha: 0.12), child: Text((c['name'].toString()).characters.first.toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primary))),
                title: Text(c['name'].toString(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: Text('${c['code']}${(c['phone'] ?? '').toString().isNotEmpty ? ' · ${c['phone']}' : ''}${(c['receivable_balance'] as int) > 0 ? ' · Piutang ${Money.format(c['receivable_balance'] as int)}' : ''}', style: TextStyle(fontSize: 11.5, color: ctx.mutedColor)),
                trailing: (c['receivable_balance'] as int) > 0 ? const StatusChip(status: 'pending', label: 'Piutang') : null,
                onTap: () => Navigator.pop(ctx, c['id'] as int),
              ),
          ]))),
        ]);
      }),
    );
    search.dispose();
    if (selected == null || !mounted) return;
    setState(() {
      if (selected == -1) { _customerId = null; _customerName = 'Pelanggan Umum'; }
      else {
        final c = list.firstWhere((e) => e['id'] == selected);
        _customerId = selected; _customerName = c['name'] as String;
      }
    });
  }

  Future<void> _editAdjustments() async {
    final discCtrl = TextEditingController(text: _moneyInput(_billDiscount));
    final taxCtrl = TextEditingController(text: (_taxRateBp / 100).toStringAsFixed(_taxRateBp % 100 == 0 ? 0 : 2));
    final extraCtrl = TextEditingController(text: _moneyInput(_extraFee));
    final notesCtrl = TextEditingController(text: _notes);
    String? err;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Diskon, Pajak & Biaya', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: SizedBox(width: 440, child: Column(mainAxisSize: MainAxisSize.min, children: [
          TwoCol(children: [
            LabeledField(label: 'Diskon keseluruhan', child: MoneyField(controller: discCtrl)),
            LabeledField(label: 'Pajak (%)', hint: 'Contoh: 11', child: TextField(controller: taxCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(hintText: '0', suffixText: '%'))),
          ]),
          const SizedBox(height: 12),
          LabeledField(label: 'Biaya tambahan', child: MoneyField(controller: extraCtrl)),
          const SizedBox(height: 12),
          LabeledField(label: 'Catatan transaksi', child: TextField(controller: notesCtrl, maxLines: 2, decoration: const InputDecoration(hintText: 'Opsional'))),
          if (err != null) Padding(padding: const EdgeInsets.only(top: 9), child: Text(err!, style: const TextStyle(color: AppColors.danger, fontSize: 12.5))),
        ])),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () {
            final disc = Money.parseOrZero(discCtrl.text);
            final extra = Money.parseOrZero(extraCtrl.text);
            final tax = double.tryParse(taxCtrl.text.trim().replaceAll(',', '.'));
            if (disc < 0 || extra < 0) { setSt(() => err = 'Diskon/biaya tidak boleh negatif.'); return; }
            if (disc > _subtotal - _lineDiscounts) { setSt(() => err = 'Diskon melebihi subtotal.'); return; }
            if (tax == null || tax < 0 || tax > 100) { setSt(() => err = 'Tarif pajak harus antara 0 dan 100.'); return; }
            if (disc > 0 && !ref.read(sessionProvider).can('sales.discount')) { setSt(() => err = 'Anda tidak memiliki izin memberi diskon.'); return; }
            _billDiscount = disc; _taxRateBp = (tax * 100).round(); _extraFee = extra; _notes = notesCtrl.text.trim();
            Navigator.pop(ctx, true);
          }, child: const Text('Terapkan')),
        ],
      )),
    );
    discCtrl.dispose(); taxCtrl.dispose(); extraCtrl.dispose(); notesCtrl.dispose();
    if (saved == true) setState(() {});
  }

  // ------------------------------------------------------------------ HOLD
  Future<void> _holdCart() async {
    if (_cart.isEmpty) { showAppSnack(context, 'Keranjang masih kosong.', error: true); return; }
    final label = await showTextPrompt(context, title: 'Hold Transaksi', label: 'Nama / label transaksi hold', hint: 'Contoh: Meja 3 / Pelanggan Ibu Sari', maxLines: 1, confirmText: 'Hold');
    if (label == null || !mounted) return;
    final user = ref.read(sessionProvider).session!;
    final ok = await runGuarded(context, () async {
      final payload = {
        'cart': _cart.map((l) => {
          'itemId': l.itemId, 'code': l.code, 'name': l.name, 'stockEffect': l.stockEffect, 'unitId': l.unitId,
          'unitName': l.unitName, 'qty': l.qty, 'conversion': l.conversion, 'price': l.price, 'discount': l.discount,
          'availableStock': l.availableStock, 'notes': l.notes, 'orderDetailId': l.orderDetailId, 'maxQty': l.maxQty,
        }).toList(),
        'customerId': _customerId, 'customerName': _customerName, 'taxRateBp': _taxRateBp,
        'billDiscount': _billDiscount, 'extraFee': _extraFee, 'notes': _notes, 'saleOrderId': _saleOrderId,
        'total': _total,
      };
      await ref.read(salesRepoProvider).saveHeld(label: label, data: payload, actor: user);
    }, success: 'Transaksi di-hold: ${label.isEmpty ? 'Transaksi hold' : label}. Stok belum berubah.');
    if (ok) setState(() { _cart.clear(); _billDiscount = 0; _extraFee = 0; _notes = ''; _saleOrderId = null; _customerId = null; _customerName = 'Pelanggan Umum'; });
  }

  Future<void> _openHeldList() async {
    final user = ref.read(sessionProvider).session!;
    final all = ref.read(sessionProvider).can('sales.view_all');
    List<Map<String, dynamic>> held = await ref.read(salesRepoProvider).listHeld(user.user.id, all: all);
    if (!mounted) return;
    final picked = await showAppDialog<Map<String, dynamic>>(
      context: context, title: 'Transaksi Hold', subtitle: 'Buka kembali keranjang yang ditunda. Stok belum berkurang sampai transaksi disimpan.', width: 640,
      actions: [OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
      child: StatefulBuilder(builder: (ctx, setSt) {
        if (held.isEmpty) return const EmptyState(icon: Icons.pause_circle_outline, title: 'Tidak ada transaksi hold', message: 'Gunakan tombol Hold untuk menunda transaksi.');
        return Column(mainAxisSize: MainAxisSize.min, children: held.map((h) {
          final data = h['data'] is Map ? Map<String, dynamic>.from(h['data'] as Map) : <String, dynamic>{};
          final count = (data['cart'] is List) ? (data['cart'] as List).length : 0;
          final total = data['total'] is int ? data['total'] as int : 0;
          return ListTile(
            dense: true, contentPadding: EdgeInsets.zero,
            leading: const CircleAvatar(radius: 16, backgroundColor: AppColors.primary, child: Icon(Icons.pause_circle_outline, size: 19, color: AppColors.primary)),
            title: Text(h['label'].toString(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            subtitle: Text('${data['customerName'] ?? 'Pelanggan Umum'} · $count item · ${Money.format(total)} · ${Dates.displayTimeStr(h['created_at'].toString())}', style: TextStyle(fontSize: 11.5, color: ctx.mutedColor)),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              TextButton(onPressed: () async { await ref.read(salesRepoProvider).deleteHeld(h['id'] as int); final fresh = await ref.read(salesRepoProvider).listHeld(user.user.id, all: all); setSt(() => held = fresh); }, style: TextButton.styleFrom(foregroundColor: AppColors.danger), child: const Text('Hapus')),
              FilledButton(onPressed: () => Navigator.pop(ctx, h), child: const Text('Buka')),
            ]),
          );
        }).toList());
      }),
    );
    if (picked == null || !mounted) return;
    await _resumeHold(picked);
  }

  Future<void> _resumeHold(Map<String, dynamic> h) async {
    final data = h['data'] is Map ? Map<String, dynamic>.from(h['data'] as Map) : <String, dynamic>{};
    final rawCart = data['cart'] is List ? data['cart'] as List : const [];
    final restored = <CartLine>[];
    for (final raw in rawCart) {
      final m = Map<String, dynamic>.from(raw as Map);
      restored.add(CartLine(
        itemId: m['itemId'] as int, code: (m['code'] ?? '').toString(), name: m['name'].toString(),
        stockEffect: (m['stockEffect'] ?? StockEffects.inventory).toString(), unitId: m['unitId'] as int,
        unitName: (m['unitName'] ?? '').toString(), qty: m['qty'] as int, conversion: (m['conversion'] ?? 1) as int,
        price: m['price'] as int, discount: (m['discount'] ?? 0) as int, availableStock: (m['availableStock'] ?? 0) as int,
        notes: (m['notes'] ?? '').toString(), orderDetailId: m['orderDetailId'] as int?, maxQty: m['maxQty'] as int?,
      ));
    }
    setState(() {
      _cart..clear()..addAll(restored);
      _customerId = data['customerId'] as int?;
      _customerName = (data['customerName'] ?? 'Pelanggan Umum').toString();
      _taxRateBp = (data['taxRateBp'] as int?) ?? _taxRateBp;
      _billDiscount = (data['billDiscount'] as int?) ?? 0;
      _extraFee = (data['extraFee'] as int?) ?? 0;
      _notes = (data['notes'] ?? '').toString();
      _saleOrderId = data['saleOrderId'] as int?;
    });
    await ref.read(salesRepoProvider).deleteHeld(h['id'] as int);
    if (mounted) showAppSnack(context, 'Transaksi hold dibuka kembali.');
  }

  // ------------------------------------------------------------------ SALES ORDER
  Future<void> _takeFromOrder() async {
    if (!ref.read(sessionProvider).can('so.view') && !ref.read(sessionProvider).can('so.manage')) {
      showAppSnack(context, 'Anda tidak memiliki izin melihat Sales Order.', error: true); return;
    }
    final orders = (await ref.read(orderRepoProvider).listSalesOrders())
        .where((o) => [SalesOrderStatus.approved, SalesOrderStatus.processing, SalesOrderStatus.partial].contains(o['status'])).toList();
    if (!mounted) return;
    final picked = await showAppDialog<Map<String, dynamic>>(
      context: context, title: 'Ambil dari Pesanan Penjualan', subtitle: 'Hanya pesanan disetujui/diproses dengan sisa qty yang dapat diambil.', width: 680,
      actions: [OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
      child: orders.isEmpty
          ? const EmptyState(icon: Icons.assignment_outlined, title: 'Tidak ada Sales Order siap dipenuhi', message: 'Setujui dan proses Sales Order terlebih dahulu.')
          : Column(mainAxisSize: MainAxisSize.min, children: orders.map((o) => ListTile(
              dense: true, contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(radius: 16, backgroundColor: AppColors.primary, child: Icon(Icons.assignment_outlined, size: 18, color: AppColors.primary)),
              title: Text('${o['number']} · ${o['customer_name']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              subtitle: Text('Terpenuhi ${Qty.format(o['fulfilled_qty'] as int)} / ${Qty.format(o['total_qty'] as int)} · Total ${Money.format(o['total'] as int)}', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
              trailing: StatusChip(status: o['status'].toString()),
              onTap: () => Navigator.pop(context, o),
            )).toList()),
    );
    if (picked == null || !mounted) return;
    await _loadOrderIntoCart(picked['id'] as int);
  }

  Future<void> _loadOrderIntoCart(int orderId) async {
    final detail = await ref.read(orderRepoProvider).salesOrderDetail(orderId);
    if (detail == null) return;
    final order = detail['order'] as Map<String, dynamic>;
    final lines = (detail['details'] as List).cast<Map<String, dynamic>>();
    final newCart = <CartLine>[];
    final master = ref.read(masterRepoProvider);
    for (final d in lines) {
      final remaining = (d['qty'] as int) - (d['fulfilled_qty'] as int);
      if (remaining <= 0) continue;
      final itemDetail = await master.itemDetail(d['item_id'] as int);
      if (itemDetail == null) continue;
      final item = Map<String, dynamic>.from(itemDetail['item'] as Map);
      final price = d['price'] as int;
      final fullNet = d['subtotal'] as int;
      final remainingNet = Money.roundDiv(fullNet * remaining, d['qty'] as int);
      final lineDiscount = remaining * price - remainingNet;
      newCart.add(CartLine(
        itemId: d['item_id'] as int, code: item['code'].toString(), name: d['item_name'].toString(),
        stockEffect: item['stock_effect'].toString(), unitId: d['unit_id'] as int, unitName: d['unit_name'].toString(),
        qty: remaining, conversion: (d['conversion'] as int?) ?? 1, price: price,
        discount: lineDiscount < 0 ? 0 : lineDiscount, availableStock: item['stock_qty'] as int? ?? 0,
        notes: (d['notes'] ?? '').toString(), orderDetailId: d['id'] as int, maxQty: remaining,
      ));
    }
    if (!mounted) return;
    if (newCart.isEmpty) { showAppSnack(context, 'Pesanan ini tidak memiliki sisa qty.', warning: true); return; }
    setState(() {
      _cart..clear()..addAll(newCart);
      _billDiscount = 0; _extraFee = 0;
      _customerId = order['customer_id'] as int?;
      _customerName = (order['customer_name'] ?? 'Pelanggan Umum').toString();
      _taxRateBp = (order['tax_rate'] as int?) ?? 0;
      _notes = (order['notes'] ?? '').toString();
      _saleOrderId = orderId;
    });
    showAppSnack(context, 'Pesanan ${order['number']} dimuat. Qty mengikuti sisa pesanan.');
  }

  // ------------------------------------------------------------------ PAYMENT
  Future<void> _openPayment() async {
    if (_saving) return;
    if (_cart.isEmpty) { showAppSnack(context, 'Keranjang masih kosong.', error: true); return; }
    if (_total < 0) { showAppSnack(context, 'Total transaksi tidak valid.', error: true); return; }
    final s = ref.read(sessionProvider);
    final tenders = await showDialog<List<Tender>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PaymentDialog(total: _total, customerName: _customerName, hasCustomer: _customerId != null),
    );
    if (tenders == null || !mounted) return;
    setState(() => _saving = true);
    int? saleId;
    try {
      final res = await ref.read(salesRepoProvider).createSale(SaleRequest(
        lines: _cart.map((l) => SaleLineRequest(itemId: l.itemId, unitId: l.unitId, qty: l.qty, price: l.price, discount: l.discount, notes: l.notes, orderDetailId: l.orderDetailId)).toList(),
        tenders: tenders, customerId: _customerId, billDiscount: _billDiscount, taxRateBp: _taxRateBp,
        extraFee: _extraFee, notes: _notes, saleOrderId: _saleOrderId, shiftId: _shiftId,
      ), s.session!);
      saleId = res['id'] as int;
      if (mounted) {
        _clearCart();
        showAppSnack(context, 'Transaksi ${res['number']} berhasil disimpan. Kembalian ${Money.format(res['change'] as int)}.');
      }
      await _loadItems();
      await _loadShift();
    } catch (e) {
      if (mounted) showAppSnack(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (saleId != null && mounted) {
      await showReceiptDialog(context, ref, saleId, openDrawer: tenders.any((t) => t.method == PaymentMethods.cash));
    }
  }

  // ------------------------------------------------------------------ SHIFT
  Future<void> _loadShift() async {
    try {
      final user = ref.read(sessionProvider).session!;
      final shift = await ref.read(salesRepoProvider).currentShift(user.user.id);
      if (mounted) setState(() => _shiftId = shift?['id'] as int?);
    } catch (_) {}
  }

  Future<void> _openShiftDialog() async {
    final repo = ref.read(salesRepoProvider);
    final s = ref.read(sessionProvider);
    final user = s.session!;
    final shift = await repo.currentShift(user.user.id);
    Map<String, dynamic>? summary;
    if (shift != null) summary = await repo.shiftSummary(shift['id'] as int);
    final cashSales = summary?['by_method'] is List ? (summary!['by_method'] as List).cast<Map>().where((m) => m['method'] == 'cash').fold<int>(0, (a, m) => a + (m['amount'] as int)) : 0;
    final history = await repo.shifts(userId: s.can('sales.view_all') ? null : user.user.id, limit: 12);
    if (!mounted) return;
    final action = await showAppDialog<String>(
      context: context, title: 'Shift Kasir', width: 680,
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup')),
        if (shift == null) FilledButton.icon(onPressed: () => Navigator.pop(context, 'open'), icon: const Icon(Icons.lock_open, size: 17), label: const Text('Buka Shift'))
        else FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white), onPressed: () => Navigator.pop(context, 'close'), icon: const Icon(Icons.lock_outline, size: 17), label: const Text('Tutup Shift')),
      ],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        if (shift == null)
          Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: AppColors.warning.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(9)), child: const Row(children: [Icon(Icons.info_outline, size: 18, color: AppColors.warning), SizedBox(width: 8), Expanded(child: Text('Belum ada shift terbuka. Transaksi tetap dapat disimpan, namun buka shift agar kas dapat direkonsiliasi.'))]))
        else ...[
          Row(children: [
            Expanded(child: _ShiftStat(label: 'Dibuka', value: Dates.displayTimeStr(shift['opened_at']?.toString()))),
            Expanded(child: _ShiftStat(label: 'Modal Awal', value: Money.format(shift['opening_cash'] as int))),
            Expanded(child: _ShiftStat(label: 'Penjualan Tunai', value: Money.format(cashSales))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: _ShiftStat(label: 'Transaksi', value: '${summary?['trx_count'] ?? 0}')),
            Expanded(child: _ShiftStat(label: 'Total Penjualan', value: Money.format((summary?['total_sales'] as int?) ?? 0))),
            Expanded(child: _ShiftStat(label: 'Kas Seharusnya', value: Money.format((shift['opening_cash'] as int) + cashSales))),
          ]),
        ],
        const SizedBox(height: 14),
        const Text('Riwayat Shift', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        if (history.isEmpty) const EmptyState(icon: Icons.history, title: 'Belum ada riwayat shift')
        else AppTable(minWidth: 600, columns: const [DataColumn(label: Text('Dibuka')), DataColumn(label: Text('Status')), DataColumn(label: Text('Modal'), numeric: true), DataColumn(label: Text('Seharusnya'), numeric: true), DataColumn(label: Text('Dihitung'), numeric: true), DataColumn(label: Text('Selisih'), numeric: true)], rows: history.map((h) => DataRow(cells: [
          DataCell(Text(Dates.displayTimeStr(h['opened_at']?.toString()), style: const TextStyle(fontSize: 12))),
          DataCell(StatusChip(status: h['status'] == 'open' ? 'approved' : 'completed', label: h['status'] == 'open' ? 'Terbuka' : 'Ditutup')),
          DataCell(MoneyText(h['opening_cash'] as int)),
          DataCell(MoneyText((h['expected_cash'] as int?) ?? 0)),
          DataCell(MoneyText((h['closing_cash'] as int?) ?? 0)),
          DataCell(MoneyText((h['difference'] as int?) ?? 0, color: ((h['difference'] as int?) ?? 0) < 0 ? AppColors.danger : null, bold: true)),
        ])).toList()),
      ]),
    );
    if (action == 'open' && mounted) await _promptOpenShift();
    if (action == 'close' && mounted && shift != null) await _promptCloseShift(shift, summary ?? const {});
  }

  Future<void> _promptOpenShift() async {
    final cashCtrl = TextEditingController();
    final opening = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Buka Shift', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: SizedBox(width: 380, child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Masukkan modal awal kas di laci kasir.', style: TextStyle(fontSize: 12.5, color: ctx.mutedColor)),
          const SizedBox(height: 12), LabeledField(label: 'Modal awal', child: MoneyField(controller: cashCtrl)),
        ])),
        actions: [OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(ctx, Money.parseOrZero(cashCtrl.text)), child: const Text('Buka Shift'))],
      ),
    );
    cashCtrl.dispose();
    if (opening == null || !mounted) return;
    final ok = await runGuarded(context, () async {
      await ref.read(salesRepoProvider).openShift(openingCash: opening, actor: ref.read(sessionProvider).session!);
      await _loadShift();
    }, success: 'Shift dibuka dengan modal ${Money.format(opening)}.');
    if (ok) await _openShiftDialog();
  }

  Future<void> _promptCloseShift(Map<String, dynamic> shift, Map<String, dynamic> summary) async {
    final cashSales = summary['by_method'] is List ? (summary['by_method'] as List).cast<Map>().where((m) => m['method'] == 'cash').fold<int>(0, (a, m) => a + (m['amount'] as int)) : 0;
    final expected = (shift['opening_cash'] as int) + cashSales;
    final cashCtrl = TextEditingController(text: _moneyInput(expected));
    final notesCtrl = TextEditingController();
    final counted = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Tutup Shift', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(padding: const EdgeInsets.all(11), decoration: BoxDecoration(color: ctx.softBg, borderRadius: BorderRadius.circular(9)), child: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Modal awal', style: TextStyle(fontSize: 12.5)), MoneyText(shift['opening_cash'] as int)]),
            const SizedBox(height: 5),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Penjualan tunai', style: TextStyle(fontSize: 12.5)), MoneyText(cashSales)]),
            const Divider(height: 16),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Kas seharusnya', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)), MoneyText(expected, bold: true)]),
          ])),
          const SizedBox(height: 12),
          LabeledField(label: 'Kas fisik dihitung', child: MoneyField(controller: cashCtrl, onChanged: (_) => setState(() {}))),
          const SizedBox(height: 10),
          LabeledField(label: 'Catatan', child: TextField(controller: notesCtrl, decoration: const InputDecoration(hintText: 'Opsional'))),
        ])),
        actions: [OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(ctx, Money.parseOrZero(cashCtrl.text)), child: const Text('Tutup Shift'))],
      ),
    );
    final notes = notesCtrl.text.trim();
    cashCtrl.dispose(); notesCtrl.dispose();
    if (counted == null || !mounted) return;
    try {
      final res = await ref.read(salesRepoProvider).closeShift(shiftId: shift['id'] as int, countedCash: counted, notes: notes, actor: ref.read(sessionProvider).session!);
      await _loadShift();
      if (!mounted) return;
      await showAppDialog<void>(
        context: context, title: 'Ringkasan Tutup Shift', width: 430,
        actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Selesai'))],
        child: Column(children: [
          _SummaryRow('Modal awal', res['opening_cash'] as int),
          _SummaryRow('Penjualan tunai', res['cash_sales'] as int),
          _SummaryRow('Kas seharusnya', res['expected_cash'] as int, bold: true),
          _SummaryRow('Kas dihitung', res['counted_cash'] as int),
          const Divider(height: 18),
          _SummaryRow('Selisih', res['difference'] as int, bold: true, color: (res['difference'] as int) == 0 ? AppColors.success : ((res['difference'] as int) < 0 ? AppColors.danger : AppColors.warning)),
        ]),
      );
    } catch (e) {
      if (mounted) showAppSnack(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    if (!s.can('pos.use') && !s.can('sales.create')) return const AccessDenied();
    if (_initializing) return const Center(child: CircularProgressIndicator());
    final paths = ref.read(appPathsProvider);
    final dbId = s.database?.id ?? '';
    final selLine = (_selectedCartIdx >= 0 && _selectedCartIdx < _cart.length) ? _cart[_selectedCartIdx] : (_cart.isNotEmpty ? _cart.last : null);
    final selImage = selLine == null ? '' : resolveItemImage(paths, dbId, selLine.imagePath);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f2): () => _searchFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.f3): () async {
          if (_selectedCartIdx >= 0 && _selectedCartIdx < _cart.length) {
            await _editLine(_selectedCartIdx);
          } else {
            final picked = await showItemPicker(context, ref);
            if (picked != null && mounted) await _addItem(picked);
          }
        },
        const SingleActivator(LogicalKeyboardKey.f12): _openPayment,
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () { if (_cart.isNotEmpty) _holdCart(); },
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): _openHeldList,
        const SingleActivator(LogicalKeyboardKey.escape): () { _searchCtrl.clear(); _loadItems(); },
      },
      child: Focus(
        autofocus: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // ---------------------------------------------------------- TOP HEADER + LCD GRAND TOTAL (Gaya Ketoko)
            AppCard(
              padding: const EdgeInsets.all(12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  flex: 6,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        const SizedBox(width: 92, child: Text('No Transaksi :', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                        Container(
                          width: 115,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(6), border: Border.all(color: context.cardBorder)),
                          child: const Text('Auto', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), minimumSize: Size.zero),
                          onPressed: _openShiftDialog,
                          icon: Icon(_shiftId == null ? Icons.lock_open_rounded : Icons.lock_outline_rounded, size: 15, color: _shiftId == null ? AppColors.warning : AppColors.success),
                          label: Text(_shiftId == null ? 'Buka Shift' : 'Shift Aktif', style: TextStyle(fontSize: 11.5, color: _shiftId == null ? AppColors.warning : AppColors.success, fontWeight: FontWeight.w700)),
                        ),
                      ]),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        const Text('Tanggal : ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(6), border: Border.all(color: context.cardBorder)),
                          child: Text(Dates.displayTime(Dates.now()), style: const TextStyle(fontSize: 12)),
                        ),
                      ]),
                    ]),
                    const SizedBox(height: 8),
                    Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        const SizedBox(width: 92, child: Text('Pelanggan :', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                        InkWell(
                          onTap: _pickCustomer,
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            width: 195,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(color: context.inputBg, borderRadius: BorderRadius.circular(6), border: Border.all(color: context.cardBorder)),
                            child: Row(children: [
                              Expanded(child: Text(_customerName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700))),
                              const Icon(Icons.search, size: 16, color: AppColors.primary),
                            ]),
                          ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), minimumSize: Size.zero),
                          onPressed: _takeFromOrder,
                          icon: const Icon(Icons.assignment_outlined, size: 15),
                          label: const Text('Ambil SO', style: TextStyle(fontSize: 11.5)),
                        ),
                      ]),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      const SizedBox(width: 62, child: Text('Jumlah :', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                      SizedBox(
                        width: 68,
                        child: TextField(
                          controller: _qtyEntryCtrl,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                          decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Text('Kode Item : ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          focusNode: _searchFocus,
                          onChanged: _onSearchChanged,
                          onSubmitted: _onSearchSubmitted,
                          style: const TextStyle(fontSize: 12.5),
                          decoration: InputDecoration(
                            hintText: 'Scan barcode / ketik kode lalu Enter (F2)',
                            prefixIcon: const Icon(Icons.qr_code_scanner_rounded, size: 17),
                            suffixIcon: _searchCtrl.text.isEmpty ? null : IconButton(icon: const Icon(Icons.close, size: 16), onPressed: () { _searchCtrl.clear(); _loadItems(); }),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10), minimumSize: Size.zero),
                        onPressed: () async {
                          final picked = await showItemPicker(context, ref);
                          if (picked != null && mounted) await _addItem(picked);
                        },
                        icon: const Icon(Icons.manage_search_rounded, size: 17),
                        label: const Text('Cari', style: TextStyle(fontSize: 12)),
                      ),
                    ]),
                  ]),
                ),
                const SizedBox(width: 14),
                // Big LCD Display
                Expanded(
                  flex: 4,
                  child: Container(
                    height: 116,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                    decoration: BoxDecoration(
                      color: context.isDark ? const Color(0xFF0A1424) : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: context.cardBorder, width: 1.5),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Row(children: [
                        StatusChip(
                          status: _saleOrderId != null ? 'pending' : 'approved',
                          label: _saleOrderId != null ? 'Dari Sales Order' : '${_cart.fold<int>(0, (s, l) => s + l.qty)} Item di Keranjang',
                        ),
                        const Spacer(),
                        Text(s.session?.user.username.toUpperCase() ?? '', style: TextStyle(fontSize: 11, color: context.mutedColor, fontWeight: FontWeight.w700)),
                      ]),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          Money.format(_total < 0 ? 0 : _total),
                          style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w900, letterSpacing: -0.8, color: AppColors.primary),
                        ),
                      ),
                    ]),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 8),

            // ---------------------------------------------------------- MIDDLE: CART TABLE + QUICK CATALOG
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // CART TABLE
                Expanded(
                  flex: 7,
                  child: AppCard(
                    padding: EdgeInsets.zero,
                    child: _cart.isEmpty
                        ? const EmptyState(
                            icon: Icons.add_shopping_cart_outlined,
                            title: 'Belum ada item transaksi',
                            message: 'Scan barcode pada kolom Kode Item atau klik item dari katalog cepat di sebelah kanan.',
                          )
                        : SingleChildScrollView(
                            child: AppTable(
                              minWidth: 740,
                              columns: const [
                                DataColumn(label: Text('No.')),
                                DataColumn(label: Text('Kode Item')),
                                DataColumn(label: Text('Nama Item')),
                                DataColumn(label: Text('Jumlah'), numeric: true),
                                DataColumn(label: Text('Satuan')),
                                DataColumn(label: Text('Harga'), numeric: true),
                                DataColumn(label: Text('Pot.'), numeric: true),
                                DataColumn(label: Text('Total'), numeric: true),
                                DataColumn(label: Text('Aksi')),
                              ],
                              rows: [
                                for (var i = 0; i < _cart.length; i++)
                                  DataRow(
                                    selected: i == _selectedCartIdx,
                                    onSelectChanged: (_) => setState(() => _selectedCartIdx = i),
                                    cells: [
                                      DataCell(Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w700))),
                                      DataCell(Text(_cart[i].code, style: const TextStyle(fontSize: 12))),
                                      DataCell(ConstrainedBox(
                                        constraints: const BoxConstraints(maxWidth: 210),
                                        child: Text(_cart[i].name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                                      )),
                                      DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                                        InkWell(onTap: () => _changeQty(i, -1), child: const Padding(padding: EdgeInsets.all(3), child: Icon(Icons.remove_circle_outline, size: 16))),
                                        Padding(padding: const EdgeInsets.symmetric(horizontal: 5), child: Text('${_cart[i].qty}', style: const TextStyle(fontWeight: FontWeight.w800))),
                                        InkWell(onTap: () => _changeQty(i, 1), child: const Padding(padding: EdgeInsets.all(3), child: Icon(Icons.add_circle_outline, size: 16, color: AppColors.primary))),
                                      ])),
                                      DataCell(Text(_cart[i].unitName, style: const TextStyle(fontSize: 12))),
                                      DataCell(MoneyText(_cart[i].price)),
                                      DataCell(MoneyText(_cart[i].discount, color: _cart[i].discount > 0 ? AppColors.danger : null)),
                                      DataCell(MoneyText(_cart[i].net, bold: true)),
                                      DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                                        IconButton(tooltip: 'Edit baris', onPressed: () => _editLine(i), icon: const Icon(Icons.edit_outlined, size: 16)),
                                        IconButton(
                                          tooltip: 'Hapus baris',
                                          onPressed: () => setState(() {
                                            _cart.removeAt(i);
                                            if (_selectedCartIdx >= _cart.length) _selectedCartIdx = _cart.length - 1;
                                          }),
                                          icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.danger),
                                        ),
                                      ])),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 8),

                // RIGHT: ITEM THUMBNAIL + QUICK CATALOG
                SizedBox(
                  width: 335,
                  child: AppCard(
                    padding: const EdgeInsets.all(10),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (selLine != null) ...[
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(8), border: Border.all(color: context.cardBorder)),
                          child: Row(children: [
                            ItemThumb(path: selImage, size: 52, radius: 6),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(selLine.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
                                Text('${selLine.code} · ${selLine.qty} ${selLine.unitName}', style: TextStyle(fontSize: 11, color: context.mutedColor)),
                                MoneyText(selLine.net, bold: true, color: AppColors.primary, size: 13),
                              ]),
                            ),
                          ]),
                        ),
                        const SizedBox(height: 8),
                      ],
                      SizedBox(
                        height: 30,
                        child: ListView(scrollDirection: Axis.horizontal, children: [
                          Padding(padding: const EdgeInsets.only(right: 5), child: ChoiceChip(label: const Text('Semua', style: TextStyle(fontSize: 11.5)), selected: _typeFilter == null, onSelected: (_) { setState(() => _typeFilter = null); _loadItems(); })),
                          for (final t in _types) Padding(padding: const EdgeInsets.only(right: 5), child: ChoiceChip(label: Text(t['name'].toString(), style: const TextStyle(fontSize: 11.5)), selected: _typeFilter == t['id'], onSelected: (_) { setState(() => _typeFilter = t['id'] as int); _loadItems(); })),
                        ]),
                      ),
                      const SizedBox(height: 6),
                      Expanded(
                        child: _itemsLoading
                            ? const Center(child: CircularProgressIndicator())
                            : _items.isEmpty
                                ? const EmptyState(icon: Icons.search_off, title: 'Item kosong')
                                : GridView.builder(
                                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: 6, mainAxisSpacing: 6, mainAxisExtent: 118),
                                    itemCount: _items.length,
                                    itemBuilder: (ctx, i) => _ProductCard(
                                      item: _items[i],
                                      imagePath: resolveItemImage(paths, dbId, _items[i]['image_path'] as String?),
                                      onTap: () => _addItem(_items[i]),
                                    ),
                                  ),
                      ),
                    ]),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 8),

            // ---------------------------------------------------------- BOTTOM SUMMARY & ACTIONS (Gaya Ketoko)
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    flex: 6,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), minimumSize: Size.zero),
                          onPressed: (_selectedCartIdx >= 0 && _selectedCartIdx < _cart.length)
                              ? () => setState(() {
                                    _cart.removeAt(_selectedCartIdx);
                                    if (_selectedCartIdx >= _cart.length) _selectedCartIdx = _cart.length - 1;
                                  })
                              : null,
                          child: const Text('Hapus Detail', style: TextStyle(fontSize: 12)),
                        ),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), minimumSize: Size.zero),
                          onPressed: (_selectedCartIdx >= 0 && _selectedCartIdx < _cart.length) ? () => _editLine(_selectedCartIdx) : null,
                          child: const Text('Detail Item [F3]', style: TextStyle(fontSize: 12)),
                        ),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), minimumSize: Size.zero),
                          onPressed: _editAdjustments,
                          child: const Text('Potongan / Pajak / Biaya', style: TextStyle(fontSize: 12)),
                        ),
                      ]),
                      const SizedBox(height: 6),
                      Text(
                        'Pajak: ${(_taxRateBp / 100).toStringAsFixed(_taxRateBp % 100 == 0 ? 0 : 2)}%   ·   Catatan: ${_notes.isEmpty ? '-' : _notes}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: context.mutedColor),
                      ),
                    ]),
                  ),
                  const SizedBox(width: 16),
                  SizedBox(
                    width: 410,
                    child: Wrap(spacing: 16, runSpacing: 4, alignment: WrapAlignment.end, children: [
                      _MiniStat('Sub Total', Money.format(_subtotal)),
                      _MiniStat('Potongan', Money.format(_lineDiscounts + _billDiscount), color: (_lineDiscounts + _billDiscount) > 0 ? AppColors.danger : null),
                      _MiniStat('Pajak', Money.format(_tax)),
                      _MiniStat('Biaya Lain', Money.format(_extraFee)),
                    ]),
                  ),
                ]),
                Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Divider(height: 1, color: context.cardBorder)),
                Row(children: [
                  OutlinedButton.icon(
                    onPressed: _cart.isEmpty ? null : _clearWithConfirm,
                    icon: const Icon(Icons.add, size: 17),
                    label: const Text('Baru'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _cart.isEmpty || _saving ? null : _openPayment,
                    icon: _saving
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.payments_rounded, size: 18),
                    label: Text(_saving ? 'Menyimpan...' : 'Bayar & Simpan [F12]'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _cart.isEmpty ? null : _holdCart,
                    icon: const Icon(Icons.pause_circle_outline, size: 17),
                    label: const Text('Pending [Ctrl+1]'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _openHeldList,
                    icon: const Icon(Icons.shopping_cart_outlined, size: 17),
                    label: const Text('Dft. Pending [Ctrl+2]'),
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: () => context.go('/app/sales'),
                    icon: const Icon(Icons.undo_rounded, size: 17),
                    label: const Text('Tutup'),
                  ),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat(this.label, this.value, {this.color});
  final String label, value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text('$label : ', style: TextStyle(fontSize: 12, color: context.mutedColor)),
      Text(value, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: color)),
    ]);
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.item, required this.imagePath, required this.onTap});
  final Map<String, dynamic> item;
  final String imagePath;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final effect = item['stock_effect'].toString();
    final stock = item['stock_qty'] as int;
    final trackStock = effect == StockEffects.inventory;
    final out = trackStock && stock <= 0;
    return Material(
      color: context.cardBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11), side: BorderSide(color: context.cardBorder)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ItemThumb(path: imagePath, size: 44, radius: 8),
              const Spacer(),
              if (effect == StockEffects.service) const StatusChip(status: 'approved', label: 'Jasa')
              else if (effect == StockEffects.bundle) const StatusChip(status: 'approved', label: 'Paket', color: AppColors.info)
              else if (out) const StatusChip(status: 'cancelled', label: 'Habis')
              else StatusChip(status: stock <= ((item['min_stock'] as int?) ?? 0) ? 'pending' : 'approved', label: 'Stok $stock', color: stock <= ((item['min_stock'] as int?) ?? 0) ? AppColors.warning : AppColors.success),
            ]),
            const SizedBox(height: 6),
            Expanded(child: Text(item['name'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.25))),
            Text('${item['code']}${(item['brand_name'] ?? '').toString().isNotEmpty ? ' · ${item['brand_name']}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: context.mutedColor)),
            const SizedBox(height: 2),
            Row(children: [
              Expanded(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(Money.format(item['sell_price'] as int), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.primary)))),
              Text('/ ${item['unit_name']}', style: TextStyle(fontSize: 10.5, color: context.mutedColor)),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _ShiftStat extends StatelessWidget {
  const _ShiftStat({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(label, style: TextStyle(fontSize: 10.5, color: context.mutedColor, fontWeight: FontWeight.w600)),
    const SizedBox(height: 2),
    FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800))),
  ]);
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow(this.label, this.cents, {this.bold = false, this.color});
  final String label;
  final int cents;
  final bool bold;
  final Color? color;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(children: [
      Expanded(child: Text(label, style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w800 : FontWeight.w500))),
      Text(Money.format(cents), style: TextStyle(fontSize: bold ? 15 : 13, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: color)),
    ]),
  );
}

// ==================================================================== PAYMENT DIALOG
class _TenderRow {
  _TenderRow({this.method = PaymentMethods.cash});
  String method;
  final amount = TextEditingController();
  final reference = TextEditingController();
}

class _PaymentDialog extends StatefulWidget {
  const _PaymentDialog({required this.total, required this.customerName, required this.hasCustomer});
  final int total;
  final String customerName;
  final bool hasCustomer;
  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  final List<_TenderRow> _rows = [_TenderRow()];
  String? _error;

  @override
  void initState() {
    super.initState();
    _rows.first.amount.text = _moneyInput(widget.total);
  }

  @override
  void dispose() {
    for (final r in _rows) { r.amount.dispose(); r.reference.dispose(); }
    super.dispose();
  }

  int _amountOf(_TenderRow r) => Money.parseOrZero(r.amount.text);
  int get _nonCredit => _rows.where((r) => r.method != PaymentMethods.credit).fold(0, (s, r) => s + _amountOf(r));
  int get _credit => _rows.where((r) => r.method == PaymentMethods.credit).fold(0, (s, r) => s + _amountOf(r));
  int get _due => widget.total - _nonCredit > 0 ? widget.total - _nonCredit : 0;
  int get _change => _nonCredit > widget.total ? _nonCredit - widget.total : 0;

  void _setCashExact() {
    if (_rows.isEmpty) return;
    final cashRows = _rows.where((r) => r.method == PaymentMethods.cash).toList();
    final target = cashRows.isEmpty ? _rows.last : cashRows.first;
    final others = _rows.where((r) => r != target && r.method != PaymentMethods.credit).fold<int>(0, (s, r) => s + _amountOf(r));
    final need = widget.total - others;
    target.amount.text = _moneyInput(need < 0 ? 0 : need);
    setState(() => _error = null);
  }

  void _submit() {
    final tenders = <Tender>[];
    for (final r in _rows) {
      final amt = _amountOf(r);
      if (amt > 0) tenders.add(Tender(method: r.method, amount: amt, reference: r.reference.text.trim()));
    }
    if (widget.total <= 0) { Navigator.pop(context, <Tender>[]); return; }
    if (_nonCredit + _credit < widget.total) {
      setState(() => _error = 'Pembayaran kurang ${Money.format(widget.total - _nonCredit - _credit)}.');
      return;
    }
    if (_due > 0) {
      if (!widget.hasCustomer) {
        setState(() => _error = 'Pembayaran kredit memerlukan pelanggan. Tutup dialog lalu pilih pelanggan terlebih dahulu.');
        return;
      }
    }
    Navigator.pop(context, tenders);
  }

  @override
  Widget build(BuildContext context) {
    final remaining = widget.total - _nonCredit;
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 760),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
            child: Row(children: [
              const Icon(Icons.payments_outlined, size: 22, color: AppColors.primary),
              const SizedBox(width: 8),
              const Expanded(child: Text('Pembayaran', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
              IconButton(icon: const Icon(Icons.close, size: 20), onPressed: () => Navigator.pop(context)),
            ]),
          ),
          Divider(height: 1, color: context.cardBorder),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(10)),
                  child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('TOTAL TAGIHAN', style: TextStyle(color: Color(0xFFB8CCE4), fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.6)),
                      const SizedBox(height: 2),
                      Text(Money.format(widget.total), style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: -0.4)),
                    ])),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      const Text('Pelanggan', style: TextStyle(color: Color(0xFFB8CCE4), fontSize: 10.5)),
                      Text(widget.customerName, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                    ]),
                  ]),
                ),
                const SizedBox(height: 14),
                for (var i = 0; i < _rows.length; i++) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 9), padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(10)),
                    child: Column(children: [
                      Row(children: [
                        Expanded(flex: 4, child: DropdownButtonFormField<String>(
                          initialValue: _rows[i].method, isExpanded: true, isDense: true,
                          decoration: const InputDecoration(labelText: 'Metode'),
                          items: PaymentMethods.all.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value, style: const TextStyle(fontSize: 12.5)))).toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() { _rows[i].method = v; _error = null; });
                          },
                        )),
                        const SizedBox(width: 8),
                        Expanded(flex: 5, child: MoneyField(controller: _rows[i].amount, label: 'Jumlah diterima', onChanged: (_) => setState(() => _error = null))),
                        const SizedBox(width: 4),
                        if (_rows.length > 1) IconButton(tooltip: 'Hapus metode', onPressed: () { final r = _rows.removeAt(i); r.amount.dispose(); r.reference.dispose(); setState(() {}); }, icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.danger)),
                      ]),
                      if (_rows[i].method != PaymentMethods.cash) Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: TextField(controller: _rows[i].reference, decoration: InputDecoration(labelText: 'Referensi / No. kartu / ID transaksi (opsional)', isDense: true)),
                      ),
                    ]),
                  ),
                ],
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(onPressed: () => setState(() => _rows.add(_TenderRow(method: PaymentMethods.transfer))), icon: const Icon(Icons.add, size: 16), label: const Text('Tambah Metode (Split Payment)')),
                ),
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('Tunai cepat:', style: TextStyle(fontSize: 11.5, color: context.mutedColor, fontWeight: FontWeight.w600)),
                  ActionChip(label: const Text('Uang Pas'), onPressed: _setCashExact),
                  for (final v in [20000, 50000, 100000, 200000]) ActionChip(label: Text(Money.format(v * 100)), onPressed: () {
                    final cash = _rows.where((r) => r.method == PaymentMethods.cash).toList();
                    final target = cash.isEmpty ? _rows.last : cash.first;
                    target.amount.text = '$v';
                    setState(() => _error = null);
                  }),
                ]),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(9), border: Border.all(color: context.cardBorder)),
                  child: Column(children: [
                    Row(children: [Expanded(child: Text('Total diterima (non-kredit)', style: TextStyle(fontSize: 12.5, color: context.mutedColor))), MoneyText(_nonCredit, bold: true)]),
                    if (_credit > 0) Padding(padding: const EdgeInsets.only(top: 5), child: Row(children: [const Expanded(child: Text('Kredit / piutang', style: TextStyle(fontSize: 12.5))), MoneyText(_credit, bold: true, color: AppColors.warning)])),
                    const Divider(height: 16),
                    if (remaining <= 0)
                      Row(children: [const Expanded(child: Text('Kembalian', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700))), Text(Money.format(_change), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.success))])
                    else
                      Row(children: [Expanded(child: Text('Kurang / harus kredit', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _credit >= remaining ? AppColors.warning : AppColors.danger))), Text(Money.format(remaining), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: _credit >= remaining ? AppColors.warning : AppColors.danger))]),
                    if (remaining > 0 && _credit >= remaining) Padding(padding: const EdgeInsets.only(top: 5), child: Row(children: [const Icon(Icons.info_outline, size: 13, color: AppColors.warning), const SizedBox(width: 5), Expanded(child: Text(_credit > remaining ? 'Kelebihan kredit ${Money.format(_credit - remaining)} diabaikan; piutang dicatat sebesar sisa tagihan.' : 'Sisa tagihan dicatat sebagai piutang pelanggan.', style: const TextStyle(fontSize: 11, color: AppColors.warning)))])) ,
                  ]),
                ),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Container(padding: const EdgeInsets.all(9), decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(7)), child: Row(children: [const Icon(Icons.error_outline, size: 16, color: AppColors.danger), const SizedBox(width: 6), Expanded(child: Text(_error!, style: const TextStyle(fontSize: 12.5, color: AppColors.danger)))]))),
              ]),
            ),
          ),
          Divider(height: 1, color: context.cardBorder),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            child: Row(children: [
              Text('Pembayaran & stok disimpan atomik', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
              const Spacer(),
              OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
              const SizedBox(width: 8),
              FilledButton.icon(onPressed: _submit, icon: const Icon(Icons.check_circle_outline, size: 18), label: const Text('Simpan Transaksi'), style: FilledButton.styleFrom(backgroundColor: AppColors.primary)),
            ]),
          ),
        ]),
      ),
    );
  }
}
