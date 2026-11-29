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

    // starting balances (what each account held on the first day you track)
    for (final m in (data['accounts'] as List? ?? []).cast<Map<String, dynamic>>()) {
      final name = m['name'] as String;
      final opening = (m['openingBalance'] as num?)?.toDouble() ?? 0;
      final i = accounts.indexWhere((a) => a.accountName.toLowerCase() == name.toLowerCase());
      final a = Account(id: i < 0 ? uuid.v4() : accounts[i].id, accountName: i < 0 ? name : accounts[i].accountName, openingBalance: opening);
      if (i < 0) {
        await AccountService.addAccount(a);
        accounts.add(a);
      } else {
        await AccountService.updateAccount(a);
        accounts[i] = a;
      }
    }

    var added = 0, updated = 0;
    for (final m in (data['transactions'] as List? ?? []).cast<Map<String, dynamic>>()) {
      final id = m['id'] as String;
      // same id again: the file's version replaces it (so a corrected file can be imported again)
      existingIds.contains(id) ? updated++ : added++;
      final sub = (m['sub'] as String?)?.trim();
      final type = TransactionType.values.firstWhere((v) => v.name == m['type'], orElse: () => TransactionType.expense);
      final transfer = type == TransactionType.transfer;
      await TransactionService.addTransaction(Transaction(
        id: id,
        date: DateTime.parse(m['date'] as String),
        transactionType: type,
        amount: (m['amount'] as num).toDouble(),
        accountId: await accountId(m['account'] as String),
        categoryId: transfer ? '' : await categoryId(m['category'] as String, sub?.isEmpty ?? true ? null : sub),
        subCategoryName: transfer || (sub?.isEmpty ?? true) ? null : sub,
        note: m['note'] as String?,
        toAccountId: transfer ? await accountId(m['to'] as String) : null,
        details: (m['details'] as String?)?.trim().isEmpty ?? true ? null : (m['details'] as String).trim(),
      ));
    }
    // entries the file says to remove (e.g. duplicates from an earlier import)
    var removed = 0;
    for (final id in (data['remove'] as List? ?? []).cast<String>()) {
      if (existingIds.contains(id)) {
        await TransactionService.deleteTransaction(id);
        removed++;
      }
    }

    var salaryNote = '';
    final sal = data['salary'] as Map<String, dynamic>?;
    if (sal != null && (ref.read(salarySetupProvider) == null || sal['replace'] == true)) {
      DateTime month(String s) {
        final p = s.split('-');
        return DateTime(int.parse(p[0]), int.parse(p[1]));
      }
      final rates = sal['rates'] is List
          ? [for (final r in (sal['rates'] as List).cast<Map<String, dynamic>>()) SalaryRate(month(r['from'] as String), (r['amount'] as num).toDouble())]
          : [SalaryRate(month(sal['from'] as String), (sal['amount'] as num).toDouble())];
      rates.sort((a, b) => a.from.compareTo(b.from));
      await ref.read(salarySetupProvider.notifier).save(SalarySetup(
            employer: sal['employer'] as String? ?? '',
            rates: rates,
            categoryId: await categoryId('Salary', null),
            accountId: sal['account'] == null ? null : await accountId(sal['account'] as String),
          ));
      salaryNote = ' Salary tracking set up.';
    }

    await ref.read(accountNotifierProvider.notifier).loadAccounts();
    await ref.read(categoryNotifierProvider.notifier).loadCategories();
    await ref.read(transactionProvider.notifier).loadTransactions();
    return 'Added $added ${added == 1 ? 'entry' : 'entries'}'
        '${updated > 0 ? ', updated $updated' : ''}${removed > 0 ? ', removed $removed' : ''}.$salaryNote';
  }
}
