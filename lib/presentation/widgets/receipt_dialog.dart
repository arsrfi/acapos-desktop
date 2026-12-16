import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/printer_service.dart';
import '../../core/services.dart';
import '../widgets/common.dart';

/// Menampilkan pratinjau struk dan tombol cetak. Tidak pernah membuat transaksi baru.
Future<void> showReceiptDialog(BuildContext context, WidgetRef ref, int saleId, {bool openDrawer = false}) async {
  try {
    final detail = await ref.read(salesRepoProvider).saleDetail(saleId);
    if (detail == null) throw StateError('Transaksi tidak ditemukan.');
    final printerService = ref.read(printerServiceProvider);
    final cfg = await printerService.config();
    final company = await Settings.all(ref.read(appDatabaseProvider).db);
    Uint8List? logoBytes;
    final logoRel = (company['company.logo'] ?? '').trim();
    try {
      if (logoRel.isNotEmpty) {
        final id = ref.read(sessionProvider).database?.id ?? '';
        final f = File(p.isAbsolute(logoRel) ? logoRel : p.join(ref.read(appPathsProvider).imagesDir(id), logoRel));
        if (await f.exists()) logoBytes = await f.readAsBytes();
      }
      logoBytes ??= (await rootBundle.load('assets/images/logo.png')).buffer.asUint8List();
    } catch (_) {}
    final sale = detail['sale'] as Map<String, dynamic>;
    final details = (detail['details'] as List).cast<Map<String, dynamic>>();
    final payments = (detail['payments'] as List).cast<Map<String, dynamic>>();
    final layout = ReceiptService.buildLayout(
      sale: sale, details: details, payments: payments, company: company, config: cfg,
      logoBytes: logoBytes, openDrawer: openDrawer,
    );
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 780, maxHeight: MediaQuery.of(ctx).size.height * 0.9),
          child: _ReceiptDialogBody(layout: layout, detail: detail, printerService: printerService, logoBytes: logoBytes),
        ),
      ),
    );
  } catch (e) {
    if (context.mounted) showAppSnack(context, errorText(e), error: true);
  }
}

class _ReceiptDialogBody extends StatefulWidget {
  const _ReceiptDialogBody({required this.layout, required this.detail, required this.printerService, required this.logoBytes});
  final ReceiptLayout layout;
  final Map<String, dynamic> detail;
  final PrinterService printerService;
  final Uint8List? logoBytes;

  @override
  State<_ReceiptDialogBody> createState() => _ReceiptDialogBodyState();
}

class _ReceiptDialogBodyState extends State<_ReceiptDialogBody> {
  bool _printing = false;

  Future<void> _print() async {
    if (_printing) return;
    setState(() => _printing = true);
    try {
      final mode = await ReceiptService.printLayout(widget.printerService, widget.layout, logoBytes: widget.logoBytes);
      if (!mounted) return;
      final msg = switch (mode) { 'escpos' => 'Struk dikirim ke printer (ESC/POS).', 'driver' => 'Struk dikirim ke printer melalui driver Windows.', _ => 'Permintaan cetak selesai.' };
      showAppSnack(context, msg);
    } catch (e) {
      if (mounted) showAppSnack(context, 'Gagal mencetak: ${errorText(e)}', error: true);
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sale = widget.detail['sale'] as Map<String, dynamic>;
    final cfg = widget.layout.config;
    final cancelled = sale['status'] == 'cancelled';
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 15, 10, 12),
        child: Row(children: [
          const Icon(Icons.receipt_long_outlined, size: 21, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Struk ${sale['number']}', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
            Text('Pratinjau ${cfg.paperWidth} mm · Cetak ulang tidak membuat transaksi baru', style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
          ])),
          if (cancelled) const Padding(padding: EdgeInsets.only(right: 8), child: StatusChip(status: 'cancelled', label: 'DIBATALKAN')),
          IconButton(icon: const Icon(Icons.close, size: 20), onPressed: () => Navigator.pop(context)),
        ]),
      ),
      Divider(height: 1, color: context.cardBorder),
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(children: [
            if (cancelled) Container(
              margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.danger.withValues(alpha: 0.3))),
              child: const Row(children: [Icon(Icons.info_outline, size: 17, color: AppColors.danger), SizedBox(width: 8), Expanded(child: Text('Transaksi ini sudah dibatalkan. Struk dicetak sebagai arsip dengan tanda DIBATALKAN.', style: TextStyle(fontSize: 12)))]),
            ),
            ReceiptPreview(layout: widget.layout, logoBytes: widget.logoBytes),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(9)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.print_outlined, size: 17, color: context.mutedColor),
                const SizedBox(width: 8),
                Expanded(child: Text(
                  'Printer: ${cfg.printerName.trim().isEmpty ? 'Belum dipilih (dialog cetak sistem)' : cfg.printerName} · Kertas ${cfg.paperWidth} mm · ${cfg.copies}x salinan · Auto cutter: ${switch (cfg.autoCutter) { 'on' => 'Aktif', 'auto' => 'Otomatis (ikuti kemampuan printer)', _ => 'Nonaktif' }} · Laci kas: ${cfg.cashDrawer == 'on' ? 'Aktif' : 'Nonaktif'}',
                  style: TextStyle(fontSize: 11.5, color: context.mutedColor, height: 1.4),
                )),
              ]),
            ),
          ]),
        ),
      ),
      Divider(height: 1, color: context.cardBorder),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
        child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup')),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: _printing ? null : _print,
            icon: _printing ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.print, size: 18),
            label: Text(_printing ? 'Mencetak...' : 'Cetak Struk'),
          ),
        ]),
      ),
    ]);
  }
}

/// Pratinjau visual struk mengikuti lebar kertas, logo, header, footer, dan informasi transaksi.
class ReceiptPreview extends StatelessWidget {
  const ReceiptPreview({super.key, required this.layout, this.logoBytes});
  final ReceiptLayout layout;
  final Uint8List? logoBytes;

  @override
  Widget build(BuildContext context) {
    final is58 = layout.config.paperWidth == '58';
    final width = is58 ? 258.0 : 368.0;
    final fontSize = is58 ? 10.0 : 11.2;
    final logo = logoBytes ?? layout.logoBytes;
    final children = <Widget>[];
    for (var i = 0; i < layout.lines.length; i++) {
      final l = layout.lines[i];
      if (l.image) {
        if (i == 0 && logo != null) {
          children.add(Padding(padding: const EdgeInsets.only(bottom: 5), child: Image.memory(logo, height: 54, fit: BoxFit.contain)));
        } else if (layout.useQr) {
          children.add(Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Icon(Icons.qr_code_2, size: 62, color: Colors.black.withValues(alpha: 0.85))));
        } else if (layout.useBarcode) {
          children.add(Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Icon(Icons.view_week_outlined, size: 38, color: Colors.black.withValues(alpha: 0.85))));
        }
        continue;
      }
      children.add(SizedBox(
        width: double.infinity,
        child: Text(
          l.text.isEmpty ? ' ' : l.text,
          textAlign: l.align == 'center' ? TextAlign.center : (l.align == 'right' ? TextAlign.right : TextAlign.left),
          softWrap: true,
          style: TextStyle(
            fontFamily: 'Consolas', fontFamilyFallback: const ['Courier New', 'monospace'],
            fontSize: l.big ? fontSize + 4.6 : fontSize,
            fontWeight: l.bold ? FontWeight.w800 : FontWeight.w400,
            height: 1.28, color: const Color(0xFF111827),
            letterSpacing: 0.05,
          ),
        ),
      ));
    }
    return Container(
      width: width,
      padding: EdgeInsets.symmetric(horizontal: is58 ? 12 : 16, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: const Color(0xFFD1D5DB)),
        boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 14, offset: Offset(0, 5))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}
