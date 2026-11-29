import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'models/transaction.dart';
import 'services/sheet_sync.dart';
import 'models/transaction_type.dart';
import 'providers/category_provider.dart';
import 'providers/transaction_provider.dart';

/// A monthly amount that applies from [from] (first day of a month) onwards.
class SalaryRate {
  final DateTime from;
  final double amount;
  const SalaryRate(this.from, this.amount);

  Map<String, dynamic> toJson() => {'from': '${from.year}-${from.month}', 'amount': amount};
  static SalaryRate fromJson(Map<String, dynamic> m) {
    final p = (m['from'] as String).split('-');
    return SalaryRate(DateTime(int.parse(p[0]), int.parse(p[1])), (m['amount'] as num).toDouble());
  }
}

/// What the company should pay: who, how much a month (with raises), from which month.
class SalarySetup {
  final String employer;
  final List<SalaryRate> rates; // oldest first; the first one is the start month
  final String categoryId; // income in this category counts as salary
  final String? accountId; // usually paid into this account

  const SalarySetup({required this.employer, required this.rates, required this.categoryId, this.accountId});

  DateTime get start => rates.first.from;

  double rateFor(DateTime month) {
    var r = rates.first.amount;
    for (final x in rates) {
      if (!x.from.isAfter(month)) r = x.amount;
    }
    return r;
  }

  SalarySetup copyWith({String? employer, List<SalaryRate>? rates, String? categoryId, String? accountId}) => SalarySetup(
        employer: employer ?? this.employer,
        rates: rates ?? this.rates,
        categoryId: categoryId ?? this.categoryId,
        accountId: accountId ?? this.accountId,
      );

  String encode() => jsonEncode({
        'employer': employer,
        'rates': [for (final r in rates) r.toJson()],
        'categoryId': categoryId,
        'accountId': accountId,
      });

  static SalarySetup? decode(String? s) {
    if (s == null || s.isEmpty) return null;
    try {
      final m = jsonDecode(s) as Map<String, dynamic>;
      final rates = [for (final r in (m['rates'] as List)) SalaryRate.fromJson(r as Map<String, dynamic>)]
        ..sort((a, b) => a.from.compareTo(b.from));
      if (rates.isEmpty) return null;
      return SalarySetup(
        employer: m['employer'] as String? ?? '',
        rates: rates,
        categoryId: m['categoryId'] as String? ?? '',
        accountId: m['accountId'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}

class SalaryNotifier extends StateNotifier<SalarySetup?> {
  SalaryNotifier() : super(null) {
    _load();
  }

  Future<void> reload() => _load();

  Future<void> _load() async {
    final box = await Hive.openBox('user');
    state = SalarySetup.decode(box.get('salary') as String?);
  }

  Future<void> save(SalarySetup? s) async {
    state = s;
    final box = await Hive.openBox('user');
    s == null ? await box.delete('salary') : await box.put('salary', s.encode());
    SheetSync.instance.changed();
  }
}

final salarySetupProvider = StateNotifierProvider<SalaryNotifier, SalarySetup?>((ref) => SalaryNotifier());

/// One month of salary: what was due and which payments covered it.
class SalaryMonth {
  final DateTime month;
  final double due;
  final bool isDue; // the month is over, so its salary is owed
  final List<(Transaction, double)> covered = []; // payment and the part of it that went to this month
  SalaryMonth(this.month, this.due, this.isDue);

  double get received => covered.fold(0, (s, c) => s + c.$2);
  double get pending => (due - received).clamp(0, double.infinity);
  bool get cleared => pending < 0.5;

  /// The day the month was fully paid, if it was.
  DateTime? get clearedOn => cleared && covered.isNotEmpty ? covered.last.$1.date : null;

  /// Days after the month ended that it was cleared (or is still waiting).
  int daysLate(DateTime today) {
    final end = DateTime(month.year, month.month + 1);
    final until = clearedOn ?? today;
    return until.difference(end).inDays;
  }
}

class SalaryStatus {
  final SalarySetup setup;
  final List<SalaryMonth> months; // oldest first
  final List<Transaction> payments; // oldest first
  final double advance; // paid beyond everything due so far

  SalaryStatus(this.setup, this.months, this.payments, this.advance);

  double get pending => months.where((m) => m.isDue).fold(0, (s, m) => s + m.pending);
  double get received => payments.fold(0, (s, t) => s + t.amount);
  SalaryMonth? get oldestPending => months.where((m) => m.isDue && !m.cleared).firstOrNull;
}

/// Replays salary payments against months, oldest month first.
SalaryStatus computeSalary(SalarySetup setup, List<Transaction> all, {DateTime? today}) {
  final now = today ?? DateTime.now();
  final current = DateTime(now.year, now.month);
  final payments = all
      .where((t) => t.transactionType == TransactionType.income && t.categoryId == setup.categoryId && !t.date.isBefore(setup.start))
      .toList()
    ..sort((a, b) => a.date.compareTo(b.date));

  final months = <SalaryMonth>[];
  for (var m = setup.start; !m.isAfter(current); m = DateTime(m.year, m.month + 1)) {
    months.add(SalaryMonth(m, setup.rateFor(m), m.isBefore(current)));
  }

  // Each payment is for one month: paid from the 20th on = that month, before the 20th = the month before
  // (salary comes at the end of the month or early next month). Anything above that month's salary
  // goes to the oldest month still unpaid; anything left after that is paid in advance.
  var extra = 0.0;
  for (final p in payments) {
    var left = p.amount;
    final target = p.date.day >= 20 ? DateTime(p.date.year, p.date.month) : DateTime(p.date.year, p.date.month - 1);
    void pay(SalaryMonth m) {
      final take = left < m.pending ? left : m.pending;
      if (take > 0.005) {
        m.covered.add((p, take));
        left -= take;
      }
    }
    final own = months.where((m) => m.month == target).firstOrNull;
    if (own != null) pay(own);
    for (final m in months) {
      if (left <= 0.5) break;
      if (!m.cleared) pay(m);
    }
    extra += left > 0.5 ? left : 0;
  }
  return SalaryStatus(setup, months, payments, extra);
}

final salaryStatusProvider = Provider<SalaryStatus?>((ref) {
  final setup = ref.watch(salarySetupProvider);
  if (setup == null) return null;
  // a deleted salary category means nothing can be matched
  if (!ref.watch(categoryNotifierProvider).any((c) => c.id == setup.categoryId)) return null;
  return computeSalary(setup, ref.watch(transactionProvider));
});
