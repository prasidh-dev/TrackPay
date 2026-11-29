import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../models/account.dart';
import '../../models/category.dart';
import '../../models/transaction.dart';
import '../../models/transaction_type.dart';
import '../../providers/account_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../salary.dart';
import '../../ui/kit.dart';
import '../../utils/app_snackbar.dart';

class AddTransactionScreen extends ConsumerStatefulWidget {
  final Transaction? initialTransaction;
  // starting choices for a new entry (e.g. "salary received" from the salary screen)
  final TransactionType? presetType;
  final String? presetCategoryId;
  final String? presetAccountId;
  final String? presetNote;
  const AddTransactionScreen({
    super.key,
    this.initialTransaction,
    this.presetType,
    this.presetCategoryId,
    this.presetAccountId,
    this.presetNote,
  });

  @override
  ConsumerState<AddTransactionScreen> createState() => _AddTransactionScreenState();
}

class _AddTransactionScreenState extends ConsumerState<AddTransactionScreen> {
  final amountCtl = TextEditingController();
  final noteCtl = TextEditingController();
  final detailsCtl = TextEditingController(); // personal note
  bool showDetails = false;
  final uuid = const Uuid();

  DateTime date = DateTime.now();
  TransactionType type = TransactionType.expense;
  String? accountId;
  String? toAccountId; // transfers
  bool accountPicked = false; // you chose the account yourself
  String? categoryId;
  String? sub;
  bool categoryTouched = false;

  bool get editing => widget.initialTransaction != null;

  @override
  void initState() {
    super.initState();
    final t = widget.initialTransaction;
    if (t != null) {
      date = t.date;
      type = t.transactionType;
      amountCtl.text = _plain(t.amount);
      noteCtl.text = t.note ?? '';
      detailsCtl.text = t.details ?? '';
      showDetails = detailsCtl.text.isNotEmpty;
      categoryId = t.categoryId;
      sub = t.subCategoryName;
      accountId = t.accountId;
      toAccountId = t.toAccountId;
      categoryTouched = true;
    } else {
      type = widget.presetType ?? type;
      categoryId = widget.presetCategoryId;
      categoryTouched = widget.presetCategoryId != null;
      accountId = widget.presetAccountId;
      accountPicked = widget.presetAccountId != null;
      noteCtl.text = widget.presetNote ?? '';
      _loadLast();
    }
  }

  Future<void> _loadLast() async {
    final box = await Hive.openBox('user');
    if (!mounted) return;
    setState(() {
      accountId ??= box.get('last_account') as String?;
    });
  }

  @override
  void dispose() {
    amountCtl.dispose();
    noteCtl.dispose();
    detailsCtl.dispose();
    super.dispose();
  }

  String _plain(double v) => v % 1 == 0 ? v.toStringAsFixed(0) : v.toString();

  /// Past entries with the same "what for" decide the category and account, unless you picked one.
  void _onNote(String v) {
    if (categoryTouched) return;
    final n = v.trim().toLowerCase();
    if (n.length < 3) return;
    final past = ref
        .read(transactionProvider)
        .where((t) => t.transactionType == type && (t.note ?? '').trim().toLowerCase() == n)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    if (past.isEmpty) return;
    setState(() {
      categoryId = past.first.categoryId;
      sub = past.first.subCategoryName;
      accountId = past.first.accountId;
      accountPicked = true;
    });
  }

  /// Most frequent recent entries of this type, as one-tap fill-ins.
  List<Transaction> _suggestions() {
    final list = ref.read(transactionProvider).where((t) => t.transactionType == type && (t.note ?? '').trim().isNotEmpty).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final seen = <String, int>{};
    final latest = <String, Transaction>{};
    for (final t in list.take(200)) {
      final k = t.note!.trim().toLowerCase();
      seen[k] = (seen[k] ?? 0) + 1;
      latest.putIfAbsent(k, () => t);
    }
    final keys = seen.keys.toList()..sort((a, b) => seen[b]!.compareTo(seen[a]!));
    return [for (final k in keys.take(8)) latest[k]!];
  }

  void _useSuggestion(Transaction t) {
    HapticFeedback.selectionClick();
    setState(() {
      noteCtl.text = t.note!.trim();
      if (amountCtl.text.trim().isEmpty) amountCtl.text = _plain(t.amount);
      categoryId = t.categoryId;
      sub = t.subCategoryName;
      accountId = t.accountId;
      accountPicked = true;
      categoryTouched = true;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(context: context, initialDate: date, firstDate: DateTime(2000), lastDate: DateTime.now());
    if (picked != null) {
      setState(() => date = DateTime(picked.year, picked.month, picked.day, date.hour, date.minute));
    }
  }

  Future<String?> _askText(String title, String label) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: label),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Add')),
        ],
      ),
    );
  }

  Future<void> _newCategory() async {
    final name = await _askText('New category', 'Name');
    if (name == null || name.isEmpty) return;
    final c = Category(id: uuid.v4(), categoryName: name, subCategories: []);
    await ref.read(categoryNotifierProvider.notifier).addCategory(c);
    setState(() {
      categoryId = c.id;
      sub = null;
      categoryTouched = true;
    });
  }

  Future<void> _newSub(Category c) async {
    final name = await _askText('Add to ${c.categoryName}', 'Sub-category');
    if (name == null || name.isEmpty) return;
    if (!c.subCategories.contains(name)) {
      await ref
          .read(categoryNotifierProvider.notifier)
          .updateCategory(Category(id: c.id, categoryName: c.categoryName, subCategories: [...c.subCategories, name]));
    }
    setState(() => sub = name);
  }

  Future<void> _newAccount() async {
    final name = await _askText('New account', 'e.g. Kotak, Cash, Karnataka Bank');
    if (name == null || name.isEmpty) return;
    final a = Account(id: uuid.v4(), accountName: name);
    await ref.read(accountNotifierProvider.notifier).addAccounts(a);
    setState(() => accountId = a.id);
  }

  Future<void> _save() async {
    final amount = double.tryParse(amountCtl.text.replaceAll(',', '').trim());
    if (amount == null || amount <= 0) {
      HapticFeedback.heavyImpact();
      AppSnackbar.show(context, message: 'Enter the amount', isError: true);
      return;
    }
    final accounts = ref.read(accountNotifierProvider);
    final categories = ref.read(categoryNotifierProvider);
    final acc = accounts.where((a) => a.id == accountId).firstOrNull ?? (accounts.length == 1 ? accounts.first : null);
    if (acc == null) {
      AppSnackbar.show(context, message: accounts.isEmpty ? 'Add an account first' : 'Pick an account', isError: true);
      return;
    }
    final transfer = type == TransactionType.transfer;
    final cat = categories.where((c) => c.id == categoryId).firstOrNull;
    if (!transfer && cat == null) {
      AppSnackbar.show(context, message: 'Pick a category', isError: true);
      return;
    }
    if (transfer && (toAccountId == null || toAccountId == acc.id)) {
      AppSnackbar.show(context, message: 'Pick the account the money went to', isError: true);
      return;
    }

    final t = Transaction(
      id: editing ? widget.initialTransaction!.id : uuid.v4(),
      date: date,
      transactionType: type,
      amount: amount,
      accountId: acc.id,
      categoryId: transfer ? '' : cat!.id,
      subCategoryName: transfer ? null : sub,
      note: noteCtl.text.trim(),
      details: detailsCtl.text.trim().isEmpty ? null : detailsCtl.text.trim(),
      toAccountId: transfer ? toAccountId : null,
    );
    try {
      final n = ref.read(transactionProvider.notifier);
      editing ? await n.updateTransaction(t) : await n.addTransaction(t);
      (await Hive.openBox('user')).put('last_account', acc.id);
      HapticFeedback.lightImpact();
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) AppSnackbar.show(context, message: 'Could not save. Please try again.', isError: true);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this transaction?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: context.money.expense, minimumSize: const Size(0, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(transactionProvider.notifier).deleteTransaction(widget.initialTransaction!.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final allTx = ref.watch(transactionProvider);
    final useAll = accountUse(allTx);
    final accounts = [...ref.watch(accountNotifierProvider)]..sort((a, b) => (useAll[b.id] ?? 0).compareTo(useAll[a.id] ?? 0));
    // a new entry starts on the account you use most for this kind of entry
    if (!editing && !accountPicked && accounts.isNotEmpty) {
      final useType = accountUse(allTx, type: type);
      final best = [...accounts]..sort((a, b) => (useType[b.id] ?? 0).compareTo(useType[a.id] ?? 0));
      accountId = (useType[best.first.id] ?? 0) > 0 ? best.first.id : (accountId ?? accounts.first.id);
    }
    final categories = ref.watch(categoryNotifierProvider);
    final code = ref.watch(settingsProvider).currency;
    final cs = context.cs;
    final isIncome = type == TransactionType.income;
    final isInvest = type == TransactionType.investment;
    final isTransfer = type == TransactionType.transfer;
    final accent = isIncome
        ? context.money.income
        : (isInvest ? investColor : (isTransfer ? cs.onSurfaceVariant : context.money.expense));
    final selectedCat = categories.where((c) => c.id == categoryId).firstOrNull;
    final salary = ref.watch(salaryStatusProvider);
    final suggestions = editing ? <Transaction>[] : _suggestions();
    final today = dayOf(DateTime.now());
    final d = dayOf(date);

    return Scaffold(
      appBar: AppBar(
        title: Text(editing
            ? 'Edit'
            : (isIncome ? 'Add income' : (isInvest ? 'Add investment' : (isTransfer ? 'Move money' : 'Add expense')))),
        actions: [
          if (editing) IconButton(tooltip: 'Delete', icon: Icon(Icons.delete_outline_rounded, color: context.money.expense), onPressed: _delete),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.of(context).viewInsets.bottom * 0),
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: accent),
            onPressed: _save,
            child: Text(editing ? 'Save changes' : 'Save'),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          // expense / income
          SegmentedButton<TransactionType>(
            segments: const [
              ButtonSegment(value: TransactionType.expense, label: Text('Expense')),
              ButtonSegment(value: TransactionType.income, label: Text('Income')),
              ButtonSegment(value: TransactionType.investment, label: Text('Invest')),
              ButtonSegment(value: TransactionType.transfer, label: Text('Transfer')),
            ],
            selected: {type},
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              selectedBackgroundColor: accent.withValues(alpha: .16),
              selectedForegroundColor: accent,
              textStyle: const TextStyle(fontWeight: FontWeight.w800),
              minimumSize: const Size(0, 48),
            ),
            onSelectionChanged: (s) => setState(() {
              type = s.first;
              // investing usually goes under the Investment category
              if (type == TransactionType.investment && !categoryTouched) {
                final inv = ref.read(categoryNotifierProvider).where((c) => c.categoryName.toLowerCase().startsWith('invest')).firstOrNull;
                if (inv != null) categoryId = inv.id;
              }
            }),
          ),

          // amount
          const SizedBox(height: 20),
          Center(
            child: IntrinsicWidth(
              child: TextField(
                controller: amountCtl,
                autofocus: !editing,
                textAlign: TextAlign.center,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                style: TextStyle(fontSize: 44, fontWeight: FontWeight.w900, color: accent, letterSpacing: -1),
                decoration: InputDecoration(
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  hintText: '0',
                  hintStyle: TextStyle(color: accent.withValues(alpha: .35)),
                  prefixText: '${currencySymbol(code)} ',
                  prefixStyle: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: accent),
                ),
              ),
            ),
          ),

          // what for
          const SizedBox(height: 8),
          TextField(
            controller: noteCtl,
            textCapitalization: TextCapitalization.sentences,
            onChanged: _onNote,
            decoration: InputDecoration(
              hintText: isIncome
                  ? 'From? (e.g. March salary)'
                  : (isInvest
                      ? 'Where? (e.g. Nifty 50 index fund)'
                      : (isTransfer ? 'Note (e.g. Credit card bill)' : 'What for? (e.g. Red Bull)')),
              prefixIcon: const Icon(Icons.edit_note_rounded),
            ),
          ),
          if (suggestions.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 38,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: suggestions.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final t = suggestions[i];
                  return ActionChip(
                    avatar: Icon(Icons.history_rounded, size: 16, color: cs.onSurfaceVariant),
                    label: Text('${t.note!.trim()} · ${moneyShort(t.amount, code)}'),
                    onPressed: () => _useSuggestion(t),
                  );
                },
              ),
            ),
          ],

          // category (not for transfers: money only moves between your accounts)
          if (!isTransfer) ...[
          _Label('Category'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in categories)
              ChoiceChip(
                avatar: Icon(catStyle(c.categoryName).icon, size: 18, color: c.id == categoryId ? cs.onPrimaryContainer : catStyle(c.categoryName).color),
                label: Text(c.categoryName),
                selected: c.id == categoryId,
                onSelected: (_) => setState(() {
                  categoryId = c.id;
                  sub = null;
                  categoryTouched = true;
                }),
              ),
            ActionChip(avatar: const Icon(Icons.add_rounded, size: 18), label: const Text('New'), onPressed: _newCategory),
          ]),
          if (selectedCat != null) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in selectedCat.subCategories)
                ChoiceChip(
                  label: Text(s),
                  selected: s == sub,
                  onSelected: (on) => setState(() => sub = on ? s : null),
                ),
              ActionChip(
                avatar: const Icon(Icons.add_rounded, size: 16),
                label: Text(selectedCat.subCategories.isEmpty ? 'Add detail (optional)' : 'Add'),
                onPressed: () => _newSub(selectedCat),
              ),
            ]),
          ],

          ],

          // salary: say what this payment clears
          if (isIncome && salary != null && categoryId == salary.setup.categoryId && !editing) _SalaryHint(salary, code),

          // account
          _Label(isIncome ? 'Received in' : (isTransfer ? 'From' : 'Paid from')),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final a in accounts)
              ChoiceChip(
                avatar: const Icon(Icons.account_balance_wallet_rounded, size: 16),
                label: Text(a.accountName),
                selected: a.id == accountId || (accountId == null && accounts.length == 1),
                onSelected: (_) => setState(() {
                  accountId = a.id;
                  accountPicked = true;
                }),
              ),
            ActionChip(avatar: const Icon(Icons.add_rounded, size: 18), label: const Text('Account'), onPressed: _newAccount),
          ]),
          if (isTransfer) ...[
            _Label('To'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final a in accounts.where((a) => a.id != accountId))
                ChoiceChip(
                  avatar: const Icon(Icons.account_balance_wallet_rounded, size: 16),
                  label: Text(a.accountName),
                  selected: a.id == toAccountId,
                  onSelected: (_) => setState(() => toAccountId = a.id),
                ),
            ]),
          ],

          // when
          _Label('When'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            ChoiceChip(
              label: const Text('Today'),
              selected: d == today,
              onSelected: (_) => setState(() => date = DateTime.now()),
            ),
            ChoiceChip(
              label: const Text('Yesterday'),
              selected: d == today.subtract(const Duration(days: 1)),
              onSelected: (_) => setState(() => date = DateTime.now().subtract(const Duration(days: 1))),
            ),
            ChoiceChip(
              avatar: const Icon(Icons.calendar_month_rounded, size: 16),
              label: Text(d.isBefore(today.subtract(const Duration(days: 1))) ? dayLabel(d) : 'Pick date'),
              selected: d.isBefore(today.subtract(const Duration(days: 1))),
              onSelected: (_) => _pickDate(),
            ),
          ]),

          // personal note: only for you, opens when you tap the entry
          const SizedBox(height: 18),
          if (!showDetails)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => showDetails = true),
                icon: const Icon(Icons.sticky_note_2_outlined),
                label: const Text('Add a personal note'),
              ),
            )
          else ...[
            _Label('Personal note'),
            TextField(
              controller: detailsCtl,
              autofocus: detailsCtl.text.isEmpty,
              minLines: 3,
              maxLines: 8,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: "Anything to remember, e.g. \"Brother's birthday, he paid half\""),
            ),
          ],
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Text(text, style: TextStyle(fontWeight: FontWeight.w800, color: context.cs.onSurfaceVariant)),
      );
}


class _SalaryHint extends StatelessWidget {
  final SalaryStatus s;
  final String code;
  const _SalaryHint(this.s, this.code);

  @override
  Widget build(BuildContext context) {
    final oldest = s.oldestPending;
    final text = oldest == null
        ? 'No salary pending. This will count as paid in advance.'
        : '${money(s.pending, code)} salary pending (oldest: ${monthNames[oldest.month.month - 1]} ${oldest.month.year}). '
            'This counts for its month first; anything extra clears the oldest unpaid month.';
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: context.money.income.withValues(alpha: .1), borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Icon(Icons.work_history_rounded, color: context.money.income, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
      ]),
    );
  }
}
