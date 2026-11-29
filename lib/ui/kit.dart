import 'package:flutter/material.dart';

import '../utils/app_colors.dart';

// ---------------- money ----------------

String currencySymbol(String code) => switch (code.toUpperCase()) {
      '' || 'INR' => '₹',
      'USD' => '\$',
      'EUR' => '€',
      'GBP' => '£',
      _ => '$code ',
    };

/// 123456.5 -> "1,23,456.50" (Indian grouping for INR, western otherwise). Paise only when present.
String groupDigits(double v, {String code = 'INR', bool decimals = false}) {
  final neg = v < 0;
  v = v.abs();
  final whole = v.truncate();
  final frac = ((v - whole) * 100).round();
  var s = whole.toString();
  final out = StringBuffer();
  if (code.toUpperCase() == 'INR' || code.isEmpty) {
    if (s.length > 3) {
      final head = s.substring(0, s.length - 3);
      final tail = s.substring(s.length - 3);
      final parts = <String>[];
      for (var i = head.length; i > 0; i -= 2) {
        parts.insert(0, head.substring(i - 2 < 0 ? 0 : i - 2, i));
      }
      s = '${parts.join(',')},$tail';
    }
  } else {
    s = s.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  }
  out.write(neg ? '-' : '');
  out.write(s);
  if (decimals || frac != 0) out.write('.${frac.toString().padLeft(2, '0')}');
  return out.toString();
}

String money(double v, String code) => '${currencySymbol(code)}${groupDigits(v, code: code)}';

/// Short form for tight spots: ₹1.2L, ₹45K
String moneyShort(double v, String code) {
  final sym = currencySymbol(code);
  final a = v.abs();
  final sign = v < 0 ? '-' : '';
  String trim(double x) => x.toStringAsFixed(x >= 10 ? 0 : 1).replaceAll(RegExp(r'\.0$'), '');
  if (code.toUpperCase() == 'INR' || code.isEmpty) {
    if (a >= 1e7) return '$sign$sym${trim(a / 1e7)}Cr';
    if (a >= 1e5) return '$sign$sym${trim(a / 1e5)}L';
  } else if (a >= 1e6) {
    return '$sign$sym${trim(a / 1e6)}M';
  }
  if (a >= 1e3) return '$sign$sym${trim(a / 1e3)}K';
  return '$sign$sym${groupDigits(a, code: code)}';
}

// ---------------- dates ----------------

const monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

String dayLabel(DateTime d) {
  final today = dayOf(DateTime.now());
  final x = dayOf(d);
  if (x == today) return 'Today';
  if (x == today.subtract(const Duration(days: 1))) return 'Yesterday';
  return '${_wd[x.weekday - 1]}, ${x.day} ${monthNames[x.month - 1].substring(0, 3)} ${x.year}';
}

// ---------------- categories ----------------

class CatStyle {
  final IconData icon;
  final Color color;
  const CatStyle(this.icon, this.color);
}

const _palette = [
  Color(0xFF10B981), Color(0xFF3B82F6), Color(0xFFF59E0B), Color(0xFFEF4444), Color(0xFF8B5CF6),
  Color(0xFFEC4899), Color(0xFF14B8A6), Color(0xFFF97316), Color(0xFF6366F1), Color(0xFF84CC16),
];

const _iconRules = <(List<String>, IconData)>[
  (['food', 'restaurant', 'dining', 'eat', 'swiggy', 'zomato', 'snack', 'cafe', 'coffee'], Icons.restaurant_rounded),
  (['grocer', 'vegetable', 'milk', 'mart'], Icons.local_grocery_store_rounded),
  (['travel', 'transport', 'fuel', 'petrol', 'cab', 'uber', 'ola', 'bus', 'train', 'flight', 'auto'], Icons.directions_car_rounded),
  (['shop', 'cloth', 'amazon', 'flipkart'], Icons.shopping_bag_rounded),
  (['bill', 'electric', 'recharge', 'mobile', 'internet', 'wifi', 'rent', 'utility'], Icons.receipt_long_rounded),
  (['subscri', 'netflix', 'spotify', 'claude', 'chatgpt', 'prime', 'youtube', 'domain', 'cloud'], Icons.autorenew_rounded),
  (['health', 'medic', 'doctor', 'hospital', 'pharma', 'gym', 'fitness'], Icons.favorite_rounded),
  (['invest', 'mutual', 'sip', 'stock', 'fund', 'gold', 'fd', 'groww', 'zerodha'], Icons.trending_up_rounded),
  (['salary', 'income', 'pay', 'freelance', 'client', 'work', 'job', 'bonus'], Icons.work_rounded),
  (['loan', 'emi', 'debt', 'credit'], Icons.account_balance_rounded),
  (['gift', 'donat', 'family', 'friend'], Icons.card_giftcard_rounded),
  (['educa', 'course', 'book', 'study', 'college', 'fee'], Icons.school_rounded),
  (['entertain', 'movie', 'game', 'fun', 'party', 'outing'], Icons.celebration_rounded),
  (['home', 'house', 'furnit', 'repair'], Icons.home_rounded),
];

CatStyle catStyle(String name) {
  final n = name.toLowerCase();
  var icon = Icons.category_rounded;
  for (final (keys, ic) in _iconRules) {
    if (keys.any(n.contains)) {
      icon = ic;
      break;
    }
  }
  final h = n.codeUnits.fold<int>(7, (a, c) => (a * 31 + c) & 0x7fffffff);
  return CatStyle(icon, _palette[h % _palette.length]);
}

/// Where the user usually invests.
const investmentKinds = ['Mutual fund', 'Stocks', 'FD'];

/// Starter categories for a new user.
const starterCategories = <(String, List<String>)>[
  ('Food', ['Eating out', 'Snacks', 'Groceries']),
  ('Travel', ['Fuel', 'Cab / Auto', 'Bus / Train']),
  ('Shopping', []),
  ('Bills', ['Mobile recharge', 'Internet', 'Rent']),
  ('Subscriptions', []),
  ('Health', []),
  ('Investment', investmentKinds),
  ('Salary', []),
  ('Freelance', []),
  ('Other', []),
];

/// The category that holds investments (income in it = money taken back out of an investment).
bool isInvestmentCategory(String name) => name.toLowerCase().startsWith('invest');

/// Trading profit/loss, charges and gains/losses on selling: a market result, not income or spending.
bool isTradingCategory(String name) {
  final n = name.toLowerCase();
  return n.startsWith('trading') || n.startsWith('gains');
}

/// Investments get their own colour: not income, not spending.
const investColor = Color(0xFF6366F1);

// ---------------- accounts ----------------

/// A credit card account (shown as "due" when it holds a balance owed).
bool isCardAccount(String name) => name.toLowerCase().contains('credit') || name.toLowerCase().contains('card');

/// How often each account was used in the last [days] days (as source or destination).
Map<String, int> accountUse(Iterable<dynamic> transactions, {int days = 60, Object? type}) {
  final since = DateTime.now().subtract(Duration(days: days));
  final use = <String, int>{};
  for (final t in transactions) {
    if (t.date.isBefore(since)) continue;
    if (type != null && t.transactionType != type) continue;
    final from = t.accountId as String;
    use[from] = (use[from] ?? 0) + 1;
    final to = t.toAccountId as String?;
    if (to != null) use[to] = (use[to] ?? 0) + 1;
  }
  return use;
}

// ---------------- widgets ----------------

extension AppColorsX on BuildContext {
  AppColors get money => Theme.of(this).extension<AppColors>()!;
  ColorScheme get cs => Theme.of(this).colorScheme;
}

class CatAvatar extends StatelessWidget {
  final String name;
  final double size;
  const CatAvatar(this.name, {super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final s = catStyle(name);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: s.color.withValues(alpha: .15), borderRadius: BorderRadius.circular(size * .32)),
      child: Icon(s.icon, color: s.color, size: size * .5),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        child: Row(children: [
          Expanded(
            child: Text(text, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: context.cs.onSurface)),
          ),
          if (trailing != null) trailing!,
        ]),
      );
}

class EmptyHint extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final Widget? action;
  const EmptyHint({super.key, required this.icon, required this.title, required this.body, this.action});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(32, 40, 32, 40),
        child: Column(children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: context.cs.primaryContainer.withValues(alpha: .6), shape: BoxShape.circle),
            child: Icon(icon, size: 34, color: context.cs.primary),
          ),
          const SizedBox(height: 16),
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800), textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(body, style: TextStyle(color: context.cs.onSurfaceVariant), textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 18), action!],
        ]),
      );
}
