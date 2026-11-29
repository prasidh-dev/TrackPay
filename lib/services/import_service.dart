import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/account.dart';
import '../models/category.dart';
import '../models/transaction.dart';
import '../models/transaction_type.dart';
import '../providers/account_provider.dart';
import '../providers/category_provider.dart';
import '../providers/transaction_provider.dart';
import '../salary.dart';
import 'account_service.dart';
import 'category_service.dart';
import 'transaction_service.dart';

/// Imports entries from a JSON file:
/// { "transactions": [ {id, date, type, amount, account, category, sub, note} ],
///   "salary": {employer, amount, from: "2026-03", account} }
/// Accounts and categories are matched by name and created when missing.
/// Entries whose id is already in the app are skipped, so importing twice is safe.
class ImportService {
  static Future<String> importFile(String path, WidgetRef ref) async {
    final data = jsonDecode(await File(path).readAsString()) as Map<String, dynamic>;
    const uuid = Uuid();

    final accounts = await AccountService.getAccounts();
    final categories = await CategoryService.getCategories();
    final existingIds = (await TransactionService.getTransactions()).map((t) => t.id).toSet();

    Future<String> accountId(String name) async {
      final hit = accounts.where((a) => a.accountName.toLowerCase() == name.toLowerCase()).firstOrNull;
      if (hit != null) return hit.id;
      final a = Account(id: uuid.v4(), accountName: name);
      await AccountService.addAccount(a);
      accounts.add(a);
      return a.id;
    }

    Future<String> categoryId(String name, String? sub) async {
      var c = categories.where((c) => c.categoryName.toLowerCase() == name.toLowerCase()).firstOrNull;
      if (c == null) {
        c = Category(id: uuid.v4(), categoryName: name, subCategories: [if (sub != null) sub]);
        await CategoryService.addCategory(c);
        categories.add(c);
      } else if (sub != null && !c.subCategories.contains(sub)) {
        final updated = Category(id: c.id, categoryName: c.categoryName, subCategories: [...c.subCategories, sub]);
        await CategoryService.updateCategory(updated);
        categories[categories.indexOf(c)] = updated;
      }
      return c.id;
    }

    var added = 0, skipped = 0;
    for (final m in (data['transactions'] as List? ?? []).cast<Map<String, dynamic>>()) {
      final id = m['id'] as String;
      if (existingIds.contains(id)) {
        skipped++;
        continue;
      }
      final sub = (m['sub'] as String?)?.trim();
      await TransactionService.addTransaction(Transaction(
        id: id,
        date: DateTime.parse(m['date'] as String),
        transactionType: TransactionType.values.firstWhere((v) => v.name == m['type'], orElse: () => TransactionType.expense),
        amount: (m['amount'] as num).toDouble(),
        accountId: await accountId(m['account'] as String),
        categoryId: await categoryId(m['category'] as String, sub?.isEmpty ?? true ? null : sub),
        subCategoryName: sub?.isEmpty ?? true ? null : sub,
        note: m['note'] as String?,
      ));
      added++;
    }

    var salaryNote = '';
    final sal = data['salary'] as Map<String, dynamic>?;
    if (sal != null && ref.read(salarySetupProvider) == null) {
      final p = (sal['from'] as String).split('-');
      await ref.read(salarySetupProvider.notifier).save(SalarySetup(
            employer: sal['employer'] as String? ?? '',
            rates: [SalaryRate(DateTime(int.parse(p[0]), int.parse(p[1])), (sal['amount'] as num).toDouble())],
            categoryId: await categoryId('Salary', null),
            accountId: sal['account'] == null ? null : await accountId(sal['account'] as String),
          ));
      salaryNote = ' Salary tracking set up.';
    }

    await ref.read(accountNotifierProvider.notifier).loadAccounts();
    await ref.read(categoryNotifierProvider.notifier).loadCategories();
    await ref.read(transactionProvider.notifier).loadTransactions();
    return 'Added $added ${added == 1 ? 'entry' : 'entries'}${skipped > 0 ? ', $skipped already there' : ''}.$salaryNote';
  }
}
