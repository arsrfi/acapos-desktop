import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/formatters.dart';
import '../../data/sales_repository.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/receipt_dialog.dart';

class SalesPage extends ConsumerStatefulWidget {
  const SalesPage({super.key});
  @override
  ConsumerState<SalesPage> createState() => _SalesPageState();
}

class _SalesPageState extends ConsumerState<SalesPage> {
  final _from = TextEditingController(
    text: Dates.date(Dates.startOfMonth(Dates.now())),
  );
  final _to = TextEditingController(text: Dates.today());
  final _search = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  bool _mineOnly = false;
  String? _status;
  int _page = 1;
  int _pageSize = 20;
  int? _selectedId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _from.dispose();
    _to.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final s = ref.read(sessionProvider);
      final canAll = s.can('sales.view_all');
      final userId = (!canAll || _mineOnly) ? s.session!.user.id : null;
      final rows = await ref
          .read(salesRepoProvider)
          .listSales(
            from: _from.text.trim(),
            to: _to.text.trim(),
            search: _search.text,
            userId: userId,
            status: _status,
          );
      if (mounted)
        setState(() {
          _rows = rows;
          _loading = false;
        });
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppSnack(context, errorText(e), error: true);
      }
    }
  }

  Future<void> _setRange(String kind) async {
    final now = Dates.now();
    String f, t;
    switch (kind) {
      case 'today':
        f = Dates.today();
        t = Dates.today();
      case 'yesterday':
        f = Dates.addDays(-1);
        t = Dates.addDays(-1);
      case 'week':
        f = Dates.date(Dates.startOfWeek(now));
        t = Dates.today();
      case 'month':
        f = Dates.date(Dates.startOfMonth(now));
        t = Dates.today();
      case 'year':
        f = Dates.date(Dates.startOfYear(now));
        t = Dates.today();
      default:
        f = Dates.date(Dates.startOfMonth(now));
        t = Dates.today();
    }
    setState(() {
      _from.text = f;
      _to.text = t;
      _page = 1;
    });
    await _load();
  }

  Future<void> _detail(int id) async {
    final d = await ref.read(salesRepoProvider).saleDetail(id);
    if (d == null || !mounted) return;
    await showAppDialog<void>(
      context: context,
      title: 'Detail Penjualan',
      subtitle: '${d['sale']['number']}',
      width: 840,
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Tutup'),
        ),
      ],
      child: _SaleDetailView(detail: d),
    );
  }

  Future<void> _cancel(Map<String, dynamic> row) async {
    final reason = await showTextPrompt(
      context,
      title: 'Batalkan Penjualan ${row['number']}',
      label: 'Alasan pembatalan',
      hint: 'Wajib diisi — tercatat di audit log',
      confirmText: 'Batalkan Transaksi',
      required: true,
    );
    if (reason == null || reason.isEmpty || !mounted) return;
    final ok = await runGuarded(
      context,
      () async => ref
          .read(salesRepoProvider)
          .cancelSale(
            row['id'] as int,
            reason,
            ref.read(sessionProvider).session!,
          ),
      success:
          'Penjualan ${row['number']} dibatalkan. Stok dan jurnal telah dikembalikan.',
    );
    if (ok) await _load();
  }

  Future<void> _return(Map<String, dynamic> row) async {
    final repo = ref.read(salesRepoProvider);
    final d = await repo.saleDetail(row['id'] as int);
    if (d == null || !mounted) return;
    final details = (d['details'] as List)
        .cast<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final controllers = <int, TextEditingController>{};
    var account = AccountCodes.cash;
    final note = TextEditingController();
    String? err;
    final result = await showDialog<Map<String, dynamic>?>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          return Dialog(
            insetPadding: const EdgeInsets.all(20),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 760,
                maxHeight: MediaQuery.of(ctx).size.height * 0.9,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 15, 12, 12),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.assignment_return_outlined,
                          size: 21,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Retur Penjualan',
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                '${d['sale']['number']} · ${d['sale']['customer_name']}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: ctx.mutedColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close, size: 20),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: ctx.cardBorder),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (details.every(
                            (x) =>
                                (x['qty'] as int) -
                                    (x['returned_qty'] as int) <=
                                0,
                          ))
                            const EmptyState(
                              icon: Icons.check_circle_outline,
                              title: 'Semua item sudah diretur',
                            )
                          else
                            for (final x in details)
                              Builder(
                                builder: (ctx) {
                                  final remaining =
                                      (x['qty'] as int) -
                                      (x['returned_qty'] as int);
                                  if (remaining <= 0)
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${x['item_name']} · sudah diretur semua',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: ctx.mutedColor,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  final ctrl = controllers.putIfAbsent(
                                    x['id'] as int,
                                    () => TextEditingController(),
                                  );
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 9),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                x['item_name'].toString(),
                                                style: const TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              Text(
                                                'Terjual ${x['qty']} ${x['unit_name']} · Sudah retur ${x['returned_qty']} · Sisa dapat retur $remaining · Harga ${Money.format(x['price'] as int)}',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: ctx.mutedColor,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        SizedBox(
                                          width: 160,
                                          child: TextField(
                                            controller: ctrl,
                                            keyboardType: TextInputType.number,
                                            decoration: InputDecoration(
                                              labelText:
                                                  'Qty retur (maks $remaining)',
                                              isDense: true,
                                            ),
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                            ),
                                            onChanged: (_) => setSt(() {}),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                          const SizedBox(height: 6),
                          TwoCol(
                            children: [
                              LabeledField(
                                label: 'Pengembalian dana ke akun',
                                child: DropdownButtonFormField<String>(
                                  initialValue: account,
                                  isDense: true,
                                  items: const [
                                    DropdownMenuItem(
                                      value: AccountCodes.cash,
                                      child: Text(
                                        'Kas (1001)',
                                        style: TextStyle(fontSize: 13),
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: AccountCodes.bank,
                                      child: Text(
                                        'Bank (1002)',
                                        style: TextStyle(fontSize: 13),
                                      ),
                                    ),
                                  ],
                                  onChanged: (v) =>
                                      setSt(() => account = v ?? account),
                                ),
                              ),
                              LabeledField(
                                label: 'Catatan retur',
                                child: TextField(controller: note),
                              ),
                            ],
                          ),
                          if (err != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Text(
                                err!,
                                style: const TextStyle(
                                  color: AppColors.danger,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          const SizedBox(height: 8),
                          Text(
                            'Hanya boleh diretur hingga sisa qty yang belum diretur. Stok barang persediaan bertambah kembali dan jurnal pembalik retur dibuat otomatis.',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: ctx.mutedColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Divider(height: 1, color: ctx.cardBorder),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Batal'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () {
                            final items = <ReturnItemInput>[];
                            for (final x in details) {
                              final qty =
                                  int.tryParse(
                                    controllers[x['id']]?.text.trim() ?? '',
                                  ) ??
                                  0;
                              if (qty > 0)
                                items.add(
                                  ReturnItemInput(
                                    saleDetailId: x['id'] as int,
                                    qty: qty,
                                  ),
                                );
                            }
                            if (items.isEmpty) {
                              setSt(
                                () => err = 'Isi qty retur minimal satu item.',
                              );
                              return;
                            }
                            Navigator.pop(ctx, {
                              'items': items
                                  .map(
                                    (e) => {'id': e.saleDetailId, 'qty': e.qty},
                                  )
                                  .toList(),
                              'account': account,
                              'note': note.text,
                            });
                          },
                          child: const Text('Proses Retur'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (result != null && mounted) {
      final res = await runGuarded(context, () async {
        final r = await repo.returnSale(
          saleId: row['id'] as int,
          items: (result['items'] as List)
              .map(
                (e) => ReturnItemInput(
                  saleDetailId: e['id'] as int,
                  qty: e['qty'] as int,
                ),
              )
              .toList(),
          accountCode: result['account'] as String,
          note: result['note'] as String,
          actor: ref.read(sessionProvider).session!,
        );
        if (mounted)
          showAppSnack(
            context,
            'Retur ${r['number']} berhasil. Dana dikembalikan ${Money.format(r['total'] as int)}.',
          );
      });
      if (res) await _load();
    }
    for (final c in controllers.values) {
      c.dispose();
    }
    note.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    if (!s.can('sales.view')) return const AccessDenied();
    final canAll = s.can('sales.view_all');
    final paged = pageSlice(_rows, _page, _pageSize);
    final totalRows = _rows
        .where((e) => e['status'] == 'posted')
        .fold<int>(0, (a, e) => a + (e['total'] as int));
    final selectedRow = _rows.where((e) => e['id'] == _selectedId).firstOrNull;
    final selectedCancelled =
        selectedRow == null || selectedRow['status'] != 'posted';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ------------------------------------------------ FILTER BAR (Gaya Ketoko)
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Kata Kunci : ',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(
                      width: 240,
                      child: SearchField(
                        controller: _search,
                        hint: 'No transaksi / pelanggan...',
                        onChanged: (_) {
                          _debounce?.cancel();
                          _debounce = Timer(
                            const Duration(milliseconds: 250),
                            () {
                              _page = 1;
                              _load();
                            },
                          );
                        },
                        onSubmitted: (_) {
                          _page = 1;
                          _load();
                        },
                      ),
                    ),
                    const SizedBox(width: 4),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        minimumSize: Size.zero,
                      ),
                      onPressed: () {
                        _page = 1;
                        _load();
                      },
                      child: const Icon(Icons.search, size: 17),
                    ),
                    const SizedBox(width: 4),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        minimumSize: Size.zero,
                      ),
                      onPressed: _load,
                      child: const Icon(Icons.refresh, size: 17),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Periode : ',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(
                      width: 125,
                      child: DateField(
                        controller: _from,
                        onChanged: (_) {
                          _page = 1;
                          _load();
                        },
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6),
                      child: Text('s/d', style: TextStyle(fontSize: 12.5)),
                    ),
                    SizedBox(
                      width: 125,
                      child: DateField(
                        controller: _to,
                        onChanged: (_) {
                          _page = 1;
                          _load();
                        },
                      ),
                    ),
                  ],
                ),
                SizedBox(
                  width: 135,
                  child: DropdownButtonFormField<String?>(
                    initialValue: _status,
                    isExpanded: true,
                    isDense: true,
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: const [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Semua', style: TextStyle(fontSize: 12.5)),
                      ),
                      DropdownMenuItem<String?>(
                        value: 'posted',
                        child: Text('Posted', style: TextStyle(fontSize: 12.5)),
                      ),
                      DropdownMenuItem<String?>(
                        value: 'cancelled',
                        child: Text(
                          'Dibatalkan',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      setState(() => _status = v);
                      _page = 1;
                      _load();
                    },
                  ),
                ),
                if (canAll)
                  FilterChip(
                    label: const Text(
                      'Transaksi saya',
                      style: TextStyle(fontSize: 12),
                    ),
                    selected: _mineOnly,
                    onSelected: (v) {
                      setState(() {
                        _mineOnly = v;
                        _page = 1;
                      });
                      _load();
                    },
                  ),
                for (final e in const [
                  ('today', 'Hari Ini'),
                  ('week', 'Minggu Ini'),
                  ('month', 'Bulan Ini'),
                ])
                  ActionChip(
                    label: Text(e.$2, style: const TextStyle(fontSize: 11.5)),
                    onPressed: () => _setRange(e.$1),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // ------------------------------------------------ TABEL PENJUALAN
          Expanded(
            child: AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  Expanded(
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : SingleChildScrollView(
                            child: AppTable(
                              minWidth: 1080,
                              emptyText: 'Belum ada transaksi penjualan pada periode ini.',
                              columns: const [
                                DataColumn(label: Text('No Transaksi')),
                                DataColumn(label: Text('Tanggal')),
                                DataColumn(label: Text('Pelanggan')),
                                DataColumn(label: Text('Kasir')),
                                DataColumn(label: Text('Tipe Bayar')),
                                DataColumn(
                                  label: Text('Total Akhir'),
                                  numeric: true,
                                ),
                                DataColumn(label: Text('Status')),
                                DataColumn(label: Text('Aksi')),
                              ],
                              rows: paged.map((x) {
                                final id = x['id'] as int;
                                final cancelled = x['status'] != 'posted';
                                final isSel = id == _selectedId;
                                final payLabel = (x['due'] as int) > 0
                                    ? 'Kredit / Piutang'
                                    : ((x['payment_summary'] ?? '')
                                              .toString()
                                              .isNotEmpty
                                          ? x['payment_summary'].toString()
                                          : 'Tunai');
                                return DataRow(
                                  selected: isSel,
                                  onSelectChanged: (_) =>
                                      setState(() => _selectedId = id),
                                  cells: [
                                    DataCell(
                                      Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            x['number'].toString(),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12.5,
                                            ),
                                          ),
                                          if ((x['returned_total'] as int) > 0)
                                            Text(
                                              'Retur ${Money.format(x['returned_total'] as int)}',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: AppColors.warning,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    DataCell(
                                      Text(
                                        Dates.displayTimeStr(
                                          x['date']?.toString(),
                                        ),
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                    DataCell(
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 185,
                                        ),
                                        child: Text(
                                          x['customer_name'].toString(),
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                    DataCell(
                                      Text(
                                        (x['cashier_name'] ?? '-').toString(),
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                    DataCell(
                                      Text(
                                        payLabel,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                    DataCell(
                                      MoneyText(x['total'] as int, bold: true),
                                    ),
                                    DataCell(
                                      StatusChip(
                                        status: cancelled
                                            ? 'cancelled'
                                            : 'completed',
                                        label: cancelled
                                            ? 'Dibatalkan'
                                            : 'Posted',
                                      ),
                                    ),
                                    DataCell(
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            tooltip: 'Detail',
                                            onPressed: () => _detail(id),
                                            icon: const Icon(
                                              Icons.visibility_outlined,
                                              size: 17,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Cetak ulang struk',
                                            onPressed: s.can('sales.reprint')
                                                ? () => showReceiptDialog(
                                                    context,
                                                    ref,
                                                    id,
                                                  )
                                                : null,
                                            icon: const Icon(
                                              Icons.print_outlined,
                                              size: 17,
                                            ),
                                          ),
                                          if (s.can('sales.return'))
                                            IconButton(
                                              tooltip: 'Retur penjualan',
                                              onPressed: cancelled
                                                  ? null
                                                  : () => _return(x),
                                              icon: const Icon(
                                                Icons
                                                    .assignment_return_outlined,
                                                size: 17,
                                                color: AppColors.warning,
                                              ),
                                            ),
                                          if (s.can('sales.cancel'))
                                            IconButton(
                                              tooltip: 'Batalkan transaksi',
                                              onPressed: cancelled
                                                  ? null
                                                  : () => _cancel(x),
                                              icon: const Icon(
                                                Icons.cancel_outlined,
                                                size: 17,
                                                color: AppColors.danger,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                );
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
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),

          // ------------------------------------------------ BOTTOM ACTION BAR (Gaya Ketoko)
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                if (s.can('pos.use'))
                  FilledButton.icon(
                    onPressed: () => context.go('/app/pos'),
                    icon: const Icon(Icons.add, size: 17),
                    label: const Text('Tambah'),
                  ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: selectedRow == null
                      ? null
                      : () => _detail(selectedRow['id'] as int),
                  icon: const Icon(Icons.visibility_outlined, size: 17),
                  label: const Text('Detail'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: selectedRow == null || !s.can('sales.reprint')
                      ? null
                      : () => showReceiptDialog(
                          context,
                          ref,
                          selectedRow['id'] as int,
                        ),
                  icon: const Icon(Icons.print_outlined, size: 17),
                  label: const Text('Cetak Struk'),
                ),
                if (s.can('sales.return')) ...[
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: selectedCancelled
                        ? null
                        : () => _return(selectedRow),
                    icon: const Icon(
                      Icons.assignment_return_outlined,
                      size: 17,
                      color: AppColors.warning,
                    ),
                    label: const Text('Retur'),
                  ),
                ],
                if (s.can('sales.cancel')) ...[
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: selectedCancelled
                        ? null
                        : () => _cancel(selectedRow),
                    icon: const Icon(
                      Icons.delete_outline,
                      size: 17,
                      color: AppColors.danger,
                    ),
                    label: const Text('Batalkan'),
                  ),
                ],
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    '${_rows.length} transaksi · Total posted ${Money.format(totalRows)}',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: context.mutedColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => context.go('/app/dashboard'),
                  icon: const Icon(Icons.undo_rounded, size: 17),
                  label: const Text('Tutup'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SaleDetailView extends StatelessWidget {
  const _SaleDetailView({required this.detail});
  final Map<String, dynamic> detail;

  @override
  Widget build(BuildContext context) {
    final sale = detail['sale'] as Map;
    final details = (detail['details'] as List)
        .cast<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final payments = (detail['payments'] as List)
        .cast<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final returns = (detail['returns'] as List)
        .cast<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    Widget kv(String k, String v) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              k,
              style: const TextStyle(fontSize: 12, color: AppColors.slate),
            ),
          ),
          Expanded(
            child: Text(
              v,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  kv('Nomor', sale['number'].toString()),
                  kv('Tanggal', Dates.displayTimeStr(sale['date']?.toString())),
                  kv('Kasir', (sale['cashier_name'] ?? '-').toString()),
                  kv('Pelanggan', sale['customer_name'].toString()),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  kv(
                    'Pembayaran',
                    (sale['due'] as int) > 0
                        ? 'Kredit (Sisa ${Money.format(sale['due'] as int)})'
                        : ((sale['payment_summary'] ?? '').toString().isNotEmpty
                              ? sale['payment_summary'].toString()
                              : 'Lunas'),
                  ),
                  kv(
                    'Status',
                    sale['status'] == 'posted' ? 'Posted' : 'Dibatalkan',
                  ),
                  kv(
                    'Catatan',
                    (sale['notes'] ?? '').toString().isEmpty
                        ? '-'
                        : sale['notes'].toString(),
                  ),
                  if ((sale['cancel_reason'] ?? '').toString().isNotEmpty)
                    kv('Alasan batal', sale['cancel_reason'].toString()),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        AppTable(
          minWidth: 700,
          columns: const [
            DataColumn(label: Text('Item')),
            DataColumn(label: Text('Qty'), numeric: true),
            DataColumn(label: Text('Harga'), numeric: true),
            DataColumn(label: Text('Diskon'), numeric: true),
            DataColumn(label: Text('Total'), numeric: true),
            DataColumn(label: Text('Retur'), numeric: true),
          ],
          rows: details
              .map(
                (d) => DataRow(
                  cells: [
                    DataCell(
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            d['item_name'].toString(),
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5,
                            ),
                          ),
                          Text(
                            d['item_code'].toString(),
                            style: TextStyle(
                              fontSize: 11,
                              color: context.mutedColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    DataCell(Text('${d['qty']} ${d['unit_name']}')),
                    DataCell(MoneyText(d['price'] as int)),
                    DataCell(MoneyText(d['discount'] as int)),
                    DataCell(MoneyText(d['total'] as int, bold: true)),
                    DataCell(Text('${d['returned_qty']}')),
                  ],
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Pembayaran',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  if (payments.isEmpty)
                    Text(
                      '-',
                      style: TextStyle(fontSize: 12, color: context.mutedColor),
                    )
                  else
                    for (final p in payments)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${PaymentMethods.label(p['method'].toString())}${(p['reference'] ?? '').toString().isNotEmpty ? ' · ${p['reference']}' : ''}',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                            MoneyText(
                              p['amount'] as int,
                              size: 12.5,
                              bold: true,
                            ),
                          ],
                        ),
                      ),
                  if (returns.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'Retur Penjualan',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    for (final r in returns)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${r['number']} · ${Dates.displayTimeStr(r['date']?.toString())}',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                            MoneyText(
                              r['total'] as int,
                              size: 12.5,
                              bold: true,
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 24),
            SizedBox(
              width: 280,
              child: Column(
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Subtotal',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                      MoneyText(sale['subtotal'] as int, size: 12.5),
                    ],
                  ),
                  Row(
                    children: [
                      const Expanded(
                        child: Text('Diskon', style: TextStyle(fontSize: 12.5)),
                      ),
                      MoneyText(-(sale['discount'] as int), size: 12.5),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Pajak (${((sale['tax_rate'] as int) / 100).toStringAsFixed(2)}%)',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                      MoneyText(sale['tax'] as int, size: 12.5),
                    ],
                  ),
                  if ((sale['extra_fee'] as int) > 0)
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Biaya tambahan',
                            style: TextStyle(fontSize: 12.5),
                          ),
                        ),
                        MoneyText(sale['extra_fee'] as int, size: 12.5),
                      ],
                    ),
                  Divider(color: context.cardBorder),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Grand Total',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      MoneyText(sale['total'] as int, size: 14.5, bold: true),
                    ],
                  ),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Dibayar',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                      MoneyText(sale['paid'] as int, size: 12.5),
                    ],
                  ),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Kembalian',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                      MoneyText(sale['change'] as int, size: 12.5),
                    ],
                  ),
                  if ((sale['due'] as int) > 0)
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Sisa Piutang',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppColors.danger,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        MoneyText(sale['due'] as int, size: 12.5, bold: true),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
