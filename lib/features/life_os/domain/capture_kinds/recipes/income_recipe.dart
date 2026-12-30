import 'package:solducci/features/life_os/domain/capture/capture_dates.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/expense_choices.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/expense_recipe.dart';
import 'package:solducci/models/income_category.dart';

/// How a text becomes money coming in. It is read as an expense is, but nobody
/// divides it.
abstract final class IncomeRecipe {
  static final _words = {
    IncomeCategory.stipendio:
        RegExp(r'\b(stipendio|salario|busta paga|tredicesima|quattordicesima)\b'),
    IncomeCategory.rimborso: RegExp(r'\brimbors'),
    IncomeCategory.regalo: RegExp(r'\b(regalo|regali|mancia|paghetta)\b'),
    IncomeCategory.rendita: RegExp(r'\b(dividend[oi]|cedol[ae]|interessi|affitto|rendita)\b'),
    IncomeCategory.vendite: RegExp(r'\b(vendita|vendite|vendut[oaie]|vinted|subito)\b'),
  };

  static String? problem(ExpenseReading reading) =>
      reading.amounts.length == 1 && reading.description.isEmpty
          ? 'Scrivi da dove arriva.'
          : reading.problem;

  /// The one chosen, else the last given to the same description, else what its
  /// words say.
  static IncomeCategory category(
    ExpenseReading reading,
    ExpenseChoices choices,
    ExpenseSurroundings? around,
  ) {
    final text = ExpenseSurroundings.key(reading.description);
    return choices.incomeCategory ??
        around?.incomeCategories[text] ??
        _words.entries.where((e) => e.value.hasMatch(text)).firstOrNull?.key ??
        IncomeCategory.altro;
  }

  static Map<String, dynamic> build({
    required ExpenseReading reading,
    required ExpenseChoices choices,
    required ExpenseSurroundings around,
    required String userId,
    required String? groupId,
  }) =>
      {
        'user_id': userId,
        'group_id': groupId,
        'wallet_id': around.wallet(choices.walletId)?.id,
        'amount': reading.amount,
        'description': reading.description,
        'date': CaptureDates.format(reading.day),
        'category': category(reading, choices, around).dbValue,
        'is_recurring': false,
      };
}
