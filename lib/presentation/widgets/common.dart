import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../core/app_paths.dart';
import '../../core/app_theme.dart';
import '../../core/errors.dart';
import '../../core/formatters.dart';

String errorText(Object e) {
  if (e is AppException) return e.message;
  final s = e.toString();
  if (s.contains('UNIQUE constraint failed')) return 'Data sudah ada (duplikat).';
  if (s.contains('FOREIGN KEY constraint failed')) return 'Data masih dipakai oleh data lain.';
  return s.replaceFirst('Exception: ', '');
}

void showAppSnack(BuildContext context, String message, {bool error = false, bool warning = false}) {
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.clearSnackBars();
  messenger.showSnackBar(SnackBar(
    content: Row(children: [
      Icon(error ? Icons.error_outline : (warning ? Icons.warning_amber_rounded : Icons.check_circle_outline),
          color: Colors.white, size: 18),
      const SizedBox(width: 8),
      Expanded(child: Text(message, style: const TextStyle(fontSize: 13))),
    ]),
    backgroundColor: error ? AppColors.danger : (warning ? AppColors.warning : const Color(0xFF15803D)),
    behavior: SnackBarBehavior.floating,
    width: 520,
    duration: Duration(seconds: error ? 5 : 3),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
  ));
}

Future<bool> runGuarded(BuildContext context, Future<void> Function() action, {String? success}) async {
  try {
    await action();
    if (success != null && context.mounted) showAppSnack(context, success);
    return true;
  } catch (e, st) {
    debugPrint('ACAPOS error: $e\n$st');
    if (context.mounted) showAppSnack(context, errorText(e), error: true);
    return false;
  }
}

/// Pembungkus kartu standar ACAPOS.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.title, this.subtitle, this.trailing, this.onTap});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Widget content;
    if (title == null) {
      content = Padding(padding: padding, child: child);
    } else {
      final header = Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title!, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700, fontSize: 14.5)),
          if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(subtitle!, style: TextStyle(fontSize: 12, color: context.mutedColor))),
        ])),
        ?trailing,
      ]);
      content = Padding(
        padding: padding,
        child: LayoutBuilder(
          builder: (ctx, constraints) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: constraints.hasTightHeight ? MainAxisSize.max : MainAxisSize.min,
            children: [
              header,
              const SizedBox(height: 12),
              if (constraints.hasTightHeight) Expanded(child: child) else child,
            ],
          ),
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        borderRadius: AppRadius.card,
        boxShadow: context.isDark ? const [] : AppShadows.soft,
      ),
      child: Material(
        color: context.cardBg,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.card, side: BorderSide(color: context.cardBorder)),
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? content : InkWell(onTap: onTap, child: content),
      ),
    );
  }
}

class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle, this.actions = const []});
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, fontSize: 24, letterSpacing: -0.4)),
          if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(subtitle!, style: TextStyle(fontSize: 13, color: context.mutedColor, height: 1.4))),
        ])),
        if (actions.isNotEmpty) Flexible(flex: 3, child: Padding(padding: const EdgeInsets.only(left: 12), child: Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: actions))),
      ],
    );
  }
}

class StatCard extends StatelessWidget {
  const StatCard({super.key, required this.title, required this.value, required this.icon, this.color, this.subtitle, this.onTap});
  final String title, value;
  final IconData icon;
  final Color? color;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.primary;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(15),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 40, height: 40,
            decoration: BoxDecoration(
              color: c.withValues(alpha: context.isDark ? 0.18 : 0.11),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: c),
          ),
          const Spacer(),
          Icon(Icons.arrow_outward_rounded, size: 15, color: context.mutedColor.withValues(alpha: onTap == null ? 0.25 : 0.55)),
        ]),
        const SizedBox(height: 12),
        Text(title, style: TextStyle(fontSize: 12, color: context.mutedColor, fontWeight: FontWeight.w600, letterSpacing: 0.1), maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 3),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.4, height: 1.1))),
        if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(subtitle!, style: TextStyle(fontSize: 11.5, color: context.mutedColor), maxLines: 1, overflow: TextOverflow.ellipsis)),
      ]),
    );
  }
}

Color statusColor(String status) {
  switch (status) {
    case 'posted': case 'completed': case 'approved': case 'ok': case 'success': case 'settled': return AppColors.success;
    case 'partial': case 'pending': case 'processing': case 'sent': case 'draft': case 'held': return AppColors.warning;
    case 'cancelled': case 'rejected': case 'missing': case 'invalid': case 'failed': return AppColors.danger;
    default: return AppColors.primary;
  }
}

String statusLabel(String status) {
  const map = {
    'posted': 'Posted', 'cancelled': 'Dibatalkan', 'draft': 'Draft', 'pending': 'Menunggu',
    'approved': 'Disetujui', 'processing': 'Diproses', 'partial': 'Sebagian', 'completed': 'Selesai',
    'sent': 'Terkirim', 'ok': 'Sehat', 'missing': 'Hilang', 'invalid': 'Rusak', 'success': 'Berhasil',
  };
  return map[status] ?? status;
}

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status, this.label, this.color});
  final String status;
  final String? label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(7)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 5, height: 5, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(label ?? statusLabel(status), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c, height: 1.15)),
      ]),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, this.icon = Icons.inbox_outlined, required this.title, this.message, this.action});
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 58, height: 58,
            decoration: BoxDecoration(color: context.softBg, shape: BoxShape.circle, border: Border.all(color: context.cardBorder)),
            child: Icon(icon, size: 26, color: context.mutedColor.withValues(alpha: 0.75)),
          ),
          const SizedBox(height: 12),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          if (message != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(message!, textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: context.mutedColor, height: 1.4))),
          if (action != null) Padding(padding: const EdgeInsets.only(top: 12), child: action!),
        ]),
        ),
      ),
    );
  }
}

class SearchField extends StatelessWidget {
  const SearchField({super.key, required this.controller, this.hint = 'Cari...', this.onChanged, this.onSubmitted, this.width});
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final double? width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        decoration: InputDecoration(
          hintText: hint, prefixIcon: const Icon(Icons.search, size: 18), prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 34),
          suffixIcon: controller.text.isEmpty ? null : IconButton(icon: const Icon(Icons.close, size: 16), onPressed: () { controller.clear(); onChanged?.call(''); }),
        ),
      ),
    );
  }
}

class AppTable extends StatelessWidget {
  const AppTable({super.key, required this.columns, required this.rows, this.minWidth = 700, this.emptyText = 'Belum ada data.'});
  final List<DataColumn> columns;
  final List<DataRow> rows;
  final double minWidth;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return EmptyState(title: emptyText);
    return LayoutBuilder(builder: (ctx, constraints) {
      final w = math.max(constraints.maxWidth, minWidth);
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: w),
          child: IconButtonTheme(
            data: IconButtonThemeData(
              style: IconButton.styleFrom(
                minimumSize: const Size(32, 32),
                maximumSize: const Size(36, 36),
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            child: DataTable(
              columnSpacing: 20,
              horizontalMargin: 16,
              headingRowHeight: 44,
              dataRowMinHeight: 44,
              dataRowMaxHeight: 58,
              dividerThickness: 1,
              showCheckboxColumn: false,
              headingRowColor: WidgetStatePropertyAll(context.softBg),
              dataRowColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.hovered)) {
                  return (context.isDark ? Colors.white : AppColors.primary).withValues(alpha: 0.035);
                }
                return Colors.transparent;
              }),
              headingTextStyle: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: context.mutedColor, letterSpacing: 0.35),
              dataTextStyle: const TextStyle(fontSize: 13),
              columns: columns,
              rows: rows,
            ),
          ),
        ),
      );
    });
  }
}

class PaginationBar extends StatelessWidget {
  const PaginationBar({super.key, required this.total, required this.page, required this.pageSize, required this.onPage, this.onPageSize});
  final int total, page, pageSize;
  final ValueChanged<int> onPage;
  final ValueChanged<int>? onPageSize;

  @override
  Widget build(BuildContext context) {
    final pages = math.max(1, (total / pageSize).ceil());
    final from = total == 0 ? 0 : (page - 1) * pageSize + 1;
    final to = math.min(total, page * pageSize);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(children: [
        Text('Menampilkan $from-$to dari $total data', style: TextStyle(fontSize: 12, color: context.mutedColor)),
        const Spacer(),
        if (onPageSize != null) ...[
          const Text('Baris:', style: TextStyle(fontSize: 12)),
          const SizedBox(width: 6),
          DropdownButton<int>(
            value: pageSize, isDense: true, underline: const SizedBox.shrink(),
            items: (<int>{10, 20, 50, 100, pageSize}.toList()..sort()).map((e) => DropdownMenuItem(value: e, child: Text('$e', style: const TextStyle(fontSize: 12)))).toList(),
            onChanged: (v) { if (v != null) onPageSize!(v); },
          ),
          const SizedBox(width: 14),
        ],
        IconButton(tooltip: 'Sebelumnya', onPressed: page > 1 ? () => onPage(page - 1) : null, icon: const Icon(Icons.chevron_left, size: 20)),
        Text('$page / $pages', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        IconButton(tooltip: 'Berikutnya', onPressed: page < pages ? () => onPage(page + 1) : null, icon: const Icon(Icons.chevron_right, size: 20)),
      ]),
    );
  }
}

List<T> pageSlice<T>(List<T> items, int page, int pageSize) {
  final start = (page - 1) * pageSize;
  if (start >= items.length) return [];
  return items.sublist(start, math.min(items.length, start + pageSize));
}

/// Judul seksi dengan garis aksen, dipakai pada form dan panel.
class AppSectionTitle extends StatelessWidget {
  const AppSectionTitle({super.key, required this.title, this.subtitle, this.trailing});
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
    Container(width: 3, height: 15, decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(2))),
    const SizedBox(width: 8),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, letterSpacing: -0.1)),
      if (subtitle != null) Text(subtitle!, style: TextStyle(fontSize: 11.5, color: context.mutedColor)),
    ])),
    ?trailing,
  ]);
}

/// Baris filter responsif untuk halaman master data dan laporan.
class AppFilterBar extends StatelessWidget {
  const AppFilterBar({super.key, required this.children, this.spacing = 8});
  final List<Widget> children;
  final double spacing;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: const EdgeInsets.all(10),
    child: Wrap(spacing: spacing, runSpacing: spacing, crossAxisAlignment: WrapCrossAlignment.center, children: children),
  );
}

/// Tombol ACAPOS dengan varian konsisten (filled, outlined, text, danger).
class AppButton extends StatelessWidget {
  const AppButton({
    super.key, required this.label, this.onPressed, this.icon, this.variant = AppButtonVariant.filled,
    this.loading = false, this.height = 40, this.expand = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final AppButtonVariant variant;
  final bool loading;
  final double height;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final child = Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      if (loading) ...[const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)), const SizedBox(width: 8)]
      else if (icon != null) ...[Icon(icon, size: 17), const SizedBox(width: 7)],
      Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
    ]);
    final pressed = loading ? null : onPressed;
    final button = switch (variant) {
      AppButtonVariant.outlined => OutlinedButton(style: OutlinedButton.styleFrom(padding: EdgeInsets.zero), onPressed: pressed, child: child),
      AppButtonVariant.text => TextButton(style: TextButton.styleFrom(padding: EdgeInsets.zero), onPressed: pressed, child: child),
      AppButtonVariant.danger => FilledButton(style: FilledButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white, padding: EdgeInsets.zero), onPressed: pressed, child: child),
      AppButtonVariant.filled => FilledButton(style: FilledButton.styleFrom(padding: EdgeInsets.zero), onPressed: pressed, child: child),
    };
    return SizedBox(height: height, width: expand ? double.infinity : null, child: button);
  }
}

enum AppButtonVariant { filled, outlined, text, danger }

class AppSearchField extends StatelessWidget {
  const AppSearchField({super.key, required this.controller, this.hint = 'Cari...', this.onChanged, this.onSubmitted, this.width});
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final double? width;

  @override
  Widget build(BuildContext context) => SearchField(controller: controller, hint: hint, onChanged: onChanged, onSubmitted: onSubmitted, width: width);
}

class AppBadge extends StatelessWidget {
  const AppBadge({super.key, required this.label, required this.status, this.color});
  final String label;
  final String status;
  final Color? color;

  @override
  Widget build(BuildContext context) => StatusChip(status: status, label: label, color: color);
}

class AppLoading extends StatelessWidget {
  const AppLoading({super.key, this.message, this.height = 220});
  final String? message;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
      const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.4)),
      if (message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(message!, style: TextStyle(fontSize: 12.5, color: context.mutedColor))),
    ])),
  );
}

class AppEmptyState extends StatelessWidget {
  const AppEmptyState({super.key, this.icon = Icons.inbox_outlined, required this.title, this.message, this.action});
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => EmptyState(icon: icon, title: title, message: message, action: action);
}

class AppPagination extends StatelessWidget {
  const AppPagination({super.key, required this.total, required this.page, required this.pageSize, required this.onPage, this.onPageSize});
  final int total, page, pageSize;
  final ValueChanged<int> onPage;
  final ValueChanged<int>? onPageSize;

  @override
  Widget build(BuildContext context) => PaginationBar(total: total, page: page, pageSize: pageSize, onPage: onPage, onPageSize: onPageSize);
}

class LabeledField extends StatelessWidget {
  const LabeledField({super.key, required this.label, required this.child, this.required = false, this.hint});
  final String label;
  final Widget child;
  final bool required;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
        if (required) const Text(' *', style: TextStyle(color: AppColors.danger, fontSize: 12, fontWeight: FontWeight.w700)),
      ]),
      if (hint != null) Padding(padding: const EdgeInsets.only(top: 1), child: Text(hint!, style: TextStyle(fontSize: 11, color: context.mutedColor))),
      const SizedBox(height: 5),
      child,
    ]);
  }
}

InputDecoration plainDecoration({String? hint, Widget? suffix, Widget? prefix}) => InputDecoration(hintText: hint, suffixIcon: suffix, prefixIcon: prefix);

/// Dialog standar dengan header, isi dapat digulir, dan tombol aksi.
Future<T?> showAppDialog<T>({
  required BuildContext context, required String title, required Widget child,
  List<Widget>? actions, double width = 560, String? subtitle,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final sw = MediaQuery.of(ctx).size.width;
      return Dialog(
        insetPadding: const EdgeInsets.all(24),
        backgroundColor: ctx.cardBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.dialog, side: BorderSide(color: ctx.cardBorder)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: math.min(width, sw - 48),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
              child: Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(subtitle, style: TextStyle(fontSize: 12, color: ctx.mutedColor))),
                ])),
                IconButton(icon: const Icon(Icons.close, size: 20), onPressed: () => Navigator.of(ctx).pop()),
              ]),
            ),
            Divider(height: 1, color: ctx.cardBorder),
            Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 12), child: child)),
            if (actions != null && actions.isNotEmpty) ...[
              Divider(height: 1, color: ctx.cardBorder),
              Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 14), child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: 8), actions[i]],
              ])),
            ],
          ]),
        ),
      );
    },
  );
}

Future<bool> showConfirmDialog(BuildContext context, {required String title, required String message, String confirmText = 'Ya, lanjutkan', String cancelText = 'Batal', bool danger = false}) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Row(children: [
        Icon(danger ? Icons.warning_amber_rounded : Icons.help_outline, color: danger ? AppColors.danger : AppColors.primary, size: 22),
        const SizedBox(width: 8),
        Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
      ]),
      content: SizedBox(width: 420, child: Text(message, style: const TextStyle(fontSize: 13.5, height: 1.45))),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: Text(cancelText)),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white) : null,
          onPressed: () => Navigator.pop(ctx, true), child: Text(confirmText),
        ),
      ],
    ),
  );
  return res ?? false;
}

Future<String?> showTextPrompt(BuildContext context, {required String title, String? label, String? initial, String? hint, int maxLines = 3, String confirmText = 'Simpan', bool required = false}) async {
  final ctrl = TextEditingController(text: initial ?? '');
  String? err;
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setState) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      content: SizedBox(width: 420, child: TextField(
        controller: ctrl, autofocus: true, maxLines: maxLines,
        decoration: InputDecoration(labelText: label, hintText: hint, errorText: err),
      )),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
        FilledButton(onPressed: () {
          if (required && ctrl.text.trim().isEmpty) { setState(() => err = 'Wajib diisi.'); return; }
          Navigator.pop(ctx, ctrl.text.trim());
        }, child: Text(confirmText)),
      ],
    )),
  );
  ctrl.dispose();
  return result;
}

class DateField extends StatelessWidget {
  const DateField({super.key, required this.controller, this.onChanged, this.hint = 'yyyy-MM-dd', this.width});
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final String hint;
  final double? width;

  Future<void> _pick(BuildContext context) async {
    final now = Dates.now();
    final parsed = DateTime.tryParse(controller.text.trim());
    final picked = await showDatePicker(
      context: context, initialDate: parsed ?? now, firstDate: DateTime(2000), lastDate: DateTime(2100),
      helpText: 'Pilih tanggal',
    );
    if (picked != null) {
      controller.text = Dates.date(picked);
      onChanged?.call(controller.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          hintText: hint,
          suffixIcon: IconButton(icon: const Icon(Icons.calendar_month_outlined, size: 18), onPressed: () => _pick(context)),
          suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 34),
        ),
      ),
    );
  }
}

class MoneyText extends StatelessWidget {
  const MoneyText(this.cents, {super.key, this.bold = false, this.color, this.size, this.decimals = false});
  final int cents;
  final bool bold;
  final Color? color;
  final double? size;
  final bool decimals;

  @override
  Widget build(BuildContext context) {
    final neg = cents < 0;
    return Text(
      Money.format(cents, decimals: decimals),
      style: TextStyle(fontSize: size ?? 13, fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
          color: color ?? (neg ? AppColors.danger : null), fontFeatures: const [FontFeature.tabularFigures()]),
    );
  }
}

class TwoCol extends StatelessWidget {
  const TwoCol({super.key, required this.children, this.spacing = 12, this.leftFlex = 1, this.rightFlex = 1});
  final List<Widget> children;
  final double spacing;
  final int leftFlex, rightFlex;

  @override
  Widget build(BuildContext context) {
    if (children.length < 2) return children.isEmpty ? const SizedBox.shrink() : children.first;
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += 2) {
      if (i + 1 < children.length) {
        rows.add(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: leftFlex, child: children[i]),
          SizedBox(width: spacing),
          Expanded(flex: rightFlex, child: children[i + 1]),
        ]));
      } else {
        rows.add(children[i]);
      }
      if (i + 2 < children.length) rows.add(SizedBox(height: spacing));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

class FullWidthButton extends StatelessWidget {
  const FullWidthButton({super.key, required this.label, required this.onPressed, this.icon, this.filled = true, this.height = 46, this.color});
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool filled;
  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final child = Row(mainAxisAlignment: MainAxisAlignment.center, children: [if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 7)], Text(label)]);
    if (filled) {
      return SizedBox(height: height, width: double.infinity, child: FilledButton(style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: color == null ? null : Colors.white, padding: EdgeInsets.zero), onPressed: onPressed, child: child));
    }
    return SizedBox(height: height, width: double.infinity, child: OutlinedButton(style: OutlinedButton.styleFrom(padding: EdgeInsets.zero), onPressed: onPressed, child: child));
  }
}

/// Field nominal Rupiah: menampilkan angka polos, mengembalikan sen.
class MoneyField extends StatelessWidget {
  const MoneyField({super.key, required this.controller, this.onChanged, this.hint = '0', this.label});
  final TextEditingController controller;
  final ValueChanged<int>? onChanged;
  final String hint;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\-]'))],
      onChanged: (v) => onChanged?.call(Money.parseOrZero(v)),
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(labelText: label, hintText: hint, prefixText: 'Rp ', prefixStyle: TextStyle(fontSize: 12.5, color: context.mutedColor, fontWeight: FontWeight.w600)),
    );
  }
}

class KbdHint extends StatelessWidget {
  const KbdHint(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(color: context.softBg, borderRadius: BorderRadius.circular(4), border: Border.all(color: context.cardBorder)),
    child: Text(text, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: context.mutedColor)),
  );
}

String resolveItemImage(AppPaths paths, String dbId, String? relative) {
  if (relative == null || relative.trim().isEmpty) return '';
  if (p.isAbsolute(relative)) return relative;
  return p.join(paths.imagesDir(dbId), relative);
}

class ItemThumb extends StatelessWidget {
  const ItemThumb({super.key, this.path, this.size = 44, this.radius = 8, this.fallbackIcon = Icons.inventory_2_outlined});
  final String? path;
  final double size;
  final double radius;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final file = path == null || path!.isEmpty ? null : p.normalize(path!);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: size, height: size, color: context.softBg,
        child: file == null
            ? Icon(fallbackIcon, size: size * 0.45, color: context.mutedColor)
            :               Image.file(
                File(file),
                fit: BoxFit.cover,
                cacheWidth: (size * 3).round(),
                errorBuilder: (_, _, _) => Icon(fallbackIcon, size: size * 0.45, color: context.mutedColor),
              ),
      ),
    );
  }
}

