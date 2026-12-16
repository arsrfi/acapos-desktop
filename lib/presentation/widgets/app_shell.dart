import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/formatters.dart';
import '../../core/services.dart';
import 'common.dart';

class _NavItem {
  const _NavItem(this.label, this.route, this.icon, {this.permissions, this.section = ''});
  final String label, route, section;
  final IconData icon;
  final List<String>? permissions;
}

const _navItems = <_NavItem>[
  _NavItem('Dashboard', '/app/dashboard', Icons.space_dashboard_outlined, permissions: ['dashboard.view'], section: 'UTAMA'),
  _NavItem('Penjualan / POS', '/app/pos', Icons.point_of_sale_outlined, permissions: ['pos.use', 'sales.create'], section: 'TRANSAKSI'),
  _NavItem('Riwayat Penjualan', '/app/sales', Icons.receipt_long_outlined, permissions: ['sales.view', 'sales.view_all']),
  _NavItem('Pembelian', '/app/purchases', Icons.local_shipping_outlined, permissions: ['purchase.view']),
  _NavItem('Pesanan Penjualan', '/app/sales-orders', Icons.assignment_outlined, permissions: ['so.view', 'so.manage']),
  _NavItem('Pesanan Pembelian', '/app/purchase-orders', Icons.assignment_return_outlined, permissions: ['po.view', 'po.manage']),
  _NavItem('Item', '/app/items', Icons.inventory_2_outlined, permissions: ['item.view', 'item.manage'], section: 'MASTER DATA'),
  _NavItem('Jenis Item', '/app/item-types', Icons.category_outlined, permissions: ['item.view', 'master.manage']),
  _NavItem('Merk Item', '/app/brands', Icons.sell_outlined, permissions: ['item.view', 'master.manage']),
  _NavItem('Satuan', '/app/units', Icons.straighten_outlined, permissions: ['item.view', 'master.manage']),
  _NavItem('Pelanggan', '/app/customers', Icons.people_outline, permissions: ['customer.view', 'customer.manage']),
  _NavItem('Supplier', '/app/suppliers', Icons.store_outlined, permissions: ['supplier.view', 'supplier.manage']),
  _NavItem('Stok', '/app/inventory', Icons.warehouse_outlined, permissions: ['inventory.view'], section: 'PERSEDIAAN'),
  _NavItem('Kartu Stok', '/app/stock-card', Icons.library_books_outlined, permissions: ['stockcard.view', 'inventory.view']),
  _NavItem('Tambah Stok', '/app/stock-in', Icons.add_box_outlined, permissions: ['inventory.adjust']),
  _NavItem('Akuntansi', '/app/accounting', Icons.account_balance_outlined, permissions: ['accounting.view'], section: 'KEUANGAN'),
  _NavItem('Laporan', '/app/reports', Icons.bar_chart_outlined, permissions: ['report.view', 'accounting.view']),
  _NavItem('Pengguna', '/app/users', Icons.manage_accounts_outlined, permissions: ['user.manage', 'role.manage'], section: 'SISTEM'),
  _NavItem('Printer', '/app/printer', Icons.print_outlined, permissions: ['printer.manage']),
  _NavItem('Backup & Restore', '/app/backup', Icons.backup_outlined, permissions: ['backup.manage']),
  _NavItem('Audit Log', '/app/audit', Icons.fact_check_outlined, permissions: ['audit.view']),
  _NavItem('Pengaturan', '/app/settings', Icons.settings_outlined, permissions: ['settings.manage']),
];

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  Timer? _clock;
  int _lowCount = 0;
  bool _collapsed = false;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) { if (mounted) setState(() {}); });
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadLow());
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    ref.read(sessionProvider.notifier).touch();
    if (oldWidget.location != widget.location) _loadLow();
  }

  Future<void> _loadLow() async {
    try {
      final low = await ref.read(inventoryRepoProvider).lowStock();
      if (mounted) setState(() => _lowCount = low.length);
    } catch (_) {}
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  String _pageTitle() {
    for (final item in _navItems) {
      if (widget.location == item.route || widget.location.startsWith('${item.route}/')) return item.label;
    }
    return 'Dashboard';
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final session = s.session;
    if (session == null) return const SizedBox.shrink();
    final isPelanggan = session.user.roleName == Permissions.pelanggan;
    final items = isPelanggan
        ? const [_NavItem('Portal Pelanggan', '/app/portal', Icons.person_outline, permissions: ['portal.view'], section: 'AKUN')]
        : _navItems.where((i) => i.permissions == null || i.permissions!.any(session.can)).toList();
    final now = Dates.now();
    final dark = context.isDark;
    final sidebarW = _collapsed ? 72.0 : 240.0;

    return Scaffold(
      body: Row(children: [
        // ------------------------------------------------------------ SIDEBAR
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: sidebarW,
          color: dark ? const Color(0xFF0B1220) : AppColors.primary,
          child: Column(children: [
            // Header / Logo
            Padding(
              padding: EdgeInsets.fromLTRB(_collapsed ? 12 : 16, 16, _collapsed ? 12 : 14, 12),
              child: Row(children: [
                ClipRRect(borderRadius: BorderRadius.circular(9), child: Image.asset('assets/images/logo.png', width: 36, height: 36, fit: BoxFit.cover)),
                if (!_collapsed) ...[
                  const SizedBox(width: 10),
                  const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('ACAPOS', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: 0.5)),
                    Text('Cashier & Accounting', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 10)),
                  ])),
                ],
              ]),
            ),
            Padding(padding: EdgeInsets.symmetric(horizontal: _collapsed ? 10 : 14), child: Divider(color: Colors.white.withValues(alpha: 0.12), height: 1)),
            // Menu
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(_collapsed ? 8 : 10, 10, _collapsed ? 8 : 10, 14),
                children: [
                  for (final item in items) ...[
                    if (item.section.isNotEmpty && !_collapsed) Padding(
                      padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
                      child: Text(item.section, style: const TextStyle(color: Color(0xFF7C8DA6), fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                    ),
                    _SideItem(item: item, active: widget.location == item.route || (item.route == '/app/sales' && widget.location.startsWith('/app/sales/')), collapsed: _collapsed),
                  ],
                ],
              ),
            ),
            // User profile card at bottom
            Container(
              margin: EdgeInsets.all(_collapsed ? 6 : 10),
              padding: EdgeInsets.all(_collapsed ? 6 : 10),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(10)),
              child: _collapsed
                  ? Center(child: CircleAvatar(radius: 16, backgroundColor: AppColors.warning.withValues(alpha: 0.9), child: Text((session.user.fullName.isNotEmpty ? session.user.fullName : session.user.username).characters.first.toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13))))
                  : Row(children: [
                      CircleAvatar(radius: 16, backgroundColor: AppColors.warning.withValues(alpha: 0.9), child: Text((session.user.fullName.isNotEmpty ? session.user.fullName : session.user.username).characters.first.toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13))),
                      const SizedBox(width: 8),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(session.user.fullName.isNotEmpty ? session.user.fullName : session.user.username, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(session.user.roleName, style: const TextStyle(color: Color(0xFF93C5FD), fontSize: 10.5, fontWeight: FontWeight.w600)),
                      ])),
                    ]),
            ),
          ]),
        ),

        // ------------------------------------------------------------ MAIN AREA
        Expanded(child: Column(children: [
          // Topbar
          Container(
            height: 62,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              color: context.cardBg,
              border: Border(bottom: BorderSide(color: context.cardBorder)),
            ),
            child: Row(children: [
              // Collapse toggle
              IconButton(
                tooltip: _collapsed ? 'Expand sidebar' : 'Collapse sidebar',
                onPressed: () => setState(() => _collapsed = !_collapsed),
                icon: Icon(_collapsed ? Icons.menu_open_rounded : Icons.menu_rounded, size: 20, color: context.mutedColor),
              ),
              const SizedBox(width: 6),
              // Page title + breadcrumb
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(_pageTitle(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
                Text('ACAPOS / ${_pageTitle()}', style: TextStyle(fontSize: 11, color: context.mutedColor)),
              ])),
              // Database aktif
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(8), border: Border.all(color: context.cardBorder)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.storage_rounded, size: 14, color: AppColors.primary),
                  const SizedBox(width: 6),
                  ConstrainedBox(constraints: const BoxConstraints(maxWidth: 180), child: Text(s.database?.name ?? '-', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
                ]),
              ),
              const SizedBox(width: 8),
              if (session.user.roleName == Permissions.kasir || session.can('pos.use'))
                _TopAction(icon: Icons.point_of_sale, label: 'POS', onTap: () => context.go('/app/pos')),
              IconButton(
                tooltip: 'Notifikasi stok',
                onPressed: () => _showLowStock(context),
                icon: Badge(
                  isLabelVisible: _lowCount > 0,
                  label: Text('$_lowCount', style: const TextStyle(fontSize: 9.5)),
                  backgroundColor: AppColors.danger,
                  child: const Icon(Icons.notifications_none_rounded, size: 20),
                ),
              ),
              IconButton(
                tooltip: dark ? 'Mode terang' : 'Mode gelap',
                onPressed: () async {
                  final notifier = ref.read(themeModeProvider.notifier);
                  notifier.toggle();
                  try {
                    await Settings.set(ref.read(appDatabaseProvider).db, 'theme.mode', ref.read(themeModeProvider) == ThemeMode.dark ? 'dark' : 'light', group: 'tampilan');
                  } catch (_) {}
                },
                icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 19),
              ),
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(8)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.schedule, size: 13, color: AppColors.slate),
                  const SizedBox(width: 5),
                  Text('${Dates.display(now)}  ${Dates.time(now)}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
                ]),
              ),
              const SizedBox(width: 8),
              PopupMenuButton<String>(
                tooltip: 'Profil',
                offset: const Offset(0, 46),
                onSelected: (v) => _onProfileAction(context, v),
                itemBuilder: (_) => [
                  PopupMenuItem<String>(
                    enabled: false,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(session.user.fullName.isNotEmpty ? session.user.fullName : session.user.username, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      Text('${session.user.username} · ${session.user.roleName}', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
                    ]),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem(value: 'password', child: ListTile(leading: Icon(Icons.password, size: 18), title: Text('Ubah Password', style: TextStyle(fontSize: 13)), dense: true, contentPadding: EdgeInsets.zero)),
                  const PopupMenuItem(value: 'switch', child: ListTile(leading: Icon(Icons.swap_horiz, size: 18), title: Text('Ganti Database', style: TextStyle(fontSize: 13)), dense: true, contentPadding: EdgeInsets.zero)),
                  const PopupMenuItem(value: 'logout', child: ListTile(leading: Icon(Icons.logout, size: 18, color: AppColors.danger), title: Text('Logout', style: TextStyle(fontSize: 13, color: AppColors.danger)), dense: true, contentPadding: EdgeInsets.zero)),
                ],
                child: Row(children: [
                  CircleAvatar(radius: 15, backgroundColor: AppColors.primary.withValues(alpha: 0.1), child: Text(session.user.username.characters.first.toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primary))),
                  const SizedBox(width: 7),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(session.user.username, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    Text(session.user.roleName, style: TextStyle(fontSize: 10.5, color: context.mutedColor)),
                  ]),
                  const Icon(Icons.arrow_drop_down, size: 18),
                ]),
              ),
            ]),
          ),
          Expanded(child: widget.child),
        ])),
      ]),
    );
  }

  Future<void> _onProfileAction(BuildContext context, String action) async {
    if (action == 'password') {
      context.go('/change-password');
    } else if (action == 'switch') {
      final ok = await showConfirmDialog(context, title: 'Ganti Database', message: 'Sesi Anda akan diakhiri dan koneksi database aktif ditutup. Lanjutkan?', confirmText: 'Ganti Database');
      if (ok) await ref.read(sessionProvider.notifier).switchDatabase();
    } else if (action == 'logout') {
      final ok = await showConfirmDialog(context, title: 'Logout', message: 'Anda yakin ingin keluar dari aplikasi?', confirmText: 'Logout', danger: true);
      if (ok) ref.read(sessionProvider.notifier).logout();
    }
  }

  Future<void> _showLowStock(BuildContext context) async {
    List<Map<String, dynamic>> low = [];
    try { low = await ref.read(inventoryRepoProvider).lowStock(); } catch (_) {}
    if (!context.mounted) return;
    await showAppDialog<void>(
      context: context, title: 'Notifikasi Stok', subtitle: 'Item dengan stok menipis atau habis', width: 580,
      actions: [
        OutlinedButton(onPressed: () { Navigator.of(context).pop(); context.go('/app/inventory'); }, child: const Text('Buka Stok')),
        FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Tutup')),
      ],
      child: low.isEmpty
          ? const EmptyState(icon: Icons.check_circle_outline, title: 'Semua stok aman', message: 'Tidak ada item yang menipis atau habis.')
          : Column(children: low.take(20).map((m) {
              final out = m['is_out'] as bool;
              return ListTile(
                dense: true, contentPadding: EdgeInsets.zero,
                leading: Icon(out ? Icons.error_outline : Icons.warning_amber_rounded, color: out ? AppColors.danger : AppColors.warning),
                title: Text(m['name'].toString(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: Text('${m['code']} · Stok ${Qty.format(m['qty'] as int)} ${m['unit_name']} · Min ${Qty.format(m['min_stock'] as int)}', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
                trailing: StatusChip(status: out ? 'cancelled' : 'pending', label: out ? 'Habis' : 'Menipis', color: out ? AppColors.danger : AppColors.warning),
              );
            }).toList()),
    );
  }
}

class _SideItem extends StatelessWidget {
  const _SideItem({required this.item, required this.active, this.collapsed = false});
  final _NavItem item;
  final bool active;
  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    final c = active ? Colors.white : const Color(0xFFB6C2D4);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: active ? Colors.white.withValues(alpha: 0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          hoverColor: Colors.white.withValues(alpha: 0.07),
          onTap: () => context.go(item.route),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 10, vertical: 9),
            child: Row(mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
              Icon(item.icon, size: 18, color: c),
              if (!collapsed) ...[
                const SizedBox(width: 10),
                Expanded(child: Text(item.label, style: TextStyle(color: c, fontSize: 12.5, fontWeight: active ? FontWeight.w700 : FontWeight.w500), maxLines: 1, overflow: TextOverflow.ellipsis)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

class _TopAction extends StatelessWidget {
  const _TopAction({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(children: [Icon(icon, size: 16, color: AppColors.primary), const SizedBox(width: 5), Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary))]),
      ),
    );
  }
}

/// Halaman ditolak bila pengguna tidak memiliki permission.
class AccessDenied extends StatelessWidget {
  const AccessDenied({super.key});
  @override
  Widget build(BuildContext context) => const Center(child: EmptyState(icon: Icons.lock_outline, title: 'Akses ditolak', message: 'Anda tidak memiliki izin untuk membuka halaman ini.'));
}
