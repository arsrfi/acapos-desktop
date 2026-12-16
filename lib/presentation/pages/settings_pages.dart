import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/export_service.dart';
import '../../core/formatters.dart';
import '../../core/printer_service.dart';
import '../../core/services.dart';
import '../../data/database_manager.dart';
import '../../data/master_repository.dart' show AppPathsLike;
import '../../domain/models.dart';
import '../widgets/app_shell.dart';
import '../widgets/common.dart';
import '../widgets/receipt_dialog.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, this.initialSection = 'company'});
  final String initialSection;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  late String _section = widget.initialSection;

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSection != widget.initialSection) {
      setState(() => _section = widget.initialSection);
    }
  }

  bool _canAccess(SessionState s, String sec) {
    return switch (sec) {
      'company' => s.can('settings.manage'),
      'users' => s.can('user.manage') || s.can('role.manage'),
      'printer' => s.can('printer.manage'),
      'backup' => s.can('backup.manage'),
      'audit' => s.can('audit.view'),
      _ => false,
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    const tabs = [
      ('company', 'Perusahaan, Transaksi & Stok', Icons.settings_outlined),
      ('users', 'Pengguna, Role & Permission', Icons.manage_accounts_outlined),
      ('printer', 'Mini Printer / Thermal', Icons.print_outlined),
      ('backup', 'Backup & Restore', Icons.backup_outlined),
      ('audit', 'Audit Log & Keamanan', Icons.fact_check_outlined),
    ];
    final available = tabs.where((t) => _canAccess(s, t.$1)).toList();
    if (available.isEmpty) return const AccessDenied();
    if (!_canAccess(s, _section)) {
      return const AccessDenied();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in available)
            Material(
              color: _section == t.$1 ? AppColors.primary : context.cardBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
                side: BorderSide(color: _section == t.$1 ? AppColors.primary : context.cardBorder),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(9),
                onTap: () => setState(() => _section = t.$1),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(t.$3, size: 17, color: _section == t.$1 ? Colors.white : context.mutedColor),
                    const SizedBox(width: 7),
                    Text(t.$2, style: TextStyle(fontSize: 12.6, fontWeight: FontWeight.w700, color: _section == t.$1 ? Colors.white : null)),
                  ]),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 12),
        Expanded(
          child: switch (_section) {
            'users' => const _UsersAndPermissionsSection(),
            'printer' => const _PrinterSettingsSection(),
            'backup' => const _BackupRestoreSection(),
            'audit' => const _AuditLogSection(),
            _ => const _GeneralSettingsSection(),
          },
        ),
      ]),
    );
  }
}

// ====================================================================== SECTION A: PERUSAHAAN, TRANSAKSI, STOK, DATABASE
class _GeneralSettingsSection extends ConsumerStatefulWidget {
  const _GeneralSettingsSection();

  @override
  ConsumerState<_GeneralSettingsSection> createState() => _GeneralSettingsSectionState();
}

class _GeneralSettingsSectionState extends ConsumerState<_GeneralSettingsSection> {
  final _companyName = TextEditingController();
  final _companyAddress = TextEditingController();
  final _companyPhone = TextEditingController();
  final _companyEmail = TextEditingController();
  final _companyNpwp = TextEditingController();
  final _companyWebsite = TextEditingController();
  final _receiptFooter = TextEditingController();

  final _fmtSale = TextEditingController();
  final _fmtPurchase = TextEditingController();
  final _fmtSo = TextEditingController();
  final _fmtPo = TextEditingController();
  final _fmtJournal = TextEditingController();
  final _fmtReturn = TextEditingController();
  final _fmtPayment = TextEditingController();
  final _fmtAdj = TextEditingController();
  final _fmtOpname = TextEditingController();

  final _taxPct = TextEditingController();
  final _discPct = TextEditingController();
  final _currency = TextEditingController();
  final _decimals = TextEditingController();
  final _minStockDefault = TextEditingController();
  final _sessionTimeout = TextEditingController();
  final _maxLoginAttempts = TextEditingController();

  String _periodReset = 'daily';
  String _costing = 'average';
  bool _allowNegativeStock = false;
  bool _lowStockAlert = true;
  String _logoRel = '';
  int _dbSizeBytes = 0;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    for (final c in [
      _companyName, _companyAddress, _companyPhone, _companyEmail, _companyNpwp,
      _companyWebsite, _receiptFooter, _fmtSale, _fmtPurchase, _fmtSo, _fmtPo,
      _fmtJournal, _fmtReturn, _fmtPayment, _fmtAdj, _fmtOpname, _taxPct,
      _discPct, _currency, _decimals, _minStockDefault, _sessionTimeout, _maxLoginAttempts,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final db = ref.read(appDatabaseProvider).db;
      final all = await Settings.all(db);
      String g(String k, [String fb = '']) => all[k] ?? fb;

      _companyName.text = g('company.name', kAppName);
      _companyAddress.text = g('company.address');
      _companyPhone.text = g('company.phone');
      _companyEmail.text = g('company.email');
      _companyNpwp.text = g('company.npwp');
      _companyWebsite.text = g('company.website');
      _receiptFooter.text = g('company.receipt_footer', 'Terima kasih telah berbelanja');
      _logoRel = g('company.logo');

      _fmtSale.text = g('format.sale', 'INV-{yyyyMMdd}-{seq:4}');
      _fmtPurchase.text = g('format.purchase', 'PUR-{yyyyMMdd}-{seq:4}');
      _fmtSo.text = g('format.so', 'SO-{yyyyMMdd}-{seq:4}');
      _fmtPo.text = g('format.po', 'PO-{yyyyMMdd}-{seq:4}');
      _fmtJournal.text = g('format.journal', 'JRN-{yyyyMMdd}-{seq:4}');
      _fmtReturn.text = g('format.return', 'RTR-{yyyyMMdd}-{seq:4}');
      _fmtPayment.text = g('format.payment', 'PAY-{yyyyMMdd}-{seq:4}');
      _fmtAdj.text = g('format.adjustment', 'ADJ-{yyyyMMdd}-{seq:4}');
      _fmtOpname.text = g('format.opname', 'OPN-{yyyyMMdd}-{seq:4}');
      _periodReset = g('period.reset', 'daily');

      final taxBp = int.tryParse(g('tax.default_rate', '0')) ?? 0;
      _taxPct.text = (taxBp / 100).toStringAsFixed(taxBp % 100 == 0 ? 0 : 2);
      _discPct.text = g('discount.default_percent', '0');
      _currency.text = g('currency', 'Rp');
      _decimals.text = g('decimal_places', '0');

      _allowNegativeStock = g('stock.allow_negative', '0') == '1';
      _costing = g('stock.costing', 'average');
      _minStockDefault.text = g('stock.min_default', '0');
      _lowStockAlert = g('stock.low_stock_alert', '1') == '1';

      _sessionTimeout.text = g('session.timeout_minutes', '30');
      _maxLoginAttempts.text = g('login.max_attempts', '5');

      final dbPath = ref.read(sessionProvider).database?.path;
      if (dbPath != null && await File(dbPath).exists()) {
        _dbSizeBytes = await File(dbPath).length();
      }
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppSnack(context, errorText(e), error: true);
      }
    }
  }

  Future<void> _pickLogo() async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: false);
      if (res == null || res.files.isEmpty || res.files.first.path == null) return;
      final dbId = ref.read(sessionProvider).database?.id ?? '';
      final paths = ref.read(appPathsProvider);
      final rel = await ref.read(masterRepoProvider).storeImage(
            AppPathsLike(paths.imagesDir(dbId)),
            res.files.first.path!,
            'company',
            'logo',
          );
      if (mounted) setState(() => _logoRel = rel);
    } catch (e) {
      if (mounted) showAppSnack(context, 'Gagal mengunggah logo: ${errorText(e)}', error: true);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    await runGuarded(context, () async {
      final appDb = ref.read(appDatabaseProvider);
      final actor = ref.read(sessionProvider).session!;
      final taxBp = ((double.tryParse(_taxPct.text.replaceAll(',', '.')) ?? 0) * 100).round().clamp(0, 10000);
      final timeout = (int.tryParse(_sessionTimeout.text.trim()) ?? 30).clamp(0, 1440);
      final maxAttempts = (int.tryParse(_maxLoginAttempts.text.trim()) ?? 5).clamp(2, 20);
      final decimals = (int.tryParse(_decimals.text.trim()) ?? 0).clamp(0, 2);

      await appDb.transaction((tx) async {
        final pairs = <String, (String, String)>{
          'company.name': (_companyName.text.trim().isEmpty ? kAppName : _companyName.text.trim(), 'perusahaan'),
          'company.address': (_companyAddress.text.trim(), 'perusahaan'),
          'company.phone': (_companyPhone.text.trim(), 'perusahaan'),
          'company.email': (_companyEmail.text.trim(), 'perusahaan'),
          'company.npwp': (_companyNpwp.text.trim(), 'perusahaan'),
          'company.website': (_companyWebsite.text.trim(), 'perusahaan'),
          'company.receipt_footer': (_receiptFooter.text.trim(), 'perusahaan'),
          'company.logo': (_logoRel, 'perusahaan'),
          'format.sale': (_fmtSale.text.trim().isEmpty ? 'INV-{yyyyMMdd}-{seq:4}' : _fmtSale.text.trim(), 'transaksi'),
          'format.purchase': (_fmtPurchase.text.trim().isEmpty ? 'PUR-{yyyyMMdd}-{seq:4}' : _fmtPurchase.text.trim(), 'transaksi'),
          'format.so': (_fmtSo.text.trim().isEmpty ? 'SO-{yyyyMMdd}-{seq:4}' : _fmtSo.text.trim(), 'transaksi'),
          'format.po': (_fmtPo.text.trim().isEmpty ? 'PO-{yyyyMMdd}-{seq:4}' : _fmtPo.text.trim(), 'transaksi'),
          'format.journal': (_fmtJournal.text.trim().isEmpty ? 'JRN-{yyyyMMdd}-{seq:4}' : _fmtJournal.text.trim(), 'transaksi'),
          'format.return': (_fmtReturn.text.trim().isEmpty ? 'RTR-{yyyyMMdd}-{seq:4}' : _fmtReturn.text.trim(), 'transaksi'),
          'format.payment': (_fmtPayment.text.trim().isEmpty ? 'PAY-{yyyyMMdd}-{seq:4}' : _fmtPayment.text.trim(), 'transaksi'),
          'format.adjustment': (_fmtAdj.text.trim().isEmpty ? 'ADJ-{yyyyMMdd}-{seq:4}' : _fmtAdj.text.trim(), 'transaksi'),
          'format.opname': (_fmtOpname.text.trim().isEmpty ? 'OPN-{yyyyMMdd}-{seq:4}' : _fmtOpname.text.trim(), 'transaksi'),
          'period.reset': (_periodReset, 'transaksi'),
          'tax.default_rate': ('$taxBp', 'transaksi'),
          'discount.default_percent': (_discPct.text.trim().isEmpty ? '0' : _discPct.text.trim(), 'transaksi'),
          'currency': (_currency.text.trim().isEmpty ? 'Rp' : _currency.text.trim(), 'transaksi'),
          'decimal_places': ('$decimals', 'transaksi'),
          'stock.allow_negative': (_allowNegativeStock ? '1' : '0', 'stok'),
          'stock.costing': (_costing, 'stok'),
          'stock.min_default': ('${int.tryParse(_minStockDefault.text.trim()) ?? 0}', 'stok'),
          'stock.low_stock_alert': (_lowStockAlert ? '1' : '0', 'stok'),
          'session.timeout_minutes': ('$timeout', 'keamanan'),
          'login.max_attempts': ('$maxAttempts', 'keamanan'),
        };
        for (final e in pairs.entries) {
          await Settings.set(tx, e.key, e.value.$1, group: e.value.$2);
        }
        await AuditLogger.log(
          tx,
          userId: actor.user.id,
          username: actor.user.username,
          action: 'settings.updated',
          module: 'settings',
          reference: 'system_settings',
          after: {'company': _companyName.text.trim(), 'allow_negative': _allowNegativeStock, 'tax_bp': taxBp},
        );
      });
    }, success: 'Pengaturan berhasil disimpan.');
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _runIntegrityCheck() async {
    await runGuarded(context, () async {
      final res = await ref.read(appDatabaseProvider).integrityCheck();
      if (!mounted) return;
      final ok = res.trim().toLowerCase() == 'ok';
      showAppSnack(context, ok ? 'SQLite Integrity Check: OK (Database sehat & konsisten).' : 'Hasil Integrity Check: $res', error: !ok);
    });
  }

  Widget _formatField(String label, TextEditingController ctrl) {
    final sample = NumberService.render(ctrl.text.trim().isEmpty ? 'DOC-{yyyyMMdd}-{seq:4}' : ctrl.text.trim(), Dates.now(), 1);
    return LabeledField(
      label: label,
      hint: 'Contoh: $sample',
      child: TextField(controller: ctrl, onChanged: (_) => setState(() {})),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final s = ref.watch(sessionProvider);
    final dbInfo = s.database;
    final paths = ref.watch(appPathsProvider);
    final logoAbs = _logoRel.isEmpty ? '' : resolveItemImage(paths, dbInfo?.id ?? '', _logoRel);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(
        title: 'Pengaturan Sistem',
        subtitle: 'Konfigurasi profil perusahaan, format nomor transaksi otomatis, kebijakan persediaan, keamanan sesi, dan database aktif.',
        actions: [
          OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh, size: 17), label: const Text('Muat Ulang')),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.save_outlined, size: 18),
            label: Text(_saving ? 'Menyimpan...' : 'Simpan Semua Pengaturan'),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Expanded(
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // A. Perusahaan
            AppCard(
              title: 'A. Pengaturan Perusahaan',
              subtitle: 'Ditampilkan pada struk penjualan, faktur pembelian, dan kop laporan PDF.',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 78,
                      height: 78,
                      color: context.softBg,
                      child: logoAbs.isNotEmpty && File(logoAbs).existsSync()
                          ? Image.file(File(logoAbs), fit: BoxFit.contain)
                          : Image.asset('assets/images/logo.png', fit: BoxFit.contain),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Logo Perusahaan & Struk', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                      Text('Disimpan lokal pada folder data client saat ini (termasuk dalam arsip backup).', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, children: [
                        OutlinedButton.icon(onPressed: _pickLogo, icon: const Icon(Icons.upload_outlined, size: 16), label: const Text('Unggah Logo')),
                        if (_logoRel.isNotEmpty)
                          TextButton(
                            onPressed: () => setState(() => _logoRel = ''),
                            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                            child: const Text('Gunakan Logo Default ACAPOS'),
                          ),
                      ]),
                    ]),
                  ),
                ]),
                const SizedBox(height: 14),
                TwoCol(children: [
                  LabeledField(label: 'Nama Perusahaan / Toko', required: true, child: TextField(controller: _companyName)),
                  LabeledField(label: 'Nomor Telepon', child: TextField(controller: _companyPhone)),
                  LabeledField(label: 'Email', child: TextField(controller: _companyEmail)),
                  LabeledField(label: 'NPWP', child: TextField(controller: _companyNpwp)),
                  LabeledField(label: 'Website', child: TextField(controller: _companyWebsite)),
                  LabeledField(label: 'Footer Struk Tambahan', child: TextField(controller: _receiptFooter)),
                  LabeledField(label: 'Alamat Lengkap', child: TextField(controller: _companyAddress, maxLines: 2)),
                  LabeledField(
                    label: 'Tema Tampilan Aplikasi',
                    child: Row(children: [
                      ChoiceChip(
                        label: const Text('Light Mode'),
                        selected: ref.watch(themeModeProvider) != ThemeMode.dark,
                        onSelected: (_) async {
                          ref.read(themeModeProvider.notifier).setMode(ThemeMode.light);
                          await Settings.set(ref.read(appDatabaseProvider).db, 'theme.mode', 'light', group: 'tampilan');
                        },
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('Dark Mode'),
                        selected: ref.watch(themeModeProvider) == ThemeMode.dark,
                        onSelected: (_) async {
                          ref.read(themeModeProvider.notifier).setMode(ThemeMode.dark);
                          await Settings.set(ref.read(appDatabaseProvider).db, 'theme.mode', 'dark', group: 'tampilan');
                        },
                      ),
                    ]),
                  ),
                ]),
              ]),
            ),
            const SizedBox(height: 12),

            // B. Transaksi
            AppCard(
              title: 'B. Pengaturan Transaksi & Penomoran Otomatis',
              subtitle: 'Token yang didukung: {yyyyMMdd}, {yyyyMM}, {yyyy}, {MM}, {dd}, {seq:4}. Dijamin unik dalam transaksi SQLite.',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                TwoCol(children: [
                  _formatField('Format Nomor Penjualan', _fmtSale),
                  _formatField('Format Nomor Pembelian', _fmtPurchase),
                  _formatField('Format Nomor Sales Order', _fmtSo),
                  _formatField('Format Nomor Purchase Order', _fmtPo),
                  _formatField('Format Nomor Jurnal Akuntansi', _fmtJournal),
                  _formatField('Format Nomor Retur', _fmtReturn),
                  _formatField('Format Nomor Pembayaran', _fmtPayment),
                  _formatField('Format Nomor Penyesuaian Stok', _fmtAdj),
                  _formatField('Format Nomor Stok Opname', _fmtOpname),
                  LabeledField(
                    label: 'Reset Nomor Urut Berdasarkan Periode',
                    child: DropdownButtonFormField<String>(
                      initialValue: _periodReset,
                      isExpanded: true,
                      isDense: true,
                      items: const [
                        DropdownMenuItem(value: 'daily', child: Text('Harian (yyyyMMdd)', style: TextStyle(fontSize: 13))),
                        DropdownMenuItem(value: 'monthly', child: Text('Bulanan (yyyyMM)', style: TextStyle(fontSize: 13))),
                        DropdownMenuItem(value: 'yearly', child: Text('Tahunan (yyyy)', style: TextStyle(fontSize: 13))),
                        DropdownMenuItem(value: 'never', child: Text('Tidak pernah di-reset', style: TextStyle(fontSize: 13))),
                      ],
                      onChanged: (v) => setState(() => _periodReset = v ?? _periodReset),
                    ),
                  ),
                  LabeledField(label: 'Pajak Default Penjualan (%)', child: TextField(controller: _taxPct, keyboardType: const TextInputType.numberWithOptions(decimal: true))),
                  LabeledField(label: 'Diskon Default (%)', child: TextField(controller: _discPct, keyboardType: const TextInputType.numberWithOptions(decimal: true))),
                  LabeledField(label: 'Simbol Mata Uang', child: TextField(controller: _currency)),
                  LabeledField(label: 'Jumlah Desimal Tampilan (0-2)', child: TextField(controller: _decimals, keyboardType: TextInputType.number)),
                ]),
              ]),
            ),
            const SizedBox(height: 12),

            // C. Stok & Keamanan
            AppCard(
              title: 'C. Pengaturan Stok & Keamanan Sesi',
              subtitle: 'Pengendalian stok minus, metode penilaian persediaan, dan batas keamanan login.',
              child: TwoCol(children: [
                LabeledField(
                  label: 'Izinkan Stok Minus',
                  hint: 'Default: Nonaktif (menolak penjualan jika stok tidak cukup)',
                  child: Row(children: [
                    Switch(value: _allowNegativeStock, onChanged: (v) => setState(() => _allowNegativeStock = v)),
                    const SizedBox(width: 6),
                    Text(_allowNegativeStock ? 'Diizinkan (Stok dapat bernilai negatif)' : 'Ditolak (Wajib stok tersedia)', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  ]),
                ),
                LabeledField(
                  label: 'Metode Penilaian Persediaan (Costing)',
                  child: DropdownButtonFormField<String>(
                    initialValue: _costing,
                    isExpanded: true,
                    isDense: true,
                    items: const [
                      DropdownMenuItem(value: 'average', child: Text('Average Cost (Rata-rata Tertimbang)', style: TextStyle(fontSize: 13))),
                    ],
                    onChanged: (v) => setState(() => _costing = v ?? 'average'),
                  ),
                ),
                LabeledField(label: 'Minimum Stok Default Item Baru', child: TextField(controller: _minStockDefault, keyboardType: TextInputType.number)),
                LabeledField(
                  label: 'Peringatan Stok Menipis / Habis',
                  child: Row(children: [
                    Switch(value: _lowStockAlert, onChanged: (v) => setState(() => _lowStockAlert = v)),
                    const SizedBox(width: 6),
                    Text(_lowStockAlert ? 'Aktif di Header & Dashboard' : 'Nonaktif', style: const TextStyle(fontSize: 12.5)),
                  ]),
                ),
                LabeledField(label: 'Session Timeout Otomatis (Menit, 0 = Nonaktif)', child: TextField(controller: _sessionTimeout, keyboardType: TextInputType.number)),
                LabeledField(label: 'Maksimal Percobaan Login Gagal (sebelum kunci 15 menit)', child: TextField(controller: _maxLoginAttempts, keyboardType: TextInputType.number)),
              ]),
            ),
            const SizedBox(height: 12),

            // E. Database Aktif
            AppCard(
              title: 'D. Informasi Database Aktif',
              subtitle: '1 Client = 1 Database SQLite terisolasi di folder Application Support pengguna.',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Nama Database: ${dbInfo?.name ?? '-'}  (${dbInfo?.fileName ?? '-'})', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                SelectableText('Lokasi File: ${dbInfo?.path ?? '-'}', style: TextStyle(fontSize: 12, color: context.mutedColor)),
                const SizedBox(height: 4),
                Text('Ukuran Database: ${DatabaseManager.formatBytes(_dbSizeBytes)}', style: TextStyle(fontSize: 12, color: context.mutedColor)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  OutlinedButton.icon(
                    onPressed: _runIntegrityCheck,
                    icon: const Icon(Icons.verified_user_outlined, size: 17),
                    label: const Text('Jalankan Integrity Check'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final ok = await showConfirmDialog(
                        context,
                        title: 'Ganti Database Aktif?',
                        message: 'Koneksi database aktif akan ditutup dengan aman dan Anda akan kembali ke Database Manager.',
                        confirmText: 'Ganti Database',
                      );
                      if (ok) await ref.read(sessionProvider.notifier).switchDatabase();
                    },
                    icon: const Icon(Icons.swap_horiz, size: 17),
                    label: const Text('Ganti Database'),
                  ),
                ]),
              ]),
            ),
            const SizedBox(height: 16),
          ]),
        ),
      ),
    ]);
  }
}

// ====================================================================== SECTION B: USERS, ROLES & PERMISSIONS
class _UsersAndPermissionsSection extends ConsumerStatefulWidget {
  const _UsersAndPermissionsSection();

  @override
  ConsumerState<_UsersAndPermissionsSection> createState() => _UsersAndPermissionsSectionState();
}

class _UsersAndPermissionsSectionState extends ConsumerState<_UsersAndPermissionsSection> {
  int _subTab = 0;
  List<Map<String, dynamic>> _users = [];
  List<Map<String, dynamic>> _roles = [];
  List<Map<String, dynamic>> _permissions = [];
  List<Map<String, dynamic>> _customers = [];
  List<Map<String, dynamic>> _loginHistory = [];
  int? _selectedRoleId;
  Set<int> _rolePermIds = {};
  bool _loading = true;
  bool _savingRole = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final auth = ref.read(authRepoProvider);
      final users = await auth.listUsers();
      final roles = await auth.listRoles();
      final perms = await auth.listPermissions();
      final hist = await auth.loginHistory(limit: 150);
      List<Map<String, dynamic>> customers = [];
      try {
        customers = await ref.read(masterRepoProvider).listCustomers(activeOnly: true);
      } catch (_) {}

      int? roleId = _selectedRoleId;
      if (roleId == null && roles.isNotEmpty) {
        final nonSuper = roles.where((r) => r['name'] != Permissions.superadmin).toList();
        roleId = (nonSuper.isNotEmpty ? nonSuper.first : roles.first)['id'] as int;
      }
      final rolePerms = roleId != null ? await auth.rolePermissionIds(roleId) : <int>{};

      if (mounted) {
        setState(() {
          _users = users;
          _roles = roles;
          _permissions = perms;
          _customers = customers;
          _loginHistory = hist;
          _selectedRoleId = roleId;
          _rolePermIds = rolePerms;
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

  Future<void> _selectRole(int roleId) async {
    final ids = await ref.read(authRepoProvider).rolePermissionIds(roleId);
    if (mounted) {
      setState(() {
        _selectedRoleId = roleId;
        _rolePermIds = ids;
      });
    }
  }

  Future<void> _saveRolePerms() async {
    if (_selectedRoleId == null || _savingRole) return;
    setState(() => _savingRole = true);
    final ok = await runGuarded(context, () async {
      await ref.read(authRepoProvider).saveRolePermissions(
            roleId: _selectedRoleId!,
            permissionIds: _rolePermIds,
            actor: ref.read(sessionProvider).session!,
          );
      await ref.read(sessionProvider.notifier).refreshSession();
    }, success: 'Permission role berhasil diperbarui.');
    if (mounted) setState(() => _savingRole = false);
    if (ok) await _load();
  }

  Future<void> _openUserForm([Map<String, dynamic>? row]) async {
    final username = TextEditingController(text: row?['username']?.toString() ?? '');
    final fullName = TextEditingController(text: row?['full_name']?.toString() ?? '');
    final password = TextEditingController();
    var roleId = (row?['role_id'] as int?) ?? (_roles.isNotEmpty ? _roles.first['id'] as int : 1);
    var customerId = row?['customer_id'] as int?;
    var isActive = (row?['is_active'] as int? ?? 1) == 1;

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          final roleName = _roles.where((r) => r['id'] == roleId).map((r) => r['name'].toString()).firstOrNull ?? '';
          return Dialog(
            insetPadding: const EdgeInsets.all(20),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 15, 12, 12),
                  child: Row(children: [
                    const Icon(Icons.person_add_alt_1_outlined, size: 21, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Text(row == null ? 'Tambah Pengguna Baru' : 'Edit Pengguna', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800))),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close, size: 20)),
                  ]),
                ),
                Divider(height: 1, color: ctx.cardBorder),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                    child: TwoCol(children: [
                      LabeledField(label: 'Username', required: true, hint: '3-30 karakter (huruf, angka, titik, strip)', child: TextField(controller: username)),
                      LabeledField(label: 'Nama Lengkap', required: true, child: TextField(controller: fullName)),
                      LabeledField(
                        label: 'Role Pengguna',
                        required: true,
                        child: DropdownButtonFormField<int>(
                          initialValue: roleId,
                          isDense: true,
                          items: _roles.map((r) => DropdownMenuItem<int>(value: r['id'] as int, child: Text(r['name'].toString(), style: const TextStyle(fontSize: 13)))).toList(),
                          onChanged: (v) => setSt(() => roleId = v ?? roleId),
                        ),
                      ),
                      LabeledField(
                        label: row == null ? 'Password Awal' : 'Password Baru (Opsional)',
                        required: row == null,
                        hint: row == null ? 'Minimal 6 karakter (wajib ganti saat login)' : 'Kosongkan jika tidak diubah',
                        child: TextField(controller: password, obscureText: true),
                      ),
                      if (roleName == Permissions.pelanggan)
                        LabeledField(
                          label: 'Hubungkan ke Profil Pelanggan',
                          child: DropdownButtonFormField<int?>(
                            initialValue: _customers.any((c) => c['id'] == customerId) ? customerId : null,
                            isExpanded: true,
                            isDense: true,
                            items: [
                              const DropdownMenuItem<int?>(value: null, child: Text('Belum dihubungkan', style: TextStyle(fontSize: 13))),
                              ..._customers.map((c) => DropdownMenuItem<int?>(
                                    value: c['id'] as int,
                                    child: Text('${c['name']} (${c['code']})', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                                  )),
                            ],
                            onChanged: (v) => setSt(() => customerId = v),
                          ),
                        ),
                      LabeledField(
                        label: 'Status Akun',
                        child: Row(children: [
                          Switch(value: isActive, onChanged: (v) => setSt(() => isActive = v)),
                          const SizedBox(width: 6),
                          Text(isActive ? 'Aktif' : 'Nonaktif', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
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
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan Pengguna')),
                  ]),
                ),
              ]),
            ),
          );
        },
      ),
    );

    if (saved == true && mounted) {
      final roleName = _roles.where((r) => r['id'] == roleId).map((r) => r['name'].toString()).firstOrNull ?? '';
      final ok = await runGuarded(context, () async {
        await ref.read(authRepoProvider).saveUser(
              id: row?['id'] as int?,
              username: username.text,
              fullName: fullName.text,
              roleId: roleId,
              password: password.text.isEmpty ? null : password.text,
              customerId: roleName == Permissions.pelanggan ? customerId : null,
              isActive: isActive,
              actor: ref.read(sessionProvider).session!,
            );
      }, success: row == null ? 'Pengguna baru berhasil ditambahkan.' : 'Data pengguna diperbarui.');
      if (ok) await _load();
    }
    username.dispose();
    fullName.dispose();
    password.dispose();
  }

  Future<void> _resetPassword(Map<String, dynamic> u) async {
    final newPw = await showTextPrompt(
      context,
      title: 'Reset Password "${u['username']}"',
      label: 'Password sementara baru (minimal 6 karakter)',
      hint: 'Pengguna wajib mengganti password ini saat login berikutnya.',
      maxLines: 1,
      confirmText: 'Reset Password',
      required: true,
    );
    if (newPw == null || newPw.isEmpty || !mounted) return;
    final ok = await runGuarded(
      context,
      () => ref.read(authRepoProvider).resetPassword(
            userId: u['id'] as int,
            newPassword: newPw,
            actor: ref.read(sessionProvider).session!,
          ),
      success: 'Password ${u['username']} berhasil di-reset.',
    );
    if (ok) await _load();
  }

  Future<void> _editUserOverrides(Map<String, dynamic> u) async {
    if (u['role_name'] == Permissions.superadmin) {
      showAppSnack(context, 'Superadmin memiliki seluruh hak akses secara penuh.', warning: true);
      return;
    }
    final auth = ref.read(authRepoProvider);
    final roleDefaults = await auth.rolePermissionIds(u['role_id'] as int);
    final current = await auth.userOverrides(u['id'] as int);
    final map = <int, String?>{for (final e in current.entries) e.key: e.value};
    if (!mounted) return;

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => Dialog(
          insetPadding: const EdgeInsets.all(20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 760, maxHeight: MediaQuery.of(ctx).size.height * 0.88),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 15, 12, 12),
                child: Row(children: [
                  const Icon(Icons.admin_panel_settings_outlined, size: 21, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Override Permission — ${u['username']} (${u['role_name']})', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                      Text('Atur izin khusus per pengguna: Ikuti Role, Izinkan (Allow), atau Tolak (Deny).', style: TextStyle(fontSize: 11.5, color: ctx.mutedColor)),
                    ]),
                  ),
                  TextButton(onPressed: () => setSt(map.clear), child: const Text('Reset ke Default Role')),
                  IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close, size: 20)),
                ]),
              ),
              Divider(height: 1, color: ctx.cardBorder),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  itemCount: _permissions.length,
                  separatorBuilder: (_, _) => Divider(height: 8, color: ctx.cardBorder),
                  itemBuilder: (_, i) {
                    final p = _permissions[i];
                    final pid = p['id'] as int;
                    final inRole = roleDefaults.contains(pid);
                    final ov = map[pid];
                    return Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${p['name']}  (${p['code']})', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                          Text('Grup: ${p['group_name']} · Default Role: ${inRole ? 'Diizinkan' : 'Tidak'}', style: TextStyle(fontSize: 11, color: ctx.mutedColor)),
                        ]),
                      ),
                      SegmentedButton<String>(
                        showSelectedIcon: false,
                        style: const ButtonStyle(visualDensity: VisualDensity.compact),
                        segments: const [
                          ButtonSegment(value: 'role', label: Text('Role', style: TextStyle(fontSize: 11.5))),
                          ButtonSegment(value: 'allow', label: Text('Allow', style: TextStyle(fontSize: 11.5))),
                          ButtonSegment(value: 'deny', label: Text('Deny', style: TextStyle(fontSize: 11.5))),
                        ],
                        selected: {ov ?? 'role'},
                        onSelectionChanged: (sel) => setSt(() {
                          final v = sel.first;
                          if (v == 'role') {
                            map.remove(pid);
                          } else {
                            map[pid] = v;
                          }
                        }),
                      ),
                    ]);
                  },
                ),
              ),
              Divider(height: 1, color: ctx.cardBorder),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan Override Permission')),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );

    if (saved == true && mounted) {
      await runGuarded(context, () async {
        await auth.setUserPermissions(userId: u['id'] as int, overrides: map, actor: ref.read(sessionProvider).session!);
        await ref.read(sessionProvider.notifier).refreshSession();
      }, success: 'Permission khusus pengguna ${u['username']} disimpan.');
    }
  }

  Future<void> _deleteUser(Map<String, dynamic> u) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Hapus Pengguna "${u['username']}"?',
      message: 'Pengguna yang sudah memiliki transaksi tidak dapat dihapus (gunakan opsi Nonaktifkan).',
      confirmText: 'Hapus Pengguna',
      danger: true,
    );
    if (!ok || !mounted) return;
    final done = await runGuarded(
      context,
      () => ref.read(authRepoProvider).deleteUser(u['id'] as int, ref.read(sessionProvider).session!),
      success: 'Pengguna berhasil dihapus.',
    );
    if (done) await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final s = ref.watch(sessionProvider);
    final canUsers = s.can('user.manage');
    final canRoles = s.can('role.manage');

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(
        title: 'Manajemen Pengguna, Role & Permission Granular',
        subtitle: 'Setiap database memiliki pengguna, password bcrypt, role, hak akses granular, dan histori login sendiri.',
        actions: [
          OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh, size: 17), label: const Text('Refresh')),
          if (canUsers && _subTab == 0)
            FilledButton.icon(onPressed: () => _openUserForm(), icon: const Icon(Icons.person_add_alt_1, size: 18), label: const Text('Tambah Pengguna')),
        ],
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 8, children: [
        ChoiceChip(label: Text('Daftar Pengguna (${_users.length})'), selected: _subTab == 0, onSelected: (_) => setState(() => _subTab = 0)),
        if (canRoles) ChoiceChip(label: const Text('Matriks Permission Role'), selected: _subTab == 1, onSelected: (_) => setState(() => _subTab = 1)),
        ChoiceChip(label: Text('Histori Login (${_loginHistory.length})'), selected: _subTab == 2, onSelected: (_) => setState(() => _subTab = 2)),
      ]),
      const SizedBox(height: 10),
      Expanded(
        child: switch (_subTab) {
          0 => AppCard(
              padding: EdgeInsets.zero,
              child: SingleChildScrollView(
                child: AppTable(
                  minWidth: 980,
                  columns: const [
                    DataColumn(label: Text('Username')),
                    DataColumn(label: Text('Nama Lengkap')),
                    DataColumn(label: Text('Role')),
                    DataColumn(label: Text('Login Terakhir')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Aksi')),
                  ],
                  rows: _users.map((u) {
                    final active = (u['is_active'] as int) == 1;
                    final mustChange = (u['must_change_password'] as int) == 1;
                    return DataRow(cells: [
                      DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(u['username'].toString(), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.8)),
                        if (mustChange) ...[
                          const SizedBox(width: 6),
                          const StatusChip(status: 'pending', label: 'Wajib Ganti PW'),
                        ],
                      ])),
                      DataCell(Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text((u['full_name'] ?? '-').toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (u['customer_name'] != null)
                          Text('Pelanggan: ${u['customer_name']}', style: TextStyle(fontSize: 11, color: context.mutedColor)),
                      ])),
                      DataCell(StatusChip(status: 'approved', label: u['role_name'].toString())),
                      DataCell(Text(u['last_login_at'] == null ? 'Belum pernah' : Dates.displayTimeStr(u['last_login_at'].toString()), style: const TextStyle(fontSize: 12))),
                      DataCell(StatusChip(status: active ? 'ok' : 'cancelled', label: active ? 'Aktif' : 'Nonaktif')),
                      DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                        if (canUsers)
                          IconButton(tooltip: 'Edit Pengguna', onPressed: () => _openUserForm(u), icon: const Icon(Icons.edit_outlined, size: 17)),
                        if (canUsers)
                          IconButton(tooltip: 'Reset Password', onPressed: () => _resetPassword(u), icon: const Icon(Icons.lock_reset_outlined, size: 18, color: AppColors.warning)),
                        if (canRoles)
                          IconButton(tooltip: 'Override Permission Pengguna', onPressed: () => _editUserOverrides(u), icon: const Icon(Icons.admin_panel_settings_outlined, size: 18, color: AppColors.primary)),
                        if (canUsers && u['username'] != 'admin' && u['id'] != s.session?.user.id)
                          IconButton(tooltip: 'Hapus Pengguna', onPressed: () => _deleteUser(u), icon: const Icon(Icons.delete_outline, size: 17, color: AppColors.danger)),
                      ])),
                    ]);
                  }).toList(),
                ),
              ),
            ),
          1 => _buildRoleMatrix(),
          _ => AppCard(
              padding: EdgeInsets.zero,
              child: SingleChildScrollView(
                child: AppTable(
                  minWidth: 780,
                  emptyText: 'Belum ada histori login.',
                  columns: const [
                    DataColumn(label: Text('Waktu')),
                    DataColumn(label: Text('Username')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Keterangan')),
                  ],
                  rows: _loginHistory.map((h) {
                    final ok = (h['success'] as int) == 1;
                    return DataRow(cells: [
                      DataCell(Text(Dates.displayTimeStr(h['created_at']?.toString()), style: const TextStyle(fontSize: 12))),
                      DataCell(Text((h['username'] ?? '-').toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                      DataCell(StatusChip(status: ok ? 'ok' : 'cancelled', label: ok ? 'Berhasil' : 'Ditolak')),
                      DataCell(Text((h['message'] ?? '').toString())),
                    ]);
                  }).toList(),
                ),
              ),
            ),
        },
      ),
    ]);
  }

  Widget _buildRoleMatrix() {
    final selectedRole = _roles.where((r) => r['id'] == _selectedRoleId).firstOrNull;
    final roleName = selectedRole?['name']?.toString() ?? '';
    final isSuper = roleName == Permissions.superadmin;
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final p in _permissions) {
      grouped.putIfAbsent((p['group_name'] ?? 'Umum').toString(), () => []).add(p);
    }

    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final r in _roles)
            ChoiceChip(
              label: Text(r['name'].toString()),
              selected: r['id'] == _selectedRoleId,
              onSelected: (_) => _selectRole(r['id'] as int),
            ),
          const Spacer(),
          if (!isSuper) ...[
            OutlinedButton(
              onPressed: () {
                final defaults = Permissions.defaultsFor(roleName);
                setState(() {
                  _rolePermIds = _permissions.where((p) => defaults.contains(p['code'])).map((p) => p['id'] as int).toSet();
                });
              },
              child: const Text('Reset Default Role'),
            ),
            FilledButton.icon(
              onPressed: _savingRole ? null : _saveRolePerms,
              icon: const Icon(Icons.save_outlined, size: 17),
              label: Text(_savingRole ? 'Menyimpan...' : 'Simpan Permission $roleName'),
            ),
          ],
        ]),
        if (isSuper)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('Superadmin memiliki akses penuh ke seluruh permission dan tidak dapat dibatasi.', style: TextStyle(fontSize: 12.5, color: context.mutedColor)),
          ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView(
            children: grouped.entries.map((entry) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(entry.key.toUpperCase(), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.primary, letterSpacing: 0.8)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: entry.value.map((p) {
                      final pid = p['id'] as int;
                      final checked = isSuper || _rolePermIds.contains(pid);
                      return SizedBox(
                        width: 270,
                        child: CheckboxListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: context.cardBorder)),
                          value: checked,
                          onChanged: isSuper
                              ? null
                              : (val) => setState(() {
                                    if (val == true) {
                                      _rolePermIds.add(pid);
                                    } else {
                                      _rolePermIds.remove(pid);
                                    }
                                  }),
                          title: Text(p['name'].toString(), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                          subtitle: Text(p['code'].toString(), style: TextStyle(fontSize: 11, color: context.mutedColor)),
                        ),
                      );
                    }).toList(),
                  ),
                ]),
              );
            }).toList(),
          ),
        ),
      ]),
    );
  }
}

// ====================================================================== SECTION C: MINI PRINTER / THERMAL PRINTER
class _PrinterSettingsSection extends ConsumerStatefulWidget {
  const _PrinterSettingsSection();

  @override
  ConsumerState<_PrinterSettingsSection> createState() => _PrinterSettingsSectionState();
}

class _PrinterSettingsSectionState extends ConsumerState<_PrinterSettingsSection> {
  List<PrinterInfo> _printers = [];
  Map<String, dynamic> _cfg = {};
  Map<String, String> _company = {};
  Uint8List? _logoBytes;
  final _header = TextEditingController();
  final _footer = TextEditingController();
  final _marginL = TextEditingController();
  final _marginR = TextEditingController();
  final _copies = TextEditingController();
  bool _loading = true;
  bool _detecting = false;
  bool _testing = false;

  static const _toggleFields = <(String, String)>[
    ('show_logo', 'Logo Perusahaan'),
    ('show_company', 'Nama Perusahaan'),
    ('show_address', 'Alamat Perusahaan'),
    ('show_phone', 'Nomor Telepon Toko'),
    ('show_receipt_no', 'Nomor Transaksi'),
    ('show_date', 'Tanggal Transaksi'),
    ('show_time', 'Jam Transaksi'),
    ('show_cashier', 'Nama Kasir'),
    ('show_customer', 'Nama Pelanggan'),
    ('show_customer_address', 'Alamat Pelanggan'),
    ('show_customer_phone', 'Telepon Pelanggan'),
    ('show_discount', 'Informasi Diskon'),
    ('show_tax', 'Informasi Pajak'),
    ('show_payment', 'Metode Pembayaran'),
    ('show_change', 'Kembalian'),
    ('show_barcode', 'Barcode Transaksi'),
    ('show_qr', 'QR Code Transaksi'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    for (final c in [_header, _footer, _marginL, _marginR, _copies]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _init() async {
    if (mounted) setState(() => _loading = true);
    try {
      final ps = ref.read(printerServiceProvider);
      final cfg = await ps.config();
      final comp = await Settings.all(ref.read(appDatabaseProvider).db);
      Uint8List? logo;
      try {
        final logoRel = (comp['company.logo'] ?? '').trim();
        if (logoRel.isNotEmpty) {
          final dbId = ref.read(sessionProvider).database?.id ?? '';
          final f = File(resolveItemImage(ref.read(appPathsProvider), dbId, logoRel));
          if (await f.exists()) logo = await f.readAsBytes();
        }
        logo ??= (await rootBundle.load('assets/images/logo.png')).buffer.asUint8List();
      } catch (_) {}

      _applyConfigMap(cfg.values);
      if (mounted) {
        setState(() {
          _company = comp;
          _logoBytes = logo;
          _loading = false;
        });
      }
      await _refreshPrinters();
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showAppSnack(context, errorText(e), error: true);
      }
    }
  }

  void _applyConfigMap(Map<String, dynamic> raw) {
    _cfg = Map<String, dynamic>.from(raw);
    _header.text = (_cfg['header_text'] ?? '').toString();
    _footer.text = (_cfg['footer_text'] ?? 'Terima kasih telah berbelanja').toString();
    _marginL.text = '${_cfg['margin_left'] ?? 2}';
    _marginR.text = '${_cfg['margin_right'] ?? 2}';
    _copies.text = '${_cfg['copies'] ?? 1}';
  }

  PrinterConfig _currentConfig() {
    final next = Map<String, dynamic>.from(_cfg);
    next['header_text'] = _header.text;
    next['footer_text'] = _footer.text;
    next['margin_left'] = double.tryParse(_marginL.text.replaceAll(',', '.')) ?? 2.0;
    next['margin_right'] = double.tryParse(_marginR.text.replaceAll(',', '.')) ?? 2.0;
    next['copies'] = (int.tryParse(_copies.text.trim()) ?? 1).clamp(1, 5);
    return PrinterConfig(next);
  }

  ReceiptLayout _buildSampleLayout({bool openDrawer = false}) {
    final nowStr = Dates.dateTime(Dates.now());
    final sampleSale = <String, dynamic>{
      'number': 'INV-${Dates.today().replaceAll('-', '')}-0001',
      'date': nowStr,
      'cashier_name': ref.read(sessionProvider).session?.user.username ?? 'admin',
      'customer_name': 'Budi Santoso',
      'customer_address': 'Jl. Merdeka No. 10, Jakarta',
      'customer_phone': '0812-3456-7890',
      'subtotal': 7500000,
      'discount': 500000,
      'tax': 770000,
      'extra_fee': 0,
      'total': 7770000,
      'paid': 10000000,
      'change': 2230000,
      'due': 0,
      'notes': 'Contoh struk uji cetak (Test Print)',
    };
    final sampleDetails = <Map<String, dynamic>>[
      {'item_name': 'Kopi Arabika Gayo 250g', 'qty': 1, 'unit_name': 'PACK', 'price': 4500000, 'discount': 500000, 'total': 4000000, 'notes': ''},
      {'item_name': 'Susu UHT Full Cream 1L', 'qty': 2, 'unit_name': 'PCS', 'price': 1500000, 'discount': 0, 'total': 3000000, 'notes': ''},
    ];
    final samplePayments = <Map<String, dynamic>>[
      {'method': 'cash', 'amount': 10000000},
    ];
    return ReceiptService.buildLayout(
      sale: sampleSale,
      details: sampleDetails,
      payments: samplePayments,
      company: _company,
      config: _currentConfig(),
      logoBytes: _logoBytes,
      openDrawer: openDrawer,
    );
  }

  Future<void> _refreshPrinters() async {
    if (_detecting) return;
    setState(() => _detecting = true);
    final list = await ref.read(printerServiceProvider).listPrinters();
    if (mounted) {
      setState(() {
        _printers = list;
        _detecting = false;
      });
    }
  }

  Future<void> _save() async {
    final cfg = _currentConfig();
    await runGuarded(
      context,
      () => ref.read(printerServiceProvider).saveConfig(cfg, ref.read(sessionProvider).session!),
      success: 'Konfigurasi mini printer berhasil disimpan.',
    );
  }

  Future<void> _reset() async {
    final ok = await showConfirmDialog(
      context,
      title: 'Reset Pengaturan Printer?',
      message: 'Seluruh pengaturan kertas, toggle struk, auto cutter, dan laci kas akan dikembalikan ke pengaturan awal.',
      confirmText: 'Reset Pengaturan',
      danger: true,
    );
    if (!ok || !mounted) return;
    await runGuarded(context, () async {
      final ps = ref.read(printerServiceProvider);
      await ps.resetConfig(ref.read(sessionProvider).session!);
      final fresh = await ps.config();
      setState(() => _applyConfigMap(fresh.values));
    }, success: 'Pengaturan printer dikembalikan ke default.');
  }

  Future<void> _testPrint() async {
    if (_testing) return;
    setState(() => _testing = true);
    try {
      final ps = ref.read(printerServiceProvider);
      final layout = _buildSampleLayout(openDrawer: _currentConfig().cashDrawer == 'on');
      final mode = await ReceiptService.printLayout(ps, layout, logoBytes: _logoBytes);
      if (mounted) {
        showAppSnack(context, switch (mode) {
          'escpos' => 'Test print berhasil dikirim melalui Windows Spooler (RAW ESC/POS).',
          'driver' => 'Test print berhasil dikirim melalui Windows Printer Driver.',
          _ => 'Dialog test print selesai.',
        });
      }
    } catch (e) {
      if (mounted) showAppSnack(context, 'Test print gagal: ${errorText(e)}', error: true);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final cfg = _currentConfig();
    final selectedName = cfg.printerName;
    final printerNames = {
      '',
      ..._printers.map((p) => p.name),
      if (selectedName.isNotEmpty) selectedName,
    }.toList();
    final matchedInfo = _printers.where((p) => p.name == selectedName).firstOrNull;
    final sampleLayout = _buildSampleLayout();

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(
        title: 'Pengaturan Mini Printer / Thermal Printer',
        subtitle: 'Deteksi printer Windows Print Spooler, dukungan ukuran 58 mm & 80 mm, ESC/POS Auto Cutter, Cash Drawer, dan pratinjau struk langsung.',
        actions: [
          OutlinedButton.icon(onPressed: _reset, icon: const Icon(Icons.restart_alt, size: 17), label: const Text('Reset Pengaturan')),
          OutlinedButton.icon(
            onPressed: _testing ? null : _testPrint,
            icon: _testing
                ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.print_outlined, size: 17),
            label: Text(_testing ? 'Mencetak...' : 'Test Print'),
          ),
          FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save_outlined, size: 18), label: const Text('Simpan Pengaturan')),
        ],
      ),
      const SizedBox(height: 12),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // LEFT SETTINGS
          Expanded(
            flex: 3,
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                AppCard(
                  title: 'A. Pilihan Printer Windows & Mode Cetak',
                  trailing: TextButton.icon(
                    onPressed: _detecting ? null : _refreshPrinters,
                    icon: _detecting
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.refresh, size: 16),
                    label: const Text('Refresh Printer'),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    LabeledField(
                      label: 'Printer Terinstal (Windows Print Spooler)',
                      child: DropdownButtonFormField<String>(
                        initialValue: selectedName,
                        isExpanded: true,
                        isDense: true,
                        items: printerNames.map((n) {
                          if (n.isEmpty) {
                            return const DropdownMenuItem(value: '', child: Text('Gunakan Dialog Cetak Sistem / PDF Preview', style: TextStyle(fontSize: 13)));
                          }
                          final info = _printers.where((p) => p.name == n).firstOrNull;
                          final tag = info == null ? ' (Tersimpan)' : '${info.isDefault ? ' [Default]' : ''} · ${info.status}';
                          return DropdownMenuItem(value: n, child: Text('$n$tag', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)));
                        }).toList(),
                        onChanged: (v) => setState(() => _cfg['printer_name'] = v ?? ''),
                      ),
                    ),
                    if (matchedInfo != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text('Status: ${matchedInfo.status} · Driver: ${matchedInfo.driver}', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
                      ),
                    const SizedBox(height: 10),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: (_cfg['use_escpos'] ?? 1) == 1,
                      onChanged: (v) => setState(() => _cfg['use_escpos'] = v ? 1 : 0),
                      title: const Text('Gunakan Perintah RAW ESC/POS Langsung', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                      subtitle: Text('Aktifkan untuk printer thermal 58/80mm yang mendukung auto-cutter & kick cash drawer. Nonaktifkan untuk mencetak via driver grafis Windows.', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
                    ),
                  ]),
                ),
                const SizedBox(height: 12),

                AppCard(
                  title: 'B. Ukuran Kertas, Auto Cutter & Cash Drawer',
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    TwoCol(children: [
                      LabeledField(
                        label: 'Ukuran Kertas Thermal',
                        child: SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(value: '58', label: Text('58 mm (32 kol)'), icon: Icon(Icons.receipt_outlined, size: 16)),
                            ButtonSegment(value: '80', label: Text('80 mm (48 kol)'), icon: Icon(Icons.receipt_long_outlined, size: 16)),
                          ],
                          selected: {cfg.paperWidth == '58' ? '58' : '80'},
                          onSelectionChanged: (s) => setState(() => _cfg['paper_width'] = s.first),
                        ),
                      ),
                      LabeledField(
                        label: 'Jumlah Copy Struk',
                        child: TextField(controller: _copies, keyboardType: TextInputType.number, onChanged: (_) => setState(() {})),
                      ),
                      LabeledField(
                        label: 'Margin Kiri (mm)',
                        child: TextField(controller: _marginL, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {})),
                      ),
                      LabeledField(
                        label: 'Margin Kanan (mm)',
                        child: TextField(controller: _marginR, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {})),
                      ),
                      LabeledField(
                        label: 'Auto Cutter (Pemotong Kertas)',
                        child: DropdownButtonFormField<String>(
                          initialValue: cfg.autoCutter,
                          isExpanded: true,
                          isDense: true,
                          items: const [
                            DropdownMenuItem(value: 'auto', child: Text('Otomatis mengikuti printer', style: TextStyle(fontSize: 13))),
                            DropdownMenuItem(value: 'on', child: Text('Aktif (Cut setiap struk)', style: TextStyle(fontSize: 13))),
                            DropdownMenuItem(value: 'off', child: Text('Nonaktif', style: TextStyle(fontSize: 13))),
                          ],
                          onChanged: (v) => setState(() => _cfg['auto_cutter'] = v ?? 'auto'),
                        ),
                      ),
                      LabeledField(
                        label: 'Cash Drawer (Laci Uang Kasir)',
                        child: DropdownButtonFormField<String>(
                          initialValue: cfg.cashDrawer,
                          isExpanded: true,
                          isDense: true,
                          items: const [
                            DropdownMenuItem(value: 'none', child: Text('Tidak menggunakan laci', style: TextStyle(fontSize: 13))),
                            DropdownMenuItem(value: 'on', child: Text('Menggunakan laci (Kick ESC/POS)', style: TextStyle(fontSize: 13))),
                          ],
                          onChanged: (v) => setState(() => _cfg['cash_drawer'] = v ?? 'none'),
                        ),
                      ),
                    ]),
                    if (cfg.cashDrawer == 'on') ...[
                      const SizedBox(height: 10),
                      LabeledField(
                        label: 'Pin Konektor RJ11 Cash Drawer',
                        child: DropdownButtonFormField<int>(
                          initialValue: cfg.drawerPin,
                          isDense: true,
                          items: const [
                            DropdownMenuItem(value: 0, child: Text('Pin 2 (Standar mayoritas printer thermal)', style: TextStyle(fontSize: 13))),
                            DropdownMenuItem(value: 1, child: Text('Pin 5 (Alternatif)', style: TextStyle(fontSize: 13))),
                          ],
                          onChanged: (v) => setState(() => _cfg['drawer_pin'] = v ?? 0),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TwoCol(children: [
                      LabeledField(label: 'Teks Header Tambahan', child: TextField(controller: _header, onChanged: (_) => setState(() {}))),
                      LabeledField(label: 'Teks Footer Struk', child: TextField(controller: _footer, onChanged: (_) => setState(() {}))),
                    ]),
                  ]),
                ),
                const SizedBox(height: 12),

                AppCard(
                  title: 'C. Komponen Informasi Struk (ON / OFF)',
                  subtitle: 'Aktifkan atau sembunyikan elemen yang dicetak pada struk kasir.',
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _toggleFields.map((f) {
                      final on = (_cfg[f.$1] ?? 0) == 1;
                      return SizedBox(
                        width: 225,
                        child: SwitchListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: context.cardBorder)),
                          value: on,
                          onChanged: (v) => setState(() => _cfg[f.$1] = v ? 1 : 0),
                          title: Text(f.$2, style: const TextStyle(fontSize: 12.3, fontWeight: FontWeight.w600)),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 14),
              ]),
            ),
          ),
          const SizedBox(width: 16),

          // RIGHT LIVE RECEIPT PREVIEW
          SizedBox(
            width: 410,
            child: AppCard(
              title: 'Pratinjau Struk (${cfg.paperWidth} mm)',
              subtitle: 'Mengikuti seluruh pengaturan di sebelah kiri secara real-time.',
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(10)),
                child: SingleChildScrollView(
                  child: Center(child: ReceiptPreview(layout: sampleLayout, logoBytes: _logoBytes)),
                ),
              ),
            ),
          ),
        ]),
      ),
    ]);
  }
}

// ====================================================================== SECTION D: BACKUP & RESTORE
class _BackupRestoreSection extends ConsumerStatefulWidget {
  const _BackupRestoreSection();

  @override
  ConsumerState<_BackupRestoreSection> createState() => _BackupRestoreSectionState();
}

class _BackupRestoreSectionState extends ConsumerState<_BackupRestoreSection> {
  List<Map<String, dynamic>> _logs = [];
  bool _autoEnabled = false;
  final _intervalDays = TextEditingController(text: '1');
  final _autoDir = TextEditingController();
  String _lastAuto = '';
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _intervalDays.dispose();
    _autoDir.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final db = ref.read(appDatabaseProvider).db;
      final logs = await ref.read(backupRepoProvider).logs();
      final auto = await Settings.getBool(db, 'backup.auto_enabled', fallback: false);
      final days = await Settings.getInt(db, 'backup.interval_days', fallback: 1);
      final dir = await Settings.getString(db, 'backup.auto_dir');
      final last = await Settings.getString(db, 'backup.last_auto');
      if (mounted) {
        setState(() {
          _logs = logs;
          _autoEnabled = auto;
          _intervalDays.text = '$days';
          _autoDir.text = dir;
          _lastAuto = last;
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

  Future<void> _backupNow({bool chooseFolder = false}) async {
    final info = ref.read(sessionProvider).database;
    if (info == null || _busy) return;
    String? targetDir;
    if (chooseFolder) {
      targetDir = await FilePicker.platform.getDirectoryPath(dialogTitle: 'Pilih Folder Tujuan Backup');
      if (targetDir == null) return;
    }
    setState(() => _busy = true);
    await runGuarded(context, () async {
      final actor = ref.read(sessionProvider).session!;
      final res = await ref.read(backupRepoProvider).backup(info, type: 'manual', targetDir: targetDir);
      await AuditLogger.log(
        ref.read(appDatabaseProvider).db,
        userId: actor.user.id,
        username: actor.user.username,
        action: 'database.backed_up',
        module: 'backup',
        reference: res.fileName,
        after: {'path': res.path, 'size': res.sizeBytes},
      );
      if (mounted) {
        showAppSnack(context, 'Backup berhasil dibuat: ${res.path} (${DatabaseManager.formatBytes(res.sizeBytes)})');
      }
    });
    if (mounted) setState(() => _busy = false);
    await _load();
  }

  Future<void> _validateOnly() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Pilih File Backup ACAPOS (.acaposbak)',
      type: FileType.custom,
      allowedExtensions: ['acaposbak', 'zip'],
    );
    if (res == null || res.files.isEmpty || res.files.first.path == null || !mounted) return;
    setState(() => _busy = true);
    final v = await ref.read(backupRepoProvider).validateBackupFile(res.files.first.path!);
    if (mounted) setState(() => _busy = false);
    if (!mounted) return;
    await showAppDialog<void>(
      context: context,
      title: v.valid ? 'File Backup Valid' : 'Validasi Backup Gagal',
      width: 520,
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Icon(v.valid ? Icons.verified_outlined : Icons.error_outline, color: v.valid ? AppColors.success : AppColors.danger, size: 22),
          const SizedBox(width: 8),
          Expanded(child: Text(v.message, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5))),
        ]),
        if (v.manifest != null) ...[
          const SizedBox(height: 10),
          Text('Database Asal: ${v.manifest!['db_name']}', style: const TextStyle(fontSize: 12.5)),
          Text('Tanggal Backup: ${Dates.displayTimeStr(v.manifest!['created_at']?.toString())}', style: const TextStyle(fontSize: 12.5)),
          Text('Versi Skema: ${v.manifest!['schema_version']} · File Pendukung: ${v.dataFiles.length} file', style: const TextStyle(fontSize: 12.5)),
        ],
      ]),
    );
  }

  Future<void> _restoreActive() async {
    final info = ref.read(sessionProvider).database;
    if (info == null || _busy) return;
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Pilih File Backup untuk Restore (.acaposbak)',
      type: FileType.custom,
      allowedExtensions: ['acaposbak', 'zip'],
    );
    if (res == null || res.files.isEmpty || res.files.first.path == null || !mounted) return;
    final backupPath = res.files.first.path!;

    setState(() => _busy = true);
    final validation = await ref.read(backupRepoProvider).validateBackupFile(backupPath);
    if (mounted) setState(() => _busy = false);
    if (!mounted) return;
    if (!validation.valid) {
      showAppSnack(context, validation.message, error: true);
      return;
    }

    final ok = await showConfirmDialog(
      context,
      title: 'Restore Database "${info.name}"?',
      message: 'Backup berasal dari "${validation.manifest?['db_name']}" (${Dates.displayTimeStr(validation.manifest?['created_at']?.toString())}).\n\n'
          'Sistem akan otomatis mem-backup database aktif terlebih dahulu, menutup koneksi, memulihkan database beserta gambar/lampiran, menjalankan integrity check, lalu meminta Anda login kembali.',
      confirmText: 'Ya, Restore Sekarang',
      danger: true,
    );
    if (!ok || !mounted) return;

    setState(() => _busy = true);
    await runGuarded(context, () async {
      await ref.read(sessionProvider.notifier).restoreActiveBackup(backupPath);
    });
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _saveAutoSchedule() async {
    await runGuarded(context, () async {
      final db = ref.read(appDatabaseProvider).db;
      final days = (int.tryParse(_intervalDays.text.trim()) ?? 1).clamp(1, 90);
      await Settings.set(db, 'backup.auto_enabled', _autoEnabled ? '1' : '0', group: 'backup');
      await Settings.set(db, 'backup.interval_days', '$days', group: 'backup');
      await Settings.set(db, 'backup.auto_dir', _autoDir.text.trim(), group: 'backup');
    }, success: 'Jadwal backup otomatis disimpan.');
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final paths = ref.watch(appPathsProvider);
    final dbInfo = ref.watch(sessionProvider).database;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(
        title: 'Backup & Restore Database',
        subtitle: 'Snapshot SQLite konsisten (VACUUM INTO) beserta seluruh gambar item, logo, dan dokumen pendukung dalam satu arsip .acaposbak.',
        actions: [
          OutlinedButton.icon(onPressed: _busy ? null : _validateOnly, icon: const Icon(Icons.verified_outlined, size: 17), label: const Text('Validasi File Backup')),
          OutlinedButton.icon(onPressed: _busy ? null : _restoreActive, icon: const Icon(Icons.restore_outlined, size: 17, color: AppColors.warning), label: const Text('Restore Database')),
          OutlinedButton.icon(onPressed: _busy ? null : () => _backupNow(chooseFolder: true), icon: const Icon(Icons.folder_open_outlined, size: 17), label: const Text('Backup ke Folder...')),
          FilledButton.icon(
            onPressed: _busy ? null : () => _backupNow(),
            icon: _busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.backup_outlined, size: 18),
            label: Text(_busy ? 'Memproses...' : 'Backup Sekarang'),
          ),
        ],
      ),
      const SizedBox(height: 12),
      AppCard(
        title: 'Jadwal Backup Otomatis & Lokasi Penyimpanan',
        subtitle: 'Folder default backup: ${paths.backupsDir} · Database aktif: ${dbInfo?.name ?? '-'}',
        child: Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.end, children: [
          SizedBox(
            width: 245,
            child: SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _autoEnabled,
              onChanged: (v) => setState(() => _autoEnabled = v),
              title: const Text('Backup Otomatis', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              subtitle: Text(_lastAuto.isEmpty ? 'Belum pernah dijalankan' : 'Terakhir: ${Dates.displayTimeStr(_lastAuto)}', style: TextStyle(fontSize: 11, color: context.mutedColor)),
            ),
          ),
          SizedBox(
            width: 140,
            child: LabeledField(label: 'Interval (Hari)', child: TextField(controller: _intervalDays, keyboardType: TextInputType.number)),
          ),
          SizedBox(
            width: 310,
            child: LabeledField(
              label: 'Folder Backup Otomatis (Kosong = Default)',
              child: TextField(
                controller: _autoDir,
                decoration: InputDecoration(
                  hintText: paths.backupsDir,
                  suffixIcon: IconButton(
                    tooltip: 'Pilih Folder',
                    icon: const Icon(Icons.folder_outlined, size: 18),
                    onPressed: () async {
                      final dir = await FilePicker.platform.getDirectoryPath();
                      if (dir != null) setState(() => _autoDir.text = dir);
                    },
                  ),
                ),
              ),
            ),
          ),
          FilledButton.tonalIcon(onPressed: _saveAutoSchedule, icon: const Icon(Icons.save_outlined, size: 17), label: const Text('Simpan Jadwal')),
        ]),
      ),
      const SizedBox(height: 12),
      Expanded(
        child: AppCard(
          padding: EdgeInsets.zero,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 13, 16, 10),
              child: Row(children: [
                const Expanded(child: Text('Riwayat Backup & Restore', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800))),
                IconButton(onPressed: _load, icon: const Icon(Icons.refresh, size: 18)),
              ]),
            ),
            Divider(height: 1, color: context.cardBorder),
            Expanded(
              child: SingleChildScrollView(
                child: AppTable(
                  minWidth: 920,
                  emptyText: 'Belum ada riwayat backup pada database ini.',
                  columns: const [
                    DataColumn(label: Text('Tanggal')),
                    DataColumn(label: Text('Nama File Backup')),
                    DataColumn(label: Text('Jenis')),
                    DataColumn(label: Text('Ukuran'), numeric: true),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Lokasi / Catatan')),
                  ],
                  rows: _logs.map((l) {
                    final type = l['type'].toString();
                    final typeLabel = switch (type) {
                      'manual' => 'Manual',
                      'auto' => 'Otomatis',
                      'pre_restore' => 'Pra-Restore',
                      'restore' => 'Restore',
                      _ => type,
                    };
                    return DataRow(cells: [
                      DataCell(Text(Dates.displayTimeStr(l['created_at']?.toString()), style: const TextStyle(fontSize: 12))),
                      DataCell(Text(l['file_name'].toString(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5))),
                      DataCell(StatusChip(status: type == 'restore' ? 'pending' : 'approved', label: typeLabel)),
                      DataCell(Text(DatabaseManager.formatBytes((l['size_bytes'] as num?)?.toInt() ?? 0))),
                      DataCell(StatusChip(status: l['status'].toString(), label: l['status'] == 'success' ? 'Berhasil' : l['status'].toString())),
                      DataCell(ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 290),
                        child: Text(
                          (l['notes'] ?? '').toString().isNotEmpty ? l['notes'].toString() : (l['file_path'] ?? '').toString(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: context.mutedColor),
                        ),
                      )),
                    ]);
                  }).toList(),
                ),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }
}

// ====================================================================== SECTION E: AUDIT LOG
class _AuditLogSection extends ConsumerStatefulWidget {
  const _AuditLogSection();

  @override
  ConsumerState<_AuditLogSection> createState() => _AuditLogSectionState();
}

class _AuditLogSectionState extends ConsumerState<_AuditLogSection> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _module = '';
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  int _page = 1;
  int _pageSize = 25;

  static const _modules = [
    '', 'auth', 'users', 'roles', 'items', 'master', 'inventory',
    'sales', 'purchases', 'sales_orders', 'purchase_orders',
    'customers', 'suppliers', 'accounting', 'printer', 'backup', 'settings', 'database',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final rows = await ref.read(authRepoProvider).auditLogs(search: _search.text, module: _module, limit: 500);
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

  String _prettyJson(Object? raw) {
    if (raw == null) return '-';
    final s = raw.toString().trim();
    if (s.isEmpty) return '-';
    try {
      final decoded = jsonDecode(s);
      return const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      return s;
    }
  }

  Future<void> _showDetail(Map<String, dynamic> r) async {
    await showAppDialog<void>(
      context: context,
      title: 'Detail Audit Log #${r['id']}',
      subtitle: '${Dates.displayTimeStr(r['created_at']?.toString())} · ${r['username']} · ${r['module']}',
      width: 680,
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text('Aktivitas: ${r['action']}   |   Referensi: ${(r['reference'] ?? '').toString().isEmpty ? '-' : r['reference']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
        const SizedBox(height: 12),
        const Text('Nilai Sebelum (Before):', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(8)),
          child: SelectableText(_prettyJson(r['before_value']), style: const TextStyle(fontFamily: 'Consolas', fontSize: 12)),
        ),
        const SizedBox(height: 10),
        const Text('Nilai Sesudah (After):', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(8)),
          child: SelectableText(_prettyJson(r['after_value']), style: const TextStyle(fontFamily: 'Consolas', fontSize: 12)),
        ),
      ]),
    );
  }

  Future<void> _exportExcel() async {
    if (_rows.isEmpty) return;
    await runGuarded(context, () async {
      final table = ReportTable(
        title: 'Audit Log Sistem ACAPOS',
        subtitle: 'Dicetak ${Dates.displayTime(Dates.now())}',
        columns: const ['Waktu', 'User', 'Modul', 'Aktivitas', 'Referensi', 'Sebelum', 'Sesudah'],
        rows: _rows.map((r) => [
          Dates.displayTimeStr(r['created_at']?.toString()),
          (r['username'] ?? '-').toString(),
          (r['module'] ?? '-').toString(),
          (r['action'] ?? '-').toString(),
          (r['reference'] ?? '').toString(),
          (r['before_value'] ?? '').toString(),
          (r['after_value'] ?? '').toString(),
        ]).toList(),
      );
      final path = await ExportService.saveReportExcel(table);
      if (path != null && mounted) showAppSnack(context, 'Audit log diekspor: $path');
    });
  }

  @override
  Widget build(BuildContext context) {
    final paged = pageSlice(_rows, _page, _pageSize);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeader(
        title: 'Audit Log & Jejak Aktivitas',
        subtitle: 'Catatan append-only untuk login, transaksi, pembatalan, perubahan harga, penyesuaian stok, backup, restore, dan perubahan permission.',
        actions: [
          OutlinedButton.icon(onPressed: _exportExcel, icon: const Icon(Icons.table_view_outlined, size: 17), label: const Text('Export Excel')),
          OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh, size: 17), label: const Text('Refresh')),
        ],
      ),
      const SizedBox(height: 12),
      AppCard(
        padding: const EdgeInsets.all(12),
        child: Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SearchField(
            controller: _search,
            width: 300,
            hint: 'Cari user, aksi, referensi, modul...',
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 240), () {
                _page = 1;
                _load();
              });
            },
          ),
          SizedBox(
            width: 200,
            child: DropdownButtonFormField<String>(
              initialValue: _module,
              isExpanded: true,
              isDense: true,
              decoration: const InputDecoration(labelText: 'Filter Modul'),
              items: _modules
                  .map((m) => DropdownMenuItem(value: m, child: Text(m.isEmpty ? 'Semua Modul' : m, style: const TextStyle(fontSize: 13))))
                  .toList(),
              onChanged: (v) {
                setState(() {
                  _module = v ?? '';
                  _page = 1;
                });
                _load();
              },
            ),
          ),
          Text('${_rows.length} log tercatat', style: TextStyle(fontSize: 12, color: context.mutedColor, fontWeight: FontWeight.w600)),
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
                        minWidth: 980,
                        emptyText: 'Belum ada audit log.',
                        columns: const [
                          DataColumn(label: Text('Waktu')),
                          DataColumn(label: Text('User')),
                          DataColumn(label: Text('Modul')),
                          DataColumn(label: Text('Aktivitas')),
                          DataColumn(label: Text('Referensi')),
                          DataColumn(label: Text('Ringkasan Perubahan')),
                          DataColumn(label: Text('Detail')),
                        ],
                        rows: paged.map((r) {
                          final summary = (r['after_value'] ?? r['before_value'] ?? '-').toString();
                          return DataRow(cells: [
                            DataCell(Text(Dates.displayTimeStr(r['created_at']?.toString()), style: const TextStyle(fontSize: 12))),
                            DataCell(Text((r['username'] ?? '-').toString(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5))),
                            DataCell(StatusChip(status: 'approved', label: (r['module'] ?? '-').toString())),
                            DataCell(Text((r['action'] ?? '-').toString(), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.3))),
                            DataCell(Text((r['reference'] ?? '').toString().isEmpty ? '-' : r['reference'].toString(), style: const TextStyle(fontSize: 12))),
                            DataCell(ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 270),
                              child: Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
                            )),
                            DataCell(IconButton(
                              tooltip: 'Lihat Detail Perubahan',
                              onPressed: () => _showDetail(r),
                              icon: const Icon(Icons.visibility_outlined, size: 17),
                            )),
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
