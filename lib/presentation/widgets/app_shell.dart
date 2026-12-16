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
  const _NavItem(this.label, this.route, this.icon, {this.permissions, this.group = ''});
  final String label, route, group;
  final IconData icon;
  final List<String>? permissions;
}

const _navItems = <_NavItem>[
  _NavItem('Dashboard', '/app/dashboard', Icons.space_dashboard_outlined, permissions: ['dashboard.view'], group: 'UTAMA'),
  // TRANSAKSI
  _NavItem('Penjualan / POS', '/app/pos', Icons.point_of_sale_outlined, permissions: ['pos.use', 'sales.create'], group: 'TRANSAKSI'),
  _NavItem('Riwayat Penjualan', '/app/sales', Icons.receipt_long_outlined, permissions: ['sales.view', 'sales.view_all']),
  _NavItem('Pembelian', '/app/purchases', Icons.local_shipping_outlined, permissions: ['purchase.view']),
  _NavItem('Pesanan Penjualan', '/app/sales-orders', Icons.assignment_outlined, permissions: ['so.view', 'so.manage']),
  _NavItem('Pesanan Pembelian', '/app/purchase-orders', Icons.assignment_return_outlined, permissions: ['po.view', 'po.manage']),
  // MASTER DATA
  _NavItem('Item', '/app/items', Icons.inventory_2_outlined, permissions: ['item.view', 'item.manage'], group: 'MASTER DATA'),
  _NavItem('Jenis Item', '/app/item-types', Icons.category_outlined, permissions: ['item.view', 'master.manage']),
  _NavItem('Merk Item', '/app/brands', Icons.sell_outlined, permissions: ['item.view', 'master.manage']),
  _NavItem('Satuan', '/app/units', Icons.straighten_outlined, permissions: ['item.view', 'master.manage']),
  _NavItem('Pelanggan', '/app/customers', Icons.people_outline, permissions: ['customer.view', 'customer.manage']),
  _NavItem('Supplier', '/app/suppliers', Icons.store_outlined, permissions: ['supplier.view', 'supplier.manage']),
  // INVENTORY
  _NavItem('Stok', '/app/inventory', Icons.warehouse_outlined, permissions: ['inventory.view'], group: 'INVENTORY'),
  _NavItem('Kartu Stok', '/app/stock-card', Icons.library_books_outlined, permissions: ['stockcard.view', 'inventory.view']),
  _NavItem('Tambah Stok', '/app/stock-in', Icons.add_box_outlined, permissions: ['inventory.adjust']),
  _NavItem('Stok Opname', '/app/opname', Icons.fact_check_outlined, permissions: ['inventory.adjust']),
  // KEUANGAN
  _NavItem('Akuntansi', '/app/accounting', Icons.account_balance_outlined, permissions: ['accounting.view'], group: 'KEUANGAN'),
  _NavItem('Jurnal Umum', '/app/accounting?tab=0', Icons.menu_book_outlined, permissions: ['accounting.view']),
  _NavItem('Buku Besar', '/app/accounting?tab=2', Icons.library_books_outlined, permissions: ['accounting.view']),
  _NavItem('Laporan Keuangan', '/app/accounting?tab=3', Icons.analytics_outlined, permissions: ['accounting.view']),
  // SISTEM
  _NavItem('Laporan', '/app/reports', Icons.bar_chart_outlined, permissions: ['report.view', 'accounting.view'], group: 'SISTEM'),
  _NavItem('Pengguna', '/app/users', Icons.manage_accounts_outlined, permissions: ['user.manage', 'role.manage']),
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadLow();
      _loadSidebarPref();
    });
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    ref.read(sessionProvider.notifier).touch();
    if (oldWidget.location != widget.location) _loadLow();
  }

  Future<void> _loadSidebarPref() async {
    try {
      final value = await Settings.getString(ref.read(appDatabaseProvider).db, 'ui.sidebar', fallback: 'expanded');
      if (mounted) setState(() { _collapsed = value == 'collapsed'; });
    } catch (_) {
      // Preferensi sidebar opsional; abaikan jika database belum siap.
    }
  }

  Future<void> _toggleSidebar() async {
    setState(() => _collapsed = !_collapsed);
    try {
      await Settings.set(ref.read(appDatabaseProvider).db, 'ui.sidebar', _collapsed ? 'collapsed' : 'expanded', group: 'tampilan');
    } catch (_) {}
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

  String get _path {
    final uri = Uri.tryParse(widget.location);
    return uri?.path ?? widget.location;
  }

  _NavItem? _activeItem() {
    for (final item in _navItems) {
      if (item.route.contains('?') && item.route == widget.location) return item;
    }
    for (final item in _navItems) {
      if (item.route.contains('?')) continue;
      if (_path == item.route || _path.startsWith('${item.route}/')) return item;
    }
    return null;
  }

  String _pageTitle() => _activeItem()?.label ?? 'Dashboard';
  String _pageGroup() {
    final item = _activeItem();
    if (item == null || item.group.isEmpty) return 'ACAPOS';
    return item.group;
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final session = s.session;
    if (session == null) return const SizedBox.shrink();
    final isPelanggan = session.user.roleName == Permissions.pelanggan;
    final items = isPelanggan
        ? const [_NavItem('Portal Pelanggan', '/app/portal', Icons.person_outline, permissions: ['portal.view'], group: 'AKUN')]
        : _navItems.where((i) => i.permissions == null || i.permissions!.any(session.can)).toList();
    final now = Dates.now();
    final dark = context.isDark;
    final sidebarW = _collapsed ? 76.0 : 248.0;
    final active = _activeItem();
    final title = _pageTitle();

    return Scaffold(
      body: Row(children: [
        // ------------------------------------------------------------ SIDEBAR
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          width: sidebarW,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: dark
                  ? const [Color(0xFF0E1728), AppColors.sidebarDark]
                  : const [AppColors.sidebar, AppColors.primaryDark],
            ),
            border: Border(right: BorderSide(color: Colors.white.withValues(alpha: 0.04))),
          ),
          child: Column(children: [
            // Header / Logo
            Padding(
              padding: EdgeInsets.fromLTRB(_collapsed ? 16 : 18, 18, _collapsed ? 16 : 14, 16),
              child: _collapsed
                  ? Center(child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.asset('assets/images/logo.png', width: 38, height: 38, fit: BoxFit.cover)))
                  : Row(children: [
                      ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.asset('assets/images/logo.png', width: 40, height: 40, fit: BoxFit.cover)),
                      const SizedBox(width: 11),
                      const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text('ACAPOS', style: TextStyle(color: Colors.white, fontSize: 17.5, fontWeight: FontWeight.w900, letterSpacing: 0.8)),
                        SizedBox(height: 2),
                        Text('Advanced Cashier & Accounting', style: TextStyle(color: Color(0xFF8FA1BE), fontSize: 9.5, letterSpacing: 0.1), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ])),
                    ]),
            ),
            Padding(padding: EdgeInsets.symmetric(horizontal: _collapsed ? 14 : 18), child: Divider(color: Colors.white.withValues(alpha: 0.09), height: 1)),
            // Menu
            Expanded(
              child: Scrollbar(
                thickness: 5,
                radius: const Radius.circular(4),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(_collapsed ? 10 : 12, 12, _collapsed ? 10 : 12, 16),
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (!_collapsed && items[i].group != (i == 0 ? '' : items[i - 1].group)) ...[
                        if (i > 0) const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 4, 10, 7),
                          child: Text(items[i].group, style: const TextStyle(color: AppColors.sidebarMuted, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.25)),
                        ),
                      ],
                      if (_collapsed && i > 0 && items[i].group != items[i - 1].group)
                        Padding(padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 10), child: Divider(color: Colors.white.withValues(alpha: 0.08), height: 1)),
                      _SideItem(
                        item: items[i],
                        active: active?.route == items[i].route,
                        collapsed: _collapsed,
                        onTap: () => context.go(items[i].route),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            // User profile card at bottom
            Container(
              margin: EdgeInsets.all(_collapsed ? 8 : 12),
              padding: EdgeInsets.all(_collapsed ? 6 : 10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.055),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
              ),
              child: _collapsed
                  ? PopupMenuButton<String>(
                      tooltip: session.user.username,
                      offset: const Offset(52, -130),
                      onSelected: (v) => _onProfileAction(context, v),
                      itemBuilder: _profileMenuItems,
                      child: Center(child: _UserAvatar(name: session.user.fullName.isNotEmpty ? session.user.fullName : session.user.username)),
                    )
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        _UserAvatar(name: session.user.fullName.isNotEmpty ? session.user.fullName : session.user.username),
                        const SizedBox(width: 9),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(session.user.fullName.isNotEmpty ? session.user.fullName : session.user.username, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                          Text(session.user.roleName, style: const TextStyle(color: Color(0xFF93C5FD), fontSize: 10.5, fontWeight: FontWeight.w600)),
                        ])),
                        PopupMenuButton<String>(
                          tooltip: 'Profil',
                          offset: const Offset(0, -150),
                          onSelected: (v) => _onProfileAction(context, v),
                          itemBuilder: _profileMenuItems,
                          icon: const Icon(Icons.more_vert_rounded, color: AppColors.sidebarText, size: 18),
                        ),
                      ]),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(7),
                            onTap: () => _onProfileAction(context, 'password'),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(7)),
                              child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                Icon(Icons.manage_accounts_outlined, size: 14, color: AppColors.sidebarText),
                                SizedBox(width: 5),
                                Text('Profil', style: TextStyle(color: AppColors.sidebarText, fontSize: 11, fontWeight: FontWeight.w600)),
                              ]),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Tooltip(
                          message: 'Logout',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(7),
                            onTap: () => _onProfileAction(context, 'logout'),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                              decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(7)),
                              child: const Icon(Icons.logout_rounded, size: 15, color: Color(0xFFFCA5A5)),
                            ),
                          ),
                        ),
                      ]),
                    ]),
            ),
          ]),
        ),

        // ------------------------------------------------------------ MAIN AREA
        Expanded(child: Column(children: [
          // Topbar
          Container(
            height: 64,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: context.cardBg,
              border: Border(bottom: BorderSide(color: context.cardBorder)),
            ),
            child: LayoutBuilder(builder: (ctx, cons) {
              final compact = cons.maxWidth < 1120;
              return Row(children: [
                IconButton(
                  tooltip: _collapsed ? 'Perluas sidebar' : 'Ciutkan sidebar',
                  onPressed: _toggleSidebar,
                  icon: Icon(_collapsed ? Icons.menu_open_rounded : Icons.menu_rounded, size: 21, color: context.mutedColor),
                ),
                const SizedBox(width: 4),
                Container(width: 1, height: 24, color: context.cardBorder),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(title, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, letterSpacing: -0.25)),
                  const SizedBox(height: 1),
                  Row(children: [
                    Text(_pageGroup(), style: TextStyle(fontSize: 10, color: context.mutedColor, fontWeight: FontWeight.w700, letterSpacing: 0.6)),
                    Text('  /  ', style: TextStyle(fontSize: 10, color: context.mutedColor.withValues(alpha: 0.5))),
                    Flexible(child: Text(title, style: TextStyle(fontSize: 10.5, color: context.mutedColor), maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ]),
                ])),
                // Database aktif
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(8), border: Border.all(color: context.cardBorder)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.storage_rounded, size: 14, color: AppColors.primary),
                    const SizedBox(width: 6),
                    ConstrainedBox(constraints: BoxConstraints(maxWidth: compact ? 110 : 170), child: Text(s.database?.name ?? '-', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700))),
                  ]),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Notifikasi stok',
                  onPressed: () => _showLowStock(context),
                  icon: Badge(
                    isLabelVisible: _lowCount > 0,
                    label: Text('$_lowCount', style: const TextStyle(fontSize: 9)),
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
                if (!compact) ...[
                  const SizedBox(width: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(8)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.schedule_rounded, size: 13, color: AppColors.slate),
                      const SizedBox(width: 5),
                      Text('${Dates.display(now)}  ${Dates.time(now)}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
                    ]),
                  ),
                ],
                const SizedBox(width: 8),
                Container(width: 1, height: 24, color: context.cardBorder),
                const SizedBox(width: 6),
                PopupMenuButton<String>(
                  tooltip: 'Profil pengguna',
                  offset: const Offset(0, 48),
                  onSelected: (v) => _onProfileAction(context, v),
                  itemBuilder: _profileMenuItems,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    child: Row(children: [
                      _UserAvatar(name: session.user.username, light: true, size: 15),
                      if (!compact) ...[
                        const SizedBox(width: 8),
                        Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                          Text(session.user.username, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          Text(session.user.roleName, style: TextStyle(fontSize: 10, color: context.mutedColor)),
                        ]),
                      ],
                      const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
                    ]),
                  ),
                ),
              ]);
            }),
          ),
          Expanded(child: widget.child),
        ])),
      ]),
    );
  }

  List<PopupMenuEntry<String>> _profileMenuItems(BuildContext context) {
    final s = ref.read(sessionProvider);
    final session = s.session!;
    return [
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
    ];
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

class _UserAvatar extends StatelessWidget {
  const _UserAvatar({required this.name, this.light = false, this.size = 16});
  final String name;
  final bool light;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    return Container(
      width: size * 2, height: size * 2,
      decoration: BoxDecoration(
        color: light ? AppColors.primary.withValues(alpha: 0.1) : AppColors.warning.withValues(alpha: 0.9),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(initial, style: TextStyle(color: light ? AppColors.primary : Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.82)),
    );
  }
}

class _SideItem extends StatelessWidget {
  const _SideItem({required this.item, required this.active, this.collapsed = false, required this.onTap});
  final _NavItem item;
  final bool active;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = active ? Colors.white : const Color(0xFFB6C2D4);
    final content = Padding(
      padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 10, vertical: 9.5),
      child: Row(mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
        Icon(item.icon, size: 18.5, color: color),
        if (!collapsed) ...[
          const SizedBox(width: 10),
          Expanded(child: Text(item.label, style: TextStyle(color: color, fontSize: 12.5, fontWeight: active ? FontWeight.w700 : FontWeight.w500, letterSpacing: active ? 0.05 : 0), maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (active) Container(width: 6, height: 6, decoration: const BoxDecoration(color: Color(0xFF93C5FD), shape: BoxShape.circle)),
        ],
      ]),
    );
    final tile = Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: active ? Colors.white.withValues(alpha: 0.13) : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          hoverColor: Colors.white.withValues(alpha: 0.07),
          onTap: onTap,
          child: Stack(children: [
            content,
            if (active)
              Positioned(left: 0, top: 8, bottom: 8, child: Container(width: 3, decoration: BoxDecoration(color: const Color(0xFF8FA8FF), borderRadius: BorderRadius.circular(2)))),
          ]),
        ),
      ),
    );
    return collapsed ? Tooltip(message: item.label, child: tile) : tile;
  }
}

/// Halaman ditolak bila pengguna tidak memiliki permission.
class AccessDenied extends StatelessWidget {
  const AccessDenied({super.key});
  @override
  Widget build(BuildContext context) => const Center(child: EmptyState(icon: Icons.lock_outline, title: 'Akses ditolak', message: 'Anda tidak memiliki izin untuk membuka halaman ini.'));
}
