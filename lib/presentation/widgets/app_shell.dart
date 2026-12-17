import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/formatters.dart';
import '../../core/services.dart';
import '../../domain/models.dart';
import 'common.dart';

/// Warna khas gaya desktop ribbon (biru Office).
const Color kRibbonBlue = Color(0xFF0B6EC1);
const Color kRibbonBlueDark = Color(0xFF085A9E);

class _RibbonItem {
  const _RibbonItem(this.label, this.route, this.icon, this.color, {this.permissions});
  final String label, route;
  final IconData icon;
  final Color color;
  final List<String>? permissions;
}

class _RibbonGroup {
  const _RibbonGroup(this.title, this.items);
  final String title;
  final List<_RibbonItem> items;
}

class _RibbonTab {
  const _RibbonTab(this.title, this.groups);
  final String title;
  final List<_RibbonGroup> groups;
}

const _orange = Color(0xFFF59E0B);
const _blue = Color(0xFF2563EB);
const _green = Color(0xFF16A34A);
const _red = Color(0xFFDC2626);
const _purple = Color(0xFF7C3AED);
const _teal = Color(0xFF0D9488);
const _slate = Color(0xFF475569);

const _dashboardItem = _RibbonItem('Menu Utama', '/app/dashboard', Icons.home_rounded, _blue, permissions: ['dashboard.view']);

const _tabs = <_RibbonTab>[
  _RibbonTab('Master Data', [
    _RibbonGroup('Data Item', [
      _RibbonItem('Daftar\nItem', '/app/items', Icons.inventory_2_rounded, _orange, permissions: ['item.view', 'item.manage']),
      _RibbonItem('Kartu\nStok', '/app/stock-card', Icons.fact_check_rounded, _slate, permissions: ['stockcard.view', 'inventory.view']),
    ]),
    _RibbonGroup('Data-data', [
      _RibbonItem('Daftar\nSupplier', '/app/suppliers', Icons.local_shipping_rounded, _blue, permissions: ['supplier.view', 'supplier.manage']),
      _RibbonItem('Daftar\nPelanggan', '/app/customers', Icons.people_alt_rounded, _purple, permissions: ['customer.view', 'customer.manage']),
    ]),
    _RibbonGroup('Data Pendukung', [
      _RibbonItem('Satuan', '/app/units', Icons.straighten_rounded, _teal, permissions: ['item.view', 'master.manage']),
      _RibbonItem('Jenis', '/app/item-types', Icons.category_rounded, _red, permissions: ['item.view', 'master.manage']),
      _RibbonItem('Merek', '/app/brands', Icons.sell_rounded, _green, permissions: ['item.view', 'master.manage']),
    ]),
  ]),
  _RibbonTab('Pembelian', [
    _RibbonGroup('Pesanan', [
      _RibbonItem('Pesanan\nPembelian', '/app/purchase-orders', Icons.assignment_return_rounded, _orange, permissions: ['po.view', 'po.manage']),
    ]),
    _RibbonGroup('Pembelian', [
      _RibbonItem('Daftar\nPembelian', '/app/purchases', Icons.shopping_basket_rounded, _red, permissions: ['purchase.view']),
    ]),
  ]),
  _RibbonTab('Penjualan', [
    _RibbonGroup('Pesanan', [
      _RibbonItem('Pesanan\nPenjualan', '/app/sales-orders', Icons.assignment_rounded, _orange, permissions: ['so.view', 'so.manage']),
    ]),
    _RibbonGroup('Penjualan', [
      _RibbonItem('Daftar\nPenjualan', '/app/sales', Icons.receipt_long_rounded, _red, permissions: ['sales.view', 'sales.view_all']),
      _RibbonItem('Penjualan\nKasir', '/app/pos', Icons.point_of_sale_rounded, _orange, permissions: ['pos.use', 'sales.create']),
    ]),
  ]),
  _RibbonTab('Persediaan', [
    _RibbonGroup('Stok', [
      _RibbonItem('Stok', '/app/inventory', Icons.warehouse_rounded, _teal, permissions: ['inventory.view']),
      _RibbonItem('Kartu\nStok', '/app/stock-card', Icons.fact_check_rounded, _slate, permissions: ['stockcard.view', 'inventory.view']),
      _RibbonItem('Tambah\nStok', '/app/stock-in', Icons.add_box_rounded, _green, permissions: ['inventory.adjust']),
    ]),
  ]),
  _RibbonTab('Akuntansi', [
    _RibbonGroup('Pembukuan', [
      _RibbonItem('Jurnal &\nBuku Besar', '/app/accounting', Icons.account_balance_rounded, _blue, permissions: ['accounting.view']),
    ]),
  ]),
  _RibbonTab('Laporan', [
    _RibbonGroup('Laporan', [
      _RibbonItem('Pusat\nLaporan', '/app/reports', Icons.bar_chart_rounded, _purple, permissions: ['report.view', 'accounting.view']),
    ]),
  ]),
  _RibbonTab('Pengaturan', [
    _RibbonGroup('Umum', [
      _RibbonItem('Pengaturan\nUmum', '/app/settings', Icons.settings_rounded, _slate, permissions: ['settings.manage']),
      _RibbonItem('Pengguna', '/app/users', Icons.manage_accounts_rounded, _blue, permissions: ['user.manage', 'role.manage']),
    ]),
    _RibbonGroup('Perangkat & Data', [
      _RibbonItem('Mini\nPrinter', '/app/printer', Icons.print_rounded, _teal, permissions: ['printer.manage']),
      _RibbonItem('Backup &\nRestore', '/app/backup', Icons.backup_rounded, _green, permissions: ['backup.manage']),
      _RibbonItem('Audit\nLog', '/app/audit', Icons.fact_check_outlined, _red, permissions: ['audit.view']),
    ]),
  ]),
];

const _routeTitles = <String, String>{
  '/app/dashboard': 'Menu Utama',
  '/app/portal': 'Portal Pelanggan',
  '/app/pos': 'Penjualan Kasir',
  '/app/sales': 'Daftar Penjualan',
  '/app/purchases': 'Daftar Pembelian',
  '/app/sales-orders': 'Pesanan Penjualan',
  '/app/purchase-orders': 'Pesanan Pembelian',
  '/app/items': 'Daftar Item',
  '/app/item-types': 'Jenis Item',
  '/app/brands': 'Merek',
  '/app/units': 'Satuan',
  '/app/inventory': 'Stok',
  '/app/stock-card': 'Kartu Stok',
  '/app/stock-in': 'Tambah Stok',
  '/app/customers': 'Daftar Pelanggan',
  '/app/suppliers': 'Daftar Supplier',
  '/app/accounting': 'Akuntansi',
  '/app/reports': 'Laporan',
  '/app/settings': 'Pengaturan',
  '/app/users': 'Pengguna',
  '/app/printer': 'Mini Printer',
  '/app/backup': 'Backup & Restore',
  '/app/audit': 'Audit Log',
};

String _shortcutHint(String route) {
  switch (route) {
    case '/app/pos':
      return '[F2]=Cari Item, [F9]=Bayar, [Enter]=Tambah ke keranjang, [CTRL+Q]=Keluar';
    case '/app/items':
    case '/app/customers':
    case '/app/suppliers':
      return '[F9]=Baru, [F10]=Edit, [CTRL+D]=Hapus, [CTRL+Q]=Keluar';
    default:
      return '[F5]=Muat Ulang, [Tab]=Berpindah, [CTRL+Q]=Keluar';
  }
}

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
  int _ribbonIndex = 0;
  final List<String> _openTabs = [];

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _trackLocation();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadLow());
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    ref.read(sessionProvider.notifier).touch();
    if (oldWidget.location != widget.location) {
      _trackLocation();
      _loadLow();
    }
  }

  void _trackLocation() {
    final loc = widget.location;
    if (_routeTitles.containsKey(loc) && !_openTabs.contains(loc)) {
      _openTabs.add(loc);
    }
    // sinkronkan tab ribbon dengan halaman aktif
    for (var i = 0; i < _tabs.length; i++) {
      if (_tabs[i].groups.any((g) => g.items.any((it) => it.route == loc))) {
        _ribbonIndex = i;
        break;
      }
    }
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

  bool _allowed(_RibbonItem it, SessionUser s) => it.permissions == null || it.permissions!.any(s.can);

  void _closeTab(String route) {
    final idx = _openTabs.indexOf(route);
    if (idx < 0) return;
    setState(() => _openTabs.removeAt(idx));
    if (widget.location == route) {
      if (_openTabs.isEmpty) {
        context.go('/app/dashboard');
      } else {
        context.go(_openTabs[(idx - 1).clamp(0, _openTabs.length - 1)]);
      }
    }
  }

  Future<void> _systemAction(String action) async {
    if (action == 'password') {
      context.go('/change-password');
    } else if (action == 'switch') {
      final ok = await showConfirmDialog(context, title: 'Ganti Database', message: 'Sesi Anda akan diakhiri dan koneksi database aktif ditutup. Lanjutkan?', confirmText: 'Ganti Database');
      if (ok) await ref.read(sessionProvider.notifier).switchDatabase();
    } else if (action == 'logout') {
      final ok = await showConfirmDialog(context, title: 'Logout', message: 'Anda yakin ingin keluar dari aplikasi?', confirmText: 'Logout', danger: true);
      if (ok) ref.read(sessionProvider.notifier).logout();
    } else if (action == 'theme') {
      final notifier = ref.read(themeModeProvider.notifier);
      notifier.toggle();
      try {
        await Settings.set(ref.read(appDatabaseProvider).db, 'theme.mode', ref.read(themeModeProvider) == ThemeMode.dark ? 'dark' : 'light', group: 'tampilan');
      } catch (_) {}
    } else if (action == 'low') {
      _showLowStock();
    }
  }

  Future<void> _showLowStock() async {
    List<Map<String, dynamic>> low = [];
    try {
      low = await ref.read(inventoryRepoProvider).lowStock();
    } catch (_) {}
    if (!mounted) return;
    await showAppDialog<void>(
      context: context,
      title: 'Notifikasi Stok',
      subtitle: 'Item dengan stok menipis atau habis',
      width: 580,
      actions: [
        OutlinedButton(onPressed: () { Navigator.of(context).pop(); context.go('/app/inventory'); }, child: const Text('Buka Stok')),
        FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Tutup')),
      ],
      child: low.isEmpty
          ? const EmptyState(icon: Icons.check_circle_outline, title: 'Semua stok aman', message: 'Tidak ada item yang menipis atau habis.')
          : Column(
              children: low.take(20).map((m) {
                final out = m['is_out'] as bool;
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(out ? Icons.error_outline : Icons.warning_amber_rounded, color: out ? AppColors.danger : AppColors.warning),
                  title: Text(m['name'].toString(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  subtitle: Text('${m['code']} · Stok ${Qty.format(m['qty'] as int)} ${m['unit_name']} · Min ${Qty.format(m['min_stock'] as int)}', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
                  trailing: StatusChip(status: out ? 'cancelled' : 'pending', label: out ? 'Habis' : 'Menipis', color: out ? AppColors.danger : AppColors.warning),
                );
              }).toList(),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final session = s.session;
    if (session == null) return const SizedBox.shrink();
    final isPelanggan = session.user.roleName == Permissions.pelanggan;
    final dark = context.isDark;
    final now = Dates.now();
    final barBg = dark ? const Color(0xFF111A2B) : Colors.white;

    final visibleTabs = <int>[
      for (var i = 0; i < _tabs.length; i++)
        if (!isPelanggan && _tabs[i].groups.any((g) => g.items.any((it) => _allowed(it, session)))) i,
    ];
    if (visibleTabs.isNotEmpty && !visibleTabs.contains(_ribbonIndex)) _ribbonIndex = visibleTabs.first;

    final tabsToShow = _openTabs.where((r) => isPelanggan ? r == '/app/portal' : r != '/app/portal').toList();

    return Scaffold(
      backgroundColor: barBg,
      body: Column(children: [
        // ------------------------------------------------ JUDUL
        Container(
          height: 30,
          color: barBg,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(children: [
            ClipRRect(borderRadius: BorderRadius.circular(4), child: Image.asset('assets/images/logo.png', width: 20, height: 20, fit: BoxFit.cover)),
            const SizedBox(width: 8),
            Expanded(
              child: Center(
                child: Text(
                  'ACAPOS Desktop, Db : ${s.database?.name ?? '-'}, User : ${session.user.username.toUpperCase()}, Role : ${session.user.roleName}, Versi : $kAppVersion',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
                ),
              ),
            ),
          ]),
        ),

        // ------------------------------------------------ TAB RIBBON
        Container(
          height: 28,
          color: barBg,
          child: Row(children: [
            PopupMenuButton<String>(
              tooltip: 'Menu Sistem',
              offset: const Offset(0, 28),
              onSelected: _systemAction,
              itemBuilder: (_) => [
                PopupMenuItem<String>(
                  enabled: false,
                  child: Text('${session.user.fullName.isNotEmpty ? session.user.fullName : session.user.username} · ${session.user.roleName}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'password', child: ListTile(leading: Icon(Icons.password, size: 18), title: Text('Ubah Password', style: TextStyle(fontSize: 13)), dense: true, contentPadding: EdgeInsets.zero)),
                const PopupMenuItem(value: 'switch', child: ListTile(leading: Icon(Icons.swap_horiz, size: 18), title: Text('Ganti Database', style: TextStyle(fontSize: 13)), dense: true, contentPadding: EdgeInsets.zero)),
                PopupMenuItem(value: 'theme', child: ListTile(leading: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, size: 18), title: Text(dark ? 'Mode Terang' : 'Mode Gelap', style: const TextStyle(fontSize: 13)), dense: true, contentPadding: EdgeInsets.zero)),
                const PopupMenuItem(value: 'logout', child: ListTile(leading: Icon(Icons.logout, size: 18, color: AppColors.danger), title: Text('Logout', style: TextStyle(fontSize: 13, color: AppColors.danger)), dense: true, contentPadding: EdgeInsets.zero)),
              ],
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                color: kRibbonBlue,
                alignment: Alignment.center,
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.menu_open_rounded, size: 16, color: Colors.white),
                  SizedBox(width: 6),
                  Text('Sistem', style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600)),
                  Icon(Icons.arrow_drop_down, size: 16, color: Colors.white),
                ]),
              ),
            ),
            if (isPelanggan)
              const Padding(padding: EdgeInsets.only(left: 14), child: Text('Portal Pelanggan', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: kRibbonBlue)))
            else
              for (final i in visibleTabs)
                InkWell(
                  onTap: () => setState(() => _ribbonIndex = i),
                  child: Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      border: _ribbonIndex == i
                          ? Border(top: const BorderSide(color: kRibbonBlue, width: 2), left: BorderSide(color: context.cardBorder), right: BorderSide(color: context.cardBorder))
                          : null,
                    ),
                    child: Text(_tabs[i].title, style: TextStyle(fontSize: 12.5, fontWeight: _ribbonIndex == i ? FontWeight.w700 : FontWeight.w500, color: _ribbonIndex == i ? kRibbonBlue : null)),
                  ),
                ),
            const Spacer(),
            IconButton(
              tooltip: 'Notifikasi stok',
              visualDensity: VisualDensity.compact,
              onPressed: _showLowStock,
              icon: Badge(
                isLabelVisible: _lowCount > 0,
                label: Text('$_lowCount', style: const TextStyle(fontSize: 9)),
                backgroundColor: AppColors.danger,
                child: const Icon(Icons.notifications_none_rounded, size: 19),
              ),
            ),
            const SizedBox(width: 6),
          ]),
        ),

        // ------------------------------------------------ PANEL RIBBON
        Container(
          height: 108,
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF16213A) : const Color(0xFFFAFBFD),
            border: Border(top: BorderSide(color: context.cardBorder), bottom: BorderSide(color: context.cardBorder)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (isPelanggan)
                _ribbonGroup('Akun', const [_RibbonItem('Portal\nSaya', '/app/portal', Icons.person_rounded, _blue)], session)
              else ...[
                _ribbonGroup('Utama', const [_dashboardItem], session),
                if (visibleTabs.contains(_ribbonIndex))
                  for (final g in _tabs[_ribbonIndex].groups) _ribbonGroup(g.title, g.items, session),
              ],
            ]),
          ),
        ),

        // ------------------------------------------------ TAB DOKUMEN
        Container(
          height: 28,
          color: dark ? const Color(0xFF0F1A2E) : const Color(0xFFF1F5F9),
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final r in tabsToShow)
              InkWell(
                onTap: () => context.go(r),
                child: Container(
                  padding: const EdgeInsets.only(left: 12, right: 4),
                  alignment: Alignment.center,
                  color: widget.location == r ? kRibbonBlue : Colors.transparent,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(_routeTitles[r] ?? r, style: TextStyle(fontSize: 12.3, fontWeight: FontWeight.w600, color: widget.location == r ? Colors.white : null)),
                    if (r != '/app/dashboard' && r != '/app/portal')
                      InkWell(
                        onTap: () => _closeTab(r),
                        child: Padding(padding: const EdgeInsets.all(5), child: Icon(Icons.close, size: 13, color: widget.location == r ? Colors.white : context.mutedColor)),
                      )
                    else
                      const SizedBox(width: 8),
                  ]),
                ),
              ),
          ]),
        ),
        Container(height: 3, color: kRibbonBlue),

        // ------------------------------------------------ KONTEN
        Expanded(child: Container(color: Theme.of(context).scaffoldBackgroundColor, child: widget.child)),

        // ------------------------------------------------ STATUS BAR
        Container(
          height: 24,
          color: kRibbonBlue,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(children: [
            Expanded(child: Text(_shortcutHint(widget.location), overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11.5))),
            Text('${Dates.date(now)} ${Dates.time(now)}  [$kAppVersion]', style: const TextStyle(color: Colors.white, fontSize: 11.5)),
          ]),
        ),
      ]),
    );
  }

  Widget _ribbonGroup(String title, List<_RibbonItem> items, SessionUser session) {
    final allowed = items.where((it) => _allowed(it, session)).toList();
    if (allowed.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(border: Border(right: BorderSide(color: context.cardBorder))),
      child: Column(children: [
        Expanded(
          child: Row(children: [
            for (final it in allowed) _RibbonButton(item: it, active: widget.location == it.route, onTap: () => context.go(it.route)),
          ]),
        ),
        Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(title, style: TextStyle(fontSize: 11, color: context.mutedColor))),
      ]),
    );
  }
}

class _RibbonButton extends StatelessWidget {
  const _RibbonButton({required this.item, required this.active, required this.onTap});
  final _RibbonItem item;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        hoverColor: kRibbonBlue.withValues(alpha: 0.10),
        onTap: onTap,
        child: Container(
          width: 76,
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          decoration: BoxDecoration(
            color: active ? kRibbonBlue.withValues(alpha: 0.14) : null,
            border: active ? Border.all(color: kRibbonBlue.withValues(alpha: 0.5)) : null,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(item.icon, size: 28, color: item.color),
            const SizedBox(height: 3),
            Text(item.label, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, height: 1.1)),
          ]),
        ),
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
