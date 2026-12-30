import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/capture/capture_plan.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';
import 'package:solducci/features/life_os/presentation/widgets/meta_entity_access_row.dart';

/// How the parts of an entity look wherever they are shown: its page, the
/// pages of its MetaEntità and the flow after a capture.

/// The list a block is in; null for a plain text.
MetaEntityKind? metaKindOf(EntityBlock block) =>
    MetaEntityKind.values.where((k) => k.blockKind == block.kind).firstOrNull;

/// The symbol [property] would be written with in a capture.
LifeOsSymbol symbolOfProperty(EntityProperty property) => switch (property) {
      EntityProperty(key: CapturePlan.progressKey) => LifeOsSymbol.progress,
      EntityProperty(type: PropertyType.date) => LifeOsSymbol.date,
      _ => LifeOsSymbol.property,
    };

/// When something is due, in the color of dates.
TextSpan dueSpan(DateTime due) => TextSpan(
      text: 'entro il ${due.day}/${due.month}/${due.year}',
      style: TextStyle(color: LifeOsSymbol.date.color),
    );

/// A question, a decision, a source or a plain text, with the answer under it.
class MetaBlockBody extends StatelessWidget {
  final EntityBlock block;
  final Widget? trailing;
  final double fontSize;

  const MetaBlockBody(this.block, {super.key, this.trailing, this.fontSize = 14});

  static const _answerColor = Color(0xFF10B981);

  @override
  Widget build(BuildContext context) {
    final kind = metaKindOf(block);
    final answered = block.isQuestion && !block.isOpenQuestion;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (kind != null) ...[
              SymbolBadge(MetaEntityStyle.symbol(kind)),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                block.content,
                style: TextStyle(
                  color: answered ? Colors.white60 : Colors.white,
                  fontSize: fontSize,
                ),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
        if (block.answer != null)
          Padding(
            key: Key('meta_answer_${block.id}'),
            padding: const EdgeInsets.only(left: 18, top: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.subdirectory_arrow_right_rounded, size: 18, color: _answerColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    block.answer!,
                    style: TextStyle(color: Colors.white, fontSize: fontSize - 0.5),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The words of a task: struck through once done, with its due date.
class MetaTaskText extends StatelessWidget {
  final EntityTaskItem task;
  final double? fontSize;

  const MetaTaskText(this.task, {super.key, this.fontSize});

  /// How far a sub-task of this [depth] is from the edge.
  static double indentOf(int depth) => 24.0 * depth.clamp(0, 5);

  @override
  Widget build(BuildContext context) {
    final due = task.dueDate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          task.title,
          style: TextStyle(
            color: task.isDone ? Colors.white38 : Colors.white,
            decoration: task.isDone ? TextDecoration.lineThrough : null,
            fontSize: fontSize,
          ),
        ),
        if (due != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text.rich(dueSpan(due), style: const TextStyle(fontSize: 11.5)),
          ),
      ],
    );
  }
}
