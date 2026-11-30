import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/transaction.dart';
import '../models/transaction_type.dart';
import '../providers/account_provider.dart';
import '../providers/category_provider.dart';
import '../providers/settings_provider.dart';
import '../screens/transactions/add_transaction_screen.dart';
import 'kit.dart';

/// "Which payments make up this number?" — a sheet listing them, newest first.
/// Tap one to open it.
void showTxListSheet(BuildContext context, WidgetRef ref, String title, List<Transaction> list) {
  final items = [...list]..sort((a, b) => b.date.compareTo(a.date));
  final cats = {for (final c in ref.read(categoryNotifierProvider)) c.id: c.categoryName};
  final accs = {for (final a in ref.read(accountNotifierProvider)) a.id: a.accountName};
  final code = ref.read(settingsProvider).currency;
  final total = items.fold<double>(0, (s, t) => s + t.amount);

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: .6,
      maxChildSize: .92,
      minChildSize: .3,
      builder: (ctx, scroll) {
        final cs = ctx.cs;
        return ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                const SizedBox(height: 2),
                Text('${items.length} ${items.length == 1 ? 'payment' : 'payments'} · ${money(total, code)}',
                    style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
              ]),
            ),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Nothing here', textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
              ),
            for (final t in items)
              Builder(builder: (_) {
                final cat = cats[t.categoryId] ?? 'Other';
                final note = t.note?.trim() ?? '';
                final sub = t.subCategoryName?.trim() ?? '';
                final income = t.transactionType == TransactionType.income;
                final color = income
                    ? ctx.money.income
                    : (t.transactionType == TransactionType.expense ? ctx.money.expense : (t.isTransfer ? cs.onSurfaceVariant : investColor));
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.push(context, MaterialPageRoute(builder: (_) => AddTransactionScreen(initialTransaction: t)));
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
                    child: Row(children: [
                      CatAvatar(cat, size: 38),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(note.isNotEmpty ? note : (sub.isNotEmpty ? sub : cat),
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text([dayLabel(t.date), if (accs[t.accountId] != null) accs[t.accountId]!].join(' · '),
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                        ]),
                      ),
                      const SizedBox(width: 8),
                      Text('${income ? '+' : '−'}${money(t.amount, code)}', style: TextStyle(fontWeight: FontWeight.w800, color: color)),
                    ]),
                  ),
                );
              }),
          ],
        );
      },
    ),
  );
}
