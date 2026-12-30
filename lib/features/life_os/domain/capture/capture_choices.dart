import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/capture/capture_plan.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/collection_match.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/collection_schema.dart';

/// A value being written after a symbol: where it starts and what there is of
/// it up to the cursor.
class ChoiceTrigger extends Equatable {
  /// `@`, `<`, `#`, `!` or `~`. The `/` of `@Owner/Name` counts as `<`.
  final String symbol;
  final int start;
  final String query;

  /// `~` (weak link) or `!` (blocked by), when written right after an `@`.
  final String? modifier;

  /// The key of `#key:value`, as written.
  final String? key;

  const ChoiceTrigger(this.symbol, this.start, this.query, {this.modifier, this.key});

  static const _symbols = {'@', '<', '#', '!', '~'};

  /// The value the cursor is in, if any: its symbol starts the text or follows
  /// a space, and it goes on up to the cursor. In quotes it can have spaces.
  static ChoiceTrigger? at(String text, int cursor) {
    if (cursor <= 0 || cursor > text.length) return null;
    for (var i = cursor - 1; i >= 0 && text[i] != '\n'; i--) {
      final symbol = text[i];
      if (!_symbols.contains(symbol)) continue;
      if (i > 0 && !const [' ', '\n', '\t', '('].contains(text[i - 1])) continue;
      final value = text.substring(i + 1, cursor);
      if (value.startsWith(symbol)) return null; // `##`, `~~`: Markdown
      if (_isOpen(value)) return _of(symbol, i, value);
    }
    return null;
  }

  static ChoiceTrigger _of(String symbol, int start, String value) {
    if (symbol == '@') {
      final slash = value.indexOf('/');
      if (slash > 0) return ChoiceTrigger('<', start + 1 + slash, _bare(value.substring(slash + 1)));
      final modifier = value.startsWith('~') || value.startsWith('!') ? value[0] : null;
      return ChoiceTrigger('@', start, _bare(value.substring(modifier == null ? 0 : 1)),
          modifier: modifier);
    }
    final colon = symbol == '#' ? value.indexOf(':', value.startsWith('"') ? value.lastIndexOf('"') : 0) : -1;
    if (colon <= 0) return ChoiceTrigger(symbol, start, _bare(value));
    return ChoiceTrigger(symbol, start, _bare(value.substring(colon + 1)),
        key: _bare(value.substring(0, colon)));
  }

  static String _bare(String value) => value.replaceAll('"', '');

  /// No space outside quotes, and nothing closed by a quote.
  static bool _isOpen(String value) {
    var quoted = false;
    for (var i = 0; i < value.length; i++) {
      if (value[i] == '"') quoted = !quoted;
      if (!quoted && (value[i] == ' ' || value[i] == '\t')) return false;
    }
    return quoted || !value.endsWith('"');
  }

  /// What stands for the value when asking whether it would be read at all.
  String get _sample => switch (symbol) {
        '!' => 'idea',
        '~' => 'esecuzione',
        _ => 'x',
      };

  /// Whether a value written here means something: `<`, `!` and `~` do only
  /// at the top. [read] says how the text of the field is read.
  bool isRead(String text, CaptureReading Function(String text) read) {
    final sample = '${text.substring(0, start)}${text[start]}$_sample';
    final reading = read(sample);
    final ends = switch (symbol) {
      '@' => reading.links.map((l) => l.end),
      '<' => reading.collections.map((c) => c.end),
      '#' => reading.tags.map((t) => t.end),
      _ => reading.values.map((v) => v.end),
    };
    return ends.contains(sample.length);
  }

  /// The same for a new capture, whose parts are read one by one.
  static CaptureReading readCapture(String text) {
    // Blanked, so that the offsets stay the same
    final part = text.lastIndexOf(RegExp(r'^\s*---\s*$', multiLine: true));
    if (part < 0) return CaptureReader.read(text);
    final from = text.indexOf('\n', text.indexOf('-', part));
    if (from < 0) return CaptureReader.read(text);
    return CaptureReader.read(text.replaceRange(0, from, '\n' * from));
  }

  @override
  List<Object?> get props => [symbol, start, query, modifier, key];
}

/// One of the values to choose from.
class CaptureChoice extends Equatable {
  final String label;

  /// What it is, beside it: "Stato", "Progetto", what a collection is in.
  final String hint;

  /// What it writes, from the symbol on. Null for [entity], which the field
  /// links by itself.
  final String? written;

  /// The value comes next, and is chosen in the same way.
  final bool asksValue;

  /// Does not exist yet: it is created with the capture.
  final bool isNew;

  final LifeEntity? entity;
  final SemanticRole? nature;
  final OperationMode? posture;

  const CaptureChoice(
    this.label, {
    this.hint = '',
    this.written,
    this.asksValue = false,
    this.isNew = false,
    this.entity,
    this.nature,
    this.posture,
  });

  @override
  List<Object?> get props => [label, hint, written, asksValue, isNew, entity, nature, posture];
}

/// The values that can follow a symbol, among those there are already. Pure.
class CaptureChoices {
  const CaptureChoices._();

  static const _maxNames = 20;

  static const _natures = [
    (SemanticRole.seed, 'seme', 'Seme'),
    (SemanticRole.idea, 'idea', 'Idea'),
    (SemanticRole.project, 'progetto', 'Progetto'),
    (SemanticRole.practice, 'pratica', 'Pratica'),
    (SemanticRole.concept, 'concetto', 'Conoscenza'),
    (SemanticRole.entity, 'entità', 'Entità'),
    (SemanticRole.collection, 'collezione', 'Collezione'),
  ];

  static const _postures = [
    (OperationMode.exploration, 'esplorazione', 'Esplorazione'),
    (OperationMode.execution, 'esecuzione', 'Esecuzione'),
    (OperationMode.practice, 'pratica', 'Pratica'),
    (OperationMode.reflection, 'riflessione', 'Riflessione'),
  ];

  static const _states = [
    ('InCorso', 'In corso'),
    ('Pausa', 'In pausa'),
    ('Fatto', 'Concluso'),
    ('Archiviato', 'Archiviato'),
  ];

  /// Those for [trigger], first the ones that start as it does. [collections]
  /// is null while they are not known; [schema] are the fields of the collection
  /// what is written goes in, and [placeOf] tells apart those of the same name.
  static List<CaptureChoice> of(
    ChoiceTrigger trigger, {
    List<LifeEntity> entities = const [],
    List<LifeEntity>? collections,
    CollectionSchema schema = CollectionSchema.empty,
    String? Function(LifeEntity collection)? placeOf,
  }) {
    final found = _all(trigger, entities, collections, schema, placeOf);
    // The names of entities keep their order: the latest first
    if (trigger.symbol == '@' || trigger.symbol == '<') return found;
    final query = TagResolver.normalize(trigger.query);
    bool starts(CaptureChoice c) => TagResolver.normalize(c.label).startsWith(query);
    return [...found.where(starts), ...found.where((c) => !starts(c))];
  }

  static List<CaptureChoice> _all(
    ChoiceTrigger trigger,
    List<LifeEntity> entities,
    List<LifeEntity>? collections,
    CollectionSchema schema,
    String? Function(LifeEntity collection)? placeOf,
  ) {
    final query = TagResolver.normalize(trigger.query);
    bool fits(String text) => TagResolver.normalize(text).contains(query);
    switch (trigger.symbol) {
      case '@':
        return [
          for (final e in entities.where((e) => fits(e.title)).take(_maxNames))
            CaptureChoice(e.title, entity: e, nature: e.semanticRole),
        ];
      case '<':
        return _collections(trigger, collections, placeOf);
      case '!':
        return [
          for (final (role, name, label) in _natures)
            if (fits(name) || fits(label) || CaptureReader.natureOf(trigger.query) == role)
              CaptureChoice(label, hint: '!$name', written: '!$name', nature: role),
        ];
      case '~':
        return [
          for (final (mode, name, label) in _postures)
            if (fits(name) || CaptureReader.postureOf(trigger.query) == mode)
              CaptureChoice(label, hint: '~$name', written: '~$name', posture: mode),
        ];
    }
    final key = trigger.key;
    if (key != null) return _valuesOf(key, entities).where((c) => fits(c.label)).toList();

    final values = [
      for (final f in schema.fields)
        CaptureChoice(f.label, hint: 'Campo', written: f.captureLine, asksValue: true),
      for (final (name, label) in _states)
        CaptureChoice(label, hint: 'Stato', written: '#$name'),
      for (final scale in TagResolver.defaultScales)
        for (final value in scale.values)
          CaptureChoice(value, hint: scale.label, written: '#$value'),
      for (final MapEntry(key: name, value: label) in _keys(entities).entries)
        if (!schema.fields.any((f) => f.matches(name)))
          CaptureChoice(label,
              hint: 'Proprietà', written: SchemaField(key: name, label: label).captureLine, asksValue: true),
      for (final label in _labels(entities))
        CaptureChoice(label, hint: 'Etichetta', written: '#${_quoted(label)}'),
      // `~` is there for them: only when looked for
      if (query.isNotEmpty)
        for (final (mode, name, label) in _postures)
          CaptureChoice(label, hint: 'Postura', written: '#$name', posture: mode),
    ];
    return [
      for (final c in values)
        if (fits(c.label) || fits(c.hint) || (c.written != null && fits(c.written!.substring(1)))) c,
    ];
  }

  static List<CaptureChoice> _collections(
    ChoiceTrigger trigger,
    List<LifeEntity>? collections,
    String? Function(LifeEntity)? placeOf,
  ) {
    if (collections == null) return const [];
    final query = TagResolver.normalize(trigger.query);
    final usable = collections.where((c) => c.isCollection && !c.isArchived);
    final name = trigger.query.trim();
    final canCreate = name.isNotEmpty && CollectionMatch.named(name, usable).isEmpty;
    return [
      for (final c in usable
          .where((c) => TagResolver.normalize(c.title).contains(query))
          .take(_maxNames))
        CaptureChoice(c.title, hint: placeOf?.call(c) ?? '', entity: c, nature: SemanticRole.collection),
      if (canCreate)
        CaptureChoice(name,
            hint: 'Nuova', written: '<${_quoted(name)}', isNew: true, nature: SemanticRole.collection),
    ];
  }

  /// The values of `#key:`: of a state, a posture, a scale or, for any other
  /// property, those it has somewhere.
  static List<CaptureChoice> _valuesOf(String key, List<LifeEntity> entities) {
    final n = TagResolver.normalize(key);
    CaptureChoice choice(String name, String label, {OperationMode? posture}) => CaptureChoice(
          label,
          hint: key,
          written: '#${_quoted(key)}:${_quoted(name)}',
          posture: posture,
        );
    if (TagResolver.lifecycleKeys.contains(n)) {
      return [for (final (name, label) in _states) choice(name, label)];
    }
    if (TagResolver.modeKeys.contains(n)) {
      return [for (final (mode, name, label) in _postures) choice(name, label, posture: mode)];
    }
    for (final scale in TagResolver.defaultScales) {
      if (TagResolver.normalize(scale.key) == n || TagResolver.normalize(scale.label) == n) {
        return [for (final value in scale.values) choice(value, value)];
      }
    }
    return [
      for (final value in _byUse([
        for (final p in _properties(entities))
          if (TagResolver.normalize(p.key) == n || TagResolver.normalize(p.label) == n)
            p.displayValue.trim(),
      ]))
        choice(value, value),
    ];
  }

  static Iterable<EntityProperty> _properties(List<LifeEntity> entities) => entities
      .expand((e) => e.properties)
      .where((p) => p.type != PropertyType.list && p.type != PropertyType.date);

  /// The properties in use that ask for a value, by key.
  static Map<String, String> _keys(List<LifeEntity> entities) {
    final known = {
      TagResolver.labelsKey,
      CapturePlan.progressKey,
      CapturePlan.deadlineKey,
      for (final scale in TagResolver.defaultScales) scale.key,
    };
    return {
      for (final p in _properties(entities))
        if (!known.contains(p.key) && p.label.trim().isNotEmpty) p.key: p.label.trim(),
    };
  }

  static List<String> _labels(List<LifeEntity> entities) => _byUse([
        for (final p in _properties(entities))
          if (p.key == TagResolver.labelsKey) ...p.displayValue.split(',').map((l) => l.trim()),
      ]);

  /// Each of [values] once, the most used first.
  static List<String> _byUse(List<String> values) {
    final count = <String, int>{};
    final first = <String, String>{};
    for (final v in values) {
      final key = TagResolver.normalize(v);
      if (key.isEmpty) continue;
      count[key] = (count[key] ?? 0) + 1;
      first[key] ??= v;
    }
    final keys = count.keys.toList()
      ..sort((a, b) => count[b] != count[a] ? count[b]!.compareTo(count[a]!) : a.compareTo(b));
    return [for (final k in keys.take(_maxNames)) first[k]!];
  }

  static final _simple = RegExp(r'^[\p{L}\p{N}_-]+$', unicode: true);

  /// [value] as it has to be written to be read whole.
  static String _quoted(String value) =>
      _simple.hasMatch(value) ? value : '"${value.replaceAll('"', '')}"';
}
