import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/formatters.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';

class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});
  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage> {
  String _preset = 'today';
  String _from = Dates.today();
  String _to = Dates.today();
  String _rangeLabel = 'Hari Ini';
  Map<String, dynamic>? _data;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _applyPreset(String preset) {
    final today = Dates.startOfDay(Dates.now());
    DateTime f, t;
    switch (preset) {
      case 'yesterday':
        f = today.subtract(const Duration(days: 1)); t = f;
      case 'week':
        f = Dates.startOfWeek(today); t = today;
      case 'month':
        f = Dates.startOfMonth(today); t = today;
      case 'year':
        f = Dates.startOfYear(today); t = today;
      default:
        f = today; t = today;
    }
    setState(() {
      _preset = preset;
      _from = Dates.date(f); _to = Dates.date(t);
      _rangeLabel = switch (preset) { 'today' => 'Hari Ini', 'yesterday' => 'Kemarin', 'week' => 'Minggu Ini', 'month' => 'Bulan Ini', 'year' => 'Tahun Ini', _ => 'Custom' };
    });
    _load();
  }

  Future<void> _customRange() async {
    final fCtrl = TextEditingController(text: _from);
    final tCtrl = TextEditingController(text: _to);
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: AppRadius.dialog),
        title: const Text('Filter Tanggal Custom', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: SizedBox(width: 400, child: Column(mainAxisSize: MainAxisSize.min, children: [
          LabeledField(label: 'Tanggal awal', child: DateField(controller: fCtrl, width: double.infinity)),
          const SizedBox(height: 12),
          LabeledField(label: 'Tanggal akhir', child: DateField(controller: tCtrl, width: double.infinity)),
        ])),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () {
            final f = DateTime.tryParse(fCtrl.text.trim()), t = DateTime.tryParse(tCtrl.text.trim());
            if (f == null || t == null || f.isAfter(t)) { showAppSnack(ctx, 'Rentang tanggal tidak valid.', error: true); return; }
            Navigator.pop(ctx, true);
          }, child: const Text('Terapkan')),
        ],
      ),
    );
    if (res == true) {
      setState(() { _preset = 'custom'; _from = fCtrl.text.trim(); _to = tCtrl.text.trim(); _rangeLabel = 'Custom'; });
      _load();
    }
    fCtrl.dispose(); tCtrl.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final data = await ref.read(reportRepoProvider).dashboard(from: _from, to: _to);
      if (mounted) setState(() { _data = data; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = errorText(e); _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    if (!s.can('dashboard.view')) return const AccessDenied();
    final d = _data;
    final full = s.can('accounting.view') || s.can('purchase.view');
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(AppSpacing.page, AppSpacing.xl, AppSpacing.page, 32),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PageHeader(
          title: 'Dashboard',
          subtitle: 'Ringkasan aktivitas bisnis dan performa operasional ${s.database?.name ?? ''}.',
          actions: [
            OutlinedButton.icon(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh_rounded, size: 17), label: const Text('Refresh')),
            if (s.can('pos.use')) FilledButton.icon(onPressed: () => context.go('/app/pos'), icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Transaksi Baru')),
          ],
        ),
        const SizedBox(height: 16),
        _PeriodBar(
          preset: _preset,
          rangeLabel: _rangeLabel,
          from: _from,
          to: _to,
          loading: _loading,
          onPreset: _applyPreset,
          onCustom: _customRange,
        ),
        const SizedBox(height: 16),
        if (_error != null)
          AppCard(child: Row(children: [const Icon(Icons.error_outline, color: AppColors.danger), const SizedBox(width: 8), Expanded(child: Text(_error!)), OutlinedButton(onPressed: _load, child: const Text('Coba Lagi'))]))
        else if (d == null || (_loading && _data == null))
          const AppLoading(height: 360)
        else ...[
          if (_loading) Padding(padding: const EdgeInsets.only(bottom: 12), child: ClipRRect(borderRadius: BorderRadius.circular(2), child: const LinearProgressIndicator(minHeight: 3))),
          _StatsGrid(data: d, full: full),
          const SizedBox(height: 16),
          LayoutBuilder(builder: (ctx, cons) {
            final wide = cons.maxWidth >= 1040;
            final chart = _ChartCard(data: d, full: full);
            final low = _LowStockCard(data: d);
            if (wide) return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 7, child: chart), const SizedBox(width: 16), Expanded(flex: 3, child: low)]);
            return Column(children: [chart, const SizedBox(height: 16), low]);
          }),
          const SizedBox(height: 16),
          LayoutBuilder(builder: (ctx, cons) {
            final wide = cons.maxWidth >= 1040;
            final recentSales = _RecentCard(title: 'Transaksi Penjualan Terbaru', icon: Icons.receipt_long_outlined, rows: (d['recent_sales'] as List).cast<Map<String, dynamic>>(), isSale: true, onSeeAll: () => context.go('/app/sales'));
            if (full) {
              final recentPurchases = _RecentCard(title: 'Pembelian Terbaru', icon: Icons.local_shipping_outlined, rows: (d['recent_purchases'] as List).cast<Map<String, dynamic>>(), isSale: false, onSeeAll: () => context.go('/app/purchases'));
              if (wide) return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: recentSales), const SizedBox(width: 16), Expanded(child: recentPurchases)]);
              return Column(children: [recentSales, const SizedBox(height: 16), recentPurchases]);
            }
            return recentSales;
          }),
        ],
      ]),
    );
  }
}

class _PeriodBar extends StatelessWidget {
  const _PeriodBar({required this.preset, required this.rangeLabel, required this.from, required this.to, required this.loading, required this.onPreset, required this.onCustom});
  final String preset, rangeLabel, from, to;
  final bool loading;
  final ValueChanged<String> onPreset;
  final VoidCallback onCustom;

  static const _presets = [('today', 'Hari Ini'), ('yesterday', 'Kemarin'), ('week', 'Minggu Ini'), ('month', 'Bulan Ini'), ('year', 'Tahun Ini')];

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(10),
      child: Row(children: [
        Expanded(child: Wrap(spacing: 4, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final p in _presets) _SegmentPill(label: p.$2, active: preset == p.$1, onTap: loading ? null : () => onPreset(p.$1)),
          _SegmentPill(
            label: preset == 'custom' ? 'Custom: ${Dates.displayStr(from)} - ${Dates.displayStr(to)}' : 'Custom Date',
            active: preset == 'custom',
            icon: Icons.date_range_outlined,
            onTap: loading ? null : onCustom,
          ),
        ])),
        if (loading) const Padding(padding: EdgeInsets.only(left: 8), child: SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))),
        if (MediaQuery.of(context).size.width > 1280) ...[
          const SizedBox(width: 12),
          Text('Periode: $rangeLabel', style: TextStyle(fontSize: 11.5, color: context.mutedColor, fontWeight: FontWeight.w600)),
        ],
      ]),
    );
  }
}

class _SegmentPill extends StatelessWidget {
  const _SegmentPill({required this.label, required this.active, required this.onTap, this.icon});
  final String label;
  final bool active;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? AppColors.primary : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        hoverColor: AppColors.primary.withValues(alpha: 0.06),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 14, color: active ? Colors.white : context.mutedColor), const SizedBox(width: 5)],
            Text(label, style: TextStyle(fontSize: 11.8, fontWeight: active ? FontWeight.w700 : FontWeight.w600, color: active ? Colors.white : context.mutedColor)),
          ]),
        ),
      ),
    );
  }
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.data, required this.full});
  final Map<String, dynamic> data;
  final bool full;

  @override
  Widget build(BuildContext context) {
    final cards = <Widget>[
      StatCard(title: 'Penjualan', value: Money.format(data['sales_total'] as int), icon: Icons.payments_outlined, color: AppColors.primary, subtitle: '${data['sales_count']} transaksi', onTap: () => context.go('/app/sales')),
      if (full) StatCard(title: 'Pembelian', value: Money.format(data['purchases_total'] as int), icon: Icons.local_shipping_outlined, color: AppColors.warning, subtitle: '${data['purchase_count']} transaksi', onTap: () => context.go('/app/purchases')),
      if (full) StatCard(title: 'Keuntungan Kotor', value: Money.format(data['gross_profit'] as int), icon: Icons.trending_up_rounded, color: AppColors.success, subtitle: 'Penjualan bersih - HPP'),
      StatCard(title: 'Jumlah Item', value: Qty.format(data['item_count'] as int), icon: Icons.inventory_2_outlined, color: AppColors.info, subtitle: 'Item aktif terdaftar', onTap: () => context.go('/app/items')),
      StatCard(title: 'Pelanggan', value: Qty.format(data['customer_count'] as int), icon: Icons.people_outline, color: AppColors.primary, subtitle: 'Pelanggan aktif', onTap: () => context.go('/app/customers')),
      if (full) StatCard(title: 'Supplier', value: Qty.format(data['supplier_count'] as int), icon: Icons.store_outlined, color: AppColors.secondary, subtitle: 'Supplier aktif', onTap: () => context.go('/app/suppliers')),
      StatCard(title: 'Total Stok', value: Qty.format(data['stock_qty'] as int), icon: Icons.warehouse_outlined, color: AppColors.slate, subtitle: 'Unit persediaan', onTap: () => context.go('/app/inventory')),
      if (full) StatCard(title: 'Nilai Persediaan', value: Money.format(data['stock_value'] as int), icon: Icons.inventory_outlined, color: AppColors.success, subtitle: 'Average cost', onTap: () => context.go('/app/inventory')),
      if (full) StatCard(title: 'Total Piutang', value: Money.format(data['receivable'] as int), icon: Icons.request_quote_outlined, color: AppColors.warning, subtitle: 'Saldo pelanggan'),
      if (full) StatCard(title: 'Total Hutang', value: Money.format(data['payable'] as int), icon: Icons.money_off_csred_outlined, color: AppColors.danger, subtitle: 'Saldo supplier'),
      StatCard(title: 'Stok Menipis', value: Qty.format(data['low_stock_count'] as int), icon: Icons.warning_amber_rounded, color: AppColors.warning, subtitle: 'Perlu restock', onTap: () => context.go('/app/inventory')),
      StatCard(title: 'Stok Habis', value: Qty.format(data['out_stock_count'] as int), icon: Icons.error_outline, color: AppColors.danger, subtitle: 'Tidak tersedia', onTap: () => context.go('/app/inventory')),
    ];
    return LayoutBuilder(builder: (ctx, cons) {
      final cols = cons.maxWidth >= 1200 ? 4 : (cons.maxWidth >= 860 ? 3 : 2);
      final w = (cons.maxWidth - 12 * (cols - 1)) / cols;
      return Wrap(spacing: 12, runSpacing: 12, children: [for (final c in cards) SizedBox(width: w, child: c)]);
    });
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.data, required this.full});
  final Map<String, dynamic> data;
  final bool full;

  @override
  Widget build(BuildContext context) {
    final rows = (data['chart'] as List).cast<Map<String, dynamic>>();
    final series = <(String, Color, List<double>)>[
      ('Penjualan', AppColors.primary, rows.map((r) => (r['sales'] as int) / 100).toList()),
      if (full) ('Pembelian', AppColors.warning, rows.map((r) => (r['purchases'] as int) / 100).toList()),
      if (full) ('Laba Kotor', AppColors.success, rows.map((r) => (r['profit'] as int) / 100).toList()),
    ];
    var maxVal = 0.0;
    for (final s in series) {
      for (final v in s.$3) { if (v > maxVal) maxVal = v; }
    }
    final maxY = maxVal <= 0 ? 100.0 : maxVal * 1.2;
    final n = rows.length;
    final labelStep = n <= 8 ? 1 : (n / 7).ceil();
    return AppCard(
      title: 'Grafik Penjualan, Pembelian & Keuntungan',
      subtitle: 'Dalam Rupiah · ${Dates.displayStr(data['from'].toString())} s/d ${Dates.displayStr(data['to'].toString())}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 16, runSpacing: 6, children: [for (final s in series) Row(mainAxisSize: MainAxisSize.min, children: [Container(width: 9, height: 9, decoration: BoxDecoration(color: s.$2, borderRadius: BorderRadius.circular(2))), const SizedBox(width: 6), Text(s.$1, style: TextStyle(fontSize: 11.5, color: context.mutedColor, fontWeight: FontWeight.w600))])]),
        const SizedBox(height: 16),
        SizedBox(
          height: 268,
          child: n == 0
              ? const EmptyState(icon: Icons.bar_chart, title: 'Belum ada data grafik', message: 'Transaksi pada periode ini akan muncul di sini.')
              : BarChart(
                  BarChartData(
                    maxY: maxY,
                    minY: 0,
                    alignment: BarChartAlignment.spaceAround,
                    gridData: FlGridData(show: true, drawVerticalLine: false, horizontalInterval: maxY / 4, getDrawingHorizontalLine: (v) => FlLine(color: context.cardBorder, strokeWidth: 1)),
                    borderData: FlBorderData(show: false),
                    barTouchData: BarTouchData(
                      enabled: true,
                      touchTooltipData: BarTouchTooltipData(
                        getTooltipColor: (_) => context.isDark ? const Color(0xFF1E293B) : const Color(0xFF172033),
                        tooltipBorderRadius: BorderRadius.circular(8),
                        tooltipPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        getTooltipItem: (group, groupIndex, rod, rodIndex) {
                          final idx = group.x.toInt();
                          final ds = idx >= 0 && idx < n ? DateTime.tryParse(rows[idx]['day'].toString()) : null;
                          final label = series[rodIndex].$1;
                          return BarTooltipItem(
                            '${ds == null ? '' : '${ds.day}/${ds.month}'}\n$label\n${Money.format((rod.toY * 100).round())}',
                            const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600, height: 1.45),
                          );
                        },
                      ),
                    ),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 48, interval: maxY / 4, getTitlesWidget: (value, meta) => Padding(padding: const EdgeInsets.only(right: 6), child: Text(_compact(value), style: TextStyle(fontSize: 10.5, color: context.mutedColor), textAlign: TextAlign.right)))),
                      bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 26, interval: 1, getTitlesWidget: (value, meta) {
                        final i = value.round();
                        if (i < 0 || i >= n) return const SizedBox.shrink();
                        if (i % labelStep != 0 && i != n - 1) return const SizedBox.shrink();
                        final ds = DateTime.tryParse(rows[i]['day'].toString());
                        return Padding(padding: const EdgeInsets.only(top: 6), child: Text(ds == null ? '' : '${ds.day}/${ds.month}', style: TextStyle(fontSize: 10.5, color: context.mutedColor)));
                      })),
                    ),
                    barGroups: [
                      for (var i = 0; i < n; i++)
                        BarChartGroupData(x: i, barsSpace: 2, barRods: [
                          for (var j = 0; j < series.length; j++)
                            BarChartRodData(
                              toY: series[j].$3[i] < 0 ? 0 : series[j].$3[i],
                              color: series[j].$2,
                              width: n > 20 ? 4 : 7,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                            ),
                        ]),
                    ],
                  ),
                ),
        ),
      ]),
    );
  }

  static String _compact(double v) {
    if (v >= 1e9) return '${(v / 1e9).toStringAsFixed(1)}M';
    if (v >= 1e6) return '${(v / 1e6).toStringAsFixed(1)}jt';
    if (v >= 1e3) return '${(v / 1e3).round()}rb';
    return v.round().toString();
  }
}

class _LowStockCard extends StatelessWidget {
  const _LowStockCard({required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final items = (data['low_stock'] as List).cast<Map<String, dynamic>>();
    return AppCard(
      title: 'Peringatan Stok',
      subtitle: '${items.length} item menipis / habis',
      trailing: TextButton(onPressed: () => context.go('/app/inventory'), child: const Text('Lihat Semua')),
      child: items.isEmpty
          ? const Padding(padding: EdgeInsets.symmetric(vertical: 18), child: EmptyState(icon: Icons.check_circle_outline, title: 'Semua stok dalam kondisi aman.', message: 'Tidak ada item yang menipis atau habis.'))
          : Column(children: items.take(6).map((m) {
              final out = m['is_out'] as bool;
              return Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: Row(children: [
                  Container(width: 34, height: 34, decoration: BoxDecoration(color: (out ? AppColors.danger : AppColors.warning).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(9)), child: Icon(out ? Icons.error_outline : Icons.warning_amber_rounded, size: 17, color: out ? AppColors.danger : AppColors.warning)),
                  const SizedBox(width: 9),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(m['name'].toString(), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text('${m['code']} · sisa ${Qty.format(m['qty'] as int)} ${m['unit_name']} · min ${Qty.format(m['min_stock'] as int)}', style: TextStyle(fontSize: 11, color: context.mutedColor), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ])),
                  StatusChip(status: out ? 'cancelled' : 'pending', label: out ? 'Habis' : 'Menipis', color: out ? AppColors.danger : AppColors.warning),
                ]),
              );
            }).toList()),
    );
  }
}

class _RecentCard extends StatelessWidget {
  const _RecentCard({required this.title, required this.icon, required this.rows, required this.isSale, required this.onSeeAll});
  final String title;
  final IconData icon;
  final List<Map<String, dynamic>> rows;
  final bool isSale;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      title: title,
      subtitle: 'Transaksi terakhir pada database aktif',
      trailing: TextButton(onPressed: onSeeAll, child: const Text('Lihat Semua')),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: rows.isEmpty
          ? const EmptyState(icon: Icons.receipt_long_outlined, title: 'Belum ada transaksi', message: 'Transaksi yang tersimpan akan tampil di sini.')
          : AppTable(
              minWidth: 880,
              columns: [
                DataColumn(label: Text(isSale ? 'No. Transaksi' : 'No. Pembelian')),
                const DataColumn(label: Text('Tanggal')),
                DataColumn(label: Text(isSale ? 'Pelanggan' : 'Supplier')),
                if (isSale) const DataColumn(label: Text('Kasir')),
                const DataColumn(label: Text('Total'), numeric: true),
                const DataColumn(label: Text('Pembayaran')),
                const DataColumn(label: Text('Status')),
              ],
              rows: rows.map((r) => DataRow(cells: [
                DataCell(Text(r['number'].toString(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5))),
                DataCell(Text(Dates.displayStr(r['date']?.toString()), style: const TextStyle(fontSize: 12.5))),
                DataCell(Text((isSale ? r['customer_name'] : r['supplier_name']).toString())),
                if (isSale) DataCell(Text((r['cashier_name'] ?? '-').toString())),
                DataCell(MoneyText(r['total'] as int, bold: true)),
                DataCell(Text(((r['payment_summary'] ?? '').toString().isEmpty ? 'Lunas' : r['payment_summary'].toString()), style: const TextStyle(fontSize: 12))),
                DataCell(StatusChip(status: r['status'].toString())),
              ])).toList(),
            ),
    );
  }
}
