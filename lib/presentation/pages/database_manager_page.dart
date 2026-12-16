import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/export_service.dart';
import '../../core/formatters.dart';
import '../../core/printer_service.dart' show formatFileSize;
import '../../domain/models.dart';
import '../widgets/common.dart';

class DatabaseManagerPage extends ConsumerStatefulWidget {
  const DatabaseManagerPage({super.key});
  @override
  ConsumerState<DatabaseManagerPage> createState() => _DatabaseManagerPageState();
}

class _DatabaseManagerPageState extends ConsumerState<DatabaseManagerPage> {
  List<DatabaseInfo> _dbs = [];
  bool _loading = true;
  String? _busyId;
  String? _localError;

  @override
  void initState() {
    super.initState();
    _load(validate: true);
  }

  Future<void> _load({bool validate = false}) async {
    if (mounted) setState(() => _loading = true);
    try {
      final list = await ref.read(databaseManagerProvider).list(validate: validate);
      if (mounted) {
        setState(() { _dbs = list; _loading = false; _localError = null; });
      }
    } catch (e) {
      if (mounted) setState(() { _loading = false; _localError = errorText(e); });
    }
  }

  Future<void> _create() async {
    final ctrl = TextEditingController();
    String? err;
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Tambah Database Baru', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Setiap client memiliki database SQLite sendiri: data, pengguna, role, transaksi, dan akuntansi terpisah sepenuhnya.', style: TextStyle(fontSize: 12.5, color: ctx.mutedColor, height: 1.4)),
          const SizedBox(height: 14),
          TextField(controller: ctrl, autofocus: true, decoration: InputDecoration(labelText: 'Nama database / client', hintText: 'Contoh: Toko Maju Jaya', errorText: err), onSubmitted: (_) => Navigator.pop(ctx, ctrl.text.trim())),
          const SizedBox(height: 10),
          Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: ctx.softBg, borderRadius: BorderRadius.circular(8)), child: const Row(children: [
            Icon(Icons.info_outline, size: 16, color: AppColors.primary),
            SizedBox(width: 8),
            Expanded(child: Text('Akun default: admin / admin (wajib ganti password saat login pertama).', style: TextStyle(fontSize: 11.5))),
          ])),
        ])),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(onPressed: () async {
            final v = ctrl.text.trim();
            if (v.isEmpty) { setSt(() => err = 'Nama database wajib diisi.'); return; }
            Navigator.pop(ctx, v);
          }, child: const Text('Buat Database')),
        ],
      )),
    );
    if (name == null || !mounted) return;
    setState(() => _busyId = 'new');
    var ok = false;
    try {
      final info = await ref.read(databaseManagerProvider).createDatabase(name);
      if (mounted) {
        showAppSnack(context, 'Database "${info.name}" berhasil dibuat dan siap digunakan.');
        ok = true;
      }
    } catch (e) {
      if (mounted) showAppSnack(context, errorText(e), error: true);
    }
    if (mounted) setState(() => _busyId = null);
    if (ok) await _load(validate: true);
  }

  Future<void> _open(DatabaseInfo info) async {
    setState(() => _busyId = info.id);
    await ref.read(sessionProvider.notifier).selectDatabase(info);
    if (!mounted) return;
    setState(() => _busyId = null);
    final err = ref.read(sessionProvider).error;
    if (err != null) showAppSnack(context, err, error: true);
  }

  Future<void> _rename(DatabaseInfo info) async {
    final ctrl = TextEditingController(text: info.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Ubah Nama Database', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: SizedBox(width: 400, child: TextField(controller: ctrl, autofocus: true, decoration: const InputDecoration(labelText: 'Nama database'), onSubmitted: (_) => Navigator.pop(ctx, ctrl.text.trim()))),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Simpan')),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final ok = await runGuarded(context, () async {
      await ref.read(databaseManagerProvider).renameDatabase(info.id, name);
    }, success: 'Nama database diperbarui.');
    if (ok) await _load();
  }

  Future<void> _backup(DatabaseInfo info) async {
    setState(() => _busyId = info.id);
    try {
      final res = await ref.read(backupRepoProvider).backup(info, type: 'manual');
      if (mounted) showAppSnack(context, 'Backup dibuat: ${res.fileName} (${formatFileSize(res.sizeBytes)})');
    } catch (e) {
      if (mounted) showAppSnack(context, errorText(e), error: true);
    }
    if (mounted) setState(() => _busyId = null);
  }

  Future<void> _validate(DatabaseInfo info) async {
    setState(() => _busyId = info.id);
    final res = await ref.read(databaseManagerProvider).validateDatabase(info.id);
    if (mounted) {
      setState(() => _busyId = null);
      await showAppDialog<void>(context: context, title: 'Validasi Database', width: 480,
        actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(res.ok ? Icons.verified_rounded : Icons.error_outline, color: res.ok ? AppColors.success : AppColors.danger, size: 30),
            const SizedBox(width: 10),
            Expanded(child: Text(res.ok ? 'Database Valid' : 'Database Bermasalah', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
          ]),
          const SizedBox(height: 10),
          Text(res.message, style: const TextStyle(fontSize: 13, height: 1.45)),
          const SizedBox(height: 10),
          Text('Lokasi: ${info.path}', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
        ]),
      );
    }
    await _load(validate: true);
  }

  Future<void> _restore(DatabaseInfo info) async {
    final picked = await ExportService.pickFile(extensions: ['acaposbak']);
    if (picked == null || !mounted) return;
    final path = picked.path;
    if (path == null) return;
    setState(() => _busyId = info.id);
    try {
      final repo = ref.read(backupRepoProvider);
      final validation = await repo.validateBackupFile(path);
      if (!validation.valid) throw Exception(validation.message);
      if (!mounted) return;
      setState(() => _busyId = null);
      final manifest = validation.manifest ?? {};
      final ok = await showConfirmDialog(context,
        title: 'Restore Database "${info.name}"?',
        message: 'Backup: ${manifest['db_name'] ?? '-'}\nDibuat: ${Dates.displayTimeStr(manifest['created_at']?.toString())}\nUkuran file: ${formatFileSize(picked.size)}\n\nSeluruh data database ini akan diganti dengan isi backup. Database saat ini otomatis dibackup terlebih dahulu sebagai pre-restore.',
        confirmText: 'Restore Sekarang', danger: true);
      if (!ok || !mounted) return;
      setState(() => _busyId = info.id);
      final updated = (await ref.read(databaseManagerProvider).findById(info.id)) ?? info;
      final res = await repo.restoreArchive(backupPath: path, target: updated, wasActive: false, closeDb: () async {}, reopenDb: () async {}, actor: null);
      if (mounted) showAppSnack(context, res.message);
    } catch (e) {
      if (mounted) showAppSnack(context, errorText(e), error: true);
    }
    if (mounted) setState(() => _busyId = null);
    await _load(validate: true);
  }

  Future<void> _delete(DatabaseInfo info) async {
    final ok = await showConfirmDialog(context,
      title: 'Hapus Database "${info.name}"?',
      message: 'File database, gambar, dokumen, dan lampiran milik database ini akan dihapus permanen. Tindakan ini tidak dapat dibatalkan. Backup terlebih dahulu bila perlu.',
      confirmText: 'Hapus Permanen', danger: true);
    if (!ok || !mounted) return;
    setState(() => _busyId = info.id);
    try {
      await ref.read(databaseManagerProvider).deleteDatabase(info.id);
      if (mounted) showAppSnack(context, 'Database "${info.name}" dihapus.');
    } catch (e) {
      if (mounted) showAppSnack(context, errorText(e), error: true);
    }
    if (mounted) setState(() => _busyId = null);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final busy = session.loading;
    return Scaffold(
      backgroundColor: context.isDark ? AppColors.bgDark : AppColors.bgLight,
      body: Stack(children: [
        Row(children: [
          // Branding panel
          if (MediaQuery.of(context).size.width >= 1050)
            Container(
              width: 380,
              color: AppColors.primary,
              padding: const EdgeInsets.fromLTRB(36, 46, 36, 34),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ClipRRect(borderRadius: BorderRadius.circular(18), child: Image.asset('assets/images/logo.png', width: 96, height: 96, fit: BoxFit.cover)),
                const SizedBox(height: 22),
                const Text('ACAPOS', style: TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
                const SizedBox(height: 6),
                const Text('Advanced Cashier & Accounting\nPoint of Sales', style: TextStyle(color: Color(0xFFBFD3EA), fontSize: 14.5, height: 1.45)),
                const SizedBox(height: 34),
                for (final f in const [
                  (Icons.offline_bolt_outlined, 'Offline-first', 'Berjalan penuh tanpa koneksi internet.'),
                  (Icons.storage_rounded, 'Multi-database', 'Satu client, satu database SQLite mandiri.'),
                  (Icons.calculate_outlined, 'Akuntansi double-entry', 'Jurnal otomatis, buku besar, neraca seimbang.'),
                  (Icons.print_outlined, 'Printer thermal', 'Deteksi printer Windows, ESC/POS, cash drawer.'),
                  (Icons.backup_outlined, 'Backup & restore', 'Snapshot SQLite konsisten + data pendukung.'),
                ]) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Container(width: 34, height: 34, decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(9)), child: Icon(f.$1, color: const Color(0xFF93C5FD), size: 18)),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(f.$2, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13.5)),
                        const SizedBox(height: 2),
                        Text(f.$3, style: const TextStyle(color: Color(0xFFA9BCD3), fontSize: 12, height: 1.35)),
                      ])),
                    ]),
                  ),
                ],
                const Spacer(),
                Text('Versi $kAppVersion  ·  Windows Desktop', style: const TextStyle(color: Color(0xFF8195AE), fontSize: 11.5)),
              ]),
            ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 26, 28, 12),
                child: PageHeader(
                  title: 'Database Manager',
                  subtitle: 'Pilih database client untuk mulai bekerja, atau buat database baru.',
                  actions: [
                    OutlinedButton.icon(onPressed: _loading ? null : () => _load(validate: true), icon: const Icon(Icons.refresh, size: 17), label: const Text('Refresh')),
                    FilledButton.icon(onPressed: _busyId == null && !busy ? _create : null, icon: const Icon(Icons.add, size: 18), label: const Text('Tambah Database')),
                  ],
                ),
              ),
              if (_localError != null || session.error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 0, 28, 8),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.danger.withValues(alpha: 0.3))),
                    child: Row(children: [const Icon(Icons.error_outline, color: AppColors.danger, size: 18), const SizedBox(width: 8), Expanded(child: Text(_localError ?? session.error!, style: const TextStyle(fontSize: 12.5, color: AppColors.danger)))]),
                  ),
                ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _dbs.isEmpty
                        ? Center(child: Padding(padding: const EdgeInsets.all(32), child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 520),
                            child: AppCard(
                              padding: const EdgeInsets.all(28),
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                const Icon(Icons.storage_rounded, size: 52, color: AppColors.primary),
                                const SizedBox(height: 12),
                                const Text('Belum ada database', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                                const SizedBox(height: 6),
                                Text('Buat database pertama untuk client Anda. ACAPOS akan menyiapkan seluruh tabel, akuntansi awal, pengaturan, dan akun Superadmin default secara otomatis.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: context.mutedColor, height: 1.45)),
                                const SizedBox(height: 16),
                                FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add, size: 18), label: const Text('Buat Database Pertama')),
                              ]),
                            ),
                          )))
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(28, 4, 28, 20),
                            itemCount: _dbs.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 12),
                            itemBuilder: (ctx, i) => _DatabaseCard(
                              info: _dbs[i], busy: _busyId == _dbs[i].id || (busy && _busyId != null),
                              onOpen: () => _open(_dbs[i]), onRename: () => _rename(_dbs[i]), onBackup: () => _backup(_dbs[i]),
                              onRestore: () => _restore(_dbs[i]), onValidate: () => _validate(_dbs[i]), onDelete: () => _delete(_dbs[i]),
                            ),
                          ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 8, 28, 14),
                child: Row(children: [
                  Icon(Icons.folder_outlined, size: 14, color: context.mutedColor),
                  const SizedBox(width: 6),
                  Expanded(child: Text('Lokasi penyimpanan: ${ref.watch(appPathsProvider).root}', style: TextStyle(fontSize: 11, color: context.mutedColor), overflow: TextOverflow.ellipsis)),
                  Text('${_dbs.length} database', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: context.mutedColor)),
                ]),
              ),
            ]),
          ),
        ]),
        if (busy) Container(color: Colors.black.withValues(alpha: 0.35), child: const Center(child: Card(child: Padding(padding: EdgeInsets.all(22), child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(), SizedBox(height: 12), Text('Membuka database...', style: TextStyle(fontWeight: FontWeight.w600))]))))),
      ]),
    );
  }
}

class _DatabaseCard extends StatelessWidget {
  const _DatabaseCard({required this.info, required this.busy, required this.onOpen, required this.onRename, required this.onBackup, required this.onRestore, required this.onValidate, required this.onDelete});
  final DatabaseInfo info;
  final bool busy;
  final VoidCallback onOpen, onRename, onBackup, onRestore, onValidate, onDelete;

  @override
  Widget build(BuildContext context) {
    final missing = info.status == 'missing';
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 44, height: 44, decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)), child: Icon(missing ? Icons.folder_off_outlined : Icons.storage_rounded, color: missing ? AppColors.danger : AppColors.primary)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(info.name, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800), overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 8),
              StatusChip(status: info.status, label: switch (info.status) { 'ok' => 'Sehat', 'missing' => 'File hilang', 'invalid' => 'Rusak', _ => 'Belum divalidasi' }),
            ]),
            const SizedBox(height: 4),
            Text(info.path, style: TextStyle(fontSize: 11.5, color: context.mutedColor), maxLines: 1, overflow: TextOverflow.ellipsis),
          ])),
          const SizedBox(width: 12),
          if (busy) const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
          else FilledButton.icon(onPressed: missing ? null : onOpen, icon: const Icon(Icons.login_rounded, size: 17), label: const Text('Pilih & Login')),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 18, runSpacing: 6, children: [
          _Meta(icon: Icons.description_outlined, text: 'Ukuran: ${formatFileSize(info.sizeBytes)}'),
          _Meta(icon: Icons.event_outlined, text: 'Dibuat: ${Dates.displayTime(info.createdAt)}'),
          _Meta(icon: Icons.dataset_outlined, text: 'File: ${info.fileName}'),
        ]),
        const SizedBox(height: 10),
        Divider(color: context.cardBorder),
        const SizedBox(height: 6),
        Wrap(spacing: 4, runSpacing: 4, children: [
          _CardAction(icon: Icons.drive_file_rename_outline, label: 'Ubah Nama', onTap: busy ? null : onRename),
          _CardAction(icon: Icons.backup_outlined, label: 'Backup', onTap: busy ? null : onBackup),
          _CardAction(icon: Icons.restore, label: 'Restore', onTap: busy || missing ? null : onRestore),
          _CardAction(icon: Icons.verified_outlined, label: 'Validasi', onTap: busy || missing ? null : onValidate),
          _CardAction(icon: Icons.delete_outline, label: 'Hapus', color: AppColors.danger, onTap: busy ? null : onDelete),
        ]),
      ]),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 14, color: context.mutedColor), const SizedBox(width: 5), Text(text, style: TextStyle(fontSize: 12, color: context.mutedColor))]);
}

class _CardAction extends StatelessWidget {
  const _CardAction({required this.icon, required this.label, required this.onTap, this.color});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: onTap,
    icon: Icon(icon, size: 16),
    label: Text(label),
    style: TextButton.styleFrom(foregroundColor: color ?? (context.isDark ? const Color(0xFF93C5FD) : AppColors.primary), padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8)),
  );
}
