import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/export_service.dart';
import '../../core/formatters.dart';
import '../../core/services.dart';
import '../../data/report_repository.dart';
import '../../domain/models.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

class _ReportMeta {
  const _ReportMeta(this.key, this.group, this.icon, {this.needsPeriod = true});
  final String key;
  final String group;
  final IconData icon;
  final bool needsPeriod;
}

const _allReportMetas = <_ReportMeta>[
  _ReportMeta('sales', 'OPERASIONAL', Icons.point_of_sale_outlined),
  _ReportMeta('purchases', 'OPERASIONAL', Icons.local_shipping_outlined),
  _ReportMeta('profit', 'OPERASIONAL', Icons.trending_up_outlined),
  _ReportMeta('inventory', 'PERSEDIAAN', Icons.warehouse_outlined, needsPeriod: false),
  _ReportMeta('stock_min', 'PERSEDIAAN', Icons.warning_amber_rounded, needsPeriod: false),
  _ReportMeta('ar', 'PIUTANG & HUTANG', Icons.account_balance_wallet_outlined, needsPeriod: false),
  _ReportMeta('ap', 'PIUTANG & HUTANG', Icons.request_quote_outlined, needsPeriod: false),
  _ReportMeta('journal', 'AKUNTANSI', Icons.menu_book_outlined),
  _ReportMeta('ledger', 'AKUNTANSI', Icons.library_books_outlined),
  _ReportMeta('trial_balance', 'AKUNTANSI', Icons.balance_outlined),
  _ReportMeta('income_statement', 'AKUNTANSI', Icons.insights_outlined),
  _ReportMeta('balance_sheet', 'AKUNTANSI', Icons.account_balance_outlined),
  _ReportMeta('cash_flow', 'AKUNTANSI', Icons.payments_outlined),
  _ReportMeta('revenue_recap', 'AKUNTANSI', Icons.arrow_circle_up_outlined),
  _ReportMeta('expense_recap', 'AKUNTANSI', Icons.arrow_circle_down_outlined),
];

class ReportsPage extends ConsumerStatefulWidget {
  const ReportsPage({super.key});

  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends ConsumerState<ReportsPage> {
  String _selected = 'sales';
  final _from = TextEditingController(text: Dates.date(Dates.startOfMonth(Dates.now())));
  final _to = TextEditingController(text: Dates.today());
  List<Map<String, dynamic>> _accounts = [];
  int? _accountId;
  ReportTable? _table;
  bool _loading = true;
  bool _exporting = false;
  int _page = 1;
  int _pageSize = 50;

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
      final s = ref.read(sessionProvider);
      if (s.can('accounting.view')) {
        final acc = await ref.read(accountingRepoProvider).accounts();
        if (mounted) {
          _accounts = acc;
          if (acc.isNotEmpty) _accountId = acc.first['id'] as int;
        }
      }
    } catch (_) {}
    await _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final table = await ref.read(reportRepoProvider).buildReport(
            _selected,
            from: _from.text.trim(),
            to: _to.text.trim(),
            accountId: _accountId,
          );
      if (mounted) {
        setState(() {
          _table = table;
          _page = 1;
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

  void _applyPreset(String preset) {
    final now = Dates.now();
    switch (preset) {
      case 'today':
        _from.text = Dates.today();
        _to.text = Dates.today();
      case 'yesterday':
        _from.text = Dates.addDays(-1);
        _to.text = Dates.addDays(-1);
      case 'week':
        _from.text = Dates.date(Dates.startOfWeek(now));
        _to.text = Dates.today();
      case 'month':
        _from.text = Dates.date(Dates.startOfMonth(now));
        _to.text = Dates.today();
      case 'year':
        _from.text = Dates.date(Dates.startOfYear(now));
        _to.text = Dates.today();
    }
    _load();
  }

  Future<void> _exportExcel() async {
    final t = _table;
    if (t == null || _exporting) return;
    setState(() => _exporting = true);
    await runGuarded(context, () async {
      final path = await ExportService.saveReportExcel(t);
      if (path != null && mounted) showAppSnack(context, 'Laporan Excel disimpan: $path');
    });
    if (mounted) setState(() => _exporting = false);
  }

  Future<void> _exportPdf({bool printPreview = false}) async {
    final t = _table;
    if (t == null || _exporting) return;
    setState(() => _exporting = true);
    await runGuarded(context, () async {
      final db = ref.read(appDatabaseProvider).db;
      final name = await Settings.getString(db, 'company.name', fallback: kAppName);
      final addr = await Settings.getString(db, 'company.address', fallback: '');
      if (printPreview) {
        final bytes = await ExportService.reportPdf(t, companyName: name, companyAddress: addr);
        await Printing.layoutPdf(name: t.title, onLayout: (_) async => bytes);
      } else {
        final path = await ExportService.saveReportPdf(t, companyName: name, companyAddress: addr);
        if (path != null && mounted) showAppSnack(context, 'Laporan PDF disimpan: $path');
      }
    });
    if (mounted) setState(() => _exporting = false);
  }

  String _formatCell(String val, bool numeric) {
    if (!numeric) return val;
    if (RegExp(r'^-?\d+\.\d{2}$').hasMatch(val)) {
      return Money.format(Money.parseOrZero(val));
    }
    return val;
  }

  bool _isBoldRow(List<String> row) {
    if (row.isEmpty) return false;
    final f = row.first.trim();
    return f == 'PENDAPATAN' ||
        f == 'BEBAN' ||
        f == 'ASET' ||
        f == 'KEWAJIBAN' ||
        f == 'EKUITAS' ||
        f.startsWith('Total ') ||
        f.startsWith('TOTAL ') ||
        f.startsWith('LABA ') ||
        f.startsWith('Kas bersih ') ||
        f.startsWith('Kenaikan ') ||
        f.startsWith('Saldo ');
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    if (!s.can('report.view') && !s.can('accounting.view')) return const AccessDenied();
    final canAccounting = s.can('accounting.view');
    final canExport = s.can('report.export');

    final metas = _allReportMetas
        .where((m) => !kAccountingReports.contains(m.key) || canAccounting)
        .toList();
    if (!metas.any((m) => m.key == _selected) && metas.isNotEmpty) {
      _selected = metas.first.key;
    }
    final currentMeta = metas.firstWhere((m) => m.key == _selected, orElse: () => metas.first);
    final t = _table;
    final pagedRows = t == null ? const <List<String>>[] : pageSlice(t.rows, _page, _pageSize);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PageHeader(
          title: 'Pusat Laporan',
          subtitle: 'Laporan operasional penjualan, pembelian, nilai persediaan, piutang, hutang, dan laporan keuangan lengkap.',
          actions: [
            if (canExport) ...[
              OutlinedButton.icon(
                onPressed: _loading || _exporting || t == null ? null : _exportExcel,
                icon: const Icon(Icons.table_view_outlined, size: 17),
                label: const Text('Export Excel'),
              ),
              OutlinedButton.icon(
                onPressed: _loading || _exporting || t == null ? null : () => _exportPdf(),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
                label: const Text('Export PDF'),
              ),
              FilledButton.icon(
                onPressed: _loading || _exporting || t == null ? null : () => _exportPdf(printPreview: true),
                icon: const Icon(Icons.print_outlined, size: 17),
                label: const Text('Cetak / Pratinjau PDF'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // ------------------------------------------------ LEFT REPORT LIST
            SizedBox(
              width: 245,
              child: AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                child: ListView(children: [
                  for (var i = 0; i < metas.length; i++) ...[
                    if (i == 0 || metas[i].group != metas[i - 1].group)
                      Padding(
                        padding: EdgeInsets.fromLTRB(8, i == 0 ? 2 : 12, 8, 5),
                        child: Text(
                          metas[i].group,
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.9, color: context.mutedColor),
                        ),
                      ),
                    _ReportNavTile(
                      label: kReportTypes[metas[i].key] ?? metas[i].key,
                      icon: metas[i].icon,
                      active: metas[i].key == _selected,
                      onTap: () {
                        if (_selected == metas[i].key) return;
                        setState(() => _selected = metas[i].key);
                        _load();
                      },
                    ),
                  ],
                ]),
              ),
            ),
            const SizedBox(width: 14),

            // ------------------------------------------------ RIGHT REPORT VIEW
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                AppCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.end, children: [
                      if (currentMeta.needsPeriod) ...[
                        if (_selected != 'balance_sheet')
                          SizedBox(
                            width: 145,
                            child: LabeledField(label: 'Dari tanggal', child: DateField(controller: _from, onChanged: (_) => _load())),
                          ),
                        SizedBox(
                          width: 145,
                          child: LabeledField(
                            label: _selected == 'balance_sheet' ? 'Per tanggal' : 'Sampai tanggal',
                            child: DateField(controller: _to, onChanged: (_) => _load()),
                          ),
                        ),
                      ],
                      if (_selected == 'ledger')
                        SizedBox(
                          width: 280,
                          child: LabeledField(
                            label: 'Akun Buku Besar',
                            child: DropdownButtonFormField<int>(
                              initialValue: _accounts.any((a) => a['id'] == _accountId) ? _accountId : null,
                              isExpanded: true,
                              isDense: true,
                              items: _accounts
                                  .map((a) => DropdownMenuItem<int>(
                                        value: a['id'] as int,
                                        child: Text('${a['code']} - ${a['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.8)),
                                      ))
                                  .toList(),
                              onChanged: (v) {
                                setState(() => _accountId = v);
                                _load();
                              },
                            ),
                          ),
                        ),
                      FilledButton.tonalIcon(
                        onPressed: _loading ? null : _load,
                        icon: const Icon(Icons.refresh, size: 17),
                        label: const Text('Muat Laporan'),
                      ),
                    ]),
                    if (currentMeta.needsPeriod) ...[
                      const SizedBox(height: 8),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final p in const [
                          ('today', 'Hari Ini'),
                          ('yesterday', 'Kemarin'),
                          ('week', 'Minggu Ini'),
                          ('month', 'Bulan Ini'),
                          ('year', 'Tahun Ini'),
                        ])
                          ActionChip(
                            label: Text(p.$2, style: const TextStyle(fontSize: 11.5)),
                            onPressed: () => _applyPreset(p.$1),
                          ),
                      ]),
                    ],
                  ]),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: AppCard(
                    padding: EdgeInsets.zero,
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : t == null
                            ? const EmptyState(title: 'Pilih laporan untuk ditampilkan.')
                            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 13, 16, 10),
                                  child: Row(children: [
                                    Expanded(
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        Text(t.title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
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
                                      minWidth: 760,
                                      emptyText: 'Tidak ada data transaksi pada periode ini.',
                                      columns: [
                                        for (var i = 0; i < t.columns.length; i++)
                                          DataColumn(label: Text(t.columns[i]), numeric: t.numericColumns.contains(i)),
                                      ],
                                      rows: pagedRows.map((r) {
                                        final bold = _isBoldRow(r);
                                        return DataRow(cells: [
                                          for (var i = 0; i < t.columns.length; i++)
                                            DataCell(Text(
                                              i < r.length ? _formatCell(r[i], t.numericColumns.contains(i)) : '',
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
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                    color: context.softBg,
                                    child: Text(t.footer!, style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w800)),
                                  ),
                                ],
                                if (t.rows.length > _pageSize) ...[
                                  Divider(height: 1, color: context.cardBorder),
                                  PaginationBar(
                                    total: t.rows.length,
                                    page: _page,
                                    pageSize: _pageSize,
                                    onPage: (p) => setState(() => _page = p),
                                    onPageSize: (ps) => setState(() {
                                      _pageSize = ps;
                                      _page = 1;
                                    }),
                                  ),
                                ],
                              ]),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _ReportNavTile extends StatelessWidget {
  const _ReportNavTile({required this.label, required this.icon, required this.active, required this.onTap});
  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Material(
        color: active ? AppColors.primary.withValues(alpha: 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8.5),
            child: Row(children: [
              Icon(icon, size: 17, color: active ? AppColors.primary : context.mutedColor),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                    color: active ? AppColors.primary : null,
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
