import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/capture/capture_dates.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/models/split_type.dart';

/// What was chosen by hand about an expense. The rest is read in the text or is
/// the usual.
class ExpenseChoices extends Equatable {
  /// Pays without a wallet.
  static const noWallet = '';

  final Tipologia? category;
  final DateTime? day;
  final String? walletId;

  /// Who paid, when it is not who writes.
  final String? payerId;

  /// Members who take no part in it.
  final Set<String> excluded;
  final SplitType splitType;

  const ExpenseChoices({
    this.category,
    this.day,
    this.walletId,
    this.payerId,
    this.excluded = const {},
    this.splitType = SplitType.equal,
  });

  ExpenseChoices copyWith({
    Tipologia? category,
    DateTime? Function()? day,
    String? walletId,
  }) =>
      ExpenseChoices(
        category: category ?? this.category,
        day: day == null ? this.day : day(),
        walletId: walletId ?? this.walletId,
        payerId: payerId,
        excluded: excluded,
        splitType: splitType,
      );

  ExpenseChoices dividedBy({
    required String? payerId,
    required Set<String> excluded,
    required SplitType splitType,
  }) =>
      ExpenseChoices(
        category: category,
        day: day,
        walletId: walletId,
        payerId: payerId,
        excluded: excluded,
        splitType: splitType,
      );

  /// What holds in another destination too: wallets and people do not.
  ExpenseChoices get elsewhere => ExpenseChoices(category: category, day: day);

  Map<String, dynamic> toJson() => {
        'category': category?.name,
        'day': day == null ? null : CaptureDates.format(day!),
        'wallet_id': walletId,
        'payer_id': payerId,
        'excluded': excluded.toList(),
        'split_type': splitType.value,
      };

  factory ExpenseChoices.fromJson(Map<String, dynamic> json) {
    final day = json['day'] as String?;
    return ExpenseChoices(
      category: Tipologia.values.asNameMap()[json['category']],
      day: day == null ? null : DateTime.parse(day),
      walletId: json['wallet_id'] as String?,
      payerId: json['payer_id'] as String?,
      excluded: Set<String>.from(json['excluded'] as List),
      splitType: SplitType.fromValue(json['split_type'] as String),
    );
  }

  @override
  List<Object?> get props => [category, day, walletId, payerId, excluded, splitType];
}

class CaptureWallet {
  final String id;
  final String name;
  final bool isDefault;
  const CaptureWallet({required this.id, required this.name, this.isDefault = false});
}

class CaptureMember {
  final String id;
  final String name;
  const CaptureMember({required this.id, required this.name});
}

/// What an expense needs to know of the place it goes to. Null is what could
/// not be read, which is not the same as nothing there.
class ExpenseSurroundings {
  final List<CaptureWallet>? wallets;

  /// Of the group; empty for personal expenses.
  final List<CaptureMember>? members;

  /// The category last given to each description.
  final Map<String, Tipologia> categories;

  const ExpenseSurroundings({this.wallets, this.members, this.categories = const {}});

  static String key(String description) => description.trim().toLowerCase();

  Tipologia? usualCategory(String description) => categories[key(description)];

  ExpenseSurroundings remembering(String description, Tipologia category) => ExpenseSurroundings(
        wallets: wallets,
        members: members,
        categories: {...categories, key(description): category},
      );

  /// The one chosen, else the usual one. Null for none.
  CaptureWallet? wallet(String? chosen) {
    if (chosen == ExpenseChoices.noWallet) return null;
    final all = wallets ?? const <CaptureWallet>[];
    return all.where((w) => w.id == chosen).firstOrNull ??
        all.where((w) => w.isDefault).firstOrNull ??
        all.firstOrNull;
  }
}
