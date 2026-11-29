import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';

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
    double income = 0, expense = 0, invested = 0;
    for (final t in monthTx) {
      switch (t.transactionType) {
        case TransactionType.income:
          income += t.amount;
        case TransactionType.expense:
          expense += t.amount;
        case TransactionType.investment:
          invested += t.amount; // saved, not spent
      }
    }

    // where the money went this month
    final byCat = <String, double>{};
    for (final t in monthTx.where((t) => t.transactionType == TransactionType.expense)) {
      byCat[t.categoryId] = (byCat[t.categoryId] ?? 0) + t.amount;
    }
    final topCats = byCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    // account balances (all time)
    final balances = {for (final a in accounts) a.id: a.openingBalance};
    for (final t in all) {
      if (!balances.containsKey(t.accountId)) continue;
      balances[t.accountId] = balances[t.accountId]! + (t.transactionType == TransactionType.income ? t.amount : -t.amount);
    }

    // everything invested so far, by kind (Mutual fund / Stocks / FD …)
    final investedByKind = <String, double>{};
    for (final t in all.where((t) => t.transactionType == TransactionType.investment)) {
      final k = (t.subCategoryName?.trim().isNotEmpty ?? false) ? t.subCategoryName!.trim() : 'Other';
      investedByKind[k] = (investedByKind[k] ?? 0) + t.amount;
    }
    final investedTotal = investedByKind.values.fold<double>(0, (a, b) => a + b);
    final kinds = investedByKind.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    // list, filtered by search, grouped by day
    final q = query.trim().toLowerCase();
    final shown = q.isEmpty
        ? monthTx
        : monthTx.where((t) {
            final hay = '${t.note ?? ''} ${catById[t.categoryId]?.categoryName ?? ''} ${t.subCategoryName ?? ''} '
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
              const SliverToBoxAdapter(child: SectionTitle('Accounts')),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 86,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    itemCount: accounts.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (_, i) {
                      final a = accounts[i];
                      final bal = balances[a.id] ?? 0;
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
                            Icon(Icons.account_balance_wallet_rounded, size: 16, color: cs.primary),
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
                            child: Text(money(bal, code),
                                style: TextStyle(
                                    fontSize: 18, fontWeight: FontWeight.w800, color: bal < 0 ? context.money.expense : cs.onSurface)),
                          ),
                        ]),
                      );
                    },
                  ),
                ),
              ),
            ],

            if (investedTotal > 0 && q.isEmpty) ...[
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
                        code: code,
                        onTap: () => _openAdd(t),
                        onDelete: () => _delete(t),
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
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          // fixed deep emerald in both themes, so white text always reads well
          colors: [Color(0xFF0E9F6E), Color(0xFF065F46)],
        ),
        boxShadow: [BoxShadow(color: const Color(0xFF065F46).withValues(alpha: .35), blurRadius: 24, offset: const Offset(0, 10))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(net >= 0 ? 'Saved this month' : 'Overspent this month',
            style: TextStyle(color: fg.withValues(alpha: .8), fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(money(net.abs(), code), style: const TextStyle(color: fg, fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: -1)),
        ),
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
          Expanded(child: _HeroStat(label: 'Income', value: money(income, code), icon: Icons.south_west_rounded, onTap: onIncome)),
          const SizedBox(width: 10),
          Expanded(child: _HeroStat(label: 'Spent', value: money(expense, code), icon: Icons.north_east_rounded, onTap: onExpense)),
          if (invested > 0) ...[
            const SizedBox(width: 10),
            Expanded(child: _HeroStat(label: 'Invested', value: money(invested, code), icon: Icons.trending_up_rounded, onTap: onExpense)),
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
  const _HeroStat({required this.label, required this.value, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: .18), borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, color: Colors.white, size: 17),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: TextStyle(color: Colors.white.withValues(alpha: .75), fontSize: 12)),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15.5)),
                  ),
                ]),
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
  const _CatBar({required this.name, required this.amount, required this.share, required this.code});

  @override
  Widget build(BuildContext context) {
    final s = catStyle(name);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(children: [
        CatAvatar(name, size: 38),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.w700))),
              Text(money(amount, code), style: const TextStyle(fontWeight: FontWeight.w800)),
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
    final net = list.fold<double>(0, (s, t) => s + (t.transactionType == TransactionType.income ? t.amount : -t.amount));
    final cs = context.cs;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 8),
      child: Row(children: [
        Expanded(
          child: Text(dayLabel(day).toUpperCase(),
              style: TextStyle(fontSize: 12, letterSpacing: .8, fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
        ),
        Text('${net >= 0 ? '+' : '−'}${money(net.abs(), code)}',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant)),
      ]),
    );
  }
}

class _TxTile extends StatelessWidget {
  final Transaction t;
  final String category;
  final String? account;
  final String code;
  final VoidCallback onTap, onDelete;
  const _TxTile({required this.t, required this.category, required this.account, required this.code, required this.onTap, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final isIncome = t.transactionType == TransactionType.income;
    final note = t.note?.trim() ?? '';
    final sub = t.subCategoryName?.trim() ?? '';
    final title = note.isNotEmpty ? note : (sub.isNotEmpty ? sub : category);
    final meta = [
      if (t.transactionType == TransactionType.investment) 'Invested',
      sub.isNotEmpty && title != sub ? '$category › $sub' : category,
      if (account != null) account!,
    ].join(' · ');

    return Dismissible(
      key: ValueKey('tx_${t.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 22),
        decoration: BoxDecoration(color: context.money.expense, borderRadius: BorderRadius.circular(20)),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.delete_rounded, color: Colors.white),
          SizedBox(width: 8),
          Text('Delete', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
        ]),
      ),
      onDismissed: (_) => onDelete(),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              CatAvatar(category),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 2),
                  Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5)),
                ]),
              ),
              const SizedBox(width: 8),
              Text(
                '${isIncome ? '+' : '−'}${money(t.amount, code)}',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15.5,
                  color: isIncome ? context.money.income : (t.transactionType == TransactionType.investment ? investColor : cs.onSurface),
                ),
              ),
            ]),
          ),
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
