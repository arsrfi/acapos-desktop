import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/export_service.dart';
import '../../core/formatters.dart';
import '../../data/master_repository.dart';
import '../../domain/models.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

// ====================================================================== SHARED HELPERS
Widget _kv(String label, String value) => Padding(
  padding: const EdgeInsets.only(bottom: 6),
  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
    SizedBox(width: 130, child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.slate))),
    Expanded(child: Text(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
  ]),
);

String _acctLabel(String code) => code == AccountCodes.cash ? 'Kas (1001)' : 'Bank (1002)';

Future<void> _showImportSummary(BuildContext context, String title, int okCount, List<String> errors, String hint) async {
  if (!context.mounted) return;
  await showAppDialog<void>(context: context, title: title, width: 600,
    actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [const Icon(Icons.check_circle_outline, color: AppColors.success, size: 22), const SizedBox(width: 8), Text('$okCount data berhasil diimpor.', style: const TextStyle(fontWeight: FontWeight.w700))]),
      const SizedBox(height: 8), Text(hint, style: TextStyle(fontSize: 12, color: context.mutedColor)),
      if (errors.isNotEmpty) ...[
        const SizedBox(height: 12), const Text('Baris yang dilewati:', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)), const SizedBox(height: 4),
        Container(width: double.infinity, padding: const EdgeInsets.all(9), decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(8)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: errors.take(15).map((e) => Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(e, style: const TextStyle(fontSize: 12, color: AppColors.danger)))).toList())),
        if (errors.length > 15) Text('... dan ${errors.length - 15} baris lain.', style: const TextStyle(fontSize: 11.5)),
      ],
    ]),
  );
}

class _PaymentRow extends StatelessWidget {
  const _PaymentRow({required this.number, required this.date, required this.amount, required this.method, this.note = ''});
  final String number, date, method, note;
  final int amount;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(number, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
        Text('${Dates.displayTimeStr(date)} · $method${note.isNotEmpty ? ' · $note' : ''}', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
      ])),
      MoneyText(amount, bold: true, size: 12.5),
    ]),
  );
}

// ====================================================================== CUSTOMERS PAGE
class CustomersPage extends ConsumerStatefulWidget {
  const CustomersPage({super.key});
  @override
  ConsumerState<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends ConsumerState<CustomersPage> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true, _busy = false, _includeInactive = true;
  int _page = 1;
  final int _pageSize = 20;

  @override
  void initState() { super.initState(); WidgetsBinding.instance.addPostFrameCallback((_) => _load()); }
  @override
  void dispose() { _debounce?.cancel(); _search.dispose(); super.dispose(); }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final all = await ref.read(masterRepoProvider).listCustomers(search: _search.text);
      if (!mounted) return;
      setState(() { _rows = _includeInactive ? all : all.where((e) => (e['is_active'] as int) == 1).toList(); _loading = false; });
    } catch (e) {
      if (mounted) { setState(() => _loading = false); showAppSnack(context, errorText(e), error: true); }
    }
  }

  Future<void> _openForm([Map<String, dynamic>? r]) async {
    final master = ref.read(masterRepoProvider);
    final code = TextEditingController(text: r?['code']?.toString() ?? (await master.nextCustomerCode()));
    final name = TextEditingController(text: r?['name']?.toString() ?? '');
    final phone = TextEditingController(text: r?['phone']?.toString() ?? '');
    final wa = TextEditingController(text: r?['whatsapp']?.toString() ?? '');
    final email = TextEditingController(text: r?['email']?.toString() ?? '');
    final address = TextEditingController(text: r?['address']?.toString() ?? '');
    final city = TextEditingController(text: r?['city']?.toString() ?? '');
    final province = TextEditingController(text: r?['province']?.toString() ?? '');
    final postal = TextEditingController(text: r?['postal_code']?.toString() ?? '');
    final npwp = TextEditingController(text: r?['npwp']?.toString() ?? '');
    final credit = TextEditingController(text: r == null ? '' : Money.plain(r['credit_limit'] as int));
    final notes = TextEditingController(text: r?['notes']?.toString() ?? '');
    var active = r == null ? true : (r['is_active'] as int) == 1;
    if (!mounted) return;
    final saved = await showDialog<bool>(context: context, barrierDismissible: false, builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) => Dialog(
      insetPadding: const EdgeInsets.all(20), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(constraints: BoxConstraints(maxWidth: 720, maxHeight: MediaQuery.of(ctx).size.height * 0.9), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 15, 12, 12), child: Row(children: [const Icon(Icons.people_outline, size: 21, color: AppColors.primary), const SizedBox(width: 8), Expanded(child: Text(r == null ? 'Tambah Pelanggan' : 'Edit Pelanggan', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800))), IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close, size: 20))])),
        Divider(height: 1, color: ctx.cardBorder),
        Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 12), child: Column(children: [
          TwoCol(children: [
            LabeledField(label: 'Kode pelanggan', required: true, child: TextField(controller: code)),
            LabeledField(label: 'Nama pelanggan', required: true, child: TextField(controller: name)),
            LabeledField(label: 'Telepon', child: TextField(controller: phone)),
            LabeledField(label: 'WhatsApp', child: TextField(controller: wa)),
            LabeledField(label: 'Email', child: TextField(controller: email)),
            LabeledField(label: 'NPWP (opsional)', child: TextField(controller: npwp)),
            LabeledField(label: 'Alamat', child: TextField(controller: address, maxLines: 2)),
            LabeledField(label: 'Kota', child: TextField(controller: city)),
            LabeledField(label: 'Provinsi', child: TextField(controller: province)),
            LabeledField(label: 'Kode pos', child: TextField(controller: postal)),
            LabeledField(label: 'Batas kredit', child: MoneyField(controller: credit)),
            LabeledField(label: 'Status', child: Row(children: [Switch(value: active, onChanged: (v) => setSt(() => active = v)), const SizedBox(width: 6), Text(active ? 'Aktif' : 'Nonaktif', style: const TextStyle(fontSize: 13))])),
            LabeledField(label: 'Catatan', child: TextField(controller: notes, maxLines: 2)),
          ]),
        ]))),
        Divider(height: 1, color: ctx.cardBorder),
        Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 14), child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')), const SizedBox(width: 8),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan Pelanggan')),
        ])),
      ])),
    )));
    if (saved == true && mounted) {
      final done = await runGuarded(context, () async => ref.read(masterRepoProvider).saveCustomer(CustomerInput(
        id: r?['id'] as int?, code: code.text, name: name.text, phone: phone.text, whatsapp: wa.text, email: email.text,
        address: address.text, city: city.text, province: province.text, postalCode: postal.text, npwp: npwp.text,
        creditLimit: Money.parseOrZero(credit.text), notes: notes.text, isActive: active,
      ), ref.read(sessionProvider).session!), success: r == null ? 'Pelanggan ditambahkan.' : 'Pelanggan diperbarui.');
      if (done) await _load();
    }
    for (final c in [code, name, phone, wa, email, address, city, province, postal, npwp, credit, notes]) { c.dispose(); }
  }

  Future<void> _receive(Map<String, dynamic> r) async {
    final balance = r['receivable_balance'] as int;
    final amount = TextEditingController(text: Money.plain(balance));
    final note = TextEditingController();
    var account = AccountCodes.cash;
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), title: Text('Terima Pembayaran Piutang', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${r['name']} · Sisa piutang ${Money.format(balance)}', style: TextStyle(fontSize: 12.5, color: ctx.mutedColor)), const SizedBox(height: 12),
        LabeledField(label: 'Jumlah diterima', required: true, child: MoneyField(controller: amount)), const SizedBox(height: 12),
        LabeledField(label: 'Masuk ke akun', child: DropdownButtonFormField<String>(initialValue: account, isExpanded: true, isDense: true, items: const [DropdownMenuItem(value: AccountCodes.cash, child: Text('Kas (1001)', style: TextStyle(fontSize: 13))), DropdownMenuItem(value: AccountCodes.bank, child: Text('Bank (1002)', style: TextStyle(fontSize: 13)))], onChanged: (v) => setSt(() => account = v ?? account))),
        const SizedBox(height: 12), LabeledField(label: 'Catatan', child: TextField(controller: note)),
      ])),
      actions: [OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Terima Pembayaran'))],
    )));
    if (ok == true && mounted) {
      final done = await runGuarded(context, () async {
        await ref.read(masterRepoProvider).receiveCustomerPayment(customerId: r['id'] as int, amount: Money.parseOrZero(amount.text), accountCode: account, note: note.text, actor: ref.read(sessionProvider).session!);
      }, success: 'Pembayaran piutang diterima dan dijurnal.');
      if (done) await _load();
    }
    amount.dispose(); note.dispose();
  }

  Future<void> _detail(Map<String, dynamic> r) async {
    final data = await ref.read(masterRepoProvider).customerHistory(r['id'] as int);
    if (!mounted) return;
    await showAppDialog<void>(context: context, title: 'Detail Pelanggan', subtitle: r['name'].toString(), width: 820,
      actions: [OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
      child: _CustomerHistoryView(name: r['name'].toString(), data: data),
    );
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    final ok = await showConfirmDialog(context, title: 'Hapus Pelanggan "${r['name']}"?', message: 'Pelanggan yang memiliki piutang, transaksi, pesanan, atau akun pengguna tidak dapat dihapus. Nonaktifkan saja.', confirmText: 'Hapus', danger: true);
    if (ok == true && mounted) { final done = await runGuarded(context, () async => ref.read(masterRepoProvider).deleteCustomer(r['id'] as int, ref.read(sessionProvider).session!), success: 'Pelanggan dihapus.'); if (done) await _load(); }
  }

  Future<void> _export() async {
    if (_rows.isEmpty) { showAppSnack(context, 'Tidak ada data untuk diekspor.', warning: true); return; }
    await runGuarded(context, () async {
      final table = ReportTable(title: 'Daftar Pelanggan', columns: const ['Kode', 'Nama', 'Telepon', 'WhatsApp', 'Email', 'Alamat', 'Kota', 'Provinsi', 'Kode Pos', 'NPWP', 'Batas Kredit', 'Piutang', 'Total Transaksi', 'Status'],
        rows: _rows.map((c) => [c['code'].toString(), c['name'].toString(), c['phone'].toString(), c['whatsapp'].toString(), c['email'].toString(), c['address'].toString(), c['city'].toString(), c['province'].toString(), c['postal_code'].toString(), c['npwp'].toString(), Money.plain(c['credit_limit'] as int), Money.plain(c['receivable_balance'] as int), Money.plain(c['total_sales'] as int), (c['is_active'] as int) == 1 ? 'Aktif' : 'Nonaktif']).toList(),
        numericColumns: const {10, 11, 12});
      final path = await ExportService.saveReportExcel(table);
      if (path != null && mounted) showAppSnack(context, 'Excel disimpan: $path');
    });
  }

  Future<void> _import() async {
    final master = ref.read(masterRepoProvider);
    final actor = ref.read(sessionProvider).session!;
    final picked = await ExportService.pickFile(extensions: ['xlsx']);
    if (picked == null || picked.bytes == null || !mounted) return;
    setState(() => _busy = true);
    var okCount = 0; final errors = <String>[];
    try {
      final rows = ExportService.parseExcelRows(picked.bytes!);
      if (rows.length < 2) throw Exception('File Excel kosong atau hanya berisi header.');
      for (var i = 1; i < rows.length; i++) {
        final row = rows[i];
        String cell(int idx) => idx < row.length ? row[idx].trim() : '';
        if (cell(0).isEmpty && cell(1).isEmpty) continue;
        try {
          final code = cell(0).isEmpty ? await master.nextCustomerCode() : cell(0);
          await master.saveCustomer(CustomerInput(code: code, name: cell(1), phone: cell(2), whatsapp: cell(3), email: cell(4), address: cell(5), city: cell(6), province: cell(7), postalCode: cell(8), npwp: cell(9), creditLimit: Money.parseOrZero(cell(10)), notes: cell(11), isActive: true), actor);
          okCount++;
        } catch (e) { errors.add('Baris ${i + 1}: ${errorText(e)}'); }
      }
    } catch (e) { errors.add(errorText(e)); }
    if (mounted) setState(() => _busy = false);
    await _load();
    if (mounted) await _showImportSummary(context, 'Hasil Import Pelanggan', okCount, errors, 'Kolom: Kode | Nama | Telepon | WhatsApp | Email | Alamat | Kota | Provinsi | Kode Pos | NPWP | Batas Kredit | Catatan. Kosongkan kode untuk generate otomatis.');
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    if (!s.can('customer.view') && !s.can('customer.manage')) return const AccessDenied();
    final paged = pageSlice(_rows, _page, _pageSize);
    return Padding(padding: const EdgeInsets.fromLTRB(24, 20, 24, 20), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: 'Pelanggan', subtitle: 'Master pelanggan, batas kredit, saldo piutang, riwayat pembelian, pesanan, dan pembayaran.', actions: [
        OutlinedButton.icon(onPressed: _busy ? null : _import, icon: const Icon(Icons.upload_file_outlined, size: 17), label: const Text('Import Excel')),
        OutlinedButton.icon(onPressed: _busy ? null : _export, icon: const Icon(Icons.table_view_outlined, size: 17), label: const Text('Export Excel')),
        if (s.can('customer.manage')) FilledButton.icon(onPressed: _busy ? null : () => _openForm(), icon: const Icon(Icons.person_add_alt_1_outlined, size: 18), label: const Text('Tambah Pelanggan')),
      ]),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SearchField(controller: _search, hint: 'Cari nama, kode, telepon, email...', width: 300, onChanged: (_) { _debounce?.cancel(); _debounce = Timer(const Duration(milliseconds: 250), () { _page = 1; _load(); }); }),
        FilterChip(label: const Text('Tampilkan nonaktif'), selected: _includeInactive, onSelected: (v) { setState(() => _includeInactive = v); _load(); }),
        IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh, size: 19)),
      ]),
      const SizedBox(height: 10),
      Expanded(child: AppCard(padding: EdgeInsets.zero, child: Column(children: [
        Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : SingleChildScrollView(child: AppTable(
          minWidth: 1120, emptyText: 'Belum ada pelanggan.',
          columns: const [DataColumn(label: Text('Pelanggan')), DataColumn(label: Text('Kontak')), DataColumn(label: Text('Kota')), DataColumn(label: Text('Batas Kredit'), numeric: true), DataColumn(label: Text('Piutang'), numeric: true), DataColumn(label: Text('Total Transaksi'), numeric: true), DataColumn(label: Text('Status')), DataColumn(label: Text('Aksi'))],
          rows: paged.map((c) {
            final recv = c['receivable_balance'] as int; final active = (c['is_active'] as int) == 1;
            return DataRow(cells: [
              DataCell(Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220), child: Text(c['name'].toString(), overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5))),
                Text(c['code'].toString(), style: TextStyle(fontSize: 11, color: context.mutedColor)),
              ])),
              DataCell(Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text((c['phone'] ?? '').toString().isEmpty ? '-' : c['phone'].toString(), style: const TextStyle(fontSize: 12)),
                Text((c['email'] ?? '').toString(), style: TextStyle(fontSize: 11, color: context.mutedColor)),
              ])),
              DataCell(Text((c['city'] ?? '').toString().isEmpty ? '-' : c['city'].toString())),
              DataCell(MoneyText(c['credit_limit'] as int)),
              DataCell(MoneyText(recv, bold: recv > 0, color: recv > 0 ? AppColors.danger : null)),
              DataCell(MoneyText(c['total_sales'] as int, bold: true)),
              DataCell(StatusChip(status: active ? 'ok' : 'draft', label: active ? 'Aktif' : 'Nonaktif')),
              DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'Detail', onPressed: () => _detail(c), icon: const Icon(Icons.visibility_outlined, size: 17)),
                if (s.can('customer.payment')) IconButton(tooltip: 'Terima pembayaran piutang', onPressed: recv > 0 ? () => _receive(c) : null, icon: const Icon(Icons.payments_outlined, size: 17, color: AppColors.success)),
                IconButton(tooltip: 'Edit', onPressed: s.can('customer.manage') ? () => _openForm(c) : null, icon: const Icon(Icons.edit_outlined, size: 17)),
                IconButton(tooltip: 'Hapus', onPressed: s.can('customer.manage') ? () => _delete(c) : null, icon: const Icon(Icons.delete_outline, size: 17, color: AppColors.danger)),
              ])),
            ]);
          }).toList(),
        ))),
        Divider(height: 1, color: context.cardBorder),
        PaginationBar(total: _rows.length, page: _page, pageSize: _pageSize, onPage: (p) => setState(() => _page = p)),
      ]))),
    ]));
  }
}

class _CustomerHistoryView extends StatefulWidget {
  const _CustomerHistoryView({required this.name, required this.data});
  final String name;
  final Map<String, dynamic> data;
  @override
  State<_CustomerHistoryView> createState() => _CustomerHistoryViewState();
}

class _CustomerHistoryViewState extends State<_CustomerHistoryView> {
  late final Map<String, dynamic> profile = Map<String, dynamic>.from(widget.data['profile'] as Map? ?? {});
  late final List<Map<String, dynamic>> sales = (widget.data['sales'] as List? ?? []).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  late final List<Map<String, dynamic>> orders = (widget.data['orders'] as List? ?? []).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  late final List<Map<String, dynamic>> payments = (widget.data['payments'] as List? ?? []).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(length: 3, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(10)), child: Column(children: [
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _kv('Kode', profile['code']?.toString() ?? '-'), _kv('Telepon', (profile['phone'] ?? '').toString().isEmpty ? '-' : '${profile['phone']}${(profile['whatsapp'] ?? '').toString().isNotEmpty ? ' / WA ${profile['whatsapp']}' : ''}'),
            _kv('Email', (profile['email'] ?? '').toString().isEmpty ? '-' : profile['email'].toString()),
            _kv('NPWP', (profile['npwp'] ?? '').toString().isEmpty ? '-' : profile['npwp'].toString()),
          ])),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _kv('Alamat', [profile['address'], profile['city'], profile['province'], profile['postal_code']].where((e) => (e ?? '').toString().trim().isNotEmpty).join(', ').ifEmpty('-')),
            _kv('Batas Kredit', Money.format(profile['credit_limit'] as int? ?? 0)),
            _kv('Saldo Piutang', Money.format(profile['receivable_balance'] as int? ?? 0)),
            _kv('Catatan', (profile['notes'] ?? '').toString().isEmpty ? '-' : profile['notes'].toString()),
          ])),
        ]),
      ])),
      const SizedBox(height: 8),
      const TabBar(tabs: [Tab(text: 'Riwayat Pembelian'), Tab(text: 'Pembayaran'), Tab(text: 'Pesanan')]),
      SizedBox(height: 340, child: TabBarView(children: [
        sales.isEmpty ? const EmptyState(icon: Icons.receipt_long_outlined, title: 'Belum ada pembelian') : ListView.separated(padding: const EdgeInsets.only(top: 8), itemCount: sales.length, separatorBuilder: (_, _) => Divider(height: 8, color: context.cardBorder), itemBuilder: (_, i) {
          final x = sales[i];
          return Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(x['number'].toString(), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              Text('${Dates.displayTimeStr(x['date']?.toString())} · ${(x['due'] as int? ?? 0) > 0 ? 'Kredit' : 'Lunas'}', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
            ])),
            StatusChip(status: x['status'] == 'posted' ? 'completed' : 'cancelled', label: x['status'] == 'posted' ? 'Posted' : 'Dibatalkan'), const SizedBox(width: 10),
            MoneyText(x['total'] as int, bold: true, size: 12.5),
          ]);
        }),
        payments.isEmpty ? const EmptyState(icon: Icons.payments_outlined, title: 'Belum ada pembayaran') : ListView(padding: const EdgeInsets.only(top: 8), children: payments.map((p) => _PaymentRow(number: p['number'].toString(), date: p['date'].toString(), amount: p['amount'] as int, method: _acctLabel(p['account_code'].toString()), note: (p['note'] ?? '').toString())).toList()),
        orders.isEmpty ? const EmptyState(icon: Icons.assignment_outlined, title: 'Belum ada pesanan') : ListView.separated(padding: const EdgeInsets.only(top: 8), itemCount: orders.length, separatorBuilder: (_, _) => Divider(height: 8, color: context.cardBorder), itemBuilder: (_, i) {
          final x = orders[i];
          return Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(x['number'].toString(), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              Text('${Dates.displayTimeStr(x['date']?.toString())} · ${SalesOrderStatus.labels[x['status']] ?? x['status']}', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
            ])),
            MoneyText(x['total'] as int, bold: true, size: 12.5),
          ]);
        }),
      ])),
    ]));
  }
}

extension on String {
  String ifEmpty(String fallback) => trim().isEmpty ? fallback : this;
}

// ====================================================================== SUPPLIERS PAGE
class SuppliersPage extends ConsumerStatefulWidget {
  const SuppliersPage({super.key});
  @override
  ConsumerState<SuppliersPage> createState() => _SuppliersPageState();
}

class _SuppliersPageState extends ConsumerState<SuppliersPage> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true, _busy = false, _includeInactive = true;
  int _page = 1;
  final int _pageSize = 20;

  @override
  void initState() { super.initState(); WidgetsBinding.instance.addPostFrameCallback((_) => _load()); }
  @override
  void dispose() { _debounce?.cancel(); _search.dispose(); super.dispose(); }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final all = await ref.read(masterRepoProvider).listSuppliers(search: _search.text);
      if (!mounted) return;
      setState(() { _rows = _includeInactive ? all : all.where((e) => (e['is_active'] as int) == 1).toList(); _loading = false; });
    } catch (e) {
      if (mounted) { setState(() => _loading = false); showAppSnack(context, errorText(e), error: true); }
    }
  }

  Future<void> _openForm([Map<String, dynamic>? r]) async {
    final master = ref.read(masterRepoProvider);
    final code = TextEditingController(text: r?['code']?.toString() ?? (await master.nextSupplierCode()));
    final name = TextEditingController(text: r?['name']?.toString() ?? '');
    final contact = TextEditingController(text: r?['contact_person']?.toString() ?? '');
    final phone = TextEditingController(text: r?['phone']?.toString() ?? '');
    final wa = TextEditingController(text: r?['whatsapp']?.toString() ?? '');
    final email = TextEditingController(text: r?['email']?.toString() ?? '');
    final address = TextEditingController(text: r?['address']?.toString() ?? '');
    final city = TextEditingController(text: r?['city']?.toString() ?? '');
    final province = TextEditingController(text: r?['province']?.toString() ?? '');
    final npwp = TextEditingController(text: r?['npwp']?.toString() ?? '');
    final notes = TextEditingController(text: r?['notes']?.toString() ?? '');
    var active = r == null ? true : (r['is_active'] as int) == 1;
    if (!mounted) return;
    final saved = await showDialog<bool>(context: context, barrierDismissible: false, builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) => Dialog(
      insetPadding: const EdgeInsets.all(20), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(constraints: BoxConstraints(maxWidth: 720, maxHeight: MediaQuery.of(ctx).size.height * 0.9), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 15, 12, 12), child: Row(children: [const Icon(Icons.local_shipping_outlined, size: 21, color: AppColors.primary), const SizedBox(width: 8), Expanded(child: Text(r == null ? 'Tambah Supplier' : 'Edit Supplier', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800))), IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close, size: 20))])),
        Divider(height: 1, color: ctx.cardBorder),
        Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 12), child: TwoCol(children: [
          LabeledField(label: 'Kode supplier', required: true, child: TextField(controller: code)),
          LabeledField(label: 'Nama supplier', required: true, child: TextField(controller: name)),
          LabeledField(label: 'Kontak (PIC)', child: TextField(controller: contact)),
          LabeledField(label: 'Telepon', child: TextField(controller: phone)),
          LabeledField(label: 'WhatsApp', child: TextField(controller: wa)),
          LabeledField(label: 'Email', child: TextField(controller: email)),
          LabeledField(label: 'Alamat', child: TextField(controller: address, maxLines: 2)),
          LabeledField(label: 'Kota', child: TextField(controller: city)),
          LabeledField(label: 'Provinsi', child: TextField(controller: province)),
          LabeledField(label: 'NPWP (opsional)', child: TextField(controller: npwp)),
          LabeledField(label: 'Status', child: Row(children: [Switch(value: active, onChanged: (v) => setSt(() => active = v)), const SizedBox(width: 6), Text(active ? 'Aktif' : 'Nonaktif', style: const TextStyle(fontSize: 13))])),
          LabeledField(label: 'Catatan', child: TextField(controller: notes, maxLines: 2)),
        ]))),
        Divider(height: 1, color: ctx.cardBorder),
        Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 14), child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')), const SizedBox(width: 8),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan Supplier')),
        ])),
      ])),
    )));
    if (saved == true && mounted) {
      final done = await runGuarded(context, () async => ref.read(masterRepoProvider).saveSupplier(SupplierInput(
        id: r?['id'] as int?, code: code.text, name: name.text, contactPerson: contact.text, phone: phone.text, whatsapp: wa.text,
        email: email.text, address: address.text, city: city.text, province: province.text, npwp: npwp.text, notes: notes.text, isActive: active,
      ), ref.read(sessionProvider).session!), success: r == null ? 'Supplier ditambahkan.' : 'Supplier diperbarui.');
      if (done) await _load();
    }
    for (final c in [code, name, contact, phone, wa, email, address, city, province, npwp, notes]) { c.dispose(); }
  }

  Future<void> _detail(Map<String, dynamic> r) async {
    final data = await ref.read(masterRepoProvider).supplierHistory(r['id'] as int);
    if (!mounted) return;
    await showAppDialog<void>(context: context, title: 'Detail Supplier', subtitle: r['name'].toString(), width: 820,
      actions: [OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
      child: _SupplierHistoryView(data: data),
    );
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    final ok = await showConfirmDialog(context, title: 'Hapus Supplier "${r['name']}"?', message: 'Supplier yang memiliki hutang, transaksi, atau pesanan tidak dapat dihapus. Nonaktifkan saja.', confirmText: 'Hapus', danger: true);
    if (ok == true && mounted) { final done = await runGuarded(context, () async => ref.read(masterRepoProvider).deleteSupplier(r['id'] as int, ref.read(sessionProvider).session!), success: 'Supplier dihapus.'); if (done) await _load(); }
  }

  Future<void> _export() async {
    if (_rows.isEmpty) { showAppSnack(context, 'Tidak ada data untuk diekspor.', warning: true); return; }
    await runGuarded(context, () async {
      final table = ReportTable(title: 'Daftar Supplier', columns: const ['Kode', 'Nama', 'Kontak', 'Telepon', 'WhatsApp', 'Email', 'Alamat', 'Kota', 'Provinsi', 'NPWP', 'Hutang', 'Total Pembelian', 'Status'],
        rows: _rows.map((c) => [c['code'].toString(), c['name'].toString(), c['contact_person'].toString(), c['phone'].toString(), c['whatsapp'].toString(), c['email'].toString(), c['address'].toString(), c['city'].toString(), c['province'].toString(), c['npwp'].toString(), Money.plain(c['payable_balance'] as int), Money.plain(c['total_purchases'] as int), (c['is_active'] as int) == 1 ? 'Aktif' : 'Nonaktif']).toList(),
        numericColumns: const {10, 11});
      final path = await ExportService.saveReportExcel(table);
      if (path != null && mounted) showAppSnack(context, 'Excel disimpan: $path');
    });
  }

  Future<void> _import() async {
    final master = ref.read(masterRepoProvider);
    final actor = ref.read(sessionProvider).session!;
    final picked = await ExportService.pickFile(extensions: ['xlsx']);
    if (picked == null || picked.bytes == null || !mounted) return;
    setState(() => _busy = true);
    var okCount = 0; final errors = <String>[];
    try {
      final rows = ExportService.parseExcelRows(picked.bytes!);
      if (rows.length < 2) throw Exception('File Excel kosong atau hanya berisi header.');
      for (var i = 1; i < rows.length; i++) {
        final row = rows[i];
        String cell(int idx) => idx < row.length ? row[idx].trim() : '';
        if (cell(0).isEmpty && cell(1).isEmpty) continue;
        try {
          final code = cell(0).isEmpty ? await master.nextSupplierCode() : cell(0);
          await master.saveSupplier(SupplierInput(code: code, name: cell(1), contactPerson: cell(2), phone: cell(3), whatsapp: cell(4), email: cell(5), address: cell(6), city: cell(7), province: cell(8), npwp: cell(9), notes: cell(10), isActive: true), actor);
          okCount++;
        } catch (e) { errors.add('Baris ${i + 1}: ${errorText(e)}'); }
      }
    } catch (e) { errors.add(errorText(e)); }
    if (mounted) setState(() => _busy = false);
    await _load();
    if (mounted) await _showImportSummary(context, 'Hasil Import Supplier', okCount, errors, 'Kolom: Kode | Nama | Kontak | Telepon | WhatsApp | Email | Alamat | Kota | Provinsi | NPWP | Catatan. Kosongkan kode untuk generate otomatis.');
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    if (!s.can('supplier.view') && !s.can('supplier.manage')) return const AccessDenied();
    final paged = pageSlice(_rows, _page, _pageSize);
    return Padding(padding: const EdgeInsets.fromLTRB(24, 20, 24, 20), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(title: 'Supplier', subtitle: 'Master supplier, saldo hutang, riwayat pembelian, pembayaran, retur, dan pesanan.', actions: [
        OutlinedButton.icon(onPressed: _busy ? null : _import, icon: const Icon(Icons.upload_file_outlined, size: 17), label: const Text('Import Excel')),
        OutlinedButton.icon(onPressed: _busy ? null : _export, icon: const Icon(Icons.table_view_outlined, size: 17), label: const Text('Export Excel')),
        if (s.can('supplier.manage')) FilledButton.icon(onPressed: _busy ? null : () => _openForm(), icon: const Icon(Icons.add_business_outlined, size: 18), label: const Text('Tambah Supplier')),
      ]),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SearchField(controller: _search, hint: 'Cari nama, kode, telepon, kontak...', width: 300, onChanged: (_) { _debounce?.cancel(); _debounce = Timer(const Duration(milliseconds: 250), () { _page = 1; _load(); }); }),
        FilterChip(label: const Text('Tampilkan nonaktif'), selected: _includeInactive, onSelected: (v) { setState(() => _includeInactive = v); _load(); }),
        IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh, size: 19)),
      ]),
      const SizedBox(height: 10),
      Expanded(child: AppCard(padding: EdgeInsets.zero, child: Column(children: [
        Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : SingleChildScrollView(child: AppTable(
          minWidth: 1080, emptyText: 'Belum ada supplier.',
          columns: const [DataColumn(label: Text('Supplier')), DataColumn(label: Text('Kontak')), DataColumn(label: Text('Kota')), DataColumn(label: Text('Hutang'), numeric: true), DataColumn(label: Text('Total Pembelian'), numeric: true), DataColumn(label: Text('Status')), DataColumn(label: Text('Aksi'))],
          rows: paged.map((c) {
            final payable = c['payable_balance'] as int; final active = (c['is_active'] as int) == 1;
            return DataRow(cells: [
              DataCell(Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 240), child: Text(c['name'].toString(), overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5))),
                Text(c['code'].toString(), style: TextStyle(fontSize: 11, color: context.mutedColor)),
              ])),
              DataCell(Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text((c['contact_person'] ?? '').toString().isEmpty ? '-' : c['contact_person'].toString(), style: const TextStyle(fontSize: 12)),
                Text([(c['phone'] ?? '').toString(), (c['email'] ?? '').toString()].where((e) => e.trim().isNotEmpty).join(' · '), style: TextStyle(fontSize: 11, color: context.mutedColor)),
              ])),
              DataCell(Text((c['city'] ?? '').toString().isEmpty ? '-' : c['city'].toString())),
              DataCell(MoneyText(payable, bold: payable > 0, color: payable > 0 ? AppColors.danger : null)),
              DataCell(MoneyText(c['total_purchases'] as int, bold: true)),
              DataCell(StatusChip(status: active ? 'ok' : 'draft', label: active ? 'Aktif' : 'Nonaktif')),
              DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'Detail', onPressed: () => _detail(c), icon: const Icon(Icons.visibility_outlined, size: 17)),
                IconButton(tooltip: 'Edit', onPressed: s.can('supplier.manage') ? () => _openForm(c) : null, icon: const Icon(Icons.edit_outlined, size: 17)),
                IconButton(tooltip: 'Hapus', onPressed: s.can('supplier.manage') ? () => _delete(c) : null, icon: const Icon(Icons.delete_outline, size: 17, color: AppColors.danger)),
              ])),
            ]);
          }).toList(),
        ))),
        Divider(height: 1, color: context.cardBorder),
        PaginationBar(total: _rows.length, page: _page, pageSize: _pageSize, onPage: (p) => setState(() => _page = p)),
      ]))),
    ]));
  }
}

class _SupplierHistoryView extends StatefulWidget {
  const _SupplierHistoryView({required this.data});
  final Map<String, dynamic> data;
  @override
  State<_SupplierHistoryView> createState() => _SupplierHistoryViewState();
}

class _SupplierHistoryViewState extends State<_SupplierHistoryView> {
  late final Map<String, dynamic> profile = Map<String, dynamic>.from(widget.data['profile'] as Map? ?? {});
  late final List<Map<String, dynamic>> purchases = (widget.data['purchases'] as List? ?? []).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  late final List<Map<String, dynamic>> payments = (widget.data['payments'] as List? ?? []).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  late final List<Map<String, dynamic>> orders = (widget.data['orders'] as List? ?? []).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  late final List<Map<String, dynamic>> returns = (widget.data['returns'] as List? ?? []).cast<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

  bool _expand = false;

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(10)), child: Column(children: [
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _kv('Kode', profile['code']?.toString() ?? '-'),
            _kv('Kontak', (profile['contact_person'] ?? '').toString().isEmpty ? '-' : profile['contact_person'].toString()),
            _kv('Telepon', (profile['phone'] ?? '').toString().isEmpty ? '-' : '${profile['phone']}${(profile['whatsapp'] ?? '').toString().isNotEmpty ? ' / WA ${profile['whatsapp']}' : ''}'),
            _kv('Email', (profile['email'] ?? '').toString().isEmpty ? '-' : profile['email'].toString()),
          ])),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _kv('Alamat', [profile['address'], profile['city'], profile['province']].where((e) => (e ?? '').toString().trim().isNotEmpty).join(', ').ifEmpty('-')),
            _kv('NPWP', (profile['npwp'] ?? '').toString().isEmpty ? '-' : profile['npwp'].toString()),
            _kv('Saldo Hutang', Money.format(profile['payable_balance'] as int? ?? 0)),
            _kv('Catatan', (profile['notes'] ?? '').toString().isEmpty ? '-' : profile['notes'].toString()),
          ])),
        ]),
      ])),
      const SizedBox(height: 6),
      Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => setState(() => _expand = !_expand), icon: Icon(_expand ? Icons.expand_less : Icons.expand_more, size: 17), label: Text(_expand ? 'Ringkas riwayat' : 'Tampilkan semua riwayat'))),
      if (_expand) ...[
        const Text('Riwayat Pembelian', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)), const SizedBox(height: 4),
        if (purchases.isEmpty) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('-', style: TextStyle(fontSize: 12)))
        else for (final x in purchases) Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(children: [Expanded(child: Text('${x['number']} · ${Dates.displayTimeStr(x['date']?.toString())}', style: const TextStyle(fontSize: 12))), StatusChip(status: x['status'] == 'posted' ? 'completed' : 'cancelled', label: x['status'] == 'posted' ? 'Posted' : 'Dibatalkan'), const SizedBox(width: 8), MoneyText(x['total'] as int, size: 12, bold: true)])),
        const SizedBox(height: 6), const Text('Riwayat Pembayaran', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)), const SizedBox(height: 4),
        if (payments.isEmpty) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('-', style: TextStyle(fontSize: 12)))
        else for (final p in payments) _PaymentRow(number: p['number']?.toString() ?? '-', date: p['paid_at']?.toString() ?? '', amount: p['amount'] as int, method: p['method'] == 'cash' ? 'Kas' : 'Bank', note: (p['reference'] ?? '').toString()),
        const SizedBox(height: 6), const Text('Pesanan Pembelian', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)), const SizedBox(height: 4),
        if (orders.isEmpty) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('-', style: TextStyle(fontSize: 12)))
        else for (final x in orders) Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(children: [Expanded(child: Text('${x['number']} · ${Dates.displayTimeStr(x['date']?.toString())} · ${PurchaseOrderStatus.labels[x['status']] ?? x['status']}', style: const TextStyle(fontSize: 12))), MoneyText(x['total'] as int, size: 12, bold: true)])),
        const SizedBox(height: 6), const Text('Retur Pembelian', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)), const SizedBox(height: 4),
        if (returns.isEmpty) const Text('-', style: TextStyle(fontSize: 12))
        else for (final x in returns) Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(children: [Expanded(child: Text('${x['number']} · ${Dates.displayTimeStr(x['date']?.toString())}', style: const TextStyle(fontSize: 12))), MoneyText(x['total'] as int, size: 12, bold: true)])),
      ],
    ]);
  }
}
