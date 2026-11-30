import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:trackpay/utils/app_colors.dart';

import '../../models/transaction_type.dart';
import '../../providers/category_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transaction_provider.dart';
import '../../ui/kit.dart' show money, isInvestmentCategory, isTradingCategory;
import '../../ui/tx_list_sheet.dart';

class AnalyticsScreen extends ConsumerStatefulWidget {
  final DateTime? initialMonth;
  final TransactionType? filterType;

  const AnalyticsScreen({super.key, this.initialMonth, this.filterType});

  @override
  ConsumerState<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends ConsumerState<AnalyticsScreen> {
  late DateTime _selectedMonth;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    if (widget.initialMonth != null) {
      final m = widget.initialMonth!;
      _selectedMonth = DateTime(m.year, m.month);
    } else {
      _selectedMonth = DateTime(now.year, now.month);
    }
  }

  void _goToPreviousMonth() {
    setState(() {
      _selectedMonth = DateTime(_selectedMonth.year, _selectedMonth.month - 1);
    });
  }

  void _goToNextMonth() {
    final now = DateTime.now();
    final currentMonth = DateTime(now.year, now.month);
    final next = DateTime(_selectedMonth.year, _selectedMonth.month + 1);
    if (!next.isAfter(currentMonth)) {
      setState(() {
        _selectedMonth = next;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final transactions = ref.watch(transactionProvider);
    final categories = ref.watch(categoryNotifierProvider);
    final settings = ref.watch(settingsProvider);

    final monthStart = DateTime(_selectedMonth.year, _selectedMonth.month);
    final nextMonthStart =
        DateTime(_selectedMonth.year, _selectedMonth.month + 1);

    final monthTransactions = transactions.where((t) {
      final date = t.date;
      final isOnOrAfterStart = !date.isBefore(monthStart);
      final isBeforeNextMonth = date.isBefore(nextMonthStart);
      return isOnOrAfterStart && isBeforeNextMonth;
    }).toList();

    double monthIncome = 0;
    double monthExpense = 0;
    // money taken back out of an investment is not income
    final investCats = {
      for (final c in categories)
        if (isInvestmentCategory(c.categoryName) || isTradingCategory(c.categoryName)) c.id
    };
    for (final t in monthTransactions) {
      if (t.transactionType == TransactionType.income && !investCats.contains(t.categoryId)) {
        monthIncome += t.amount;
      } else if (t.transactionType == TransactionType.expense && !investCats.contains(t.categoryId)) {
        monthExpense += t.amount;
      }
    }

    final categoryById = {for (final c in categories) c.id: c};

    final Map<String, double> expenseByCategory = {};
    for (final t in monthTransactions) {
      if (t.transactionType != TransactionType.expense || investCats.contains(t.categoryId)) continue;
      expenseByCategory.update(t.categoryId, (value) => value + t.amount,
          ifAbsent: () => t.amount);
    }

    final totalExpenseForShare =
        expenseByCategory.values.fold<double>(0, (s, v) => s + v);

    String formatCurrency(double value) => money(value, settings.currency);

    String monthLabel(DateTime date) {
      const monthNames = [
        'January',
        'February',
        'March',
        'April',
        'May',
        'June',
        'July',
        'August',
        'September',
        'October',
        'November',
        'December',
      ];
      return '${monthNames[date.month - 1]} ${date.year}';
    }

    Widget buildSummaryCards() {
      final ft = widget.filterType;
      final tiles = <Widget>[];

      if (ft == null || ft == TransactionType.income) {
        tiles.add(
          Expanded(
            child: _SummaryTile(
              title: 'Income',
              value: formatCurrency(monthIncome),
              color: Theme.of(context).extension<AppColors>()?.income ??
                  Theme.of(context).colorScheme.tertiary,
              icon: Icons.trending_up_rounded,
            ),
          ),
        );
      }

      if (ft == null) {
        tiles.add(const SizedBox(width: 12));
      }

      if (ft == null || ft == TransactionType.expense) {
        tiles.add(
          Expanded(
            child: _SummaryTile(
              title: 'Expense',
              value: formatCurrency(monthExpense),
              color: Theme.of(context).extension<AppColors>()?.expense ??
                  Theme.of(context).colorScheme.error,
              icon: Icons.trending_down_rounded,
            ),
          ),
        );
      }

      return Row(children: tiles);
    }

    Widget buildCategoryBreakdown() {
      // Category breakdown is only relevant for expenses
      if (widget.filterType == TransactionType.income) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'Category breakdown is available for expenses only',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        );
      }

      if (expenseByCategory.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No expenses for this month yet',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        );
      }

      final entries = expenseByCategory.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));

      return Column(
        children: entries.map((entry) {
          final cat = categoryById[entry.key];
          final name = cat?.categoryName ?? 'Unknown';
          final amount = entry.value;
          final share = totalExpenseForShare == 0
              ? 0.0
              : (amount / totalExpenseForShare).clamp(0.0, 1.0);
          final percentage = totalExpenseForShare == 0
              ? 0
              : ((amount / totalExpenseForShare) * 100).round();

          return InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => showTxListSheet(
              context,
              ref,
              '$name · ${monthLabel(_selectedMonth)}',
              monthTransactions
                  .where((t) => t.transactionType == TransactionType.expense && t.categoryId == entry.key)
                  .toList(),
            ),
            child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      formatCurrency(amount),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).extension<AppColors>()?.expense,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: LinearProgressIndicator(
                    value: share,
                    minHeight: 8,
                    backgroundColor: Theme.of(context)
                        .colorScheme
                        .surfaceVariant
                        .withOpacity(0.4),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      Theme.of(context).extension<AppColors>()?.expense ?? Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$percentage%',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(
                          color: Theme.of(context)
                              .colorScheme
                              .onSurfaceVariant),
                ),
              ],
            ),
          ),
          );
        }).toList(),
      );
    }

    Widget buildMonthlyTrend() {
      final now = DateTime.now();
      final List<_MonthStat> lastSixMonths = [];

      for (int i = 5; i >= 0; i--) {
        final date = DateTime(now.year, now.month - i);
        final start = DateTime(date.year, date.month);
        final end = DateTime(date.year, date.month + 1);

        double monthTotal = 0;
        for (final t in transactions) {
          final d = t.date;
          if (!d.isBefore(start) && d.isBefore(end)) {
            if (widget.filterType == TransactionType.income) {
              if (t.transactionType == TransactionType.income && !investCats.contains(t.categoryId)) {
                monthTotal += t.amount;
              }
            } else {
              if (t.transactionType == TransactionType.expense && !investCats.contains(t.categoryId)) {
                monthTotal += t.amount;
              }
            }
          }
        }

        lastSixMonths.add(
          _MonthStat(
            label: monthLabel(date),
            totalExpense: monthTotal,
            month: start,
          ),
        );
      }

      final maxValue = lastSixMonths
          .fold<double>(0, (max, s) => s.totalExpense > max ? s.totalExpense : max);

      if (maxValue == 0) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No trend yet. Start adding transactions!',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        );
      }

      final appColors = Theme.of(context).extension<AppColors>();
      final cs = Theme.of(context).colorScheme;
      return Column(
        children: lastSixMonths.map((stat) {
          final barValue = (stat.totalExpense / maxValue).clamp(0.0, 1.0);
          final wantIncome = widget.filterType == TransactionType.income;
          return InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => showTxListSheet(
              context,
              ref,
              '${wantIncome ? 'Income' : 'Spent'} · ${stat.label}',
              transactions
                  .where((t) =>
                      t.date.year == stat.month.year &&
                      t.date.month == stat.month.month &&
                      t.transactionType == (wantIncome ? TransactionType.income : TransactionType.expense) &&
                      !investCats.contains(t.categoryId))
                  .toList(),
            ),
            child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 110,
                  child: Text(
                    stat.label,
                    style: Theme.of(context).textTheme.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: barValue,
                      minHeight: 8,
                      backgroundColor: cs.surfaceVariant.withOpacity(0.4),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        (widget.filterType == TransactionType.income
                                ? appColors?.income
                                : appColors?.expense) ??
                            cs.primary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatCurrency(stat.totalExpense),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
          );
        }).toList(),
      );
    }

    final ft = widget.filterType;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          ft == null
              ? 'Analytics'
              : (ft == TransactionType.income
                  ? 'Income Analytics'
                  : 'Expense Analytics'),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.chevron_left_rounded),
                      onPressed: _goToPreviousMonth,
                    ),
                    Column(
                      children: [
                        Text(
                          monthLabel(_selectedMonth),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          ft == null
                              ? 'Overview of your spending and income'
                              : (ft == TransactionType.income
                                  ? 'Overview of your income'
                                  : 'Overview of your spending'),
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.chevron_right_rounded),
                      onPressed: _goToNextMonth,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                buildSummaryCards(),
                const SizedBox(height: 24),
                Text(
                  ft == TransactionType.income
                      ? 'Income by category'
                      : 'Spending by category',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: buildCategoryBreakdown(),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  ft == TransactionType.income
                      ? 'Income trend (last 6 months)'
                      : 'Spending trend (last 6 months)',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: buildMonthlyTrend(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SummaryTile extends StatelessWidget {
  final String title;
  final String value;
  final Color color;
  final IconData icon;

  const _SummaryTile({
    required this.title,
    required this.value,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant.withOpacity(0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthStat {
  final String label;
  final double totalExpense;

  final DateTime month;

  _MonthStat({required this.label, required this.totalExpense, required this.month});
}