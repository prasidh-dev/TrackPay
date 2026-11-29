import 'package:hive/hive.dart';
import 'transaction_type.dart';

part 'transaction.g.dart';

@HiveType(typeId: 4)
class Transaction {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final DateTime date;

  @HiveField(2)
  final String accountId;

  @HiveField(3)
  final String categoryId;

  @HiveField(4)
  final TransactionType transactionType;

  @HiveField(5)
  final double amount;

  @HiveField(6)
  final String? subCategoryName;

  @HiveField(7)
  final String? note;

  /// Transfers only: the account the money went to ([accountId] is where it came from).
  @HiveField(8)
  final String? toAccountId;

  /// A longer private note (the short title is [note]).
  @HiveField(9)
  final String? details;

  
  Transaction({
    required this.id,
    required this.date,
    required this.transactionType,
    required this.amount,
    required this.accountId,
    required this.categoryId,
    this.subCategoryName,
    this.note,
    this.toAccountId,
    this.details,
  });

  bool get isTransfer => transactionType == TransactionType.transfer;
}