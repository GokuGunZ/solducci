import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/capture/capture_plan.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';

/// A symbol recognised in the text, shown as a chip while writing. Undoing
/// it writes `\` at [offset], which turns the symbol back into text.
class CaptureMark extends Equatable {
  /// The symbol it is about: `@`, `?`, `[ ]`...
  final String symbol;

  /// What was written with it.
  final String text;
  final int offset;

  /// The symbol with its modifier (`@~`, `[x]`), when it has one.
  final String written;

  /// The value of `!` and `~`.
  final SemanticRole? nature;
  final OperationMode? posture;

  const CaptureMark(
    this.symbol,
    this.text,
    this.offset, {
    String? written,
    this.nature,
    this.posture,
  }) : written = written ?? symbol;

  String get label => '$written$text';

  @override
  List<Object?> get props => [symbol, text, offset, written, nature, posture];

  @override
  String toString() => 'CaptureMark($label @$offset)';
}

/// What the capture bar tells while writing: the chips of the symbols and
/// one line on what will be created. Pure.
class CapturePreview {
  const CapturePreview._();

  static const _roleNames = {
    SemanticRole.seed: ('seme', false),
    SemanticRole.idea: ('idea', true),
    SemanticRole.project: ('progetto', false),
    SemanticRole.practice: ('pratica', true),
    SemanticRole.concept: ('concetto', false),
    SemanticRole.entity: ('entità', true),
    SemanticRole.collection: ('collezione', true),
  };

  static const _months = [
    'gen', 'feb', 'mar', 'apr', 'mag', 'giu', 'lug', 'ago', 'set', 'ott', 'nov', 'dic',
  ];

  /// The symbols of [text] that can be undone, in order.
  static List<CaptureMark> marks(String text) {
    final reading = CaptureReader.read(text);
    final marks = <CaptureMark>[
      for (final l in reading.links)
        CaptureMark(
          '@',
          l.name,
          l.start,
          written: switch (l.modifier) {
            LinkModifier.weak => '@~',
            LinkModifier.blocker => '@!',
            LinkModifier.none => null,
          },
        ),
      for (final c in reading.collections)
        if (!reading.links.any((l) => l.start == c.start)) CaptureMark('<', c.name, c.start),
      for (final t in reading.tags) CaptureMark('#', t.raw, t.start),
      for (final v in reading.values)
        CaptureMark(
          v.symbol,
          v.value,
          v.start,
          nature: v.symbol == '!' ? CaptureReader.natureOf(v.value) : null,
          posture: v.symbol == '~' ? CaptureReader.postureOf(v.value) : null,
        ),
      for (final d in reading.dates) CaptureMark('^', d.raw, d.start),
      for (final line in reading.body)
        if (line.kind != CaptureLineKind.text && line.start >= 0)
          CaptureMark(
            line.kind.isTask ? '[ ]' : line.kind.symbol,
            // An expense keeps its symbol in the text
            line.kind == CaptureLineKind.expense
                ? _short(line.text.substring(1))
                : ' ${_short(line.text)}',
            line.start,
            written: line.kind.symbol,
          ),
    ];
    marks.sort((a, b) => a.offset.compareTo(b.offset));
    return marks;
  }

  /// One line on what [text] will create, or null when it is a plain seed.
  /// [ownerName] is the "figlio di" chip and [homeName] the collection chosen
  /// with a chip, if any. [newCollection] says that `<Name` is to be created,
  /// inside [newCollectionOwner].
  static String? describe(
    String text, {
    String? ownerName,
    String? homeName,
    String? newCollection,
    String? newCollectionOwner,
    required DateTime now,
  }) {
    final readings = CaptureReader.readAll(text);
    if (readings.isEmpty) return null;
    final plans = [for (final r in readings) CapturePlan.of(r, now: now)];
    if (plans.length == 1 && plans.single.isPlain) return null;

    final first = plans.first;
    final owner = ownerName ?? first.reading.owner?.name;
    final home = homeName ?? first.reading.collections.firstOrNull?.name;
    final where = owner == null ? home : (home == null ? owner : '$owner › $home');

    final parts = <String>[];
    if (first.isAddition && owner != null) {
      parts.add('Aggiunta a $owner');
    } else if (plans.length > 1) {
      parts.add('${plans.length} semi${where == null ? '' : ' in $where'}');
    } else {
      final (name, feminine) = _roleNames[first.reading.nature ?? SemanticRole.seed]!;
      parts.add('${feminine ? 'Nuova' : 'Nuovo'} $name${where == null ? '' : ' in $where'}');
    }

    if (newCollection != null) {
      final inside = newCollectionOwner == null ? '' : ' in $newCollectionOwner';
      parts.add('crea la collezione $newCollection$inside');
    }

    final posture = first.reading.posture;
    if (posture != null) parts.add(_postureLabel(posture));
    final deadline = first.deadline;
    if (deadline != null) parts.add('entro il ${deadline.day} ${_months[deadline.month - 1]}');
    final progress = first.reading.progress;
    if (progress != null) parts.add('al $progress%');

    var questions = 0, decisions = 0, sources = 0, tasks = 0, children = 0, notes = 0;
    void count(List<PlannedItem> items) {
      for (final item in items) {
        switch (item) {
          case PlannedBlock(kind: BlockKind.question):
            questions++;
          case PlannedBlock(kind: BlockKind.decision):
            decisions++;
          case PlannedBlock(kind: BlockKind.source):
            sources++;
          case PlannedBlock():
            notes++;
          case PlannedTask():
            tasks++;
          case PlannedChild():
            children++;
            count(item.items);
        }
      }
    }

    for (final p in plans) {
      count(p.items);
    }
    void add(int n, String one, String many) {
      if (n > 0) parts.add('$n ${n == 1 ? one : many}');
    }

    add(questions, 'domanda', 'domande');
    add(decisions, 'decisione', 'decisioni');
    add(tasks, 'task', 'task');
    add(sources, 'fonte', 'fonti');
    add(children, 'figlio', 'figli');
    add(notes, 'nota', 'note');
    return parts.join(', ');
  }

  static String _postureLabel(OperationMode mode) => switch (mode) {
        OperationMode.exploration => 'in esplorazione',
        OperationMode.execution => 'in esecuzione',
        OperationMode.practice => 'in pratica',
        OperationMode.reflection => 'in riflessione',
      };

  static String _short(String text) => text.length <= 18 ? text : '${text.substring(0, 17)}…';
}
