import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:barcode/barcode.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show ConflictAlgorithm;
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../data/database_manager.dart';
import '../domain/models.dart';
import 'app_paths.dart';
import 'database.dart';
import 'errors.dart';
import 'formatters.dart';
import 'services.dart';

class PrinterInfo {
  PrinterInfo({required this.name, this.isDefault = false, this.status = '', this.driver = ''});
  final String name;
  final bool isDefault;
  final String status;
  final String driver;
}

/// Deteksi printer Windows (Print Spooler) dan pengiriman raw ESC/POS.
class PrinterService {
  PrinterService(this.appDb, this.paths);
  final AppDatabase appDb;
  final AppPaths paths;

  Future<PrinterConfig> config() async {
    final rows = await appDb.db.query('printer_settings', where: 'id = 1', limit: 1);
    if (rows.isEmpty) {
      await appDb.db.insert('printer_settings', {'id': 1, 'updated_at': Dates.dateTime(Dates.now())}, conflictAlgorithm: ConflictAlgorithm.ignore);
      final again = await appDb.db.query('printer_settings', where: 'id = 1', limit: 1);
      return PrinterConfig(again.isEmpty ? <String, dynamic>{} : Map<String, dynamic>.from(again.first));
    }
    return PrinterConfig(Map<String, dynamic>.from(rows.first));
  }

  Future<void> saveConfig(PrinterConfig cfg, SessionUser actor) async {
    if (!actor.can('printer.manage')) throw PermissionException();
    final values = Map<String, dynamic>.from(cfg.values)..remove('id')..['updated_at'] = Dates.dateTime(Dates.now());
    // Pastikan tipe data konsisten.
    for (final k in values.keys.toList()) {
      if (k.startsWith('show_') && values[k] is bool) values[k] = (values[k] as bool) ? 1 : 0;
    }
    await appDb.db.update('printer_settings', values, where: 'id = 1');
    await AuditLogger.log(appDb.db, userId: actor.user.id, username: actor.user.username, action: 'printer.settings_updated',
        module: 'printer', reference: cfg.printerName, after: {'printer': cfg.printerName, 'paper': cfg.paperWidth, 'cutter': cfg.autoCutter, 'drawer': cfg.cashDrawer});
  }

  Future<void> resetConfig(SessionUser actor) async {
    if (!actor.can('printer.manage')) throw PermissionException();
    await appDb.db.update('printer_settings', {
      'printer_name': '', 'paper_width': '80', 'margin_left': 2.0, 'margin_right': 2.0, 'copies': 1,
      'header_text': '', 'footer_text': 'Terima kasih telah berbelanja', 'show_logo': 1, 'show_company': 1,
      'show_address': 1, 'show_phone': 1, 'show_customer': 1, 'show_customer_address': 0,
      'show_customer_phone': 0, 'show_cashier': 1, 'show_date': 1, 'show_time': 1, 'show_receipt_no': 1,
      'show_barcode': 0, 'show_qr': 0, 'show_discount': 1, 'show_tax': 1, 'show_payment': 1, 'show_change': 1,
      'auto_cutter': 'auto', 'cash_drawer': 'none', 'drawer_pin': 0, 'use_escpos': 1,
      'updated_at': Dates.dateTime(Dates.now()),
    }, where: 'id = 1');
    await AuditLogger.log(appDb.db, userId: actor.user.id, username: actor.user.username, action: 'printer.settings_reset', module: 'printer');
  }

  /// Daftar printer terinstal melalui Windows Print Spooler.
  Future<List<PrinterInfo>> listPrinters() async {
    if (!Platform.isWindows) return [];
    // Widget test memakai fake-async; proses PowerShell tidak dapat selesai di sana.
    if (const bool.fromEnvironment('FLUTTER_TEST') || Platform.environment['FLUTTER_TEST'] == 'true') return [];
    try {
      const script = "Get-CimInstance Win32_Printer | Select-Object Name,Default,PrinterStatus,DriverName | ConvertTo-Json -Compress";
      final res = await Process.run('powershell', ['-NoProfile', '-NonInteractive', '-Command', script], stdoutEncoding: utf8, stderrEncoding: utf8).timeout(const Duration(seconds: 20));
      final out = (res.stdout as String).trim();
      if (out.isEmpty) return [];
      final decoded = jsonDecode(out);
      final list = decoded is List ? decoded : [decoded];
      return list.whereType<Map>().map((m) {
        final statusCode = m['PrinterStatus'];
        final statusText = switch (statusCode) {
          1 => 'Other', 2 => 'Unknown', 3 => 'Idle', 4 => 'Printing', 5 => 'Warmup', 6 => 'Stopped', 7 => 'Offline',
          _ => statusCode?.toString() ?? '-',
        };
        return PrinterInfo(name: m['Name']?.toString() ?? '', isDefault: m['Default'] == true,
            status: statusText, driver: m['DriverName']?.toString() ?? '');
      }).where((e) => e.name.isNotEmpty).toList();
    } catch (e) {
      appLogger.w('Gagal mendeteksi printer: $e');
      return [];
    }
  }

  Future<void> _ensureRawScript() async {
    final script = File(p.join(paths.tempDir, 'acapos_rawprint.ps1'));
    if (await script.exists()) return;
    await script.parent.create(recursive: true);
    await script.writeAsString(r'''
param([string]$Printer, [string]$File)
$code = @"
using System;
using System.Runtime.InteropServices;
public class AcaposRawPrinter {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  public struct DOCINFOW {
    [MarshalAs(UnmanagedType.LPWStr)] public string pDocName;
    [MarshalAs(UnmanagedType.LPWStr)] public string pOutputFile;
    [MarshalAs(UnmanagedType.LPWStr)] public string pDataType;
  }
  [DllImport("winspool.drv", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool OpenPrinter(string name, out IntPtr h, IntPtr pDefault);
  [DllImport("winspool.drv", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool StartDocPrinter(IntPtr h, int level, ref DOCINFOW doc);
  [DllImport("winspool.drv", SetLastError=true)] static extern bool StartPagePrinter(IntPtr h);
  [DllImport("winspool.drv", SetLastError=true)] static extern bool WritePrinter(IntPtr h, byte[] data, int count, out int written);
  [DllImport("winspool.drv", SetLastError=true)] static extern bool EndPagePrinter(IntPtr h);
  [DllImport("winspool.drv", SetLastError=true)] static extern bool EndDocPrinter(IntPtr h);
  [DllImport("winspool.drv", SetLastError=true)] static extern bool ClosePrinter(IntPtr h);
  public static string Send(string printer, byte[] data) {
    IntPtr h;
    if (!OpenPrinter(printer, out h, IntPtr.Zero)) return "ERR: OpenPrinter gagal (" + Marshal.GetLastWin32Error() + ")";
    try {
      DOCINFOW di = new DOCINFOW();
      di.pDocName = "ACAPOS Receipt"; di.pDataType = "RAW"; di.pOutputFile = null;
      if (!StartDocPrinter(h, 1, ref di)) return "ERR: StartDocPrinter gagal (" + Marshal.GetLastWin32Error() + ")";
      if (!StartPagePrinter(h)) { EndDocPrinter(h); return "ERR: StartPagePrinter gagal"; }
      int written;
      bool ok = WritePrinter(h, data, data.Length, out written);
      EndPagePrinter(h); EndDocPrinter(h);
      return ok ? "OK" : "ERR: WritePrinter gagal (" + Marshal.GetLastWin32Error() + ")";
    } finally { ClosePrinter(h); }
  }
}
"@
Add-Type -TypeDefinition $code
$bytes = [System.IO.File]::ReadAllBytes($File)
$result = [AcaposRawPrinter]::Send($Printer, $bytes)
Write-Output $result
if ($result -ne "OK") { exit 1 }
''');
  }

  /// Kirim byte mentah (ESC/POS) langsung ke antrean printer Windows.
  Future<void> sendRaw(String printerName, Uint8List bytes) async {
    if (!Platform.isWindows) throw AppException('Cetak langsung hanya didukung di Windows.');
    if (printerName.trim().isEmpty) throw ValidationException('Pilih printer terlebih dahulu.');
    await paths.ensureBase();
    await _ensureRawScript();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final rawFile = File(p.join(paths.tempDir, 'print_$stamp.bin'));
    await rawFile.writeAsBytes(bytes, flush: true);
    try {
      final res = await Process.run('powershell', [
        '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File',
        p.join(paths.tempDir, 'acapos_rawprint.ps1'), '-Printer', printerName, '-File', rawFile.path,
      ], stdoutEncoding: utf8, stderrEncoding: utf8).timeout(const Duration(seconds: 30));
      final out = '${res.stdout}${res.stderr}'.trim();
      if (res.exitCode != 0 || !out.contains('OK')) {
        throw AppException('Gagal mengirim data ke printer: ${out.isEmpty ? 'exit ${res.exitCode}' : out}');
      }
    } finally {
      try { if (await rawFile.exists()) await rawFile.delete(); } catch (_) {}
    }
  }

  /// Cetak PDF melalui driver printer (fallback kompatibilitas). Tanpa nama printer → dialog cetak.
  Future<void> printPdfBytes(Uint8List pdf, String printerName, {int copies = 1}) async {
    if (printerName.trim().isEmpty) {
      final ok = await Printing.layoutPdf(name: 'ACAPOS', onLayout: (_) async => pdf);
      if (!ok) throw AppException('Pencetakan dibatalkan.');
      return;
    }
    final printer = Printer(url: printerName, name: printerName);
    for (var i = 0; i < (copies < 1 ? 1 : copies); i++) {
      final ok = await Printing.directPrintPdf(printer: printer, name: 'ACAPOS', onLayout: (_) async => pdf);
      if (!ok) throw AppException('Printer "$printerName" gagal mencetak.');
    }
  }
}

/// Penyusun perintah ESC/POS.
class EscPos {
  final BytesBuilder _b = BytesBuilder();
  static Uint8List _bytes(String s) {
    final out = <int>[];
    for (final r in s.runes) {
      if (r == 10) { out.add(10); } else if (r <= 255) { out.add(r); } else if (r == 0x2013 || r == 0x2014) { out.add(45); } else { out.add(63); }
    }
    return Uint8List.fromList(out);
  }
  void init() => _b.add([0x1B, 0x40]);
  void align(int a) => _b.add([0x1B, 0x61, a]);
  void bold(bool on) => _b.add([0x1B, 0x45, on ? 1 : 0]);
  void doubleSize(bool on) => _b.add([0x1D, 0x21, on ? 0x11 : 0x00]);
  void raw(List<int> bytes) => _b.add(bytes);
  void line(String text) { _b.add(_bytes(text)); _b.add([10]); }
  void feed([int n = 1]) { for (var i = 0; i < n; i++) { _b.add([10]); } }
  void cut() => _b.add([0x1D, 0x56, 0x42, 0x00]);
  void drawer({int pin = 0}) => _b.add([0x1B, 0x70, pin == 1 ? 1 : 0, 0x19, 0xFA]);
  void qr(String data) {
    final d = _bytes(data);
    final len = d.length + 3;
    _b.add([0x1D, 0x28, 0x6B, 0x04, 0x00, 0x31, 0x41, 0x32, 0x00]);
    _b.add([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, 0x06]);
    _b.add([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 0x31]);
    _b.add([0x1D, 0x28, 0x6B, len & 0xFF, (len >> 8) & 0xFF, 0x31, 0x50, 0x30, ...d]);
    _b.add([0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30]);
  }
  Uint8List build() => _b.toBytes();
}

class ReceiptLine {
  ReceiptLine(this.text, {this.align = 'left', this.bold = false, this.big = false, this.image = false});
  final String text;
  final String align; // left | center | right
  final bool bold;
  final bool big;
  final bool image;
}

class ReceiptLayout {
  ReceiptLayout({
    required this.lines, required this.width, required this.sale, required this.details,
    required this.payments, required this.config, required this.companyName, required this.logoBytes,
    required this.openDrawer, required this.useQr, required this.useBarcode, required this.extraFooter,
  });
  final List<ReceiptLine> lines;
  final int width;
  final Map<String, dynamic> sale;
  final List<Map<String, dynamic>> details;
  final List<Map<String, dynamic>> payments;
  final PrinterConfig config;
  final String companyName;
  final Uint8List? logoBytes;
  final bool openDrawer;
  final bool useQr;
  final bool useBarcode;
  final String extraFooter;

  bool get cut => config.autoCutter != 'off';
}

/// Struk: layout teks (untuk preview & ESC/POS) dan PDF termal (fallback driver).
class ReceiptService {
  static String _twoCol(String left, String right, int width) {
    final space = width - left.length - right.length;
    if (space >= 1) return '$left${' ' * space}$right';
    return '$left\n${' ' * (width - right.length < 0 ? 0 : width - right.length)}$right';
  }

  static List<String> _wrap(String text, int width) {
    final words = text.split(' ');
    final out = <String>[];
    var cur = '';
    for (final w in words) {
      if (w.length > width) {
        if (cur.isNotEmpty) { out.add(cur); cur = ''; }
        var rest = w;
        while (rest.length > width) {
          out.add(rest.substring(0, width));
          rest = rest.substring(width);
        }
        cur = rest;
        continue;
      }
      if (cur.isEmpty) { cur = w; } else if (cur.length + 1 + w.length <= width) { cur = '$cur $w'; } else { out.add(cur); cur = w; }
    }
    if (cur.isNotEmpty) out.add(cur);
    return out.isEmpty ? [''] : out;
  }

  static ReceiptLayout buildLayout({
    required Map<String, dynamic> sale,
    required List<Map<String, dynamic>> details,
    required List<Map<String, dynamic>> payments,
    required Map<String, String> company,
    required PrinterConfig config,
    Uint8List? logoBytes,
    bool openDrawer = false,
  }) {
    final width = config.paperWidth == '58' ? 32 : 48;
    final lines = <ReceiptLine>[];
    void add(String text, {String align = 'left', bool bold = false, bool big = false}) {
      for (final l in _wrap(text, big ? width ~/ 2 : width)) {
        lines.add(ReceiptLine(l, align: align, bold: bold, big: big));
      }
    }
    void center(String text, {bool bold = false, bool big = false}) => add(text, align: 'center', bold: bold, big: big);
    void kv(String k, String v, {bool bold = false}) {
      final w = bold ? width : width;
      for (final l in _twoCol(k, v, w).split('\n')) {
        lines.add(ReceiptLine(l, bold: bold));
      }
    }
    final div = '-' * width;
    final dbl = '=' * width;

    if (config.showLogo && logoBytes != null) {
      lines.add(ReceiptLine('', align: 'center', image: true));
    }
    if (config.headerText.trim().isNotEmpty) center(config.headerText.trim(), bold: true);
    if (config.showCompany) center(company['company.name']?.isNotEmpty == true ? company['company.name']! : 'ACAPOS', bold: true, big: width == 48);
    if (config.showAddress && (company['company.address'] ?? '').trim().isNotEmpty) center(company['company.address']!.trim());
    if (config.showPhone && (company['company.phone'] ?? '').trim().isNotEmpty) center('Telp: ${company['company.phone']!.trim()}');
    lines.add(ReceiptLine(dbl));
    if (config.showReceiptNo) add('No   : ${sale['number']}');
    if (config.showDate || config.showTime) {
      final dt = DateTime.tryParse(sale['date']?.toString() ?? '');
      final ds = config.showDate ? Dates.display(dt) : '';
      final ts = config.showTime && dt != null ? Dates.time(dt) : '';
      add('Tgl  : ${[ds, ts].where((e) => e.isNotEmpty).join(' ')}');
    }
    if (config.showCashier) add('Kasir: ${sale['cashier_name'] ?? '-'}');
    if (config.showCustomer) add('Plgg : ${sale['customer_name'] ?? 'Pelanggan Umum'}');
    if (config.showCustomerAddress && (sale['customer_address'] ?? '').toString().trim().isNotEmpty) add('Alamat: ${sale['customer_address']}');
    if (config.showCustomerPhone && (sale['customer_phone'] ?? '').toString().trim().isNotEmpty) add('Telp : ${sale['customer_phone']}');
    lines.add(ReceiptLine(div));
    var totalQty = 0;
    for (final d in details) {
      final qty = d['qty'] as int;
      totalQty += qty;
      add(d['item_name'].toString(), bold: true);
      kv('  $qty ${d['unit_name']} x ${Money.format(d['price'] as int)}', Money.format(d['total'] as int));
      if (config.showDiscount && (d['discount'] as int) > 0) add('  Diskon -${Money.format(d['discount'] as int)}');
      if ((d['notes'] ?? '').toString().trim().isNotEmpty) add('  * ${d['notes']}');
    }
    lines.add(ReceiptLine(div));
    kv('Total Item', '$totalQty');
    kv('Subtotal', Money.format(sale['subtotal'] as int));
    if (config.showDiscount && (sale['discount'] as int) > 0) kv('Diskon', '-${Money.format(sale['discount'] as int)}');
    if (config.showTax && (sale['tax'] as int) > 0) kv('Pajak', Money.format(sale['tax'] as int));
    if ((sale['extra_fee'] as int) > 0) kv('Biaya Tambahan', Money.format(sale['extra_fee'] as int));
    lines.add(ReceiptLine(div));
    lines.add(ReceiptLine(_twoCol('GRAND TOTAL', Money.format(sale['total'] as int), width ~/ 2), bold: true, big: true));
    lines.add(ReceiptLine(div));
    if (config.showPayment) {
      for (final pm in payments) {
        kv(PaymentMethodsLabel.of(pm['method'].toString()), Money.format(pm['amount'] as int));
      }
      if ((sale['paid'] as int) > 0) kv('Dibayar', Money.format(sale['paid'] as int));
    }
    if ((sale['due'] as int) > 0) kv('Belum Dibayar', Money.format(sale['due'] as int), bold: true);
    if (config.showChange && (sale['change'] as int) > 0) kv('Kembalian', Money.format(sale['change'] as int));
    if ((sale['notes'] ?? '').toString().trim().isNotEmpty) add('Catatan: ${sale['notes']}');
    lines.add(ReceiptLine(div));
    if (config.footerText.trim().isNotEmpty) center(config.footerText.trim());
    final extra = (company['company.receipt_footer'] ?? '').trim();
    if (extra.isNotEmpty && extra != config.footerText.trim()) center(extra);
    if (config.flag('show_barcode') || config.flag('show_qr')) {
      lines.add(ReceiptLine('', align: 'center', image: true));
    }
    final suffix = config.flag('show_qr') ? '\n\n\n\n' : (config.flag('show_barcode') ? '\n\n' : '');
    return ReceiptLayout(
      lines: lines, width: width, sale: sale, details: details, payments: payments, config: config,
      companyName: company['company.name']?.isNotEmpty == true ? company['company.name']! : 'ACAPOS',
      logoBytes: logoBytes, openDrawer: openDrawer, useQr: config.flag('show_qr'),
      useBarcode: config.flag('show_barcode'), extraFooter: suffix,
    );
  }

  static Uint8List escPos(ReceiptLayout layout) {
    final esc = EscPos()..init();
    for (final l in layout.lines) {
      if (l.image) continue; // gambar/QR ditangani PDF; ESC/POS QR dicetak di bawah.
      esc.align(l.align == 'center' ? 1 : (l.align == 'right' ? 2 : 0));
      esc.bold(l.bold);
      esc.doubleSize(l.big);
      esc.line(l.text);
    }
    esc.bold(false);
    esc.doubleSize(false);
    if (layout.useQr) {
      esc.align(1);
      esc.qr(layout.sale['number'].toString());
      esc.feed(3);
    }
    esc.feed(3);
    if (layout.openDrawer && layout.config.cashDrawer == 'on') {
      esc.drawer(pin: layout.config.drawerPin);
    }
    if (layout.cut) esc.cut();
    return esc.build();
  }

  static Future<Uint8List> pdf(ReceiptLayout layout, {Uint8List? logoBytes}) async {
    final doc = pw.Document(title: 'Struk ${layout.sale['number']}');
    final widthMm = layout.config.paperWidth == '58' ? 58.0 : 80.0;
    final widthPt = widthMm * PdfPageFormat.mm;
    final marginL = layout.config.marginLeft * PdfPageFormat.mm;
    final marginR = layout.config.marginRight * PdfPageFormat.mm;
    const marginV = 8.0;
    final bodyWidth = widthPt - marginL - marginR;
    final bigFont = layout.config.paperWidth == '58' ? 8.5 : 9.5;
    final smallFont = layout.config.paperWidth == '58' ? 6.8 : 8.0;
    final children = <pw.Widget>[];
    final logo = logoBytes ?? layout.logoBytes;
    for (final l in layout.lines) {
      if (l.image) {
        if (l != layout.lines.first || logo == null) continue;
        children.add(pw.Center(child: pw.Image(pw.MemoryImage(logo), width: bodyWidth * 0.45, height: 48, fit: pw.BoxFit.contain)));
        children.add(pw.SizedBox(height: 3));
        continue;
      }
      children.add(pw.SizedBox(
        width: bodyWidth,
        child: pw.Text(
          l.text,
          textAlign: l.align == 'center' ? pw.TextAlign.center : (l.align == 'right' ? pw.TextAlign.right : pw.TextAlign.left),
          style: pw.TextStyle(font: pw.Font.courier(), fontSize: l.big ? bigFont + 1.5 : smallFont + 0.4,
              fontWeight: l.bold ? pw.FontWeight.bold : pw.FontWeight.normal, height: 1.22),
        ),
      ));
    }
    if (layout.useBarcode) {
      children.add(pw.SizedBox(height: 4));
      children.add(pw.Center(child: pw.BarcodeWidget(barcode: Barcode.code128(), data: layout.sale['number'].toString(), width: bodyWidth * 0.8, height: 28)));
    }
    if (layout.useQr) {
      children.add(pw.SizedBox(height: 4));
      children.add(pw.Center(child: pw.BarcodeWidget(barcode: Barcode.qrCode(), data: layout.sale['number'].toString(), width: 58, height: 58)));
    }
    final hasLogo = layout.lines.isNotEmpty && layout.lines.first.image && logo != null;
    final estHeight = marginV * 2 + (hasLogo ? 58.0 : 0.0) +
        layout.lines.where((l) => !l.image).fold<double>(0, (s, l) => s + (l.big ? bigFont + 1.5 : smallFont + 0.4) * 1.35) +
        (layout.useBarcode ? 38.0 : 0.0) + (layout.useQr ? 68.0 : 0.0) + 12;
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat(widthPt, estHeight, marginLeft: marginL, marginRight: marginR, marginTop: marginV, marginBottom: marginV),
      build: (ctx) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: children),
    ));
    return doc.save();
  }

  /// Cetak struk. Mengembalikan cara cetak yang dipakai ('escpos' | 'driver' | 'dialog').
  static Future<String> printLayout(PrinterService printerService, ReceiptLayout layout, {required Uint8List? logoBytes}) async {
    final cfg = layout.config;
    final printerName = cfg.printerName.trim();
    if (printerName.isNotEmpty && Platform.isWindows && cfg.useEscPos) {
      final bytes = escPos(layout);
      for (var i = 0; i < (cfg.copies < 1 ? 1 : cfg.copies); i++) {
        await printerService.sendRaw(printerName, bytes);
      }
      return 'escpos';
    }
    final pdfBytes = await ReceiptService.pdf(layout, logoBytes: logoBytes);
    await printerService.printPdfBytes(pdfBytes, printerName, copies: cfg.copies);
    return printerName.isEmpty ? 'dialog' : 'driver';
  }
}

class PaymentMethodsLabel {
  static String of(String code) {
    switch (code) {
      case 'cash': return 'Tunai';
      case 'transfer': return 'Transfer Bank';
      case 'qris': return 'QRIS';
      case 'debit': return 'Kartu Debit';
      case 'credit': return 'Kredit / Piutang';
      case 'ewallet': return 'E-Wallet';
      default: return code;
    }
  }
}

/// Helper kecil untuk ukuran file di UI.
String formatFileSize(int bytes) => DatabaseManager.formatBytes(bytes);
