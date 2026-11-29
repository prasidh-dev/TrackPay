import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../models/category.dart';
import '../../models/transaction_type.dart';
import '../../providers/account_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/settings_provider.dart';
import '../../salary.dart';
import '../../ui/kit.dart';
import '../transactions/add_transaction_screen.dart';

const _amber = Color(0xFFF59E0B);

String _monthLabel(DateTime m) => '${monthNames[m.month - 1]} ${m.year}';
String _shortDate(DateTime d) => '${d.day} ${monthNames[d.month - 1].substring(0, 3)} ${d.year}';

/// What the company should have paid, what came in, and what is still owed, month by month.
class SalaryScreen extends ConsumerWidget {
  const SalaryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setup = ref.watch(salarySetupProvider);
    if (setup == null) return const SalarySetupScreen();
    final s = ref.watch(salaryStatusProvider);
    final code = ref.watch(settingsProvider).currency;
    final cs = context.cs;
    if (s == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Salary')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final due = s.months.where((m) => m.isDue).toList();
    final cleared = due.where((m) => m.cleared).toList();
    final avgLate = cleared.isEmpty ? null : (cleared.fold<int>(0, (a, m) => a + m.daysLate(DateTime.now())) / cleared.length).round();

    void addReceived() => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => AddTransactionScreen(
              presetType: TransactionType.income,
              presetCategoryId: setup.categoryId,
              presetAccountId: setup.accountId,
              presetNote: setup.employer,
            ),
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Salary'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'edit') {
                Navigator.push(context, MaterialPageRoute(builder: (_) => SalarySetupScreen(existing: setup)));
              } else if (v == 'raise') {
                _raise(context, ref, setup, code);
              } else if (v == 'stop') {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Stop tracking salary?'),
                    content: const Text('Your payments stay in the app. Only the salary tracking is removed.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Stop')),
                    ],
                  ),
                );
                if (ok == true) ref.read(salarySetupProvider.notifier).save(null);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'raise', child: Text('Salary changed')),
              PopupMenuItem(value: 'edit', child: Text('Edit details')),
              PopupMenuItem(value: 'stop', child: Text('Stop tracking')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: addReceived,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Salary received'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
        children: [
          // owed
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: s.pending > 0.5 ? const [Color(0xFFD97706), Color(0xFF92400E)] : const [Color(0xFF0E9F6E), Color(0xFF065F46)],
              ),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.pending > 0.5 ? '${setup.employer.isEmpty ? 'Company' : setup.employer} still owes you' : 'All salary received',
                  style: TextStyle(color: Colors.white.withValues(alpha: .85), fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(money(s.pending, code),
                    style: const TextStyle(color: Colors.white, fontSize: 38, fontWeight: FontWeight.w900, letterSpacing: -1)),
              ),
              const SizedBox(height: 6),
              Text(
                [
                  '${money(setup.rateFor(DateTime(DateTime.now().year, DateTime.now().month)), code)} a month',
                  'since ${_monthLabel(setup.start)}',
                  if (s.oldestPending != null) 'oldest unpaid: ${_monthLabel(s.oldestPending!.month)}',
                ].join(' · '),
                style: TextStyle(color: Colors.white.withValues(alpha: .8), fontSize: 12.5),
              ),
              if (s.advance > 0.5) ...[
                const SizedBox(height: 6),
                Text('${money(s.advance, code)} paid in advance',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5)),
              ],
            ]),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _Stat('Received', money(s.received, code))),
            const SizedBox(width: 10),
            Expanded(child: _Stat('Months fully paid', '${cleared.length} of ${due.length}')),
            const SizedBox(width: 10),
            Expanded(child: _Stat('Usually paid', avgLate == null ? '—' : (avgLate <= 0 ? 'On time' : '$avgLate days late'))),
          ]),

          const SizedBox(height: 8),
          for (final m in s.months.reversed)
            Padding(padding: const EdgeInsets.only(top: 8), child: _MonthTile(m, code)),

          const SizedBox(height: 14),
          Text(
            'Each payment clears the oldest unpaid month first. Income in the "${ref.watch(categoryNotifierProvider).where((c) => c.id == setup.categoryId).firstOrNull?.categoryName ?? 'Salary'}" '
            'category counts as salary.',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Future<void> _raise(BuildContext context, WidgetRef ref, SalarySetup setup, String code) async {
    final amount = TextEditingController();
    var from = DateTime(DateTime.now().year, DateTime.now().month);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Salary changed'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: amount,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: 'New monthly salary', prefixText: '${currencySymbol(code)} '),
            ),
            const SizedBox(height: 12),
            _MonthPickerField(label: 'From', value: from, onChanged: (v) => set(() => from = v)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    final v = double.tryParse(amount.text.trim());
    if (ok != true || v == null || v <= 0) return;
    final rates = [...setup.rates.where((r) => r.from != from), SalaryRate(from, v)]..sort((a, b) => a.from.compareTo(b.from));
    ref.read(salarySetupProvider.notifier).save(setup.copyWith(rates: rates));
  }
}

class _Stat extends StatelessWidget {
  final String label, value;
  const _Stat(this.label, this.value);

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: context.cs.onSurfaceVariant)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            ),
          ]),
        ),
      );
}

class _MonthTile extends StatelessWidget {
  final SalaryMonth m;
  final String code;
  const _MonthTile(this.m, this.code);

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final now = DateTime.now();
    final (pill, color) = !m.isDue && !m.cleared
        ? ('THIS MONTH', cs.onSurfaceVariant)
        : m.cleared
            ? ('PAID', context.money.income)
            : (m.received > 0 ? 'PART PAID' : 'PENDING', _amber);
    final late = m.daysLate(now);
    final note = m.cleared
        ? 'Cleared ${_shortDate(m.clearedOn!)}${late > 0 ? ' · $late days after month end' : ''}'
        : m.isDue
            ? 'Waiting $late days · ${money(m.pending, code)} pending'
            : 'Due after ${monthNames[m.month.month - 1]} ends';

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: m.covered.isEmpty ? null : () => _showPayments(context),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(_monthLabel(m.month), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(color: color.withValues(alpha: .15), borderRadius: BorderRadius.circular(20)),
                child: Text(pill, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .4)),
              ),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: m.due <= 0 ? 1 : (m.received / m.due).clamp(0.0, 1.0),
                    minHeight: 7,
                    backgroundColor: color.withValues(alpha: .15),
                    valueColor: AlwaysStoppedAnimation(color),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text('${money(m.received, code)} / ${money(m.due, code)}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
            ]),
            const SizedBox(height: 6),
            Text(note, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ]),
        ),
      ),
    );
  }

  void _showPayments(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${_monthLabel(m.month)} salary', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text('Paid by these payments', style: TextStyle(color: context.cs.onSurfaceVariant)),
            const SizedBox(height: 10),
            for (final (t, part) in m.covered)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_shortDate(t.date), style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                        (part - t.amount).abs() < 0.5 ? 'Whole payment' : 'Part of ${money(t.amount, code)} received',
                        style: TextStyle(fontSize: 12.5, color: context.cs.onSurfaceVariant),
                      ),
                    ]),
                  ),
                  Text(money(part, code), style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}

/// First-time setup (or editing): employer, monthly amount, start month, where it is paid.
class SalarySetupScreen extends ConsumerStatefulWidget {
  final SalarySetup? existing;
  const SalarySetupScreen({super.key, this.existing});

  @override
  ConsumerState<SalarySetupScreen> createState() => _SalarySetupScreenState();
}

class _SalarySetupScreenState extends ConsumerState<SalarySetupScreen> {
  final employer = TextEditingController();
  final amount = TextEditingController();
  late DateTime start;
  String? accountId;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    start = e?.start ?? DateTime(DateTime.now().year, DateTime.now().month);
    if (e != null) {
      employer.text = e.employer;
      amount.text = e.rates.first.amount.toStringAsFixed(0);
      accountId = e.accountId;
    }
  }

  @override
  void dispose() {
    employer.dispose();
    amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final v = double.tryParse(amount.text.replaceAll(',', '').trim());
    if (v == null || v <= 0) {
      HapticFeedback.heavyImpact();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter your monthly salary')));
      return;
    }
    // salary payments are income in the Salary category: create it if missing
    final cats = ref.read(categoryNotifierProvider);
    var cat = cats.where((c) => c.id == widget.existing?.categoryId).firstOrNull ??
        cats.where((c) => c.categoryName.toLowerCase() == 'salary').firstOrNull;
    if (cat == null) {
      cat = Category(id: const Uuid().v4(), categoryName: 'Salary', subCategories: []);
      await ref.read(categoryNotifierProvider.notifier).addCategory(cat);
    }
    final old = widget.existing;
    final rates = old == null
        ? [SalaryRate(start, v)]
        : ([SalaryRate(start, v), ...old.rates.skip(1).where((r) => r.from.isAfter(start))]);
    await ref.read(salarySetupProvider.notifier).save(SalarySetup(
          employer: employer.text.trim(),
          rates: rates,
          categoryId: cat.id,
          accountId: accountId,
        ));
    if (mounted && old != null) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountNotifierProvider);
    final code = ref.watch(settingsProvider).currency;
    final cs = context.cs;
    return Scaffold(
      appBar: AppBar(title: Text(widget.existing == null ? 'Track your salary' : 'Salary details')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(onPressed: _save, child: Text(widget.existing == null ? 'Start tracking' : 'Save')),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (widget.existing == null)
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Text(
                'See what your company still owes, month by month. Every salary you add as income clears the oldest unpaid month.',
                style: TextStyle(color: cs.onSurfaceVariant, height: 1.4),
              ),
            ),
          TextField(
            controller: employer,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Company', hintText: 'e.g. Binary Flow', prefixIcon: Icon(Icons.business_rounded)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: amount,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Monthly salary',
              prefixText: '${currencySymbol(code)} ',
              prefixIcon: const Icon(Icons.payments_rounded),
            ),
          ),
          const SizedBox(height: 12),
          _MonthPickerField(label: 'Salary starts from', value: start, onChanged: (v) => setState(() => start = v)),
          if (accounts.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text('Usually paid into', style: TextStyle(fontWeight: FontWeight.w800, color: cs.onSurfaceVariant)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final a in accounts)
                ChoiceChip(
                  label: Text(a.accountName),
                  selected: a.id == accountId,
                  onSelected: (on) => setState(() => accountId = on ? a.id : null),
                ),
            ]),
          ],
        ],
      ),
    );
  }
}

class _MonthPickerField extends StatelessWidget {
  final String label;
  final DateTime value;
  final ValueChanged<DateTime> onChanged;
  const _MonthPickerField({required this.label, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          final picked = await showModalBottomSheet<DateTime>(context: context, builder: (_) => _MonthGrid(value));
          if (picked != null) onChanged(picked);
        },
        child: InputDecorator(
          decoration: InputDecoration(labelText: label, prefixIcon: const Icon(Icons.calendar_month_rounded)),
          child: Text(_monthLabel(value)),
        ),
      );
}

class _MonthGrid extends StatefulWidget {
  final DateTime initial;
  const _MonthGrid(this.initial);
  @override
  State<_MonthGrid> createState() => _MonthGridState();
}

class _MonthGridState extends State<_MonthGrid> {
  late int year = widget.initial.year;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final now = DateTime.now();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            IconButton(onPressed: () => setState(() => year--), icon: const Icon(Icons.chevron_left_rounded)),
            Expanded(child: Text('$year', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
            IconButton(onPressed: year >= now.year ? null : () => setState(() => year++), icon: const Icon(Icons.chevron_right_rounded)),
          ]),
          GridView.count(
            shrinkWrap: true,
            crossAxisCount: 4,
            childAspectRatio: 1.8,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (var m = 1; m <= 12; m++)
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: Material(
                    color: year == widget.initial.year && m == widget.initial.month ? cs.primaryContainer : cs.surfaceContainer,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: DateTime(year, m).isAfter(DateTime(now.year, now.month)) ? null : () => Navigator.pop(context, DateTime(year, m)),
                      child: Center(
                        child: Text(monthNames[m - 1].substring(0, 3),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: DateTime(year, m).isAfter(DateTime(now.year, now.month)) ? cs.onSurface.withValues(alpha: .3) : null,
                            )),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ]),
      ),
    );
  }
}
