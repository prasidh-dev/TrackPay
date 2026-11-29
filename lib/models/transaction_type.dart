import 'package:hive/hive.dart';

part 'transaction_type.g.dart';

@HiveType(typeId: 6) 
enum TransactionType {
  @HiveField(0)
  income,
  @HiveField(1)
  expense,
  /// Money moved into investments (mutual funds, stocks, gold…). Leaves the account, but is not spending.
  @HiveField(2)
  investment,
  /// Money moved between your own accounts (e.g. paying the credit card bill from the bank).
  /// Not income, not spending.
  @HiveField(3)
  transfer,
}
