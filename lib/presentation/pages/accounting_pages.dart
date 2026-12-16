import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/export_service.dart';
import '../../core/formatters.dart';
import '../../core/services.dart';
import '../../data/accounting_repository.dart';
import '../../domain/models.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

const Map<String, String> _kAccountTypeLabels = {
  'asset': 'Aset',
  'liability': 'Kewajiban',
  'equity': 'Ekuitas',
  'revenue': 'Pendapatan',
  'expense': 'Beban',
};

const Map<String, String> _kJournalSourceLabels = {
  'manual': 'Jurnal Manual',
  'sale': 'Penjualan',
  'sale_return': 'Retur Penjualan',
  'purchase': 'Pembelian',
  'purchase_payment': 'Pembayaran Hutang',
  'purchase_return': 'Retur Pembelian',
  'customer_payment': 'Penerimaan Piutang',
  'stock_adjustment': 'Penyesuaian Stok',
  'stock_opname': 'Stok Opname',
  'reversal': 'Jurnal Pembalik',
};

String _formatReportCell(String val, bool isNumeric) {
  if (!isNumeric) return val;
  if (RegExp(r'^-?\d+\.\d{2}$').hasMatch(val)) {
    return Money.format(Money.parseOrZero(val));
  }
  return val;
}

class AccountingPage extends ConsumerStatefulWidget {
  const AccountingPage({super.key, this.initialTab = 0});
  final int initialTab;

  @override
  ConsumerState<AccountingPage> createState() => _AccountingPageState();
}

class _AccountingPageState extends ConsumerState<AccountingPage> {
  late int _tab = widget.initialTab;

  @override
  void didUpdateWidget(covariant AccountingPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) setState(() => _tab = widget.initialTab);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    if (!s.can('accounting.view')) return const AccessDenied();

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const PageHeader(
          title: 'Akuntansi (Double-Entry Bookkeeping)',
          subtitle: 'Chart of Accounts, Jurnal Umum & Otomatis, Jurnal Pembalik, Buku Besar, Neraca Saldo, Laba Rugi, Neraca, dan Arus Kas.',
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _TabPill(icon: Icons.menu_book_outlined, label: 'Jurnal Umum', active: _tab == 0, onTap: () => setState(() => _tab = 0)),
          _TabPill(icon: Icons.account_tree_outlined, label: 'Chart of Accounts (COA)', active: _tab == 1, onTap: () => setState(() => _tab = 1)),
          _TabPill(icon: Icons.library_books_outlined, label: 'Buku Besar', active: _tab == 2, onTap: () => setState(() => _tab = 2)),
          _TabPill(icon: Icons.analytics_outlined, label: 'Neraca & Laba Rugi', active: _tab == 3, onTap: () => setState(() => _tab = 3)),
        ]),
        const SizedBox(height: 12),
        Expanded(
          child: switch (_tab) {
            0 => const _JournalsTab(),
            1 => const _ChartOfAccountsTab(),
            2 => const _GeneralLedgerTab(),
            _ => const _FinancialStatementsTab(),
          },
        ),
      ]),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({required this.icon, required this.label, required this.active, required this.onTap});
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? AppColors.primary : context.cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(color: active ? AppColors.primary : context.cardBorder),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 17, color: active ? Colors.white : context.mutedColor),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.8,
                fontWeight: FontWeight.w700,
                color: active ? Colors.white : null,
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ====================================================================== TAB 1: JURNAL UMUM
class _JournalsTab extends ConsumerStatefulWidget {
  const _JournalsTab();

  @override
  ConsumerState<_JournalsTab> createState() => _JournalsTabState();
}

class _JournalsTabState extends ConsumerState<_JournalsTab> {
  final _from = TextEditingController(text: Dates.date(Dates.startOfMonth(Dates.now())));
  final _to = TextEditingController(text: Dates.today());
  final _search = TextEditingController();
  Timer? _debounce;
  String _sourceType = '';
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  int _page = 1;
  int _pageSize = 20;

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
      final f = _from.text.trim();
      final t = _to.text.trim();
      final rows = await ref.read(accountingRepoProvider).listJournals(
            from: f.isEmpty ? null : f,
            to: t.isEmpty ? null : '$t 23:59:59',
            search: _search.text,
            sourceType: _sourceType.isEmpty ? null : _sourceType,
          );
      if (mounted) {
        setState(() {
          _rows = rows;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppSnack(context, errorText(e), error: true);
      }
    }
  }

  Future<void> _newManualJournal() async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _ManualJournalDialog(),
    );
    if (ok == true && mounted) {
      showAppSnack(context, 'Jurnal umum berhasil diposting.');
      await _load();
    }
  }

  Future<void> _reverse(Map<String, dynamic> j) async {
    final reason = await showTextPrompt(
      context,
      title: 'Buat Jurnal Pembalik (${j['number']})',
      label: 'Alasan pembalikan / koreksi',
      hint: 'Jurnal asli tidak dihapus; sistem akan memposting jurnal pembalik secara otomatis.',
      confirmText: 'Posting Jurnal Pembalik',
      required: true,
    );
    if (reason == null || reason.isEmpty || !mounted) return;
    final actor = ref.read(sessionProvider).session!;
    final appDb = ref.read(appDatabaseProvider);
    final repo = ref.read(accountingRepoProvider);
    final ok = await runGuarded(context, () async {
      await appDb.transaction((tx) async {
        final revId = await repo.reverseJournal(
          tx,
          journalId: j['id'] as int,
          date: Dates.dateTime(Dates.now()),
          reason: reason,
          actor: actor,
        );
        await AuditLogger.log(
          tx,
          userId: actor.user.id,
          username: actor.user.username,
          action: 'journal.reversed',
          module: 'accounting',
          reference: j['number'].toString(),
          after: {'reversed_by_id': revId, 'reason': reason},
        );
      });
    }, success: 'Jurnal pembalik untuk ${j['number']} berhasil diposting.');
    if (ok) await _load();
  }

  Future<void> _showDetail(int id) async {
    final d = await ref.read(accountingRepoProvider).journalDetail(id);
    if (d == null || !mounted) return;
    final j = d['journal'] as Map<String, dynamic>;
    final lines = (d['details'] as List).cast<Map<String, dynamic>>();
    final s = ref.read(sessionProvider);
    final canPost = s.role == Permissions.superadmin || s.can('accounting.post');
    final canReverse = canPost && j['source_type'] == 'manual' && j['status'] != 'reversed' && j['reversal_of'] == null;

    var totalD = 0, totalC = 0;
    for (final l in lines) {
      totalD += l['debit'] as int;
      totalC += l['credit'] as int;
    }

    await showAppDialog<void>(
      context: context,
      title: 'Detail Jurnal ${j['number']}',
      subtitle: '${Dates.displayTimeStr(j['date']?.toString())} · ${_kJournalSourceLabels[j['source_type']] ?? j['source_type']}',
      width: 820,
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup')),
        if (canReverse)
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              _reverse(j);
            },
            icon: const Icon(Icons.swap_horiz, size: 17, color: AppColors.warning),
            label: const Text('Buat Jurnal Pembalik'),
          ),
        FilledButton.icon(
          onPressed: () => _printJournalPdf(j, lines, totalD, totalC),
          icon: const Icon(Icons.print_outlined, size: 17),
          label: const Text('Cetak Bukti Jurnal'),
        ),
      ],
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(10)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _jKv('No. Jurnal', j['number'].toString()),
              _jKv('Tanggal', Dates.displayTimeStr(j['date']?.toString())),
              _jKv('Referensi', (j['reference'] ?? '').toString().isEmpty ? '-' : j['reference'].toString()),
            ])),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _jKv('Sumber', _kJournalSourceLabels[j['source_type']] ?? j['source_type'].toString()),
              _jKv('Status', j['status'] == 'reversed' ? 'Dibalik (Reversed)' : 'Posted'),
              _jKv('User', (j['username'] ?? '-').toString()),
            ])),
          ]),
        ),
        if ((j['description'] ?? '').toString().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Keterangan: ${j['description']}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          ),
        const SizedBox(height: 10),
        AppTable(
          minWidth: 700,
          columns: const [
            DataColumn(label: Text('Kode Akun')),
            DataColumn(label: Text('Nama Akun')),
            DataColumn(label: Text('Keterangan')),
            DataColumn(label: Text('Debit'), numeric: true),
            DataColumn(label: Text('Kredit'), numeric: true),
          ],
          rows: lines
              .map((l) => DataRow(cells: [
                    DataCell(Text(l['account_code'].toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                    DataCell(Text(l['account_name'].toString())),
                    DataCell(Text((l['description'] ?? '').toString().isEmpty ? '-' : l['description'].toString())),
                    DataCell(MoneyText(l['debit'] as int, bold: (l['debit'] as int) > 0)),
                    DataCell(MoneyText(l['credit'] as int, bold: (l['credit'] as int) > 0)),
                  ]))
              .toList(),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: (totalD == totalC ? AppColors.success : AppColors.danger).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(children: [
            Icon(totalD == totalC ? Icons.verified_outlined : Icons.warning_amber_rounded, size: 18, color: totalD == totalC ? AppColors.success : AppColors.danger),
            const SizedBox(width: 8),
            Text(totalD == totalC ? 'JURNAL SEIMBANG' : 'TIDAK SEIMBANG', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: totalD == totalC ? AppColors.success : AppColors.danger)),
            const Spacer(),
            Text('Total Debit: ${Money.format(totalD)}   |   Total Kredit: ${Money.format(totalC)}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
          ]),
        ),
      ]),
    );
  }

  Widget _jKv(String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(children: [
          SizedBox(width: 95, child: Text(k, style: const TextStyle(fontSize: 12, color: AppColors.slate))),
          Expanded(child: Text(v, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700))),
        ]),
      );

  Future<void> _printJournalPdf(Map<String, dynamic> j, List<Map<String, dynamic>> lines, int totalD, int totalC) async {
    try {
      final db = ref.read(appDatabaseProvider).db;
      final company = await Settings.getString(db, 'company.name', fallback: kAppName);
      final doc = pw.Document(title: j['number'].toString());
      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => [
          pw.Text(company, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          pw.Text('BUKTI JURNAL UMUM — ${j['number']}', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
          pw.Text('Tanggal: ${Dates.displayTimeStr(j['date']?.toString())}   |   Referensi: ${j['reference'] ?? '-'}   |   User: ${j['username'] ?? '-'}', style: const pw.TextStyle(fontSize: 9)),
          if ((j['description'] ?? '').toString().isNotEmpty) pw.Text('Keterangan: ${j['description']}', style: const pw.TextStyle(fontSize: 9)),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            headers: const ['Kode Akun', 'Nama Akun', 'Keterangan', 'Debit', 'Kredit'],
            data: [
              ...lines.map((l) => [
                    l['account_code'].toString(),
                    l['account_name'].toString(),
                    (l['description'] ?? '').toString(),
                    Money.format(l['debit'] as int),
                    Money.format(l['credit'] as int),
                  ]),
              ['', 'TOTAL', '', Money.format(totalD), Money.format(totalC)],
            ],
            headerStyle: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey800),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellAlignments: {3: pw.Alignment.centerRight, 4: pw.Alignment.centerRight},
          ),
        ],
      ));
      await Printing.layoutPdf(name: j['number'].toString(), onLayout: (_) async => doc.save());
    } catch (e) {
      if (mounted) showAppSnack(context, 'Gagal mencetak jurnal: ${errorText(e)}', error: true);
    }
  }

  Future<void> _export(bool pdf) async {
    await runGuarded(context, () async {
      final table = await ref.read(reportRepoProvider).buildReport('journal', from: _from.text.trim(), to: _to.text.trim());
      if (pdf) {
        final db = ref.read(appDatabaseProvider).db;
        final name = await Settings.getString(db, 'company.name', fallback: kAppName);
        final addr = await Settings.getString(db, 'company.address', fallback: '');
        final path = await ExportService.saveReportPdf(table, companyName: name, companyAddress: addr);
        if (path != null && mounted) showAppSnack(context, 'PDF disimpan: $path');
      } else {
        final path = await ExportService.saveReportExcel(table);
        if (path != null && mounted) showAppSnack(context, 'Excel disimpan: $path');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final canPost = s.role == Permissions.superadmin || s.can('accounting.post');
    final canExport = s.can('report.export');
    final paged = pageSlice(_rows, _page, _pageSize);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppCard(
        padding: const EdgeInsets.all(12),
        child: Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.end, children: [
          SizedBox(width: 135, child: LabeledField(label: 'Dari tanggal', child: DateField(controller: _from, onChanged: (_) { _page = 1; _load(); }))),
          SizedBox(width: 135, child: LabeledField(label: 'Sampai tanggal', child: DateField(controller: _to, onChanged: (_) { _page = 1; _load(); }))),
          SizedBox(
            width: 185,
            child: LabeledField(
              label: 'Sumber jurnal',
              child: DropdownButtonFormField<String>(
                initialValue: _sourceType,
                isExpanded: true,
                isDense: true,
                items: [
                  const DropdownMenuItem(value: '', child: Text('Semua sumber', style: TextStyle(fontSize: 13))),
                  ..._kJournalSourceLabels.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)))),
                ],
                onChanged: (v) {
                  setState(() {
                    _sourceType = v ?? '';
                    _page = 1;
                  });
                  _load();
                },
              ),
            ),
          ),
          SizedBox(
            width: 240,
            child: LabeledField(
              label: 'Cari nomor / referensi / ket.',
              child: SearchField(
                controller: _search,
                hint: 'JRN-... / INV-... / keterangan',
                onChanged: (_) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 240), () {
                    _page = 1;
                    _load();
                  });
                },
              ),
            ),
          ),
          IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh, size: 19)),
          if (canExport) ...[
            OutlinedButton.icon(onPressed: () => _export(false), icon: const Icon(Icons.table_view_outlined, size: 17), label: const Text('Excel')),
            OutlinedButton.icon(onPressed: () => _export(true), icon: const Icon(Icons.picture_as_pdf_outlined, size: 17), label: const Text('PDF')),
          ],
          if (canPost)
            FilledButton.icon(
              onPressed: _newManualJournal,
              icon: const Icon(Icons.post_add_outlined, size: 18),
              label: const Text('Jurnal Manual Baru'),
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
                        minWidth: 1040,
                        emptyText: 'Belum ada jurnal pada periode yang dipilih.',
                        columns: const [
                          DataColumn(label: Text('No. Jurnal')),
                          DataColumn(label: Text('Tanggal')),
                          DataColumn(label: Text('Referensi')),
                          DataColumn(label: Text('Sumber')),
                          DataColumn(label: Text('Keterangan')),
                          DataColumn(label: Text('User')),
                          DataColumn(label: Text('Status')),
                          DataColumn(label: Text('Aksi')),
                        ],
                        rows: paged.map((j) {
                          final reversed = j['status'] == 'reversed';
                          final canRev = canPost && j['source_type'] == 'manual' && !reversed && j['reversal_of'] == null;
                          return DataRow(cells: [
                            DataCell(Text(j['number'].toString(), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5))),
                            DataCell(Text(Dates.displayTimeStr(j['date']?.toString()), style: const TextStyle(fontSize: 12))),
                            DataCell(Text((j['reference'] ?? '').toString().isEmpty ? '-' : j['reference'].toString(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                            DataCell(Text(_kJournalSourceLabels[j['source_type']] ?? j['source_type'].toString(), style: const TextStyle(fontSize: 12))),
                            DataCell(ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 260),
                              child: Text((j['description'] ?? '-').toString(), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                            )),
                            DataCell(Text((j['username'] ?? '-').toString(), style: const TextStyle(fontSize: 12))),
                            DataCell(StatusChip(
                              status: reversed ? 'cancelled' : 'posted',
                              label: reversed ? 'Dibalik' : 'Posted',
                            )),
                            DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(
                                tooltip: 'Lihat Detail Jurnal',
                                onPressed: () => _showDetail(j['id'] as int),
                                icon: const Icon(Icons.visibility_outlined, size: 17),
                              ),
                              if (canRev)
                                IconButton(
                                  tooltip: 'Buat Jurnal Pembalik',
                                  onPressed: () => _reverse(j),
                                  icon: const Icon(Icons.swap_horiz, size: 17, color: AppColors.warning),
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
    ]);
  }
}

class _ManualJLine {
  _ManualJLine({this.accountId})
      : descCtrl = TextEditingController(),
        debitCtrl = TextEditingController(),
        creditCtrl = TextEditingController();

  int? accountId;
  int debit = 0;
  int credit = 0;
  final TextEditingController descCtrl;
  final TextEditingController debitCtrl;
  final TextEditingController creditCtrl;

  void dispose() {
    descCtrl.dispose();
    debitCtrl.dispose();
    creditCtrl.dispose();
  }
}

class _ManualJournalDialog extends ConsumerStatefulWidget {
  const _ManualJournalDialog();

  @override
  ConsumerState<_ManualJournalDialog> createState() => _ManualJournalDialogState();
}

class _ManualJournalDialogState extends ConsumerState<_ManualJournalDialog> {
  final _date = TextEditingController(text: Dates.today());
  final _ref = TextEditingController();
  final _desc = TextEditingController();
  final List<_ManualJLine> _lines = [_ManualJLine(), _ManualJLine()];
  List<Map<String, dynamic>> _accounts = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final acc = await ref.read(accountingRepoProvider).accounts(activeOnly: true);
        if (!mounted) return;
        if (acc.length >= 2) {
          _lines[0].accountId = acc[0]['id'] as int;
          _lines[1].accountId = acc[1]['id'] as int;
        }
        setState(() {
          _accounts = acc;
          _loading = false;
        });
      } catch (e) {
        if (mounted) {
          setState(() {
            _loading = false;
            _error = errorText(e);
          });
        }
      }
    });
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _date.dispose();
    _ref.dispose();
    _desc.dispose();
    super.dispose();
  }

  int get _totalDebit => _lines.fold(0, (s, l) => s + l.debit);
  int get _totalCredit => _lines.fold(0, (s, l) => s + l.credit);
  bool get _balanced => _totalDebit > 0 && _totalDebit == _totalCredit;

  Future<void> _submit() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final dt = DateTime.tryParse(_date.text.trim());
      if (dt == null) throw Exception('Tanggal jurnal tidak valid (yyyy-MM-dd).');
      if (_desc.text.trim().isEmpty) throw Exception('Keterangan jurnal wajib diisi.');
      final inputs = <JournalLineInput>[];
      for (final l in _lines) {
        if (l.debit == 0 && l.credit == 0) continue;
        if (l.accountId == null) throw Exception('Pilih akun pada setiap baris jurnal yang memiliki nominal.');
        if (l.debit > 0 && l.credit > 0) throw Exception('Satu baris jurnal tidak boleh mengisi debit dan kredit sekaligus.');
        inputs.add(JournalLineInput(
          accountId: l.accountId!,
          debit: l.debit,
          credit: l.credit,
          description: l.descCtrl.text.trim(),
        ));
      }
      if (inputs.length < 2) throw Exception('Minimal dua baris akun (debit & kredit) harus diisi.');
      if (!_balanced) {
        throw Exception('Jurnal belum seimbang: Debit ${Money.format(_totalDebit)} vs Kredit ${Money.format(_totalCredit)}.');
      }

      final dateStr = '${Dates.date(dt)} ${Dates.time(Dates.now())}:00';
      await ref.read(accountingRepoProvider).postManual(
            date: dateStr,
            reference: _ref.text.trim(),
            description: _desc.text.trim(),
            lines: inputs,
            actor: ref.read(sessionProvider).session!,
          );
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
    final diff = (_totalDebit - _totalCredit).abs();
    return Dialog(
      insetPadding: const EdgeInsets.all(18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 980, maxHeight: MediaQuery.of(context).size.height * 0.92),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 12),
            child: Row(children: [
              const Icon(Icons.post_add_outlined, size: 21, color: AppColors.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Posting Jurnal Umum Manual', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
                  Text('Total debit wajib sama dengan total kredit (Double-Entry Bookkeeping).', style: TextStyle(fontSize: 11.5, color: AppColors.slate)),
                ]),
              ),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, size: 20)),
            ]),
          ),
          Divider(height: 1, color: context.cardBorder),
          if (_loading)
            const SizedBox(height: 240, child: Center(child: CircularProgressIndicator()))
          else
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    SizedBox(width: 155, child: LabeledField(label: 'Tanggal', required: true, child: DateField(controller: _date))),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 200,
                      child: LabeledField(
                        label: 'Referensi',
                        child: TextField(controller: _ref, style: const TextStyle(fontSize: 13), decoration: const InputDecoration(hintText: 'No. bukti / memo')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: LabeledField(
                        label: 'Keterangan Jurnal',
                        required: true,
                        child: TextField(controller: _desc, style: const TextStyle(fontSize: 13), decoration: const InputDecoration(hintText: 'Contoh: Pembayaran listrik bulan ini / setoran modal')),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  Row(children: [
                    const Text('Baris Ayat Jurnal', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                    const Spacer(),
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _lines.add(_ManualJLine(accountId: _accounts.isNotEmpty ? _accounts.first['id'] as int : null))),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Tambah Baris Akun'),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  for (var i = 0; i < _lines.length; i++) _buildLine(i),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      color: (_balanced ? AppColors.success : AppColors.warning).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: (_balanced ? AppColors.success : AppColors.warning).withValues(alpha: 0.3)),
                    ),
                    child: Row(children: [
                      Icon(_balanced ? Icons.check_circle_outline : Icons.balance_outlined, size: 19, color: _balanced ? AppColors.success : AppColors.warning),
                      const SizedBox(width: 8),
                      Text(
                        _balanced ? 'SEIMBANG — Siap diposting' : 'Selisih: ${Money.format(diff)}',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _balanced ? AppColors.success : AppColors.warning),
                      ),
                      const Spacer(),
                      Text('Debit: ${Money.format(_totalDebit)}', style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w800)),
                      const SizedBox(width: 16),
                      Text('Kredit: ${Money.format(_totalCredit)}', style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w800)),
                    ]),
                  ),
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
                    : const Icon(Icons.check_circle_outline, size: 18),
                label: Text(_saving ? 'Memposting...' : 'Posting Jurnal'),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _buildLine(int i) {
    final l = _lines[i];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: context.softBg.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: context.cardBorder),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          flex: 3,
          child: LabeledField(
            label: 'Akun #${i + 1}',
            child: DropdownButtonFormField<int>(
              initialValue: _accounts.any((a) => a['id'] == l.accountId) ? l.accountId : null,
              isExpanded: true,
              isDense: true,
              hint: const Text('Pilih akun...', style: TextStyle(fontSize: 12.5)),
              items: _accounts
                  .map((a) => DropdownMenuItem<int>(
                        value: a['id'] as int,
                        child: Text('${a['code']} - ${a['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => l.accountId = v),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: LabeledField(
            label: 'Keterangan baris',
            child: TextField(controller: l.descCtrl, style: const TextStyle(fontSize: 12.5), decoration: const InputDecoration(hintText: 'Opsional')),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 155,
          child: LabeledField(
            label: 'Debit',
            child: MoneyField(
              controller: l.debitCtrl,
              onChanged: (v) {
                setState(() {
                  l.debit = v;
                  if (v > 0 && l.credit > 0) {
                    l.credit = 0;
                    l.creditCtrl.clear();
                  }
                });
              },
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 155,
          child: LabeledField(
            label: 'Kredit',
            child: MoneyField(
              controller: l.creditCtrl,
              onChanged: (v) {
                setState(() {
                  l.credit = v;
                  if (v > 0 && l.debit > 0) {
                    l.debit = 0;
                    l.debitCtrl.clear();
                  }
                });
              },
            ),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: 'Hapus baris',
          onPressed: _lines.length <= 2
              ? null
              : () => setState(() {
                    _lines[i].dispose();
                    _lines.removeAt(i);
                  }),
          icon: const Icon(Icons.close, size: 17, color: AppColors.danger),
        ),
      ]),
    );
  }
}

// ====================================================================== TAB 2: CHART OF ACCOUNTS (COA)
class _ChartOfAccountsTab extends ConsumerStatefulWidget {
  const _ChartOfAccountsTab();

  @override
  ConsumerState<_ChartOfAccountsTab> createState() => _ChartOfAccountsTabState();
}

class _ChartOfAccountsTabState extends ConsumerState<_ChartOfAccountsTab> {
  final _search = TextEditingController();
  String _typeFilter = '';
  bool _includeInactive = true;
  List<Map<String, dynamic>> _accounts = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final rows = await ref.read(accountingRepoProvider).accounts(activeOnly: !_includeInactive);
      if (mounted) {
        setState(() {
          _accounts = rows;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppSnack(context, errorText(e), error: true);
      }
    }
  }

  Future<void> _openAccountForm([Map<String, dynamic>? row]) async {
    final code = TextEditingController(text: row?['code']?.toString() ?? '');
    final name = TextEditingController(text: row?['name']?.toString() ?? '');
    final category = TextEditingController(text: row?['category']?.toString() ?? '');
    var type = row?['type']?.toString() ?? 'asset';
    var normal = row?['normal_balance']?.toString() ?? 'debit';
    var parentId = row?['parent_id'] as int?;
    var isCash = (row?['is_cash'] as int? ?? 0) == 1;
    var isActive = (row?['is_active'] as int? ?? 1) == 1;

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => Dialog(
          insetPadding: const EdgeInsets.all(20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 15, 12, 12),
                child: Row(children: [
                  const Icon(Icons.account_tree_outlined, size: 21, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(row == null ? 'Tambah Akun Perkiraan' : 'Edit Akun Perkiraan', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800))),
                  IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close, size: 20)),
                ]),
              ),
              Divider(height: 1, color: ctx.cardBorder),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                  child: TwoCol(children: [
                    LabeledField(label: 'Kode Akun', required: true, child: TextField(controller: code, decoration: const InputDecoration(hintText: 'Contoh: 6004'))),
                    LabeledField(label: 'Nama Akun', required: true, child: TextField(controller: name, decoration: const InputDecoration(hintText: 'Contoh: Beban Sewa'))),
                    LabeledField(
                      label: 'Tipe Akun',
                      required: true,
                      child: DropdownButtonFormField<String>(
                        initialValue: type,
                        isExpanded: true,
                        isDense: true,
                        items: _kAccountTypeLabels.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value, style: const TextStyle(fontSize: 13)))).toList(),
                        onChanged: (v) {
                          if (v == null) return;
                          setSt(() {
                            type = v;
                            normal = (v == 'asset' || v == 'expense') ? 'debit' : 'credit';
                          });
                        },
                      ),
                    ),
                    LabeledField(
                      label: 'Saldo Normal',
                      required: true,
                      child: DropdownButtonFormField<String>(
                        initialValue: normal,
                        isExpanded: true,
                        isDense: true,
                        items: const [
                          DropdownMenuItem(value: 'debit', child: Text('Debit', style: TextStyle(fontSize: 13))),
                          DropdownMenuItem(value: 'credit', child: Text('Kredit', style: TextStyle(fontSize: 13))),
                        ],
                        onChanged: (v) => setSt(() => normal = v ?? normal),
                      ),
                    ),
                    LabeledField(label: 'Kategori / Kelompok', child: TextField(controller: category, decoration: const InputDecoration(hintText: 'Contoh: Aset Lancar / Beban Operasional'))),
                    LabeledField(
                      label: 'Parent Account (Induk)',
                      child: DropdownButtonFormField<int?>(
                        initialValue: _accounts.any((a) => a['id'] == parentId && a['id'] != row?['id']) ? parentId : null,
                        isExpanded: true,
                        isDense: true,
                        items: [
                          const DropdownMenuItem<int?>(value: null, child: Text('Tanpa akun induk', style: TextStyle(fontSize: 13))),
                          ..._accounts
                              .where((a) => a['id'] != row?['id'])
                              .map((a) => DropdownMenuItem<int?>(
                                    value: a['id'] as int,
                                    child: Text('${a['code']} - ${a['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                                  )),
                        ],
                        onChanged: (v) => setSt(() => parentId = v),
                      ),
                    ),
                    LabeledField(
                      label: 'Akun Kas / Bank',
                      child: Row(children: [
                        Switch(value: isCash, onChanged: (v) => setSt(() => isCash = v)),
                        const SizedBox(width: 6),
                        Expanded(child: Text(isCash ? 'Ya (masuk Arus Kas)' : 'Bukan kas/bank', style: const TextStyle(fontSize: 12.5))),
                      ]),
                    ),
                    LabeledField(
                      label: 'Status Akun',
                      child: Row(children: [
                        Switch(value: isActive, onChanged: (v) => setSt(() => isActive = v)),
                        const SizedBox(width: 6),
                        Text(isActive ? 'Aktif' : 'Nonaktif', style: const TextStyle(fontSize: 12.5)),
                      ]),
                    ),
                  ]),
                ),
              ),
              Divider(height: 1, color: ctx.cardBorder),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan Akun')),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );

    if (saved == true && mounted) {
      final done = await runGuarded(context, () async {
        await ref.read(accountingRepoProvider).saveAccount(
              id: row?['id'] as int?,
              code: code.text,
              name: name.text,
              type: type,
              category: category.text,
              normalBalance: normal,
              isCash: isCash,
              isActive: isActive,
              parentId: parentId,
              actor: ref.read(sessionProvider).session!,
            );
      }, success: row == null ? 'Akun perkiraan ditambahkan.' : 'Akun perkiraan diperbarui.');
      if (done) await _load();
    }
    code.dispose();
    name.dispose();
    category.dispose();
  }

  Future<void> _deleteAccount(Map<String, dynamic> row) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Hapus Akun ${row['code']} - ${row['name']}?',
      message: 'Akun yang sudah pernah digunakan pada jurnal atau memiliki sub-akun tidak dapat dihapus.',
      confirmText: 'Hapus Akun',
      danger: true,
    );
    if (!ok || !mounted) return;
    final done = await runGuarded(
      context,
      () => ref.read(accountingRepoProvider).deleteAccount(row['id'] as int, ref.read(sessionProvider).session!),
      success: 'Akun berhasil dihapus.',
    );
    if (done) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final canManage = s.role == Permissions.superadmin || s.can('accounting.manage');
    final q = _search.text.trim().toLowerCase();
    final byId = {for (final a in _accounts) a['id'] as int: a};
    final filtered = _accounts.where((a) {
      if (_typeFilter.isNotEmpty && a['type'] != _typeFilter) return false;
      if (q.isEmpty) return true;
      return '${a['code']} ${a['name']} ${a['category'] ?? ''}'.toLowerCase().contains(q);
    }).toList();

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppCard(
        padding: const EdgeInsets.all(12),
        child: Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SearchField(controller: _search, width: 280, hint: 'Cari kode atau nama akun...', onChanged: (_) => setState(() {})),
          SizedBox(
            width: 180,
            child: DropdownButtonFormField<String>(
              initialValue: _typeFilter,
              isExpanded: true,
              isDense: true,
              decoration: const InputDecoration(labelText: 'Tipe Akun'),
              items: [
                const DropdownMenuItem(value: '', child: Text('Semua Tipe', style: TextStyle(fontSize: 13))),
                ..._kAccountTypeLabels.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value, style: const TextStyle(fontSize: 13)))),
              ],
              onChanged: (v) => setState(() => _typeFilter = v ?? ''),
            ),
          ),
          FilterChip(
            label: const Text('Tampilkan nonaktif'),
            selected: _includeInactive,
            onSelected: (v) {
              setState(() => _includeInactive = v);
              _load();
            },
          ),
          IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh, size: 19)),
          if (canManage)
            FilledButton.icon(
              onPressed: () => _openAccountForm(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Tambah Akun'),
            ),
        ]),
      ),
      const SizedBox(height: 10),
      Expanded(
        child: AppCard(
          padding: EdgeInsets.zero,
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  child: AppTable(
                    minWidth: 960,
                    emptyText: 'Tidak ada akun perkiraan.',
                    columns: const [
                      DataColumn(label: Text('Kode')),
                      DataColumn(label: Text('Nama Akun')),
                      DataColumn(label: Text('Tipe')),
                      DataColumn(label: Text('Kategori')),
                      DataColumn(label: Text('Saldo Normal')),
                      DataColumn(label: Text('Induk')),
                      DataColumn(label: Text('Status')),
                      DataColumn(label: Text('Aksi')),
                    ],
                    rows: filtered.map((a) {
                      final active = (a['is_active'] as int) == 1;
                      final isCash = (a['is_cash'] as int) == 1;
                      final parent = a['parent_id'] != null ? byId[a['parent_id'] as int] : null;
                      return DataRow(cells: [
                        DataCell(Text(a['code'].toString(), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5))),
                        DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(a['name'].toString(), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                          if (isCash) ...[
                            const SizedBox(width: 6),
                            const StatusChip(status: 'approved', label: 'Kas/Bank'),
                          ],
                        ])),
                        DataCell(Text(_kAccountTypeLabels[a['type']] ?? a['type'].toString())),
                        DataCell(Text((a['category'] ?? '-').toString())),
                        DataCell(Text(a['normal_balance'] == 'debit' ? 'Debit' : 'Kredit', style: const TextStyle(fontWeight: FontWeight.w600))),
                        DataCell(Text(parent == null ? '-' : '${parent['code']} - ${parent['name']}', style: TextStyle(fontSize: 12, color: context.mutedColor))),
                        DataCell(StatusChip(status: active ? 'ok' : 'draft', label: active ? 'Aktif' : 'Nonaktif')),
                        DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: 'Edit Akun',
                            onPressed: canManage ? () => _openAccountForm(a) : null,
                            icon: const Icon(Icons.edit_outlined, size: 17),
                          ),
                          IconButton(
                            tooltip: 'Hapus Akun',
                            onPressed: canManage && !isCash ? () => _deleteAccount(a) : null,
                            icon: const Icon(Icons.delete_outline, size: 17, color: AppColors.danger),
                          ),
                        ])),
                      ]);
                    }).toList(),
                  ),
                ),
        ),
      ),
    ]);
  }
}

// ====================================================================== TAB 3: BUKU BESAR
class _GeneralLedgerTab extends ConsumerStatefulWidget {
  const _GeneralLedgerTab();

  @override
  ConsumerState<_GeneralLedgerTab> createState() => _GeneralLedgerTabState();
}

class _GeneralLedgerTabState extends ConsumerState<_GeneralLedgerTab> {
  final _from = TextEditingController(text: Dates.date(Dates.startOfMonth(Dates.now())));
  final _to = TextEditingController(text: Dates.today());
  List<Map<String, dynamic>> _accounts = [];
  int? _accountId;
  ReportTable? _table;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final acc = await ref.read(accountingRepoProvider).accounts();
      if (!mounted) return;
      _accounts = acc;
      if (acc.isNotEmpty) _accountId = acc.first['id'] as int;
      await _load();
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppSnack(context, errorText(e), error: true);
      }
    }
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final t = await ref.read(reportRepoProvider).buildReport(
            'ledger',
            accountId: _accountId,
            from: _from.text.trim(),
            to: _to.text.trim(),
          );
      if (mounted) {
        setState(() {
          _table = t;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppSnack(context, errorText(e), error: true);
      }
    }
  }

  Future<void> _export(bool pdf) async {
    final t = _table;
    if (t == null) return;
    await runGuarded(context, () async {
      if (pdf) {
        final db = ref.read(appDatabaseProvider).db;
        final name = await Settings.getString(db, 'company.name', fallback: kAppName);
        final addr = await Settings.getString(db, 'company.address', fallback: '');
        final path = await ExportService.saveReportPdf(t, companyName: name, companyAddress: addr);
        if (path != null && mounted) showAppSnack(context, 'PDF Buku Besar disimpan: $path');
      } else {
        final path = await ExportService.saveReportExcel(t);
        if (path != null && mounted) showAppSnack(context, 'Excel Buku Besar disimpan: $path');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final canExport = ref.watch(sessionProvider).can('report.export');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppCard(
        padding: const EdgeInsets.all(12),
        child: Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.end, children: [
          SizedBox(
            width: 300,
            child: LabeledField(
              label: 'Pilih Akun Perkiraan',
              child: DropdownButtonFormField<int>(
                initialValue: _accounts.any((a) => a['id'] == _accountId) ? _accountId : null,
                isExpanded: true,
                isDense: true,
                items: _accounts
                    .map((a) => DropdownMenuItem<int>(
                          value: a['id'] as int,
                          child: Text('${a['code']} - ${a['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                        ))
                    .toList(),
                onChanged: (v) {
                  setState(() => _accountId = v);
                  _load();
                },
              ),
            ),
          ),
          SizedBox(width: 140, child: LabeledField(label: 'Dari tanggal', child: DateField(controller: _from, onChanged: (_) => _load()))),
          SizedBox(width: 140, child: LabeledField(label: 'Sampai tanggal', child: DateField(controller: _to, onChanged: (_) => _load()))),
          IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh, size: 19)),
          if (canExport) ...[
            OutlinedButton.icon(onPressed: () => _export(false), icon: const Icon(Icons.table_view_outlined, size: 17), label: const Text('Export Excel')),
            OutlinedButton.icon(onPressed: () => _export(true), icon: const Icon(Icons.picture_as_pdf_outlined, size: 17), label: const Text('Export PDF')),
          ],
        ]),
      ),
      const SizedBox(height: 10),
      Expanded(child: _ReportTableCard(table: _table, loading: _loading)),
    ]);
  }
}

// ====================================================================== TAB 4: FINANCIAL STATEMENTS
class _FinancialStatementsTab extends ConsumerStatefulWidget {
  const _FinancialStatementsTab();

  @override
  ConsumerState<_FinancialStatementsTab> createState() => _FinancialStatementsTabState();
}

class _FinancialStatementsTabState extends ConsumerState<_FinancialStatementsTab> {
  String _type = 'trial_balance';
  final _from = TextEditingController(text: Dates.date(Dates.startOfMonth(Dates.now())));
  final _to = TextEditingController(text: Dates.today());
  ReportTable? _table;
  bool _loading = true;

  static const _options = {
    'trial_balance': 'Neraca Saldo (Trial Balance)',
    'income_statement': 'Laporan Laba Rugi',
    'balance_sheet': 'Neraca (Balance Sheet)',
    'cash_flow': 'Laporan Arus Kas',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final t = await ref.read(reportRepoProvider).buildReport(_type, from: _from.text.trim(), to: _to.text.trim());
      if (mounted) {
        setState(() {
          _table = t;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppSnack(context, errorText(e), error: true);
      }
    }
  }

  Future<void> _export(bool pdf) async {
    final t = _table;
    if (t == null) return;
    await runGuarded(context, () async {
      if (pdf) {
        final db = ref.read(appDatabaseProvider).db;
        final name = await Settings.getString(db, 'company.name', fallback: kAppName);
        final addr = await Settings.getString(db, 'company.address', fallback: '');
        final path = await ExportService.saveReportPdf(t, companyName: name, companyAddress: addr);
        if (path != null && mounted) showAppSnack(context, 'PDF disimpan: $path');
      } else {
        final path = await ExportService.saveReportExcel(t);
        if (path != null && mounted) showAppSnack(context, 'Excel disimpan: $path');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final canExport = ref.watch(sessionProvider).can('report.export');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppCard(
        padding: const EdgeInsets.all(12),
        child: Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.end, children: [
          SizedBox(
            width: 255,
            child: LabeledField(
              label: 'Laporan Keuangan',
              child: DropdownButtonFormField<String>(
                initialValue: _type,
                isExpanded: true,
                isDense: true,
                items: _options.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value, style: const TextStyle(fontSize: 13)))).toList(),
                onChanged: (v) {
                  setState(() => _type = v ?? _type);
                  _load();
                },
              ),
            ),
          ),
          if (_type != 'balance_sheet')
            SizedBox(width: 140, child: LabeledField(label: 'Dari tanggal', child: DateField(controller: _from, onChanged: (_) => _load()))),
          SizedBox(
            width: 140,
            child: LabeledField(
              label: _type == 'balance_sheet' ? 'Per tanggal' : 'Sampai tanggal',
              child: DateField(controller: _to, onChanged: (_) => _load()),
            ),
          ),
          IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh, size: 19)),
          if (canExport) ...[
            OutlinedButton.icon(onPressed: () => _export(false), icon: const Icon(Icons.table_view_outlined, size: 17), label: const Text('Export Excel')),
            OutlinedButton.icon(onPressed: () => _export(true), icon: const Icon(Icons.picture_as_pdf_outlined, size: 17), label: const Text('Export PDF')),
          ],
        ]),
      ),
      const SizedBox(height: 10),
      Expanded(child: _ReportTableCard(table: _table, loading: _loading)),
    ]);
  }
}

class _ReportTableCard extends StatelessWidget {
  const _ReportTableCard({required this.table, required this.loading});
  final ReportTable? table;
  final bool loading;

  bool _isHighlightRow(List<String> r) {
    if (r.isEmpty) return false;
    final first = r.first.trim();
    return first == 'PENDAPATAN' ||
        first == 'BEBAN' ||
        first == 'ASET' ||
        first == 'KEWAJIBAN' ||
        first == 'EKUITAS' ||
        first.startsWith('Total ') ||
        first.startsWith('TOTAL ') ||
        first.startsWith('LABA ') ||
        first == 'Saldo awal';
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const AppCard(child: Center(child: CircularProgressIndicator()));
    final t = table;
    if (t == null) return const AppCard(child: EmptyState(title: 'Data belum dimuat.'));

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 13, 16, 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                if ((t.subtitle ?? '').isNotEmpty)
                  Text(t.subtitle!, style: TextStyle(fontSize: 12, color: context.mutedColor)),
              ]),
            ),
            Text('${t.rows.length} baris', style: TextStyle(fontSize: 12, color: context.mutedColor, fontWeight: FontWeight.w600)),
          ]),
        ),
        Divider(height: 1, color: context.cardBorder),
        Expanded(
          child: SingleChildScrollView(
            child: AppTable(
              minWidth: 740,
              emptyText: 'Belum ada transaksi untuk laporan ini.',
              columns: [
                for (var i = 0; i < t.columns.length; i++)
                  DataColumn(label: Text(t.columns[i]), numeric: t.numericColumns.contains(i)),
              ],
              rows: t.rows.map((r) {
                final bold = _isHighlightRow(r);
                return DataRow(cells: [
                  for (var i = 0; i < t.columns.length; i++)
                    DataCell(Text(
                      i < r.length ? _formatReportCell(r[i], t.numericColumns.contains(i)) : '',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
                        fontFeatures: t.numericColumns.contains(i) ? const [FontFeature.tabularFigures()] : null,
                      ),
                    )),
                ]);
              }).toList(),
            ),
          ),
        ),
        if ((t.footer ?? '').isNotEmpty) ...[
          Divider(height: 1, color: context.cardBorder),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            color: context.softBg,
            child: Text(t.footer!, style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w800)),
          ),
        ],
      ]),
    );
  }
}
