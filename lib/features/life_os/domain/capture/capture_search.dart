import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/capture/capture_dates.dart';
import 'package:solducci/features/life_os/domain/capture/capture_plan.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';

/// A `@Name` or `<Collection` of a search. The words written after it may
/// belong to the name (`@Casa al mare`): that is known only with the titles.
class SearchName extends Equatable {
  final String name;
  final bool isCollection;
  final LinkModifier modifier;

  /// Position in [SearchQuery.words] of the first word after the name, and
  /// how many follow before the next symbol.
  final int nextWord;
  final int followingWords;

  const SearchName(
    this.name, {
    this.isCollection = false,
    this.modifier = LinkModifier.none,
    this.nextWord = 0,
    this.followingWords = 0,
  });

  @override
  List<Object?> get props => [name, isCollection, modifier, nextWord, followingWords];
}

/// A search written with the capture syntax: symbols filter instead of
/// creating (LIFE_OS_COLLECTIONS_AND_CAPTURE_SYNTAX_V0_1 §5.7). Pure.
///
/// - `@X`: inside X, at any depth; `@~X`, `@!X`: linked to X, blocked by X;
/// - `<X`: members of the collection X;
/// - `!natura`, `~postura`, `#tag`, `#chiave:valore`, `#chiave:` (has it);
/// - `%40`: progress of 40 or more; `^data`: due by that day;
/// - `?`, `=`, `[ ]`, `[x]`, `"`: look for open questions, decisions, tasks,
///   sources instead of entities;
/// - the rest is text: every word must be there, `"two words"` together.
class SearchQuery extends Equatable {
  final List<SearchName> names;
  final List<CaptureTag> tags;
  final SemanticRole? nature;
  final OperationMode? posture;
  final int? minProgress;
  final DateTime? dueBy;

  /// What to look for inside entities; empty means entities themselves.
  final Set<CaptureLineKind> kinds;
  final List<String> words;

  const SearchQuery({
    this.names = const [],
    this.tags = const [],
    this.nature,
    this.posture,
    this.minProgress,
    this.dueBy,
    this.kinds = const {},
    this.words = const [],
  });

  static const _lone = {'@', '<', '#', '!', '~', '%', '^'};
  static final _piece = RegExp(r'"(?=\s|$)|"([^"]+)"?|\[([ xX]?)\]|\S+');
  static final _gluedPunctuation = RegExp(r'^[.,;:!?)\]}]+');

  factory SearchQuery.parse(String text, {required DateTime now}) {
    final line = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final tokens = CaptureReader.searchTokens(line);
    final names = <SearchName>[];
    final tags = <CaptureTag>[];
    final kinds = <CaptureLineKind>{};
    final words = <String>[];
    SemanticRole? nature;
    OperationMode? posture;
    int? progress;
    DateTime? dueBy;

    /// Reads the plain text between two symbols; returns how many words come
    /// before anything that is not a word.
    int readText(String piece, {required bool afterSymbol}) {
      final text = afterSymbol ? piece.replaceFirst(_gluedPunctuation, '') : piece;
      var leading = 0;
      var onlyWords = true;
      for (final m in _piece.allMatches(text)) {
        final raw = m[0]!;
        if (raw == '"') {
          kinds.add(CaptureLineKind.source);
          onlyWords = false;
        } else if (m[1] != null) {
          words.add(m[1]!.trim());
          onlyWords = false;
        } else if (m[2] != null) {
          kinds.add(m[2]!.trim().isEmpty ? CaptureLineKind.task : CaptureLineKind.doneTask);
          onlyWords = false;
        } else {
          final symbol = raw[0];
          final doubled = raw.length > 1 && raw[1] == symbol;
          final kind = switch (symbol) {
            '?' when !doubled => CaptureLineKind.question,
            '=' when !doubled => CaptureLineKind.decision,
            '/' => CaptureReader.commands[raw.substring(1).toLowerCase()],
            _ => null,
          };
          if (kind != null) {
            kinds.add(kind);
            onlyWords = false;
            if (symbol != '/' && raw.length > 1) words.add(CaptureReader.unescape(raw.substring(1)));
          } else if (!_lone.contains(raw)) {
            words.add(CaptureReader.unescape(raw));
            if (onlyWords) leading++;
          }
        }
      }
      return leading;
    }

    readText(line.substring(0, tokens.isEmpty ? line.length : tokens.first.start), afterSymbol: false);
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      final end = i + 1 < tokens.length ? tokens[i + 1].start : line.length;
      final nextWord = words.length;
      final following = readText(line.substring(token.end, end), afterSymbol: true);
      switch (token.symbol) {
        case '@':
          final slash = token.quoted ? -1 : token.value.indexOf('/');
          final collection = slash > 0 ? token.value.substring(slash + 1).trim() : '';
          names.add(SearchName(
            slash > 0 ? token.value.substring(0, slash).trim() : token.value,
            modifier: token.modifier,
            nextWord: nextWord,
            followingWords: token.quoted || slash > 0 ? 0 : following,
          ));
          if (collection.isNotEmpty) {
            names.add(SearchName(
              collection,
              isCollection: true,
              nextWord: nextWord,
              followingWords: following,
            ));
          }
        case '<':
          names.add(SearchName(
            token.value,
            isCollection: true,
            nextWord: nextWord,
            followingWords: token.quoted ? 0 : following,
          ));
        case '#':
          tags.add(token.tag!);
        case '!':
          nature = CaptureReader.natures[TagResolver.normalize(token.value)];
        case '~':
          posture = TagResolver.modeAliases[TagResolver.normalize(token.value)];
        case '%':
          progress = int.parse(token.value);
        case '^':
          dueBy = CaptureDates.parse(token.value, now);
      }
    }

    final query = SearchQuery(
      names: names,
      tags: tags,
      nature: nature,
      posture: posture,
      minProgress: progress,
      dueBy: dueBy,
      kinds: kinds,
      words: words.where((w) => w.isNotEmpty).toList(),
    );
    // Without symbols the text is searched as written, spaces included.
    if (query.isPlain && !line.contains('"') && query.words.length > 1) {
      return SearchQuery(words: [CaptureReader.unescape(line)]);
    }
    return query;
  }

  /// Only text, no filter.
  bool get isPlain =>
      names.isEmpty &&
      tags.isEmpty &&
      nature == null &&
      posture == null &&
      minProgress == null &&
      dueBy == null &&
      kinds.isEmpty;

  bool get isEmpty => isPlain && words.isEmpty;

  bool get wantsTasks =>
      kinds.contains(CaptureLineKind.task) || kinds.contains(CaptureLineKind.doneTask);

  /// The state asked with `#InCorso`, `#Archiviato`...
  LifecycleState? get lifecycle => const TagResolver().resolve(tags).lifecycleState;

  @override
  List<Object?> get props =>
      [names, tags, nature, posture, minProgress, dueBy, kinds, words];
}

/// A question, decision, source or task found inside [owner].
class SearchHit extends Equatable {
  final LifeEntity owner;
  final CaptureLineKind kind;
  final String id;
  final String text;
  final DateTime? dueDate;

  const SearchHit({
    required this.owner,
    required this.kind,
    required this.id,
    required this.text,
    this.dueDate,
  });

  @override
  List<Object?> get props => [owner.id, kind, id, text, dueDate];
}

class SearchResults extends Equatable {
  /// Entities found, in the order given; empty when looking for [hits].
  final List<LifeEntity> entities;
  final List<SearchHit> hits;

  /// Names that match no entity or collection: nothing can be found.
  final List<String> unknownNames;

  const SearchResults({
    this.entities = const [],
    this.hits = const [],
    this.unknownNames = const [],
  });

  int get length => entities.length + hits.length;

  @override
  List<Object?> get props => [entities, hits, unknownNames];
}

/// Runs a [SearchQuery] over loaded entities and relations. Pure.
class LifeSearch {
  /// Everything loaded: names and paths are looked up here.
  final List<LifeEntity> all;
  final Map<String, List<String>> _contents = {};
  final List<EntityRelation> _links = [];

  LifeSearch({required this.all, Iterable<EntityRelation> relations = const []}) {
    for (final r in relations) {
      if (r.targetType != TargetType.entity) continue;
      if (r.relationType == RelationType.partOf || r.relationType == RelationType.memberOf) {
        _contents.putIfAbsent(r.targetId, () => []).add(r.sourceId);
        if (r.relationType == RelationType.memberOf) {
          _members.putIfAbsent(r.targetId, () => {}).add(r.sourceId);
        }
      } else {
        _links.add(r);
      }
    }
  }

  final Map<String, Set<String>> _members = {};

  /// [among] is what may be returned (already filtered by the screen);
  /// [tasks] are the tasks of each entity, for `[ ]` and `[x]`.
  SearchResults run(
    SearchQuery query, {
    required List<LifeEntity> among,
    Map<String, List<EntityTaskItem>> tasks = const {},
  }) {
    final unknown = <String>[];
    final usedWords = <int>{};
    final lookInside = query.kinds.isNotEmpty;

    List<LifeEntity> resolve(SearchName name) {
      final (found, used) = _resolve(name, query.words);
      if (found.isEmpty) unknown.add(name.name);
      for (var i = 0; i < used; i++) {
        usedWords.add(name.nextWord + i);
      }
      return found;
    }

    /// Every id an entity must be in, one set per name.
    final scopes = <Set<String>>[];
    Set<String>? inside;
    for (final name in query.names.where((n) => !n.isCollection)) {
      final targets = resolve(name).map((e) => e.id).toSet();
      if (name.modifier == LinkModifier.none) {
        final tree = {for (final id in targets) ..._subtree(id)};
        inside = inside == null ? tree : inside.intersection(tree);
        // The entity itself is not "inside" itself, but its questions count.
        scopes.add(lookInside ? tree : tree.difference(targets));
      } else {
        scopes.add(_linkedTo(targets, blockers: name.modifier == LinkModifier.blocker));
      }
    }
    for (final name in query.names.where((n) => n.isCollection)) {
      var collections = resolve(name);
      // `@Solducci/Moduli`: the one inside Solducci, if there is one.
      final scope = inside;
      if (scope != null && collections.any((c) => scope.contains(c.id))) {
        collections = collections.where((c) => scope.contains(c.id)).toList();
      }
      scopes.add({for (final c in collections) ...?_members[c.id]});
    }
    if (unknown.isNotEmpty) return SearchResults(unknownNames: unknown);

    final words = [
      for (var i = 0; i < query.words.length; i++)
        if (!usedWords.contains(i)) query.words[i].toLowerCase(),
    ];
    bool hasWords(Iterable<String?> texts) => words.every(
          (w) => texts.any((t) => t != null && t.toLowerCase().contains(w)),
        );

    final owners = among.where((e) => scopes.every((s) => s.contains(e.id)) && _hasFields(e, query));
    if (!lookInside) {
      return SearchResults(entities: [
        for (final e in owners)
          if ((query.dueBy == null || _isDueBy(e, query.dueBy!)) &&
              hasWords([e.title, e.description, for (final b in e.blocks) b.content]))
            e,
      ]);
    }

    final hits = <SearchHit>[];
    for (final owner in owners) {
      if (query.dueBy == null || _isDueBy(owner, query.dueBy!)) {
        for (final b in [...owner.blocks]..sort((a, b) => a.position.compareTo(b.position))) {
          final kind = switch (b.kind) {
            BlockKind.question when b.isOpenQuestion => CaptureLineKind.question,
            BlockKind.decision => CaptureLineKind.decision,
            BlockKind.source => CaptureLineKind.source,
            _ => null,
          };
          if (kind == null || !query.kinds.contains(kind) || !hasWords([b.content])) continue;
          hits.add(SearchHit(owner: owner, kind: kind, id: b.id, text: b.content));
        }
      }
      for (final t in tasks[owner.id] ?? const <EntityTaskItem>[]) {
        final kind = t.isDone ? CaptureLineKind.doneTask : CaptureLineKind.task;
        if (!query.kinds.contains(kind) || !hasWords([t.title])) continue;
        // With tasks, `^date` is about the task.
        final due = t.dueDate;
        if (query.dueBy != null && (due == null || _day(due).isAfter(query.dueBy!))) continue;
        hits.add(SearchHit(owner: owner, kind: kind, id: t.id, text: t.title, dueDate: due));
      }
    }
    return SearchResults(hits: hits);
  }

  /// The entities [name] may stand for, and how many of the words after it
  /// are part of it: the longest exact title, else titles starting with it,
  /// else titles containing it (so it narrows while typing).
  (List<LifeEntity>, int) _resolve(SearchName name, List<String> words) {
    final candidates = name.isCollection ? all.where((e) => e.isCollection).toList() : all;
    List<LifeEntity> where(bool Function(String title) test) =>
        [for (final e in candidates) if (test(TagResolver.normalize(e.title))) e];

    for (var used = name.followingWords; used >= 0; used--) {
      final full = [name.name, ...words.skip(name.nextWord).take(used)].join(' ');
      final key = TagResolver.normalize(full);
      final exact = where((t) => t == key);
      if (exact.isNotEmpty) return (exact, used);
    }
    final key = TagResolver.normalize(name.name);
    if (key.isEmpty) return (const [], 0);
    final starting = where((t) => t.startsWith(key));
    return (starting.isNotEmpty ? starting : where((t) => t.contains(key)), 0);
  }

  /// [root] and everything in it (parts and members), loops cut.
  Set<String> _subtree(String root) {
    final seen = <String>{};
    final stack = [root];
    while (stack.isNotEmpty) {
      final id = stack.removeLast();
      if (seen.add(id)) stack.addAll(_contents[id] ?? const []);
    }
    return seen;
  }

  /// Links are found from both ends; a blocker only from the blocked one.
  Set<String> _linkedTo(Set<String> targets, {required bool blockers}) => {
        for (final r in _links) ...[
          if (targets.contains(r.targetId) && (!blockers || r.isBlocker)) r.sourceId,
          if (!blockers && targets.contains(r.sourceId)) r.targetId,
        ],
      };

  static bool _hasFields(LifeEntity e, SearchQuery query) {
    if (query.nature != null && e.semanticRole != query.nature) return false;
    if (query.posture != null && e.currentMode != query.posture) return false;
    final min = query.minProgress;
    if (min != null) {
      final progress = _property(e, CapturePlan.progressKey)?.asNumber;
      if (progress == null || progress < min) return false;
    }
    return query.tags.every((t) => _hasTag(e, t));
  }

  static bool _hasTag(LifeEntity e, CaptureTag tag) {
    final asked = const TagResolver().resolve([tag]);
    if (asked.lifecycleState != null) return e.lifecycleState == asked.lifecycleState;
    if (asked.mode != null) return e.currentMode == asked.mode;

    final key = tag.key;
    if (key != null) {
      final value = TagResolver.normalize(tag.value);
      final number = num.tryParse(tag.value.replaceAll(',', '.'));
      return e.properties.any((p) {
        if (!_isKey(p, key) || p.displayValue.trim().isEmpty) return false;
        if (value.isEmpty) return true;
        if (number != null && p.asNumber != null) return p.asNumber == number;
        return TagResolver.normalize(p.displayValue).startsWith(value);
      });
    }
    for (final p in asked.properties) {
      final own = _property(e, p.key);
      if (own == null || TagResolver.normalize(own.displayValue) != TagResolver.normalize(p.displayValue)) {
        return false;
      }
    }
    final labels = [
      for (final l in (_property(e, TagResolver.labelsKey)?.displayValue ?? '').split(','))
        TagResolver.normalize(l),
    ];
    return asked.labels.every((l) => labels.any((own) => own.startsWith(TagResolver.normalize(l))));
  }

  static bool _isKey(EntityProperty p, String key) {
    final n = TagResolver.normalize(key);
    return TagResolver.normalize(p.key) == n || TagResolver.normalize(p.label) == n;
  }

  static EntityProperty? _property(LifeEntity e, String key) =>
      e.properties.where((p) => p.key == key).firstOrNull;

  static bool _isDueBy(LifeEntity e, DateTime day) {
    final deadline = _property(e, CapturePlan.deadlineKey)?.asDate;
    return deadline != null && !_day(deadline).isAfter(day);
  }

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
}
