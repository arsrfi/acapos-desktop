import 'dart:io';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/models.dart';
import 'formatters.dart';

/// Ekspor laporan/daftar ke PDF & Excel, serta impor Excel.
class ExportService {
  static Future<Uint8List> reportPdf(ReportTable table, {required String companyName, String? companyAddress}) async {
    final doc = pw.Document(title: table.title, author: companyName);
    final landscape = table.columns.length >= 5;
    final numericAlign = <int, pw.AlignmentGeometry>{
      for (final i in table.numericColumns) i: pw.Alignment.centerRight,
    };
    final data = <List<dynamic>>[table.columns, ...table.rows];
    doc.addPage(pw.MultiPage(
      pageFormat: landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      header: (ctx) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(companyName.isEmpty ? 'ACAPOS' : companyName, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.blueGrey900)),
        if ((companyAddress ?? '').trim().isNotEmpty) pw.Text(companyAddress!.trim(), style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
        pw.SizedBox(height: 10),
        pw.Text(table.title, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
        if ((table.subtitle ?? '').isNotEmpty) pw.Text(table.subtitle!, style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
        pw.Divider(color: PdfColors.grey400),
      ]),
      footer: (ctx) => pw.Column(children: [
        if ((table.footer ?? '').isNotEmpty) ...[
          pw.Divider(color: PdfColors.grey400),
          pw.Align(alignment: pw.Alignment.centerLeft, child: pw.Text(table.footer!, style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold))),
        ],
        pw.SizedBox(height: 4),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('Dicetak: ${Dates.displayTime(Dates.now())}', style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey600)),
          pw.Text('Halaman ${ctx.pageNumber} / ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey600)),
        ]),
      ]),
      build: (ctx) => [
        pw.TableHelper.fromTextArray(
          data: data,
          headerCount: 1,
          headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
          headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey800),
          cellStyle: const pw.TextStyle(fontSize: 7.5),
          cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3.5),
          cellAlignments: numericAlign,
          headerAlignments: numericAlign,
          oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
        ),
      ],
    ));
    return doc.save();
  }

  static String _sheetName(String input) {
    var s = input.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
    if (s.isEmpty) s = 'Laporan';
    if (s.length > 31) s = s.substring(0, 31);
    return s;
  }

  static Uint8List reportExcel(ReportTable table, {String? sheetName}) {
    final excel = Excel.createExcel();
    final name = _sheetName(sheetName ?? table.title);
    final sheet = excel[name];
    sheet.appendRow([TextCellValue(table.title)]);
    if ((table.subtitle ?? '').isNotEmpty) sheet.appendRow([TextCellValue(table.subtitle!)]);
    sheet.appendRow([]);
    sheet.appendRow([for (final c in table.columns) TextCellValue(c)]);
    for (final row in table.rows) {
      final values = <CellValue?>[];
      for (var i = 0; i < row.length; i++) {
        final text = row[i];
        if (table.numericColumns.contains(i)) {
          final asInt = int.tryParse(text);
          if (asInt != null) {
            values.add(IntCellValue(asInt));
          } else {
            final asDouble = double.tryParse(text);
            values.add(asDouble != null ? DoubleCellValue(asDouble) : TextCellValue(text));
          }
        } else {
          values.add(TextCellValue(text));
        }
      }
      sheet.appendRow(values);
    }
    if ((table.footer ?? '').isNotEmpty) {
      sheet.appendRow([]);
      sheet.appendRow([TextCellValue(table.footer!)]);
    }
    for (final s in excel.tables.keys.toList()) {
      if (s != name) {
        excel.delete(s);
      }
    }
    final bytes = excel.encode();
    if (bytes == null) throw StateError('Gagal membuat file Excel.');
    return Uint8List.fromList(bytes);
  }

  static Future<String?> saveBytes(Uint8List bytes, String fileName, String extension) async {
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Simpan $fileName',
      fileName: '$fileName.$extension',
      type: FileType.custom,
      allowedExtensions: [extension],
      bytes: bytes,
    );
    if (path == null) return null;
    final file = File(path);
    // Sebagian platform sudah menulis bytes; pastikan file tersimpan.
    if (!await file.exists() || await file.length() == 0) {
      await file.writeAsBytes(bytes, flush: true);
    }
    return path;
  }

  static Future<String?> saveReportPdf(ReportTable table, {required String companyName, String? companyAddress, String? fileName}) async {
    final bytes = await reportPdf(table, companyName: companyName, companyAddress: companyAddress);
    return saveBytes(bytes, fileName ?? _safeName(table.title), 'pdf');
  }

  static Future<String?> saveReportExcel(ReportTable table, {String? fileName}) async {
    final bytes = reportExcel(table);
    return saveBytes(bytes, fileName ?? _safeName(table.title), 'xlsx');
  }

  static String _safeName(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9_\-]+'), '_');

  static Future<PlatformFile?> pickFile({required List<String> extensions}) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom, allowedExtensions: extensions, withData: true, allowMultiple: false,
    );
    if (result == null || result.files.isEmpty) return null;
    return result.files.first;
  }

  static List<List<String>> parseExcelRows(Uint8List bytes) {
    final excel = Excel.decodeBytes(bytes);
    final rows = <List<String>>[];
    if (excel.tables.isEmpty) return rows;
    final sheet = excel.tables[excel.tables.keys.first]!;
    for (final row in sheet.rows) {
      final texts = row.map((c) {
        final v = c?.value;
        if (v == null) return '';
        if (v is TextCellValue) return v.value.text?.trim() ?? v.value.toString().trim();
        return v.toString().trim();
      }).toList();
      if (texts.any((t) => t.isNotEmpty)) rows.add(texts);
    }
    return rows;
  }
}
