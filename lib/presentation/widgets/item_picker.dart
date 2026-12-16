import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/formatters.dart';
import '../widgets/common.dart';

/// Dialog pemilih item. Mengembalikan map item lengkap dengan `conversions`, `components`, `stock_effect`, dan `stock_qty`.
Future<Map<String, dynamic>?> showItemPicker(
  BuildContext context,
  WidgetRef ref, {
  String title = 'Pilih Item',
  String subtitle = 'Cari berdasarkan nama, kode, atau barcode.',
  bool inventoryOnly = false,
  Set<String>? allowedEffects,
  Set<int> excludedIds = const {},
}) async {
  List<Map<String, dynamic>> all = [];
  try {
    all = await ref.read(masterRepoProvider).listItems(activeOnly: true);
  } catch (e) {
    if (context.mounted) showAppSnack(context, errorText(e), error: true);
    return null;
  }
  if (!context.mounted) return null;
  final search = TextEditingController();
  final picked = await showAppDialog<Map<String, dynamic>>(
    context: context, title: title, subtitle: subtitle, width: 620,
    actions: [OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
    child: StatefulBuilder(builder: (ctx, setSt) {
      final q = search.text.trim().toLowerCase();
      final filtered = all.where((m) {
        final effect = m['stock_effect'].toString();
        if (inventoryOnly && effect != StockEffects.inventory) return false;
        if (allowedEffects != null && !allowedEffects.contains(effect)) return false;
        if (excludedIds.contains(m['id'])) return false;
        if (q.isEmpty) return true;
        return '${m['name']} ${m['code']} ${m['barcode'] ?? ''} ${m['sku'] ?? ''}'.toLowerCase().contains(q);
      }).toList();
      return Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: search, autofocus: true, onChanged: (_) => setSt(() {}), decoration: const InputDecoration(hintText: 'Cari item...', prefixIcon: Icon(Icons.search, size: 18))),
        const SizedBox(height: 10),
        Flexible(child: SizedBox(height: 380, child: filtered.isEmpty
            ? const EmptyState(icon: Icons.search_off, title: 'Item tidak ditemukan')
            : ListView.builder(
                itemCount: filtered.length,
                itemBuilder: (_, i) {
                  final m = filtered[i];
                  final effect = m['stock_effect'].toString();
                  final stock = m['stock_qty'] as int;
                  return ListTile(
                    dense: true,
                    leading: const Icon(Icons.inventory_2_outlined, size: 20, color: AppColors.slate),
                    title: Text(m['name'].toString(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    subtitle: Text('${m['code']} · ${m['type_name']} · ${m['unit_name']}${effect == StockEffects.inventory ? ' · Stok ${Qty.format(stock)}' : ''}${(m['barcode'] ?? '').toString().isNotEmpty ? ' · ${m['barcode']}' : ''}', style: TextStyle(fontSize: 11.5, color: ctx.mutedColor)),
                    trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                      MoneyText(m['sell_price'] as int, bold: true, size: 12),
                      Text('Beli ${Money.format(m['buy_price'] as int)}', style: TextStyle(fontSize: 10.5, color: ctx.mutedColor)),
                    ]),
                    onTap: () => Navigator.pop(ctx, m),
                  );
                },
              ))),
      ]);
    }),
  );
  search.dispose();
  if (picked == null) return null;
  final detail = await ref.read(masterRepoProvider).itemDetail(picked['id'] as int);
  if (detail == null) return picked;
  return {
    ...picked,
    ...Map<String, dynamic>.from(detail['item'] as Map),
    'conversions': detail['conversions'] ?? [],
    'components': detail['components'] ?? [],
  };
}
