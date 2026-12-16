import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/formatters.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/receipt_dialog.dart';

class CustomerPortalPage extends ConsumerStatefulWidget {
  const CustomerPortalPage({super.key});

  @override
  ConsumerState<CustomerPortalPage> createState() => _CustomerPortalPageState();
}

class _CustomerPortalPageState extends ConsumerState<CustomerPortalPage> {
  Map<String, dynamic>? _data;
  bool _loading = true;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final user = ref.read(sessionProvider).session?.user;
    if (user == null) return;
    if (user.customerId == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (mounted) setState(() => _loading = true);
    try {
      final res = await ref.read(masterRepoProvider).customerHistory(user.customerId!);
      if (mounted) {
        setState(() {
          _data = res;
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

  Future<void> _showOrderDetail(int orderId) async {
    final detail = await ref.read(orderRepoProvider).salesOrderDetail(orderId);
    if (detail == null || !mounted) return;
    final order = detail['order'] as Map<String, dynamic>;
    final lines = (detail['details'] as List).cast<Map<String, dynamic>>();
    await showAppDialog<void>(
      context: context,
      title: 'Detail Pesanan ${order['number']}',
      subtitle: SalesOrderStatus.labels[order['status']] ?? order['status'].toString(),
      width: 720,
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Tanggal Pesanan: ${Dates.displayTimeStr(order['date']?.toString())}', style: const TextStyle(fontSize: 12.5)),
        if ((order['delivery_date'] ?? '').toString().isNotEmpty)
          Text('Jadwal Pengiriman: ${Dates.displayStr(order['delivery_date'].toString())}', style: const TextStyle(fontSize: 12.5)),
        const SizedBox(height: 10),
        AppTable(
          minWidth: 620,
          columns: const [
            DataColumn(label: Text('Item')),
            DataColumn(label: Text('Dipesan'), numeric: true),
            DataColumn(label: Text('Terpenuhi'), numeric: true),
            DataColumn(label: Text('Harga'), numeric: true),
            DataColumn(label: Text('Subtotal'), numeric: true),
          ],
          rows: lines
              .map((d) => DataRow(cells: [
                    DataCell(Text(d['item_name'].toString(), style: const TextStyle(fontWeight: FontWeight.w600))),
                    DataCell(Text('${d['qty']} ${d['unit_name']}')),
                    DataCell(Text('${d['fulfilled_qty']} ${d['unit_name']}')),
                    DataCell(MoneyText(d['price'] as int)),
                    DataCell(MoneyText(d['subtotal'] as int, bold: true)),
                  ]))
              .toList(),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerRight,
          child: Text('Total Pesanan: ${Money.format(order['total'] as int)}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
        ),
      ]),
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 115, child: Text(k, style: const TextStyle(fontSize: 12, color: AppColors.slate))),
          Expanded(child: Text(v.trim().isEmpty ? '-' : v, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    if (!s.can('portal.view') && s.role != Permissions.pelanggan) return const AccessDenied();
    final user = s.session?.user;

    if (_loading) return const Center(child: CircularProgressIndicator());

    if (user?.customerId == null || _data == null || (_data!['profile'] as Map).isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(28),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: AppCard(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.person_pin_outlined, size: 48, color: AppColors.primary),
                const SizedBox(height: 12),
                Text('Halo, ${user?.fullName.isNotEmpty == true ? user!.fullName : user?.username ?? '-'}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(
                  'Akun pelanggan Anda belum dihubungkan dengan profil Master Pelanggan. Hubungi administrator toko untuk menghubungkan akun ini agar riwayat transaksi, pesanan, dan tagihan tampil di sini.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: context.mutedColor, height: 1.45),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () => context.go('/change-password'),
                  icon: const Icon(Icons.password_outlined, size: 17),
                  label: const Text('Ubah Password Akun'),
                ),
              ]),
            ),
          ),
        ),
      );
    }

    final profile = _data!['profile'] as Map<String, dynamic>;
    final sales = (_data!['sales'] as List).cast<Map<String, dynamic>>();
    final orders = (_data!['orders'] as List).cast<Map<String, dynamic>>();
    final payments = (_data!['payments'] as List).cast<Map<String, dynamic>>();

    final postedSales = sales.where((x) => x['status'] == 'posted').toList();
    final totalPurchase = postedSales.fold<int>(0, (sum, x) => sum + (x['total'] as int));
    final receivable = (profile['receivable_balance'] as int?) ?? 0;
    final creditLimit = (profile['credit_limit'] as int?) ?? 0;
    final remainingLimit = creditLimit > receivable ? creditLimit - receivable : 0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PageHeader(
          title: 'Portal Pelanggan — ${profile['name']}',
          subtitle: 'Profil pelanggan, riwayat belanja, status pesanan, tagihan piutang, dan riwayat pembayaran.',
          actions: [
            OutlinedButton.icon(
              onPressed: () => context.go('/change-password'),
              icon: const Icon(Icons.password_outlined, size: 17),
              label: const Text('Ubah Password'),
            ),
            FilledButton.tonalIcon(
              onPressed: _load,
              icon: const Icon(Icons.refresh, size: 17),
              label: const Text('Refresh'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: StatCard(title: 'Total Pembelian', value: Money.format(totalPurchase), subtitle: '${postedSales.length} transaksi', icon: Icons.shopping_bag_outlined, color: AppColors.primary)),
          const SizedBox(width: 10),
          Expanded(child: StatCard(title: 'Pesanan Saya', value: '${orders.length}', subtitle: '${orders.where((o) => !['completed', 'cancelled'].contains(o['status'])).length} pesanan aktif', icon: Icons.assignment_outlined, color: AppColors.primaryLight)),
          const SizedBox(width: 10),
          Expanded(child: StatCard(title: 'Tagihan / Saldo Piutang', value: Money.format(receivable), subtitle: receivable > 0 ? 'Belum lunas' : 'Tidak ada tagihan', icon: Icons.receipt_long_outlined, color: receivable > 0 ? AppColors.danger : AppColors.success)),
          const SizedBox(width: 10),
          Expanded(child: StatCard(title: 'Batas Kredit', value: creditLimit > 0 ? Money.format(creditLimit) : 'Tidak dibatasi', subtitle: creditLimit > 0 ? 'Tersisa ${Money.format(remainingLimit)}' : 'Sesuai kebijakan toko', icon: Icons.credit_score_outlined, color: AppColors.warning)),
        ]),
        const SizedBox(height: 12),
        AppCard(
          title: 'Profil Pelanggan',
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _kv('Kode Pelanggan', (profile['code'] ?? '').toString()),
              _kv('Nama Lengkap', (profile['name'] ?? '').toString()),
              _kv('Telepon / WA', [profile['phone'], profile['whatsapp']].where((e) => (e ?? '').toString().trim().isNotEmpty).join(' / ')),
            ])),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _kv('Email', (profile['email'] ?? '').toString()),
              _kv('Alamat', [profile['address'], profile['city'], profile['province'], profile['postal_code']].where((e) => (e ?? '').toString().trim().isNotEmpty).join(', ')),
              _kv('NPWP', (profile['npwp'] ?? '').toString()),
            ])),
          ]),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, children: [
          ChoiceChip(label: Text('Riwayat Pembelian & Tagihan (${sales.length})'), selected: _tab == 0, onSelected: (_) => setState(() => _tab = 0)),
          ChoiceChip(label: Text('Pesanan Saya (${orders.length})'), selected: _tab == 1, onSelected: (_) => setState(() => _tab = 1)),
          ChoiceChip(label: Text('Riwayat Pembayaran (${payments.length})'), selected: _tab == 2, onSelected: (_) => setState(() => _tab = 2)),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: AppCard(
            padding: EdgeInsets.zero,
            child: SingleChildScrollView(
              child: switch (_tab) {
                0 => AppTable(
                    minWidth: 820,
                    emptyText: 'Belum ada riwayat pembelian.',
                    columns: const [
                      DataColumn(label: Text('No. Struk')),
                      DataColumn(label: Text('Tanggal')),
                      DataColumn(label: Text('Total'), numeric: true),
                      DataColumn(label: Text('Dibayar'), numeric: true),
                      DataColumn(label: Text('Sisa Tagihan'), numeric: true),
                      DataColumn(label: Text('Status')),
                      DataColumn(label: Text('Struk')),
                    ],
                    rows: sales.map((x) {
                      final posted = x['status'] == 'posted';
                      final due = posted ? (x['due'] as int) : 0;
                      return DataRow(cells: [
                        DataCell(Text(x['number'].toString(), style: const TextStyle(fontWeight: FontWeight.w800))),
                        DataCell(Text(Dates.displayTimeStr(x['date']?.toString()))),
                        DataCell(MoneyText(x['total'] as int, bold: true)),
                        DataCell(MoneyText(x['paid'] as int)),
                        DataCell(MoneyText(due, bold: due > 0, color: due > 0 ? AppColors.danger : null)),
                        DataCell(StatusChip(
                          status: !posted ? 'cancelled' : (due > 0 ? 'pending' : 'completed'),
                          label: !posted ? 'Dibatalkan' : (due > 0 ? 'Belum Lunas' : 'Lunas'),
                        )),
                        DataCell(IconButton(
                          tooltip: 'Lihat Struk',
                          onPressed: () => showReceiptDialog(context, ref, x['id'] as int),
                          icon: const Icon(Icons.receipt_outlined, size: 18),
                        )),
                      ]);
                    }).toList(),
                  ),
                1 => AppTable(
                    minWidth: 760,
                    emptyText: 'Belum ada pesanan penjualan.',
                    columns: const [
                      DataColumn(label: Text('No. Pesanan')),
                      DataColumn(label: Text('Tanggal')),
                      DataColumn(label: Text('Jadwal Kirim')),
                      DataColumn(label: Text('Total'), numeric: true),
                      DataColumn(label: Text('Status Pesanan')),
                      DataColumn(label: Text('Detail')),
                    ],
                    rows: orders
                        .map((o) => DataRow(cells: [
                              DataCell(Text(o['number'].toString(), style: const TextStyle(fontWeight: FontWeight.w800))),
                              DataCell(Text(Dates.displayTimeStr(o['date']?.toString()))),
                              DataCell(Text((o['delivery_date'] ?? '').toString().isEmpty ? '-' : Dates.displayStr(o['delivery_date'].toString()))),
                              DataCell(MoneyText(o['total'] as int, bold: true)),
                              DataCell(StatusChip(status: o['status'].toString(), label: SalesOrderStatus.labels[o['status']] ?? o['status'].toString())),
                              DataCell(IconButton(
                                tooltip: 'Lihat Detail Pesanan',
                                onPressed: () => _showOrderDetail(o['id'] as int),
                                icon: const Icon(Icons.visibility_outlined, size: 18),
                              )),
                            ]))
                        .toList(),
                  ),
                _ => AppTable(
                    minWidth: 720,
                    emptyText: 'Belum ada riwayat pembayaran tagihan.',
                    columns: const [
                      DataColumn(label: Text('No. Bukti')),
                      DataColumn(label: Text('Tanggal')),
                      DataColumn(label: Text('Metode')),
                      DataColumn(label: Text('Catatan')),
                      DataColumn(label: Text('Jumlah'), numeric: true),
                    ],
                    rows: payments
                        .map((p) => DataRow(cells: [
                              DataCell(Text(p['number'].toString(), style: const TextStyle(fontWeight: FontWeight.w800))),
                              DataCell(Text(Dates.displayTimeStr(p['date']?.toString()))),
                              DataCell(Text(p['account_code'] == AccountCodes.cash ? 'Tunai (Kas)' : 'Transfer Bank')),
                              DataCell(Text((p['note'] ?? '').toString().isEmpty ? '-' : p['note'].toString())),
                              DataCell(MoneyText(p['amount'] as int, bold: true, color: AppColors.success)),
                            ]))
                        .toList(),
                  ),
              },
            ),
          ),
        ),
      ]),
    );
  }
}

