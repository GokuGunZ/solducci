import 'package:solducci/features/life_os/domain/capture_kinds/expense_choices.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/amount_reader.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/past_date_reader.dart';
import 'package:solducci/models/expense.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/models/split_type.dart';
import 'package:solducci/service/expense_split_rules.dart';

/// What a text says of an expense, together with what was chosen by hand.
class ExpenseReading {
  /// More than one when it is not clear which.
  final List<AmountMatch> amounts;
  final DateMatch? date;
  final DateTime day;
  final bool isToday;
  final String description;

  const ExpenseReading({
    required this.amounts,
    required this.date,
    required this.day,
    required this.isToday,
    required this.description,
  });

  double? get amount => amounts.length == 1 ? amounts.single.value : null;

  /// What is missing before it can be stored.
  String? get problem {
    if (amounts.isEmpty) return 'Scrivi l\'importo, per esempio 12,50.';
    if (amounts.length > 1) return 'Quale di questi è l\'importo? Toccalo.';
    if (description.isEmpty) return 'Scrivi per cosa hai speso.';
    return null;
  }
}

/// How a text becomes an expense. The amount and the day leave the description
/// only here: under the fingers the text does not move.
abstract final class ExpenseRecipe {
  static ExpenseReading read(
    String text,
    List<String> ignored,
    ExpenseChoices choices,
    DateTime now,
  ) {
    final amounts = AmountReader.find(text, ignored);
    var rest = text;
    if (amounts.length == 1) {
      // Same length, so that what is found next is where it is in the text
      final AmountMatch(:start, :end) = amounts.single;
      rest = rest.replaceRange(start, end, ' ' * (end - start));
    }
    final date = choices.day == null ? PastDateReader.find(rest, now, ignored) : null;
    if (date != null) {
      rest = rest.replaceRange(date.start, date.end, ' ' * (date.end - date.start));
    }
    final today = DateTime(now.year, now.month, now.day);
    final day = choices.day ?? date?.day ?? today;
    return ExpenseReading(
      amounts: amounts,
      date: date,
      day: day,
      isToday: day == today,
      description:
          rest.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'^[\s,;:-]+|[\s,;:-]+$'), ''),
    );
  }

  static Tipologia category(
    ExpenseReading reading,
    ExpenseChoices choices,
    ExpenseSurroundings? around,
  ) =>
      choices.category ?? around?.usualCategory(reading.description) ?? Tipologia.altro;

  static String payer(ExpenseChoices choices, List<CaptureMember> members, String me) =>
      members.any((m) => m.id == choices.payerId) ? choices.payerId! : me;

  /// Who takes part in an expense divided in equal parts.
  static List<String> sharers(ExpenseChoices choices, List<CaptureMember> members) => [
        for (final member in members)
          if (!choices.excluded.contains(member.id)) member.id,
      ];

  /// The expense as the app itself would write it, and what each member owes.
  static ({Map<String, dynamic> row, List<Map<String, dynamic>> splits}) build({
    required ExpenseReading reading,
    required ExpenseChoices choices,
    required ExpenseSurroundings around,
    required String userId,
    required String? groupId,
    required DateTime now,
  }) {
    final amount = reading.amount!;
    final members = groupId == null ? const <CaptureMember>[] : around.members!;
    final paidBy = groupId == null ? null : payer(choices, members, userId);
    final sharing = sharers(choices, members);

    Map<String, double>? splitData;
    if (groupId != null &&
        choices.splitType == SplitType.equal &&
        sharing.length < members.length) {
      final shares = ExpenseSplitRules.equalShares(amount, sharing);
      splitData = {for (final member in members) member.id: shares[member.id] ?? 0};
    }
    final expense = Expense(
      id: -1,
      description: reading.description,
      amount: amount,
      date: reading.isToday ? now : reading.day,
      type: category(reading, choices, around),
      userId: userId,
      groupId: groupId,
      paidBy: paidBy,
      splitType: groupId == null ? null : choices.splitType,
      splitData: splitData,
      // Someone else's money does not leave my wallet
      walletId: paidBy == null || paidBy == userId ? around.wallet(choices.walletId)?.id : null,
    );
    return (
      row: expense.toMap(),
      splits: [
        if (groupId != null)
          for (final split in ExpenseSplitRules.splitRows(
            expenseId: 0,
            expense: expense,
            memberIds: [for (final member in members) member.id],
          ))
            {...split}..remove('expense_id'),
      ],
    );
  }
}
