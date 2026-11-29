import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/transaction.dart';
import '../models/transaction_type.dart';
import '../providers/account_provider.dart';
import '../providers/category_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/transaction_provider.dart';
import '../salary.dart';
import 'account_service.dart';
import 'sheet_sync.dart';
import 'category_service.dart';

/// Talks to the Android "shake to add" box (it runs even when TrackPay is closed).
class QuickAddService {
  static const _ch = MethodChannel('trackpay/quick');

  static Future<bool> canOverlay() async => await _ch.invokeMethod<bool>('canOverlay') ?? false;
  static Future<void> openOverlaySettings() => _ch.invokeMethod('openOverlaySettings');
  static Future<bool> isOn() async => await _ch.invokeMethod<bool>('isOn') ?? false;
  static Future<void> setOn(bool on) => _ch.invokeMethod('setOn', on);
  static Future<void> openUrl(String url) => _ch.invokeMethod('openUrl', url);

  static Future<void> pushOptions(WidgetRef ref) async {
    final cats = await CategoryService.getCategories();
    final accs = await AccountService.getAccounts();
    final cur = ref.read(settingsProvider).currency;
    final inv = cats.where((c) => c.categoryName.toLowerCase().startsWith('invest')).firstOrNull;
    await _ch.invokeMethod('setOptions', jsonEncode({
      'currency': cur,
      'categories': [for (final c in cats) {'id': c.id, 'name': c.categoryName}],
      'accounts': [for (final a in accs) {'id': a.id, 'name': a.accountName}],
      if (inv != null) 'investment': {'categoryId': inv.id, 'kinds': inv.subCategories},
    }));
  }

  /// Moves entries saved from the quick-add box into the app. Returns how many came in.
  static Future<int> takePending(WidgetRef ref) async {
    final raw = await _ch.invokeMethod<String>('takePending') ?? '[]';
    final list = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
    if (list.isEmpty) return 0;
    // read straight from storage: the providers may not have loaded yet
    final cats = await CategoryService.getCategories();
    final accs = await AccountService.getAccounts();
    final n = ref.read(transactionProvider.notifier);
    for (final m in list) {
      String pick(String id, List<String> ids) => ids.contains(id) ? id : (ids.isNotEmpty ? ids.first : '');
      await n.addTransaction(Transaction(
        id: m['id'] as String,
        date: DateTime.fromMillisecondsSinceEpoch((m['date'] as num).toInt()),
        transactionType: switch (m['type']) {
          'income' => TransactionType.income,
          'investment' => TransactionType.investment,
          _ => TransactionType.expense,
        },
        amount: (m['amount'] as num).toDouble(),
        accountId: pick(m['accountId'] as String? ?? '', [for (final a in accs) a.id]),
        categoryId: pick(m['categoryId'] as String? ?? '', [for (final c in cats) c.id]),
        note: (m['note'] as String?)?.isEmpty ?? true ? null : m['note'] as String,
        subCategoryName: (m['sub'] as String?)?.isEmpty ?? true ? null : m['sub'] as String,
      ));
    }
    return list.length;
  }
}

/// Wraps the app: brings in quick-add entries whenever the app opens, and keeps
/// the box's category/account chips in step with the app.
class QuickAddSync extends ConsumerStatefulWidget {
  final Widget child;
  const QuickAddSync({super.key, required this.child});
  @override
  ConsumerState<QuickAddSync> createState() => _QuickAddSyncState();
}

class _QuickAddSyncState extends ConsumerState<QuickAddSync> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // give the providers a moment to load from Hive first
    Future.delayed(const Duration(milliseconds: 800), _sync);
    // Google Sheet sync: reload everything when it brings changes from the sheet
    SheetSync.instance.onLocalChanged = () async {
      await ref.read(accountNotifierProvider.notifier).loadAccounts();
      await ref.read(categoryNotifierProvider.notifier).loadCategories();
      await ref.read(transactionProvider.notifier).loadTransactions();
      await ref.read(salarySetupProvider.notifier).reload();
    };
    SheetSync.instance.start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _sync();
      SheetSync.instance.sync();
    }
  }

  Future<void> _sync() async {
    try {
      await QuickAddService.pushOptions(ref);
      await QuickAddService.takePending(ref);
    } catch (_) {
      // not on Android, or the channel is not ready yet
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(categoryNotifierProvider, (_, _) => QuickAddService.pushOptions(ref).catchError((_) {}));
    ref.listen(accountNotifierProvider, (_, _) => QuickAddService.pushOptions(ref).catchError((_) {}));
    return widget.child;
  }
}
