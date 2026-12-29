import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/capture/capture_dates.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/entity_draft.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/expense_choices.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/expense_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/amount_reader.dart';
import 'package:solducci/features/life_os/domain/models/capture_draft.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/models/split_type.dart';

void main() {
  // A Tuesday
  final now = DateTime(2026, 12, 29, 18, 30);
  ExpenseReading read(String text, [List<String> ignored = const []]) =>
      ExpenseRecipe.read(text, ignored, const ExpenseChoices(), now);

  group('amount', () {
    for (final (text, amounts) in <(String, List<double>)>[
      ('12,50 pizza', [12.5]),
      ('pizza 12.50', [12.5]),
      ('pizza 15', [15]),
      ('pizza', []),
      ('2 pizze 15', [2, 15]),
      ('iphone 15 800', [15, 800]),
      ('iphone 15 800€', [800]),
      ('iphone 15 € 800', [15, 800]),
      ('€ 800 iphone 15', [800]),
      ('pizza 15 €', [15]),
      ('15€ 2 pizze', [15]),
      ('2 pizze 15 euro', [15]),
      ('2 pizze 15,00', [15]),
      ('2 caffè 2', [2]),
      ('affitto 1.250', [1250]),
      ('affitto 1.250,50 €', [1250.5]),
      ('benzina 1,999', [2]),
      ('pizza 0', []),
      ('pizza -5', []),
      ('sconto 20% scarpe 40', [40]),
      ('latte 1,5l 3,20', [3.2]),
      ('cena 12/12 30', [30]),
      ('treno 10:30 9', [9]),
      ('99999999999', []),
    ]) {
      test('"$text"', () {
        expect(AmountReader.find(text).map((a) => a.value), amounts);
      });
    }

    test('an ignored piece is ordinary text', () {
      expect(read('iphone 15 800', ['15']).amount, 800);
      expect(read('iphone 15 800', ['15']).description, 'iphone 15');
    });

    test('is shown the Italian way', () {
      expect([12.5, 12.0, 8.33].map(AmountReader.format), ['12,50 €', '12 €', '8,33 €']);
    });
  });

  group('day', () {
    for (final (raw, day) in [
      ('oggi', '2026-12-29'),
      ('ieri', '2026-12-28'),
      ('ven', '2026-12-25'),
      ('mar', '2026-12-22'),
      ('12/12', '2026-12-12'),
      ('30/12', '2025-12-30'),
      ('12/12/2024', '2024-12-12'),
      ('2026-01-02', '2026-01-02'),
    ]) {
      test('"$raw" has passed', () {
        expect(CaptureDates.format(CaptureDates.parsePast(raw, now)!), day);
      });
    }

    test('dates to come are still read as before', () {
      expect(CaptureDates.format(CaptureDates.parse('ven', now)!), '2027-01-01');
    });

    test('is read at the end or after ^, not in the middle', () {
      expect(read('12,50 pizza ieri').description, 'pizza');
      expect(read('12,50 pizza ieri').day, DateTime(2026, 12, 28));
      expect(read('pizza ieri 12,50').day, DateTime(2026, 12, 28));
      expect(read('pizza di ieri sera 12').day, DateTime(2026, 12, 29));
      final marked = read('pizza ^ieri con Anna 12');
      expect((marked.day, marked.description), (DateTime(2026, 12, 28), 'pizza con Anna'));
      expect(read('12 pizza ieri', ['ieri']).description, 'pizza ieri');
    });
  });

  test('says what is missing', () {
    expect(read('pizza').problem, contains('importo'));
    expect(read('2 pizze 15').problem, contains('Quale'));
    expect(read('12,50').problem, contains('cosa'));
    expect(read('12,50 pizza').problem, isNull);
  });

  group('row', () {
    const members = [
      CaptureMember(id: 'me', name: 'Io'),
      CaptureMember(id: 'b', name: 'Bea'),
      CaptureMember(id: 'c', name: 'Carlo'),
    ];
    const around = ExpenseSurroundings(
      wallets: [CaptureWallet(id: 'w1', name: 'Conto', isDefault: true)],
      members: members,
      categories: {'pizza': Tipologia.ristorante},
    );
    ({Map<String, dynamic> row, List<Map<String, dynamic>> splits}) build(
      String text, {
      ExpenseChoices choices = const ExpenseChoices(),
      String? group = 'g1',
    }) =>
        ExpenseRecipe.build(
          reading: ExpenseRecipe.read(text, const [], choices, now),
          choices: choices,
          around: around,
          userId: 'me',
          groupId: group,
          now: now,
        );
    int cents(Iterable<Object?> amounts) =>
        amounts.fold(0, (sum, a) => sum + ((a! as num) * 100).round());

    test('personal: now, usual category and wallet, nothing of a group', () {
      final built = build('12,50 Pizza', group: null);
      expect(built.row, {
        'description': 'Pizza',
        'amount': 12.5,
        'date': now.toIso8601String(),
        'type': 'ristorante',
        'user_id': 'me',
        'group_id': null,
        'wallet_id': 'w1',
      });
      expect(built.splits, isEmpty);
    });

    test('10 € between three add up to exactly 10 €', () {
      final built = build('10 cena');
      expect((built.row['paid_by'], built.row['split_type']), ('me', 'equal'));
      expect(built.row.containsKey('split_data'), isFalse);
      expect(built.splits, hasLength(3));
      expect(cents(built.splits.map((s) => s['amount'])), 1000);
      expect(built.splits.every((s) => !s.containsKey('expense_id')), isTrue);
    });

    test('someone left out owes nothing', () {
      final built = build('10 cena', choices: const ExpenseChoices(excluded: {'c'}));
      expect(built.row['split_data'], {'me': 5.0, 'b': 5.0, 'c': 0.0});
      expect(cents(built.splits.map((s) => s['amount'])), 1000);
    });

    test('paid by another: not from my wallet', () {
      final built = build('10 cena', choices: const ExpenseChoices(payerId: 'b', walletId: 'w1'));
      expect(built.row['paid_by'], 'b');
      expect(built.row.containsKey('wallet_id'), isFalse);
    });

    test('offered: no shares', () {
      final built = build('10 cena', choices: const ExpenseChoices(splitType: SplitType.offer));
      expect(built.row['split_type'], 'offer');
      expect(built.splits, isEmpty);
    });
  });

  test('choices survive the disk, and a change of place takes away what is only there', () {
    final choices = ExpenseChoices(
      category: Tipologia.cibo,
      day: DateTime(2026, 12, 12),
      walletId: 'w1',
      payerId: 'b',
      excluded: const {'c'},
    );
    final draft = CaptureDraft(
      text: '12 pizza',
      entity: EntityDraft(kind: CaptureKind.expense, expense: choices),
    );
    expect(CaptureDraft.fromJson(draft.toJson()).entity.expense, choices);
    final moved = draft.movedTo('g2').entity.expense;
    expect(moved, ExpenseChoices(category: Tipologia.cibo, day: DateTime(2026, 12, 12)));
  });
}
