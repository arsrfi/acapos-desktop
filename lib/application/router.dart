import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/constants.dart';
import '../presentation/pages/accounting_pages.dart';
import '../presentation/pages/contacts_pages.dart';
import '../presentation/pages/dashboard_page.dart';
import '../presentation/pages/database_manager_page.dart';
import '../presentation/pages/inventory_pages.dart';
import '../presentation/pages/items_pages.dart';
import '../presentation/pages/login_page.dart';
import '../presentation/pages/orders_pages.dart';
import '../presentation/pages/pos_page.dart';
import '../presentation/pages/portal_page.dart';
import '../presentation/pages/purchases_page.dart';
import '../presentation/pages/reports_page.dart';
import '../presentation/pages/sales_page.dart';
import '../presentation/pages/settings_pages.dart';
import '../presentation/widgets/app_shell.dart';
import 'providers.dart';

GoRouter buildRouter(Ref ref, Listenable refresh) {
  return GoRouter(
    initialLocation: '/databases',
    refreshListenable: refresh,
    redirect: (context, state) {
      final s = ref.read(sessionProvider);
      final loc = state.matchedLocation;
      final loggedIn = s.loggedIn;
      final isPelanggan = s.session?.user.roleName == Permissions.pelanggan;
      final home = isPelanggan ? '/app/portal' : '/app/dashboard';
      if (!loggedIn) {
        if (s.database == null) return loc == '/databases' ? null : '/databases';
        return loc == '/login' ? null : '/login';
      }
      if (s.mustChangePassword) return loc == '/change-password' ? null : '/change-password';
      if (loc == '/change-password') return null;
      if (loc == '/login' || loc == '/' || loc == '/app') return home;
      if (loc == '/databases') return null;
      if (!loc.startsWith('/app')) return home;
      if (isPelanggan && loc != '/app/portal') return '/app/portal';
      return null;
    },
    routes: [
      GoRoute(path: '/databases', builder: (context, state) => const DatabaseManagerPage()),
      GoRoute(path: '/login', builder: (context, state) => const LoginPage()),
      GoRoute(path: '/change-password', builder: (context, state) => const ChangePasswordPage()),
      ShellRoute(
        builder: (context, state, child) => AppShell(location: state.uri.toString(), child: child),
        routes: [
          GoRoute(path: '/app/dashboard', builder: (c, s) => const DashboardPage()),
          GoRoute(path: '/app/portal', builder: (c, s) => const CustomerPortalPage()),
          GoRoute(path: '/app/pos', builder: (c, s) => const PosPage()),
          GoRoute(path: '/app/sales', builder: (c, s) => const SalesPage()),
          GoRoute(path: '/app/purchases', builder: (c, s) => const PurchasesPage()),
          GoRoute(path: '/app/sales-orders', builder: (c, s) => const SalesOrdersPage()),
          GoRoute(path: '/app/purchase-orders', builder: (c, s) => const PurchaseOrdersPage()),
          GoRoute(path: '/app/items', builder: (c, s) => const ItemsPage()),
          GoRoute(path: '/app/item-types', builder: (c, s) => const ItemTypesPage()),
          GoRoute(path: '/app/brands', builder: (c, s) => const BrandsPage()),
          GoRoute(path: '/app/units', builder: (c, s) => const UnitsPage()),
          GoRoute(path: '/app/inventory', builder: (c, s) => const InventoryPage()),
          GoRoute(path: '/app/stock-card', builder: (c, s) => const StockCardPage()),
          GoRoute(path: '/app/stock-in', builder: (c, s) => const StockInPage()),
          GoRoute(path: '/app/opname', builder: (c, s) => const StockInPage(initialType: AdjustmentTypes.opname)),
          GoRoute(path: '/app/customers', builder: (c, s) => const CustomersPage()),
          GoRoute(path: '/app/suppliers', builder: (c, s) => const SuppliersPage()),
          GoRoute(path: '/app/accounting', builder: (c, s) {
            final tab = int.tryParse(s.uri.queryParameters['tab'] ?? '') ?? 0;
            return AccountingPage(initialTab: tab.clamp(0, 3));
          }),
          GoRoute(path: '/app/reports', builder: (c, s) => const ReportsPage()),
          GoRoute(path: '/app/settings', builder: (c, s) => const SettingsPage(initialSection: 'company')),
          GoRoute(path: '/app/users', builder: (c, s) => const SettingsPage(initialSection: 'users')),
          GoRoute(path: '/app/printer', builder: (c, s) => const SettingsPage(initialSection: 'printer')),
          GoRoute(path: '/app/backup', builder: (c, s) => const SettingsPage(initialSection: 'backup')),
          GoRoute(path: '/app/audit', builder: (c, s) => const SettingsPage(initialSection: 'audit')),
        ],
      ),
    ],
  );
}
