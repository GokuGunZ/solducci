import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/entity_draft.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/event_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/expense_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/income_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/note_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/resource_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/amount_reader.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/product_reader.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/task_reader.dart';

/// What each kind makes of a text.
abstract final class CaptureRecipe {
  /// In a task read together with the one it is inside of: the place of that
  /// one among the rows, until they have an id.
  static const parentRow = 'parent_row';

  /// The content of each row, still without id and list. Empty when there is
  /// nothing to store. A movement needs more than its text: [ExpenseRecipe.build],
  /// [IncomeRecipe.build].
  static List<Map<String, dynamic>> read(String text, EntityDraft entity) {
    switch (entity.kind) {
      case CaptureKind.seed || CaptureKind.expense || CaptureKind.income:
        return const [];
      case CaptureKind.event:
        final reading = EventRecipe.read(text, entity.ignored, entity.event, DateTime.now());
        return [
          if (reading.problem == null) EventRecipe.row(reading, entity.event),
        ];
      case CaptureKind.resource:
        return ResourceRecipe.read(text, entity.links);
      case CaptureKind.task:
        final task = entity.task;
        return [
          for (final (i, line) in TaskReader.read(text, DateTime.now(), entity.ignored).indexed)
            {
              'title': line.title,
              'status': 'pending',
              'priority': task.priority?.value,
              'due_date': (line.due?.day ?? task.due)?.toIso8601String(),
              'parent_task_id': line.parent == null ? task.parent?.id : null,
              if (line.parent != null) parentRow: line.parent,
              'position': i,
            },
        ];
      case CaptureKind.product:
        return [
          for (final (i, product) in ProductReader.read(text, entity.ignored).indexed)
            {
              'name': product.name,
              'quantity': product.quantity,
              'unit': product.unit,
              'position': i,
            },
        ];
      case CaptureKind.asterisk:
        final content = text.trim();
        return [
          if (content.isNotEmpty) {'content': content, 'position': 0},
        ];
      case CaptureKind.note:
        final note = NoteRecipe.read(text);
        return [
          if (note != null) {'content': note.content, 'position': 0},
        ];
    }
  }

  /// What is missing before it can be stored, to say it; null when nothing is.
  static String? problem(String text, EntityDraft entity) {
    final now = DateTime.now();
    if (entity.kind.isMovement) {
      final reading = ExpenseRecipe.read(text, entity.ignored, entity.expense, now);
      return entity.kind == CaptureKind.income ? IncomeRecipe.problem(reading) : reading.problem;
    }
    if (entity.kind == CaptureKind.event) {
      return EventRecipe.read(text, entity.ignored, entity.event, now).problem;
    }
    if (read(text, entity).isNotEmpty) return null;
    return switch (entity.kind) {
      CaptureKind.task => 'Scrivi cosa c\'è da fare.',
      CaptureKind.product => 'Scrivi almeno un prodotto.',
      CaptureKind.note => 'Scrivi il testo della nota.',
      CaptureKind.asterisk => 'Scrivi di cosa si tratta.',
      _ => 'Incolla un link o scrivi un titolo.',
    };
  }

  /// What was stored and where, in one line.
  static String describe(EntityCapturePlan plan) {
    final row = plan.rows.first;
    if (plan.kind == CaptureKind.event) {
      return '${plan.list.title}, ${EventRecipe.describe(row, DateTime.now())}';
    }
    final what = switch (plan.kind) {
      _ when plan.rows.length > 1 =>
        '${plan.rows.length} ${plan.kind == CaptureKind.product ? 'prodotti' : 'link'}',
      CaptureKind.product when row['quantity'] != 1 || row['unit'] != null =>
        '${row['name']} ${ProductReader.amount((row['quantity'] as num).toDouble(), row['unit'] as String?)}',
      CaptureKind.product => row['name'] as String,
      CaptureKind.asterisk =>
        NoteRecipe.shorten((row['content'] as String).replaceAll(RegExp(r'\s+'), ' '), 40),
      CaptureKind.note => plan.list.title,
      CaptureKind.expense ||
      CaptureKind.income =>
        '${row['description']} ${AmountReader.format((row['amount'] as num).toDouble())}',
      _ => row['title'] as String,
    };
    return '$what in ${plan.kind.hasFolder ? plan.folder ?? 'Note' : plan.list.title}';
  }
}
