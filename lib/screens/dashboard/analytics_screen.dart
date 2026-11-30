import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/transaction.dart';
import '../../models/transaction_type.dart';
import '../../providers/category_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../ui/kit.dart';
import '../../ui/tx_list_sheet.dart';
import '../transactions/add_transaction_screen.dart';

/// Insights for a month: what came in, what went out, where it went, and how it compares.
/// Every number can be tapped to see the payments behind it.
class AnalyticsScreen extends ConsumerStatefulWidget {
  final DateTime? initialMonth;
  final TransactionType? filterType;

  const AnalyticsScreen({super.key, this.initialMonth, this.filterType});

  @override
  ConsumerState<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends ConsumerState<AnalyticsScreen> {
  late DateTime month;
  late bool showIncome; // false = spending, true = income

  @override
  void initState() {
    super.initState();
    final m = widget.initialMonth ?? DateTime.now();
    month = DateTime(m.year, m.month);
    showIncome = widget.filterType == TransactionType.income;
  }

  bool get _isCurrentMonth {
    final now = DateTime.now();
    return month.year == now.year && month.month == now.month;
  }

  void _shift(int d) {
    final next = DateTime(month.year, month.month + d);
    final now = DateTime.now();
    if (next.isAfter(DateTime(now.year, now.month))) return;
    HapticFeedback.selectionClick();
    setState(() => month = next);
  }

  String _label(DateTime m) => '${monthNames[m.month - 1]} ${m.year}';

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(transactionProvider);
    final categories = ref.watch(categoryNotifierProvider);
    final code = ref.watch(settingsProvider).currency;
    final cs = context.cs;
    final catById = {for (final c in categories) c.id: c};

    // investments, withdrawals and trading results are not income or spending
    final skipCats = {
      for (final c in categories)
        if (isInvestmentCategory(c.categoryName) || isTradingCategory(c.categoryName)) c.id
    };
    bool isIncome(Transaction t) => t.transactionType == TransactionType.income && !skipCats.contains(t.categoryId);
    bool isSpend(Transaction t) => t.transactionType == TransactionType.expense && !skipCats.contains(t.categoryId);
    bool inMonth(Transaction t, DateTime m) => t.date.year == m.year && t.date.month == m.month;

    final monthTx = all.where((t) => inMonth(t, month)).toList();
    final incomeTx = monthTx.where(isIncome).toList();
    final spendTx = monthTx.where(isSpend).toList();
    final income = incomeTx.fold<double>(0, (s, t) => s + t.amount);
    final spent = spendTx.fold<double>(0, (s, t) => s + t.amount);
    final saved = income - spent;

    final view = showIncome ? incomeTx : spendTx;
    final viewTotal = showIncome ? income : spent;
    final accent = showIncome ? context.money.income : context.money.expense;

    // by category
    final byCat = <String, List<Transaction>>{};
    for (final t in view) {
      byCat.putIfAbsent(t.categoryId, () => []).add(t);
    }
    final cats = byCat.entries.toList()
      ..sort((a, b) => b.value.fold<double>(0, (s, t) => s + t.amount).compareTo(a.value.fold<double>(0, (s, t) => s + t.amount)));

    // biggest payments
    final biggest = [...view]..sort((a, b) => b.amount.compareTo(a.amount));

    // last 6 months
    final months = [for (var i = 5; i >= 0; i--) DateTime(month.year, month.month - i)];
    final trend = [
      for (final m in months) all.where((t) => inMonth(t, m) && (showIncome ? isIncome(t) : isSpend(t))).fold<double>(0, (s, t) => s + t.amount)
    ];
    final withData = trend.where((v) => v > 0).toList();
    final avg = withData.isEmpty ? 0.0 : withData.reduce((a, b) => a + b) / withData.length;

    return Scaffold(
      appBar: AppBar(title: const Text('Insights')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          // month
          Container(
            decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left_rounded)),
              Expanded(
                child: Text(_label(month), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              ),
              IconButton(onPressed: _isCurrentMonth ? null : () => _shift(1), icon: const Icon(Icons.chevron_right_rounded)),
            ]),
          ),
          const SizedBox(height: 12),

          // summary
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: IntrinsicHeight(
                child: Row(children: [
                  Expanded(
                    child: _Figure(
                      label: 'Income',
                      value: money(income.roundToDouble(), code),
                      color: context.money.income,
                      onTap: () => showTxListSheet(context, ref, 'Income · ${_label(month)}', incomeTx),
                    ),
                  ),
                  VerticalDivider(width: 1, color: cs.outlineVariant.withValues(alpha: .4)),
                  Expanded(
                    child: _Figure(
                      label: 'Spent',
                      value: money(spent.roundToDouble(), code),
                      color: context.money.expense,
                      onTap: () => showTxListSheet(context, ref, 'Spent · ${_label(month)}', spendTx),
                    ),
                  ),
                  VerticalDivider(width: 1, color: cs.outlineVariant.withValues(alpha: .4)),
                  Expanded(
                    child: _Figure(
                      label: saved >= 0 ? 'Saved' : 'Overspent',
                      value: '${saved >= 0 ? '+' : '−'}${money(saved.abs().roundToDouble(), code)}',
                      color: saved >= 0 ? context.money.income : context.money.expense,
                    ),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // spending / income
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Spending'), icon: Icon(Icons.north_east_rounded)),
              ButtonSegment(value: true, label: Text('Income'), icon: Icon(Icons.south_west_rounded)),
            ],
            selected: {showIncome},
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              selectedBackgroundColor: accent.withValues(alpha: .16),
              selectedForegroundColor: accent,
              textStyle: const TextStyle(fontWeight: FontWeight.w800),
              minimumSize: const Size(0, 46),
            ),
            onSelectionChanged: (s) => setState(() => showIncome = s.first),
          ),

          // where it went / came from
          _Title(showIncome ? 'Where it came from' : 'Where it went'),
          if (cats.isEmpty)
            _Empty(showIncome ? 'No income this month' : 'Nothing spent this month')
          else
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(children: [
                  for (final e in cats)
                    Builder(builder: (_) {
                      final name = catById[e.key]?.categoryName ?? 'Other';
                      final amt = e.value.fold<double>(0, (s, t) => s + t.amount);
                      final share = viewTotal == 0 ? 0.0 : amt / viewTotal;
                      return InkWell(
                        onTap: () => showTxListSheet(context, ref, '$name · ${_label(month)}', e.value),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                          child: Row(children: [
                            CatAvatar(name, size: 40),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Expanded(
                                    child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  ),
                                  Text(money(amt.roundToDouble(), code), style: TextStyle(fontWeight: FontWeight.w800, color: accent)),
                                ]),
                                const SizedBox(height: 6),
                                Row(children: [
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: LinearProgressIndicator(
                                        value: share,
                                        minHeight: 6,
                                        backgroundColor: accent.withValues(alpha: .12),
                                        valueColor: AlwaysStoppedAnimation(accent),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text('${(share * 100).round()}% · ${e.value.length}',
                                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
                                ]),
                              ]),
                            ),
                            const SizedBox(width: 4),
                            Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant, size: 20),
                          ]),
                        ),
                      );
                    }),
                ]),
              ),
            ),

          // biggest payments
          if (biggest.isNotEmpty) ...[
            _Title(showIncome ? 'Biggest income' : 'Biggest spends'),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(children: [
                  for (final t in biggest.take(5))
                    InkWell(
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AddTransactionScreen(initialTransaction: t))),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        child: Row(children: [
                          CatAvatar(catById[t.categoryId]?.categoryName ?? 'Other', size: 36),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(
                                (t.note ?? '').trim().isNotEmpty ? t.note!.trim() : (catById[t.categoryId]?.categoryName ?? 'Other'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              Text(dayLabel(t.date), style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                            ]),
                          ),
                          Text('${showIncome ? '+' : '−'}${money(t.amount, code)}', style: TextStyle(fontWeight: FontWeight.w800, color: accent)),
                        ]),
                      ),
                    ),
                ]),
              ),
            ),
          ],

          // last 6 months
          _Title(showIncome ? 'Income, last 6 months' : 'Spending, last 6 months'),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (avg > 0)
                  Text('Average ${money(avg.roundToDouble(), code)} a month',
                      style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600, fontSize: 13)),
                const SizedBox(height: 12),
                SizedBox(
                  height: 170,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    for (var i = 0; i < months.length; i++)
                      Expanded(
                        child: _Bar(
                          value: trend[i],
                          max: trend.fold<double>(0, (a, b) => a > b ? a : b),
                          label: monthNames[months[i].month - 1].substring(0, 3),
                          amount: moneyShort(trend[i], code),
                          color: accent,
                          selected: months[i] == month,
                          onTap: () {
                            setState(() => month = months[i]);
                            showTxListSheet(
                              context,
                              ref,
                              '${showIncome ? 'Income' : 'Spent'} · ${_label(months[i])}',
                              all.where((t) => inMonth(t, months[i]) && (showIncome ? isIncome(t) : isSpend(t))).toList(),
                            );
                          },
                        ),
                      ),
                  ]),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          Text('Tap any number, category or bar to see the payments behind it.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  final String label, value;
  final Color color;
  final VoidCallback? onTap;
  const _Figure({required this.label, required this.value, required this.color, this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(label, style: TextStyle(fontSize: 12.5, color: context.cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color)),
            ),
          ]),
        ),
      );
}

class _Bar extends StatelessWidget {
  final double value, max;
  final String label, amount;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  const _Bar({
    required this.value,
    required this.max,
    required this.label,
    required this.amount,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final h = max <= 0 ? 0.0 : (value / max).clamp(0.0, 1.0);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value > 0 ? amount : '–',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: selected ? color : cs.onSurfaceVariant)),
          ),
          const SizedBox(height: 4),
          Flexible(
            child: FractionallySizedBox(
              heightFactor: h == 0 ? .02 : h,
              child: Container(
                decoration: BoxDecoration(
                  color: selected ? color : color.withValues(alpha: .35),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(label,
              style: TextStyle(
                  fontSize: 12, fontWeight: selected ? FontWeight.w900 : FontWeight.w600, color: selected ? cs.onSurface : cs.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

class _Title extends StatelessWidget {
  final String text;
  const _Title(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
      );
}

class _Empty extends StatelessWidget {
  final String text;
  const _Empty(this.text);

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: context.cs.onSurfaceVariant)),
        ),
      );
}
