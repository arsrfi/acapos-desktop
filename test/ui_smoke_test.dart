import 'dart:io';

import 'package:acapos/app.dart';
import 'package:acapos/application/providers.dart';
import 'package:acapos/core/app_paths.dart';
import 'package:acapos/core/constants.dart';
import 'package:acapos/data/accounting_repository.dart';
import 'package:acapos/data/master_repository.dart';
import 'package:acapos/domain/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  testWidgets('Seluruh rute UI ACAPOS (Superadmin & Portal Pelanggan) termuat tanpa error', (tester) async {
    sqfliteFfiInit();
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final temp = Directory.systemTemp.createTempSync('acapos_ui_test_');
    final paths = AppPaths(temp.path);
    await tester.runAsync(() => paths.ensureBase());

    final container = ProviderContainer(
      overrides: [appPathsProvider.overrideWithValue(paths)],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AcaposApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // 1. Halaman awal adalah Database Manager
    expect(find.textContaining('Database'), findsWidgets);

    // 2. Buat database baru, pilih, login admin/admin, dan ganti password default
    late DatabaseInfo dbInfo;
    await tester.runAsync(() async {
      dbInfo = await container.read(databaseManagerProvider).createDatabase('Cabang Utama');
      await container.read(sessionProvider.notifier).selectDatabase(dbInfo);
    });
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('Masuk ke ACAPOS'), findsOneWidget);

    await tester.runAsync(() async {
      await container.read(sessionProvider.notifier).login('admin', 'admin');
    });
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('Ganti Password Default'), findsOneWidget);

    await tester.runAsync(() async {
      await container.read(sessionProvider.notifier).changeOwnPassword('admin', 'admin123');
      // Seed sedikit data transaksi, pesanan, jurnal manual, dan akun pelanggan
      final actor = container.read(sessionProvider).session!;
      final master = container.read(masterRepoProvider);
      final orders = container.read(orderRepoProvider);
      final accounting = container.read(accountingRepoProvider);
      final auth = container.read(authRepoProvider);

      final types = await master.listItemTypes();
      final units = await master.listUnits();
      final itemId = await master.saveItem(
        ItemInput(
          code: 'ITM-UI-01',
          name: 'Kopi Susu Signature',
          itemTypeId: types.first['id'] as int,
          unitId: units.first['id'] as int,
          buyPrice: 1200000,
          sellPrice: 2200000,
          minStock: 5,
        ),
        actor,
      );
      final custId = await master.saveCustomer(
        CustomerInput(code: 'CUST-UI', name: 'Pelanggan Portal', creditLimit: 50000000),
        actor,
      );
      final supId = await master.saveSupplier(
        SupplierInput(code: 'SUP-UI', name: 'Supplier Kopi Nusantara'),
        actor,
      );
      await orders.saveSalesOrder(
        req: OrderRequest(
          partnerId: custId,
          lines: [OrderLineRequest(itemId: itemId, unitId: units.first['id'] as int, qty: 3, price: 2200000)],
        ),
        actor: actor,
      );
      await orders.savePurchaseOrder(
        req: OrderRequest(
          partnerId: supId,
          lines: [OrderLineRequest(itemId: itemId, unitId: units.first['id'] as int, qty: 10, price: 1200000)],
        ),
        actor: actor,
      );
      final accs = await accounting.accounts(activeOnly: true);
      final cashAcc = accs.firstWhere((a) => a['code'] == AccountCodes.cash)['id'] as int;
      final capAcc = accs.firstWhere((a) => a['code'] == AccountCodes.capital)['id'] as int;
      await accounting.postManual(
        date: '2026-12-16 09:00:00',
        reference: 'MEMO-01',
        description: 'Setoran modal awal kasir',
        lines: [
          JournalLineInput(accountId: cashAcc, debit: 50000000, description: 'Setoran kas'),
          JournalLineInput(accountId: capAcc, credit: 50000000, description: 'Modal toko'),
        ],
        actor: actor,
      );
      final roles = await auth.listRoles();
      final pelangganRoleId = roles.firstWhere((r) => r['name'] == Permissions.pelanggan)['id'] as int;
      await auth.saveUser(
        username: 'pelanggan1',
        fullName: 'Pelanggan Portal',
        roleId: pelangganRoleId,
        password: 'password123',
        customerId: custId,
        actor: actor,
      );
    });
    await tester.pump(const Duration(milliseconds: 200));

    // 3. Kunjungi seluruh rute Superadmin dan pastikan tidak ada exception Flutter
    final router = container.read(routerProvider);
    const routes = [
      '/app/dashboard',
      '/app/pos',
      '/app/sales',
      '/app/purchases',
      '/app/sales-orders',
      '/app/purchase-orders',
      '/app/items',
      '/app/item-types',
      '/app/brands',
      '/app/units',
      '/app/inventory',
      '/app/stock-card',
      '/app/stock-in',
      '/app/opname',
      '/app/customers',
      '/app/suppliers',
      '/app/accounting',
      '/app/accounting?tab=0',
      '/app/accounting?tab=2',
      '/app/accounting?tab=3',
      '/app/reports',
      '/app/users',
      '/app/printer',
      '/app/backup',
      '/app/audit',
      '/app/settings',
    ];

    final prevOnError = FlutterError.onError;
    FlutterError.onError = (d) {
      debugPrint('FLUTTERERR ${d.exceptionAsString()} ${d.informationCollector?.call().map((e) => e.toStringDeep()).join(' | ') ?? ''}');
      prevOnError?.call(d);
    };
    addTearDown(() => FlutterError.onError = prevOnError);
    for (final route in routes) {
      router.go(route);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.takeException(), isNull, reason: 'Exception pada rute $route');
    }

    // 3b. Pastikan layout utama aman pada resolusi minimum 1366x768.
    tester.view.physicalSize = const Size(1366, 768);
    await tester.pump(const Duration(milliseconds: 120));
    const compactRoutes = [
      '/app/dashboard',
      '/app/pos',
      '/app/items',
      '/app/inventory',
      '/app/accounting?tab=3',
      '/app/reports',
      '/app/settings',
    ];
    for (final route in compactRoutes) {
      router.go(route);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.takeException(), isNull, reason: 'Overflow/exception pada resolusi 1366x768 rute $route');
    }
    tester.view.physicalSize = const Size(1440, 900);
    await tester.pump(const Duration(milliseconds: 120));

    // 4. Uji login & tampilan Portal Pelanggan
    container.read(sessionProvider.notifier).logout();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() async {
      await container.read(sessionProvider.notifier).login('pelanggan1', 'password123');
      await container.read(sessionProvider.notifier).changeOwnPassword('password123', 'pelangganBaru1');
    });
    await tester.pump(const Duration(milliseconds: 150));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.textContaining('Portal Pelanggan'), findsWidgets);
    expect(tester.takeException(), isNull);

    // 5. Bersihkan koneksi & timer
    await tester.runAsync(() async {
      await container.read(sessionProvider.notifier).switchDatabase();
    });
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.runAsync(() async {
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
    });
  });
}

