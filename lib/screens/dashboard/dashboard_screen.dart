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
import '../../services/category_service.dart';
import '../../services/sheet_sync.dart';
import '../../ui/kit.dart';
import '../../ui/tx_list_sheet.dart';
import '../../salary.dart';
import '../salary/salary_screen.dart';
import '../settings/settings_screen.dart';
import '../transactions/add_transaction_screen.dart';
import 'analytics_screen.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  bool searching = false;
  String query = '';
  bool showStopped = false;

  @override
  void initState() {
    super.initState();
    _seedCategories();
  }

  /// A new user starts with a useful set of categories instead of an empty list.
  Future<void> _seedCategories() async {
    final existing = await CategoryService.getCategories();
    if (existing.isNotEmpty) return _fixInvestmentKinds(existing);
    const uuid = Uuid();
    for (final (name, subs) in starterCategories) {
      await CategoryService.addCategory(Category(id: uuid.v4(), categoryName: name, subCategories: subs));
    }
    await ref.read(categoryNotifierProvider.notifier).loadCategories();
  }

  /// Make sure the Investment category offers Mutual fund, Stocks and FD (once; unused 'Gold' is dropped).
  Future<void> _fixInvestmentKinds(List<Category> cats) async {
    final box = await Hive.openBox('user');
    if (box.get('inv_kinds_v1') == true) return;
    final inv = cats.where((c) => c.categoryName.toLowerCase().startsWith('invest')).firstOrNull;
    if (inv != null) {
      final used = ref.read(transactionProvider).where((t) => t.categoryId == inv.id).map((t) => t.subCategoryName).toSet();
      final subs = [
        ...inv.subCategories.where((x) => x != 'Gold' || used.contains('Gold')),
        for (final k in investmentKinds)
          if (!inv.subCategories.contains(k)) k,
      ];
      await ref
          .read(categoryNotifierProvider.notifier)
          .updateCategory(Category(id: inv.id, categoryName: inv.categoryName, subCategories: subs));
    }
    await box.put('inv_kinds_v1', true);
  }

  bool get _isCurrentMonth {
    final now = DateTime.now();
    return month.year == now.year && month.month == now.month;
  }

  void _shiftMonth(int d) {
    final next = DateTime(month.year, month.month + d);
    final now = DateTime.now();
    if (next.isAfter(DateTime(now.year, now.month))) return;
    HapticFeedback.selectionClick();
    setState(() => month = next);
  }

  void _openAdd([Transaction? t]) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => AddTransactionScreen(initialTransaction: t)),
      );

  void _openAnalytics(TransactionType? type) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => AnalyticsScreen(initialMonth: month, filterType: type)),
      );

  void _options(Transaction t) {
    final cats = {for (final c in ref.read(categoryNotifierProvider)) c.id: c.categoryName};
    final note = (t.note ?? '').trim();
    final title = note.isNotEmpty ? note : (t.isTransfer ? 'Transfer' : (cats[t.categoryId] ?? 'Transaction'));
    final code = ref.read(settingsProvider).currency;
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
            child: Text('$title · ${money(t.amount, code)}',
                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Edit'),
            onTap: () {
              Navigator.pop(ctx);
              _openAdd(t);
            },
          ),
          ListTile(
            leading: const Icon(Icons.copy_rounded),
            title: const Text('Add again today'),
            subtitle: const Text('Same amount, category and account'),
            onTap: () async {
              Navigator.pop(ctx);
              final copy = Transaction(
                id: const Uuid().v4(),
                date: DateTime.now(),
                transactionType: t.transactionType,
                amount: t.amount,
                accountId: t.accountId,
                categoryId: t.categoryId,
                subCategoryName: t.subCategoryName,
                note: t.note,
                toAccountId: t.toAccountId,
              );
              await ref.read(transactionProvider.notifier).addTransaction(copy);
              if (mounted) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(content: Text('Added $title again for today')));
              }
            },
          ),
          ListTile(
            leading: Icon(Icons.delete_outline_rounded, color: context.money.expense),
            title: Text('Delete', style: TextStyle(color: context.money.expense, fontWeight: FontWeight.w700)),
            onTap: () async {
              Navigator.pop(ctx);
              final ok = await showDialog<bool>(
                context: context,
                builder: (d) => AlertDialog(
                  title: const Text('Delete this transaction?'),
                  content: Text('$title · ${money(t.amount, code)}'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: context.money.expense, minimumSize: const Size(0, 44)),
                      onPressed: () => Navigator.pop(d, true),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              );
              if (ok == true) _delete(t);
            },
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  Future<void> _delete(Transaction t) async {
    HapticFeedback.mediumImpact();
    final n = ref.read(transactionProvider.notifier);
    await n.deleteTransaction(t.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: const Text('Transaction deleted'),
        action: SnackBarAction(label: 'UNDO', onPressed: () => n.addTransaction(t)),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(transactionProvider);
    final accounts = ref.watch(accountNotifierProvider);
    final categories = ref.watch(categoryNotifierProvider);
    final settings = ref.watch(settingsProvider);
    final code = settings.currency;
    final cs = context.cs;

    final catById = {for (final c in categories) c.id: c};
    final accById = {for (final a in accounts) a.id: a};

    final monthTx = all.where((t) => t.date.year == month.year && t.date.month == month.month).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final investCats = {for (final c in categories) if (isInvestmentCategory(c.categoryName)) c.id};
    bool isWithdrawal(Transaction t) => t.transactionType == TransactionType.income && investCats.contains(t.categoryId);
    final tradingCats = {for (final c in categories) if (isTradingCategory(c.categoryName)) c.id};
    bool isTrading(Transaction t) => tradingCats.contains(t.categoryId);
    double income = 0, expense = 0, invested = 0;
    for (final t in monthTx) {
      if (isTrading(t)) continue; // market results are shown with investments, not as income/spending
      switch (t.transactionType) {
        case TransactionType.income:
          // money taken back out of an investment is not income
          isWithdrawal(t) ? invested -= t.amount : income += t.amount;
        case TransactionType.expense:
          expense += t.amount;
        case TransactionType.investment:
          invested += t.amount; // saved, not spent
        case TransactionType.transfer:
          break; // between your own accounts
      }
    }

    // where the money went this month
    final byCat = <String, double>{};
    for (final t in monthTx.where((t) => t.transactionType == TransactionType.expense && !isTrading(t))) {
      byCat[t.categoryId] = (byCat[t.categoryId] ?? 0) + t.amount;
    }
    final topCats = byCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    // account balances (all time)
    final balances = {for (final a in accounts) a.id: a.openingBalance};
    for (final t in all) {
      if (t.isTransfer && balances.containsKey(t.toAccountId)) balances[t.toAccountId!] = balances[t.toAccountId!]! + t.amount;
      if (!balances.containsKey(t.accountId)) continue;
      balances[t.accountId] = balances[t.accountId]! + (t.transactionType == TransactionType.income ? t.amount : -t.amount);
    }

    // everything invested so far, by kind (Mutual fund / Stocks / FD …)
    final investedByKind = <String, double>{};
    for (final t in all.where((t) => t.transactionType == TransactionType.investment || isWithdrawal(t))) {
      final k = (t.subCategoryName?.trim().isNotEmpty ?? false) ? t.subCategoryName!.trim() : 'Other';
      investedByKind[k] = (investedByKind[k] ?? 0) + (isWithdrawal(t) ? -t.amount : t.amount);
    }
    investedByKind.removeWhere((_, v) => v < 0.5);
    // all-time trading / selling result (profit +, loss -)
    final tradingResult = all
        .where(isTrading)
        .fold<double>(0, (s, t) => s + (t.transactionType == TransactionType.income ? t.amount : -t.amount));
    final investedTotal = investedByKind.values.fold<double>(0, (a, b) => a + b);
    final kinds = investedByKind.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    // accounts in the order you use them; empty unused ones (e.g. a closed bank) are tucked away
    final use = accountUse(all);
    final ordered = [...accounts]..sort((a, b) => (use[b.id] ?? 0).compareTo(use[a.id] ?? 0));
    bool stopped(Account a) => (use[a.id] ?? 0) == 0 && (balances[a.id] ?? 0).abs() < 1;
    final active = ordered.where((a) => !stopped(a)).toList();
    final stoppedAccs = ordered.where(stopped).toList();
    final shownAccs = showStopped ? ordered : active;

    // net worth: what you have + what you are owed - what you owe
    final cashAndBank = accounts.where((a) => !isCardAccount(a.accountName)).fold<double>(0, (s, a) => s + (balances[a.id] ?? 0));
    final cardDue = accounts
        .where((a) => isCardAccount(a.accountName))
        .fold<double>(0, (s, a) => s + (-(balances[a.id] ?? 0)).clamp(0, double.infinity));
    final salaryOwed = ref.watch(salaryStatusProvider)?.pending ?? 0;
    final netWorth = cashAndBank + investedTotal + salaryOwed - cardDue;

    // list, filtered by search, grouped by day
    final q = query.trim().toLowerCase();
    final shown = q.isEmpty
        ? monthTx
        : monthTx.where((t) {
            final hay = '${t.note ?? ''} ${t.details ?? ''} ${catById[t.categoryId]?.categoryName ?? ''} ${t.subCategoryName ?? ''} '
                    '${accById[t.accountId]?.accountName ?? ''} ${t.amount.toStringAsFixed(0)}'
                .toLowerCase();
            return q.split(RegExp(r'\s+')).every(hay.contains);
          }).toList();
    final days = <DateTime, List<Transaction>>{};
    for (final t in shown) {
      days.putIfAbsent(dayOf(t.date), () => []).add(t);
    }

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openAdd(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add'),
      ),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          // pull down: sync with the Google Sheet (if connected)
          onRefresh: () => SheetSync.instance.sync(),
          child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            // header
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_greeting(settings.userName), style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13.5)),
                      const Text('TrackPay', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: -.5)),
                    ]),
                  ),
                  IconButton(
                    tooltip: 'Search',
                    icon: Icon(searching ? Icons.close_rounded : Icons.search_rounded),
                    onPressed: () => setState(() {
                      searching = !searching;
                      if (!searching) query = '';
                    }),
                  ),
                  IconButton(tooltip: 'Insights', icon: const Icon(Icons.insights_rounded), onPressed: () => _openAnalytics(null)),
                  IconButton(
                    tooltip: 'Settings',
                    icon: const Icon(Icons.settings_outlined),
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
                  ),
                ]),
              ),
            ),

            // net worth
            if (q.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: _NetWorth(
                    total: netWorth,
                    code: code,
                    parts: [
                      ('Cash & bank', cashAndBank),
                      ('Investments', investedTotal),
                      if (salaryOwed > 0.5) ('Salary owed to you', salaryOwed),
                      if (cardDue > 0.5) ('Credit card due', -cardDue),
                    ],
                  ),
                ),
              ),

            // month switcher
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: _MonthSwitcher(
                  label: '${monthNames[month.month - 1]} ${month.year}',
                  canNext: !_isCurrentMonth,
                  onPrev: () => _shiftMonth(-1),
                  onNext: () => _shiftMonth(1),
                  onTapLabel: _isCurrentMonth
                      ? null
                      : () => setState(() => month = DateTime(DateTime.now().year, DateTime.now().month)),
                ),
              ),
            ),

            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _HeroCard(
                  income: income,
                  expense: expense,
                  invested: invested,
                  code: code,
                  onIncome: () => _openAnalytics(TransactionType.income),
                  onExpense: () => _openAnalytics(TransactionType.expense),
                ),
              ),
            ),

            SliverToBoxAdapter(child: _SalaryCard(code: code)),

            if (accounts.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: SectionTitle('Accounts',
                    trailing: stoppedAccs.isEmpty
                        ? null
                        : TextButton(
                            onPressed: () => setState(() => showStopped = !showStopped),
                            child: Text(showStopped ? 'Hide stopped' : 'Show stopped (${stoppedAccs.length})'),
                          )),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 86,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    itemCount: shownAccs.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (_, i) {
                      final a = shownAccs[i];
                      final bal = balances[a.id] ?? 0;
                      final card = isCardAccount(a.accountName);
                      final isStopped = stopped(a);
                      return Container(
                        width: 160,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: cs.outlineVariant.withValues(alpha: .35)),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                          Row(children: [
                            Icon(
                                card
                                    ? Icons.credit_card_rounded
                                    : (a.accountName.toLowerCase() == 'cash' ? Icons.payments_rounded : Icons.account_balance_rounded),
                                size: 16,
                                color: isStopped ? cs.onSurfaceVariant : cs.primary),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(a.accountName,
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
                            ),
                          ]),
                          const SizedBox(height: 6),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(card && bal < 0 ? '${money(-bal, code)} due' : (isStopped ? 'Stopped' : money(bal, code)),
                                style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: bal < -0.5 ? context.money.expense : (isStopped ? cs.onSurfaceVariant : cs.onSurface))),
                          ),
                        ]),
                      );
                    },
                  ),
                ),
              ),
            ],

            if ((investedTotal > 0 || tradingResult.abs() > 0.5) && q.isEmpty) ...[
              const SliverToBoxAdapter(child: SectionTitle('Investments')),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Invested so far', style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(money(investedTotal, code), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: investColor)),
                        const SizedBox(height: 10),
                        // one bar split by kind
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Row(children: [
                            for (final (i, e) in kinds.indexed)
                              Expanded(
                                flex: (e.value / investedTotal * 1000).round().clamp(1, 1000),
                                child: Container(height: 8, color: investColor.withValues(alpha: 1 - i * .25 < .3 ? .3 : 1 - i * .25)),
                              ),
                          ]),
                        ),
                        const SizedBox(height: 8),
                        for (final (i, e) in kinds.indexed)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: investColor.withValues(alpha: 1 - i * .25 < .3 ? .3 : 1 - i * .25),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(child: Text(e.key, style: const TextStyle(fontWeight: FontWeight.w700))),
                              Text(money(e.value, code), style: const TextStyle(fontWeight: FontWeight.w800)),
                            ]),
                          ),
                        if (tradingResult.abs() > 0.5) ...[
                          const Divider(height: 18),
                          Row(children: [
                            Icon(Icons.candlestick_chart_rounded, size: 18, color: cs.onSurfaceVariant),
                            const SizedBox(width: 8),
                            Expanded(child: Text('Trading & selling result', style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600))),
                            Text('${tradingResult >= 0 ? '+' : '−'}${money(tradingResult.abs(), code)}',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: tradingResult >= 0 ? context.money.income : context.money.expense)),
                          ]),
                        ],
                      ]),
                    ),
                  ),
                ),
              ),
            ],

            if (topCats.isNotEmpty && q.isEmpty) ...[
              SliverToBoxAdapter(
                child: SectionTitle('Where it went',
                    trailing: TextButton(onPressed: () => _openAnalytics(TransactionType.expense), child: const Text('See all'))),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(children: [
                        for (final e in topCats.take(4))
                          _CatBar(
                            name: catById[e.key]?.categoryName ?? 'Other',
                            amount: e.value,
                            share: expense == 0 ? 0 : e.value / expense,
                            code: code,
                            onTap: () => showTxListSheet(
                              context,
                              ref,
                              '${catById[e.key]?.categoryName ?? 'Other'} · ${monthNames[month.month - 1]} ${month.year}',
                              monthTx.where((t) => t.transactionType == TransactionType.expense && t.categoryId == e.key).toList(),
                            ),
                          ),
                      ]),
                    ),
                  ),
                ),
              ),
            ],

            SliverToBoxAdapter(
              child: searching
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                      child: TextField(
                        autofocus: true,
                        onChanged: (v) => setState(() => query = v),
                        decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search note, category, account…'),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),

            if (monthTx.isNotEmpty) SliverToBoxAdapter(child: SectionTitle(q.isEmpty ? 'Transactions' : '${shown.length} found')),

            if (shown.isEmpty)
              SliverToBoxAdapter(
                child: q.isNotEmpty
                    ? const EmptyHint(icon: Icons.search_off_rounded, title: 'Nothing found', body: 'Try another word.')
                    : EmptyHint(
                        icon: Icons.receipt_long_rounded,
                        title: _isCurrentMonth ? 'Nothing spent yet' : 'No transactions',
                        body: _isCurrentMonth
                            ? 'Add what you spend and earn.\nTip: shake your phone in any app to add quickly.'
                            : 'Nothing was added for this month.',
                      ),
              )
            else
              for (final d in days.keys) ...[
                SliverToBoxAdapter(child: _DayHeader(day: d, list: days[d]!, code: code)),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverList.separated(
                    itemCount: days[d]!.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final t = days[d]![i];
                      return _TxTile(
                        t: t,
                        category: catById[t.categoryId]?.categoryName ?? 'Other',
                        account: accById[t.accountId]?.accountName,
                        toAccount: t.toAccountId == null ? null : accById[t.toAccountId]?.accountName,
                        withdrawal: isWithdrawal(t),
                        code: code,
                        onTap: () => _openAdd(t),
                        onOptions: () => _options(t),
                      );
                    },
                  ),
                ),
              ],

            const SliverToBoxAdapter(child: SizedBox(height: 110)),
          ],
        ),
        ),
      ),
    );
  }

  String _greeting(String name) {
    final h = DateTime.now().hour;
    final part = h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening');
    return name.isEmpty || name == 'User' ? part : '$part, $name';
  }
}

class _MonthSwitcher extends StatelessWidget {
  final String label;
  final bool canNext;
  final VoidCallback onPrev, onNext;
  final VoidCallback? onTapLabel;
  const _MonthSwitcher({required this.label, required this.canNext, required this.onPrev, required this.onNext, this.onTapLabel});

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return Container(
      decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        IconButton(onPressed: onPrev, icon: const Icon(Icons.chevron_left_rounded)),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTapLabel,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(children: [
                Text(label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                if (onTapLabel != null)
                  Text('Tap for this month', style: TextStyle(fontSize: 11, color: cs.primary, fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
        ),
        IconButton(onPressed: canNext ? onNext : null, icon: const Icon(Icons.chevron_right_rounded)),
      ]),
    );
  }
}

class _HeroCard extends StatelessWidget {
  final double income, expense, invested;
  final String code;
  final VoidCallback onIncome, onExpense;
  const _HeroCard(
      {required this.income, required this.expense, required this.invested, required this.code, required this.onIncome, required this.onExpense});

  @override
  Widget build(BuildContext context) {
    // investing is saving: only real spending reduces what you saved
    final net = income - expense;
    final spentShare = income <= 0 ? (expense > 0 ? 1.0 : 0.0) : (expense / income).clamp(0.0, 1.0);
    const fg = Colors.white;
    final saved = net >= 0 && (income > 0 || expense == 0);
    final rate = income > 0 ? (net / income * 100).round() : 0;
    // green when you saved, red when you spent more than came in (fixed colours: white text always reads well)
    final colors = saved ? const [Color(0xFF0E9F6E), Color(0xFF065F46)] : const [Color(0xFFE11D48), Color(0xFF881337)];
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
        boxShadow: [BoxShadow(color: colors.last.withValues(alpha: .35), blurRadius: 24, offset: const Offset(0, 10))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(saved ? Icons.savings_rounded : Icons.warning_amber_rounded, color: fg, size: 18),
          const SizedBox(width: 6),
          Expanded(
            child: Text(saved ? 'Saved this month' : 'Spent more than came in',
                style: TextStyle(color: fg.withValues(alpha: .9), fontWeight: FontWeight.w700)),
          ),
          if (saved && income > 0 && rate > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .2), borderRadius: BorderRadius.circular(20)),
              child: Text('$rate% saved', style: const TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w800)),
            ),
        ]),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text('${saved ? '+' : '−'}${money(net.abs().roundToDouble(), code)}',
              style: const TextStyle(color: fg, fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: -1)),
        ),
        if (saved && rate >= 20)
          Text(rate >= 40 ? 'Excellent! Keep it up.' : 'Good going. Every rupee saved counts.',
              style: TextStyle(color: fg.withValues(alpha: .9), fontSize: 13, fontWeight: FontWeight.w600)),
        if (!saved)
          Text('Slow down on spending this month.', style: TextStyle(color: fg.withValues(alpha: .9), fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: spentShare,
            minHeight: 8,
            backgroundColor: fg.withValues(alpha: .18),
            valueColor: AlwaysStoppedAnimation(spentShare > .9 ? const Color(0xFFFDA4AF) : fg),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          [
            income > 0 ? 'Spent ${(expense / income * 100).round()}% of what came in' : (expense > 0 ? 'No income added this month' : 'Nothing added yet'),
            if (invested > 0) '${money(invested, code)} of it invested',
          ].join(' · '),
          style: TextStyle(color: fg.withValues(alpha: .75), fontSize: 12.5),
        ),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: _HeroStat(label: 'Income', value: money(income.roundToDouble(), code), icon: Icons.south_west_rounded, onTap: onIncome, tint: const Color(0xFF22C55E))),
          const SizedBox(width: 10),
          Expanded(child: _HeroStat(label: 'Spent', value: money(expense.roundToDouble(), code), icon: Icons.north_east_rounded, onTap: onExpense, tint: const Color(0xFFE11D48))),
          if (invested > 0) ...[
            const SizedBox(width: 10),
            Expanded(child: _HeroStat(label: 'Invested', value: money(invested.roundToDouble(), code), icon: Icons.trending_up_rounded, onTap: onExpense, tint: const Color(0xFFA5B4FC))),
          ],
        ]),
      ]),
    );
  }
}

class _HeroStat extends StatelessWidget {
  final String label, value;
  final IconData icon;
  final VoidCallback onTap;
  final Color? tint;
  const _HeroStat({required this.label, required this.value, required this.icon, required this.onTap, this.tint});

  @override
  Widget build(BuildContext context) => Material(
        color: tint == null ? Colors.white.withValues(alpha: .12) : tint!.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icon, color: Colors.white.withValues(alpha: .85), size: 15),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(label,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withValues(alpha: .8), fontSize: 12)),
                ),
              ]),
              const SizedBox(height: 4),
              SizedBox(
                width: double.infinity,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                ),
              ),
            ]),
          ),
        ),
      );
}

class _CatBar extends StatelessWidget {
  final String name;
  final double amount, share;
  final String code;
  final VoidCallback? onTap;
  const _CatBar({required this.name, required this.amount, required this.share, required this.code, this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = catStyle(name);
    return InkWell(
      onTap: onTap,
      child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(children: [
        CatAvatar(name, size: 38),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.w700))),
              Text(money(amount, code), style: TextStyle(fontWeight: FontWeight.w800, color: context.money.expense)),
            ]),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: share,
                    minHeight: 6,
                    backgroundColor: s.color.withValues(alpha: .12),
                    valueColor: AlwaysStoppedAnimation(s.color),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 36,
                child: Text('${(share * 100).round()}%',
                    textAlign: TextAlign.end, style: TextStyle(fontSize: 12, color: context.cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
              ),
            ]),
          ]),
        ),
      ]),
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  final DateTime day;
  final List<Transaction> list;
  final String code;
  const _DayHeader({required this.day, required this.list, required this.code});

  @override
  Widget build(BuildContext context) {
    final net = list.fold<double>(
        0, (s, t) => s + (t.isTransfer ? 0 : (t.transactionType == TransactionType.income ? t.amount : -t.amount)));
    final cs = context.cs;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 8),
      child: Row(children: [
        Expanded(
          child: Text(dayLabel(day).toUpperCase(),
              style: TextStyle(fontSize: 12, letterSpacing: .8, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
        ),
        Text('${net >= 0 ? '+' : '−'}${money(net.abs(), code)}',
            style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: net.abs() < 0.5 ? cs.onSurfaceVariant : (net > 0 ? context.money.income : context.money.expense))),
      ]),
    );
  }
}

class _TxTile extends StatelessWidget {
  final Transaction t;
  final String category;
  final String? account, toAccount;
  final bool withdrawal;
  final String code;
  final VoidCallback onTap, onOptions;
  const _TxTile({
    required this.t,
    required this.category,
    required this.account,
    this.toAccount,
    this.withdrawal = false,
    required this.code,
    required this.onTap,
    required this.onOptions,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final isIncome = t.transactionType == TransactionType.income;
    final note = t.note?.trim() ?? '';
    final sub = t.subCategoryName?.trim() ?? '';
    final title = t.isTransfer ? (note.isNotEmpty ? note : 'Transfer') : (note.isNotEmpty ? note : (sub.isNotEmpty ? sub : category));
    final meta = t.isTransfer
        ? '${account ?? '?'} → ${toAccount ?? '?'}'
        : [
            if (t.transactionType == TransactionType.investment) 'Invested',
            if (withdrawal) 'Withdrawn',
            sub.isNotEmpty && title != sub ? '$category › $sub' : category,
            if (account != null) account!,
          ].join(' · ');
    final sign = t.isTransfer ? '' : (isIncome ? '+' : '−');
    final amountColor = t.isTransfer
        ? cs.onSurfaceVariant
        : (withdrawal || t.transactionType == TransactionType.investment)
            ? investColor
            : (isIncome ? context.money.income : context.money.expense);

    return Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onLongPress: () {
            HapticFeedback.mediumImpact();
            onOptions();
          },
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              t.isTransfer
                  ? Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(14)),
                      child: Icon(Icons.swap_horiz_rounded, color: cs.onSurfaceVariant),
                    )
                  : CatAvatar(category),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 2),
                  Row(children: [
                    if ((t.details ?? '').isNotEmpty) ...[
                      Icon(Icons.sticky_note_2_outlined, size: 14, color: cs.primary),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5)),
                    ),
                  ]),
                ]),
              ),
              const SizedBox(width: 8),
              Text(
                '$sign${money(t.amount, code)}',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, color: amountColor),
              ),
            ]),
          ),
        ),
    );
  }
}


/// Salary at a glance: what the company still owes. Before setup, a small invite to start.
class _SalaryCard extends ConsumerWidget {
  final String code;
  const _SalaryCard({required this.code});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setup = ref.watch(salarySetupProvider);
    final s = ref.watch(salaryStatusProvider);
    final cs = context.cs;
    final owed = s != null && s.pending > 0.5;
    final color = owed ? const Color(0xFFF59E0B) : context.money.income;
    final title = setup == null
        ? 'Track your salary'
        : s == null
            ? 'Salary'
            : owed
                ? '${money(s.pending, code)} salary pending'
                : 'Salary all received';
    final sub = setup == null
        ? 'See what your company still owes you'
        : s?.oldestPending != null
            ? 'Oldest unpaid: ${monthNames[s!.oldestPending!.month.month - 1]} ${s.oldestPending!.month.year}'
            : (setup.employer.isEmpty ? 'Up to date' : '${setup.employer} · up to date');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SalaryScreen())),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: color.withValues(alpha: .15), borderRadius: BorderRadius.circular(14)),
                child: Icon(Icons.work_history_rounded, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 2),
                  Text(sub, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5)),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
            ]),
          ),
        ),
      ),
    );
  }
}


/// Everything you own and are owed, minus what you owe.
class _NetWorth extends StatelessWidget {
  final double total;
  final String code;
  final List<(String, double)> parts;
  const _NetWorth({required this.total, required this.code, required this.parts});

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => showModalBottomSheet(
          context: context,
          builder: (_) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Net worth', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text('What you have and are owed, minus what you owe.', style: TextStyle(color: cs.onSurfaceVariant)),
                const SizedBox(height: 12),
                for (final (l, v) in parts)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(children: [
                      Expanded(child: Text(l, style: const TextStyle(fontWeight: FontWeight.w600))),
                      Text('${v < 0 ? '−' : ''}${money(v.abs().roundToDouble(), code)}',
                          style: TextStyle(fontWeight: FontWeight.w800, color: v < 0 ? context.money.expense : null)),
                    ]),
                  ),
                const Divider(height: 20),
                Row(children: [
                  const Expanded(child: Text('Net worth', style: TextStyle(fontWeight: FontWeight.w900))),
                  Text(money(total.roundToDouble(), code), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                ]),
                const SizedBox(height: 10),
                Text("Investments are counted at what you paid, not today's market value.",
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ]),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: cs.primaryContainer.withValues(alpha: .6), borderRadius: BorderRadius.circular(13)),
              child: Icon(Icons.account_balance_wallet_rounded, color: cs.primary, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Net worth', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5, fontWeight: FontWeight.w600)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(money(total.roundToDouble(), code), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                ),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}
