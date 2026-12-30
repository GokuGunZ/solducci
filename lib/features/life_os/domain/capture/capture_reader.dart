import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/capture/capture_dates.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/models/enums.dart';
import 'package:solducci/features/life_os/domain/models/entity_block.dart';

part 'capture_edit.dart';

/// Where a symbol was written in a capture.
enum CaptureScope {
  /// The first lines starting with a symbol: they apply to the whole capture.
  header,

  /// The first line without a leading symbol.
  title,

  /// Everything after the title.
  body,
}

/// How a `@` link was written.
enum LinkModifier {
  /// `@Name`: "part of" in the header, a simple link elsewhere.
  none,

  /// `@~Name`: a simple link, even in the header.
  weak,

  /// `@!Name`: a link marked as a blocker.
  blocker,
}

/// A `@Name` reference, not resolved to an entity yet.
class CaptureLink extends Equatable {
  final String name;
  final CaptureScope scope;
  final LinkModifier modifier;

  /// The first `@` of the header: the owner of what is captured (`partOf`),
  /// or the entity that receives the blocks when there is no title.
  final bool isOwner;

  /// Offsets of the whole token (symbol included) in the captured text.
  final int start;
  final int end;

  const CaptureLink({
    required this.name,
    required this.scope,
    this.modifier = LinkModifier.none,
    this.isOwner = false,
    required this.start,
    required this.end,
  });

  @override
  List<Object?> get props => [name, scope, modifier, isOwner, start, end];

  @override
  String toString() => 'CaptureLink($name, $scope${isOwner ? ', owner' : ''})';
}

/// A `<Collection` reference ("home" collection), not resolved yet.
class CaptureCollectionRef extends Equatable {
  final String name;

  /// The `@` it is bound to: the last one written before it in the header,
  /// or the first part of `@Owner/Collection`. Null when none precedes it.
  final String? ownerName;

  final int start;
  final int end;

  const CaptureCollectionRef({
    required this.name,
    this.ownerName,
    required this.start,
    required this.end,
  });

  @override
  List<Object?> get props => [name, ownerName, start, end];

  @override
  String toString() => 'CaptureCollectionRef($name in $ownerName)';
}

/// A `#tag`: a label (`#Importante`) or a key and a value (`#Priorità:Alta`).
/// Which field or scale it maps to is decided later, by the resolver.
class CaptureTag extends Equatable {
  /// What follows `#`, quotes removed.
  final String raw;

  /// The part before the first `:`; null for a label.
  final String? key;

  /// The part after the first `:`, or the whole label.
  final String value;

  final CaptureScope scope;
  final int start;
  final int end;

  const CaptureTag({
    required this.raw,
    this.key,
    required this.value,
    required this.scope,
    required this.start,
    required this.end,
  });

  bool get isLabel => key == null;

  @override
  List<Object?> get props => [raw, key, value, scope, start, end];

  @override
  String toString() => key == null ? 'CaptureTag($value)' : 'CaptureTag($key: $value)';
}

/// A `^date`, not turned into a day yet (that needs "now").
class CaptureDate extends Equatable {
  final String raw;
  final CaptureScope scope;

  /// Written in the header, the title or a line of only tags and dates:
  /// it is the date of the captured entity (its deadline).
  final bool onEntity;
  final int start;
  final int end;

  const CaptureDate({
    required this.raw,
    required this.scope,
    required this.onEntity,
    required this.start,
    required this.end,
  });

  @override
  List<Object?> get props => [raw, scope, onEntity, start, end];
}

/// What a body line is, from its first characters.
enum CaptureLineKind {
  text,

  /// `?Come gestisco l'offline`
  question,

  /// `=Uso Supabase perché è già lì`
  decision,

  /// `[ ] Scrivere il parser`
  task,

  /// `[x] Scritto`
  doneTask,

  /// `"Una citazione` or a bare link `https://...`
  source,

  /// `$12.50 hosting`
  expense;

  bool get isTask => this == task || this == doneTask;

  /// What a line of this kind starts with; empty for plain text.
  String get symbol => switch (this) {
        text => '',
        question => '?',
        decision => '=',
        task => '[ ]',
        doneTask => '[x]',
        source => '"',
        expense => r'$',
      };
}

/// One line of the body, with its indentation level (a tab or two spaces).
/// [text] has the line's symbol taken off (`?`, `=`, `[ ]`, `"`).
class CaptureLine extends Equatable {
  final String text;
  final int indent;
  final CaptureLineKind kind;

  /// The `^dates` of the line, as written. On a task line they are also
  /// taken out of [text].
  final List<String> dates;

  /// Offset of the line's first character (after the indentation) in the
  /// captured text; -1 when unknown. Not part of equality.
  final int start;

  const CaptureLine(
    this.text, {
    this.indent = 0,
    this.kind = CaptureLineKind.text,
    this.dates = const [],
    this.start = -1,
  });

  @override
  List<Object?> get props => [text, indent, kind, dates];

  @override
  String toString() => 'CaptureLine(${'  ' * indent}${kind.name}: $text)';
}

/// A body line with the lines indented under it.
class CaptureNode extends Equatable {
  final CaptureLine line;
  final List<CaptureNode> children;

  const CaptureNode(this.line, [this.children = const []]);

  /// [lines] as a tree: a line owns the following lines indented deeper.
  static List<CaptureNode> treeOf(List<CaptureLine> lines) {
    var i = 0;
    List<CaptureNode> level(int minIndent) {
      final out = <CaptureNode>[];
      while (i < lines.length && lines[i].indent >= minIndent) {
        final line = lines[i++];
        final children = level(line.indent + 1);
        out.add(CaptureNode(line, children));
      }
      return out;
    }

    final roots = <CaptureNode>[];
    while (i < lines.length) {
      roots.addAll(level(lines[i].indent));
    }
    return roots;
  }

  @override
  List<Object?> get props => [line, children];
}

/// What a capture says, before any name is resolved.
class CaptureReading extends Equatable {
  final String? title;
  final List<CaptureLine> body;
  final List<CaptureLink> links;
  final List<CaptureCollectionRef> collections;
  final List<CaptureTag> tags;

  /// `!idea`: the nature of what is captured.
  final SemanticRole? nature;

  /// `~esecuzione`: its posture.
  final OperationMode? posture;

  /// `%40`: its progress, 0 to 100.
  final int? progress;

  /// The `! ~ %` behind [nature], [posture] and [progress], where written.
  final List<CaptureToken> values;

  /// Every `^date` (see [CaptureDate.onEntity]).
  final List<CaptureDate> dates;

  const CaptureReading({
    this.title,
    this.body = const [],
    this.links = const [],
    this.collections = const [],
    this.tags = const [],
    this.nature,
    this.posture,
    this.progress,
    this.values = const [],
    this.dates = const [],
  });

  /// The body as a tree of indented lines.
  List<CaptureNode> get tree => CaptureNode.treeOf(body);

  /// The date of the captured entity: the first one written for it.
  String? get entityDate => dates.where((d) => d.onEntity).firstOrNull?.raw;

  static const empty = CaptureReading();

  CaptureLink? get owner {
    for (final link in links) {
      if (link.isOwner) return link;
    }
    return null;
  }

  /// No title under a header `@`: the body is added to that entity instead of
  /// creating a new seed.
  bool get isAddition => title == null && owner != null;

  bool get isEmpty =>
      title == null &&
      body.isEmpty &&
      links.isEmpty &&
      collections.isEmpty &&
      tags.isEmpty &&
      nature == null &&
      posture == null &&
      progress == null &&
      dates.isEmpty;

  @override
  List<Object?> get props =>
      [title, body, links, collections, tags, nature, posture, progress, values, dates];
}

/// Reads the LifeOS capture syntax out of plain text.
///
/// Pure: no I/O, no entity lookup. Every symbol is optional, and text without
/// symbols is a valid capture whose first line is the title.
///
/// - **Header**: the first lines made of `@ < # ! ~ % ^` symbols.
///   `@Name` alone on a line takes the rest of the line as its name; with more
///   symbols on the line, names end at a space unless quoted (`@"Life OS"`).
///   `@X/Y` is `@X` followed by `<Y`. `<` binds to the last `@` before it.
///   `@~X` is a simple link and `@!X` a blocker, never the owner.
///   `!natura`, `~postura`, `%40` and `^data` must be known values, or the
///   line is not a header line. Words after the symbols (`!idea Un timer`) are
///   the first line of what follows.
/// - **Title**: the first line after the header, if it starts with no symbol.
///   Its tags and dates are taken out of it. When the first line is typed
///   (`?`, `=`, `[ ]`...) there is no title: the capture adds to the owner.
/// - **Body**: the rest. A line starting with `?`, `=`, `[ ]`/`[x]`, `"`, a
///   bare link or `$12` is typed; `@`, `#` and `^` inside a line are read; a
///   line made only of tags and dates adds them and no line. Indented lines
///   (a tab or two spaces) belong to the line above them.
/// - `\@`, `\#`, `\?`... write the character itself; `# Heading` (with a
///   space), `##` and `~~` are Markdown; `a@b.com` and `C#` are not symbols.
/// - A line `---` splits the text into several captures that share the
///   header ([readAll]).
///
/// With `into` the text is added to an entity that is already open: there is no
/// title, and a `@Name` is a link, never the owner. `lineKind` is what a line
/// without a symbol is there (the page of the questions writes questions).
///
/// A saved text being changed is read by [CaptureEdit] instead.
class CaptureReader {
  const CaptureReader._();

  static const _headerSymbols = {'@', '<', '#', '!', '~', '%', '^'};
  static const _inlineSymbols = {'@', '#', '^'};
  static const _doubledMarkdown = {'#', '~'};
  static const _trailingPunctuation = '.,;:!?)]}';

  static const natures = {
    'seme': SemanticRole.seed,
    'seed': SemanticRole.seed,
    'idea': SemanticRole.idea,
    'progetto': SemanticRole.project,
    'project': SemanticRole.project,
    'pratica': SemanticRole.practice,
    'practice': SemanticRole.practice,
    'concetto': SemanticRole.concept,
    'concept': SemanticRole.concept,
    'entita': SemanticRole.entity,
    'entity': SemanticRole.entity,
    'collezione': SemanticRole.collection,
    'collection': SemanticRole.collection,
  };

  static SemanticRole? natureOf(String name) => natures[TagResolver.normalize(name)];

  static OperationMode? postureOf(String name) =>
      TagResolver.modeAliases[TagResolver.normalize(name)];

  static final _taskMarker = RegExp(r'^\[([ xX])\][ \t]+');

  /// Readable commands at the start of a line: `/domanda Come...`.
  static const commands = {
    'domanda': CaptureLineKind.question,
    'decisione': CaptureLineKind.decision,
    'task': CaptureLineKind.task,
    'fatto': CaptureLineKind.doneTask,
    'fonte': CaptureLineKind.source,
  };
  static final _command = RegExp(r'^/([a-zA-Z]+)[ \t]+\S');
  static final _expense = RegExp(r'^\$\d');
  static final _link = RegExp(r'^https?://\S');

  /// [text] split at the lines `---`: one reading per part, each with the
  /// header of the first part. Empty parts are left out.
  static List<CaptureReading> readAll(
    String text, {
    bool into = false,
    CaptureLineKind? lineKind,
  }) {
    final lines = text.split('\n');
    final parts = <List<String>>[[]];
    for (final line in lines) {
      if (line.trim() == '---') {
        parts.add([]);
      } else {
        parts.last.add(line);
      }
    }
    if (parts.length == 1) {
      final reading = read(text, into: into, lineKind: lineKind);
      return reading.isEmpty ? const [] : [reading];
    }

    final header = <String>[];
    for (final line in parts.first) {
      if (line.trim().isEmpty) continue;
      final symbols = _headerLine(line, 0, into: into);
      if (symbols == null) break;
      header.add(line.substring(0, symbols.rest));
      if (symbols.rest != null) break;
    }
    final out = <CaptureReading>[];
    for (var i = 0; i < parts.length; i++) {
      final part = parts[i];
      if (part.every((l) => l.trim().isEmpty)) continue;
      final reading = read(
        [if (i > 0) ...header, ...part].join('\n'),
        into: into,
        lineKind: lineKind,
      );
      if (i > 0 && reading.title == null && reading.body.isEmpty) continue;
      out.add(reading);
    }
    return out;
  }

  static CaptureReading read(String text, {bool into = false, CaptureLineKind? lineKind}) {
    if (text.trim().isEmpty) return CaptureReading.empty;

    final links = <CaptureLink>[];
    final collections = <CaptureCollectionRef>[];
    final tags = <CaptureTag>[];
    final dates = <CaptureDate>[];
    final values = <CaptureToken>[];
    final body = <CaptureLine>[];
    String? title;
    SemanticRole? nature;
    OperationMode? posture;
    int? progress;
    var inHeader = true;
    var titleOpen = !into;
    String? lastHeaderLink;

    var offset = 0;
    for (final rawLine in text.split('\n')) {
      final lineOffset = offset;
      offset += rawLine.length + 1;
      var line = rawLine.endsWith('\r') ? rawLine.substring(0, rawLine.length - 1) : rawLine;
      if (line.trim().isEmpty) continue;

      final header = inHeader ? _headerLine(line, lineOffset, into: into) : null;
      if (header != null) {
        for (final token in header.tokens) {
          if (const {'!', '~', '%'}.contains(token.symbol)) {
            values.add(CaptureToken(
              symbol: token.symbol,
              value: token.value,
              start: token.start,
              end: token.end,
            ));
          }
          switch (token.symbol) {
            case '@':
              final (modifier, value) = _modifierOf(token);
              final slash = token.quoted ? -1 : value.indexOf('/');
              final name = slash > 0 ? value.substring(0, slash).trim() : value;
              if (name.isEmpty) continue;
              final isOwner =
                  !into && modifier == LinkModifier.none && !links.any((l) => l.isOwner);
              links.add(CaptureLink(
                name: name,
                scope: CaptureScope.header,
                modifier: modifier,
                isOwner: isOwner,
                start: token.start,
                end: token.end,
              ));
              lastHeaderLink = name;
              final collection = slash > 0 ? value.substring(slash + 1).trim() : '';
              if (collection.isNotEmpty) {
                collections.add(CaptureCollectionRef(
                  name: collection,
                  ownerName: name,
                  start: token.start,
                  end: token.end,
                ));
              }
            case '<':
              collections.add(CaptureCollectionRef(
                name: token.value,
                ownerName: lastHeaderLink,
                start: token.start,
                end: token.end,
              ));
            case '#':
              tags.add(_tag(token, CaptureScope.header));
            case '!':
              nature = natureOf(token.value);
            case '~':
              posture = postureOf(token.value);
            case '%':
              progress = int.parse(token.value);
            case '^':
              dates.add(_date(token, CaptureScope.header, onEntity: true));
          }
        }
        final rest = header.rest;
        if (rest == null) continue;
        // What was read becomes blank, so that the offsets stay the same
        line = line.replaceRange(0, rest, ' ' * rest);
      }
      inHeader = false;

      final indent = header != null ? 0 : _indentOf(line);
      final content = line.trimLeft();
      var (kind, marker) = _kindOf(content);
      final isTitle = titleOpen && kind == CaptureLineKind.text;
      titleOpen = false;
      final scope = isTitle ? CaptureScope.title : CaptureScope.body;

      final tokens = _scan(line, lineOffset, _inlineSymbols);
      final dateTokens = tokens.where((t) => t.symbol == '^').toList();
      final metaOnly = kind == CaptureLineKind.text &&
          !isTitle &&
          tokens.isNotEmpty &&
          tokens.every((t) => t.symbol != '@') &&
          _plainText(line, tokens, lineOffset).trim().isEmpty;
      if (lineKind != null && !isTitle && !metaOnly && indent == 0 && kind == CaptureLineKind.text) {
        kind = lineKind;
      }
      for (final token in tokens) {
        switch (token.symbol) {
          case '@':
            final (modifier, name) = _modifierOf(token);
            if (name.isEmpty) continue;
            links.add(CaptureLink(
              name: name,
              scope: scope,
              modifier: modifier,
              start: token.start,
              end: token.end,
            ));
          case '#':
            final tag = _tag(token, scope);
            // `#Stato:` asks for a value only on a line of tags (the lines
            // of a schema); inside a sentence the colon is punctuation.
            final keyOnly = tag.key != null && tag.value.isEmpty;
            tags.add(keyOnly && !metaOnly
                ? CaptureTag(raw: tag.key!, value: tag.key!, scope: scope, start: tag.start, end: tag.end)
                : tag);
          case '^':
            dates.add(_date(token, scope, onEntity: isTitle || metaOnly));
        }
      }

      if (isTitle) {
        title = _plainText(line, tokens.where((t) => t.symbol != '@'), lineOffset).trim();
        continue;
      }
      if (metaOnly) continue;

      final removed = kind.isTask ? dateTokens : const <_Token>[];
      var lineText = _plainText(line, removed, lineOffset).trimLeft().substring(marker);
      if (kind == CaptureLineKind.source && content.startsWith('"') && lineText.trimRight().endsWith('"')) {
        lineText = lineText.trimRight();
        lineText = lineText.substring(0, lineText.length - 1);
      }
      body.add(CaptureLine(
        lineText.trim(),
        indent: indent,
        kind: kind,
        dates: [for (final t in dateTokens) t.value],
        start: lineOffset + line.length - content.length,
      ));
    }

    return CaptureReading(
      title: title == null || title.isEmpty ? null : title,
      body: body,
      links: links,
      collections: collections,
      tags: tags,
      nature: nature,
      posture: posture,
      progress: progress,
      values: values,
      dates: dates,
    );
  }

  /// [text] as it should be stored once its tags are applied: header and
  /// title tags taken out, lines made only of tags dropped. Tags inside body
  /// sentences stay. Everything else is kept as written.
  static String withoutTags(String text) {
    final tags = read(text).tags;
    if (tags.isEmpty) return text;
    final out = <String>[];
    var offset = 0;
    for (final rawLine in text.split('\n')) {
      final lineStart = offset;
      final lineEnd = offset + rawLine.length;
      offset = lineEnd + 1;
      final inLine = tags.where((t) => t.start >= lineStart && t.end <= lineEnd).toList()
        ..sort((a, b) => a.start.compareTo(b.start));
      if (inLine.isEmpty) {
        out.add(rawLine);
        continue;
      }
      String cut(Iterable<CaptureTag> removed) {
        final buffer = StringBuffer();
        var i = 0;
        for (final t in removed) {
          buffer.write(rawLine.substring(i, t.start - lineStart));
          i = t.end - lineStart;
        }
        buffer.write(rawLine.substring(i));
        return buffer.toString();
      }

      if (cut(inLine).trim().isEmpty) continue; // only tags
      final removable = inLine.where((t) => t.scope != CaptureScope.body);
      if (removable.isEmpty) {
        out.add(rawLine);
        continue;
      }
      final cr = rawLine.endsWith('\r');
      var kept = cut(removable).replaceAll(RegExp(r'[ \t]{2,}'), ' ').trimRight();
      if (cr && !kept.endsWith('\r')) kept = '$kept\r';
      out.add(kept);
    }
    return out.join('\n');
  }

  /// The symbols of a search, wherever they are on [line]. Unlike in a
  /// header, a name never takes the rest of the line. `! ~ % ^` with an
  /// unknown value stay text.
  static List<CaptureToken> searchTokens(String line) => [
        for (final t in _scan(line, 0, _headerSymbols))
          if (_isKnown(t))
            CaptureToken(
              symbol: t.symbol,
              value: t.symbol == '@' ? _modifierOf(t).$2 : t.value,
              modifier: t.symbol == '@' ? _modifierOf(t).$1 : LinkModifier.none,
              tag: t.symbol == '#' ? _tag(t, CaptureScope.header) : null,
              quoted: t.quoted,
              start: t.start,
              end: t.end,
            ),
      ];

  static bool _isKnown(_Token token) => switch (token.symbol) {
        '!' => natureOf(token.value) != null,
        '~' => postureOf(token.value) != null,
        '%' => _progress(token.value) != null,
        '^' => CaptureDates.isDate(token.value),
        _ => true,
      };

  /// The tokens of a header line, or null when [line] is not one: it must
  /// start with a symbol and every `! ~ % ^` on it must be a known value.
  ///
  /// With words after the symbols, only the symbols before them count, and
  /// `rest` is where the words start in [line]. [into] an entity a `@` followed
  /// by words is part of the sentence. [counts] leaves out symbols, by offset.
  static ({List<_Token> tokens, int? rest})? _headerLine(
    String line,
    int lineOffset, {
    bool into = false,
    bool Function(int offset)? counts,
  }) {
    final start = lineOffset + line.length - line.trimLeft().length;
    final tokens = [
      for (final t in into
          ? _scan(line, lineOffset, _headerSymbols)
          : _headerTokens(line, lineOffset))
        if (counts == null || counts(t.start)) t,
    ];
    if (tokens.isEmpty || tokens.first.start != start) return null;

    final run = <_Token>[];
    var end = start;
    for (final t in tokens) {
      if (line.substring(end - lineOffset, t.start - lineOffset).trim().isNotEmpty) break;
      run.add(t);
      end = t.end;
    }
    final after = line.substring(end - lineOffset);
    if (after.trim().isEmpty) return tokens.every(_isKnown) ? (tokens: run, rest: null) : null;
    if (into) {
      final link = run.indexWhere((t) => t.symbol == '@');
      if (link >= 0) run.removeRange(link, run.length);
    }
    if (run.isEmpty || !run.every(_isKnown)) return null;
    var rest = run.last.end - lineOffset;
    while (rest < line.length && _isSpace(line[rest])) {
      rest++;
    }
    return (tokens: run, rest: rest);
  }

  static int? _progress(String value) {
    final n = int.tryParse(value);
    return n != null && n >= 0 && n <= 100 ? n : null;
  }

  /// The kind of a body line and the length of its symbol.
  static (CaptureLineKind, int) _kindOf(String content) {
    if (content.startsWith(r'\')) return (CaptureLineKind.text, 0);
    final command = _command.firstMatch(content);
    if (command != null) {
      final kind = commands[command[1]!.toLowerCase()];
      if (kind != null) return (kind, command.end - 1);
    }
    final task = _taskMarker.firstMatch(content);
    if (task != null && content.length > task.end) {
      return (task[1] == ' ' ? CaptureLineKind.task : CaptureLineKind.doneTask, task.end);
    }
    for (final (symbol, kind) in const [
      ('?', CaptureLineKind.question),
      ('=', CaptureLineKind.decision),
      ('"', CaptureLineKind.source),
    ]) {
      if (!content.startsWith(symbol) || content.length < 2) continue;
      if (content[1] == symbol) break; // `??`, `==`: plain text
      var marker = 1;
      while (marker < content.length && _isSpace(content[marker])) {
        marker++;
      }
      if (marker < content.length) return (kind, marker);
    }
    if (_link.hasMatch(content)) return (CaptureLineKind.source, 0);
    if (_expense.hasMatch(content)) return (CaptureLineKind.expense, 0);
    return (CaptureLineKind.text, 0);
  }

  /// `@~Name` and `@!Name`.
  static (LinkModifier, String) _modifierOf(_Token token) {
    final value = token.value;
    if (token.quoted || value.length < 2) return (LinkModifier.none, value);
    return switch (value[0]) {
      '~' => (LinkModifier.weak, _unquote(value.substring(1))),
      '!' => (LinkModifier.blocker, _unquote(value.substring(1))),
      _ => (LinkModifier.none, value),
    };
  }

  static CaptureDate _date(_Token token, CaptureScope scope, {required bool onEntity}) =>
      CaptureDate(
        raw: token.value,
        scope: scope,
        onEntity: onEntity,
        start: token.start,
        end: token.end,
      );

  /// Header tokens, with the "rest of the line is the name" rule for a line
  /// holding a single unquoted `@` or `<`.
  static List<_Token> _headerTokens(String line, int lineOffset) {
    final tokens = _scan(line, lineOffset, _headerSymbols);
    if (tokens.length == 1 && const {'@', '<'}.contains(tokens.first.symbol) && !tokens.first.quoted) {
      final token = tokens.first;
      final rest = _unescape(line.substring(token.start - lineOffset + 1)).trim();
      if (rest.isNotEmpty) {
        return [
          _Token(token.symbol, rest, token.start, lineOffset + line.trimRight().length, false),
        ];
      }
    }
    return tokens;
  }

  static CaptureTag _tag(_Token token, CaptureScope scope) {
    final raw = token.value;
    final colon = token.quoted ? -1 : raw.indexOf(':');
    if (!token.quoted && raw.length > 1 && raw.endsWith(':') && colon == raw.length - 1) {
      return CaptureTag(
        raw: raw,
        key: _unquote(raw.substring(0, raw.length - 1)),
        value: '',
        scope: scope,
        start: token.start,
        end: token.end,
      );
    }
    if (colon > 0 && colon < raw.length - 1) {
      return CaptureTag(
        raw: raw,
        key: _unquote(raw.substring(0, colon)),
        value: _unquote(raw.substring(colon + 1)),
        scope: scope,
        start: token.start,
        end: token.end,
      );
    }
    return CaptureTag(
      raw: raw,
      value: _unquote(raw),
      scope: scope,
      start: token.start,
      end: token.end,
    );
  }

  /// Finds the symbols of [symbols] in [line]. Offsets are absolute.
  static List<_Token> _scan(String line, int lineOffset, Set<String> symbols) {
    final tokens = <_Token>[];
    var i = 0;
    while (i < line.length) {
      final char = line[i];
      if (char == r'\' && i + 1 < line.length) {
        i += 2;
        continue;
      }
      final atBoundary = i == 0 || _isSpace(line[i - 1]) || line[i - 1] == '(';
      if (!symbols.contains(char) || !atBoundary || i + 1 >= line.length) {
        i++;
        continue;
      }
      final next = line[i + 1];
      if (_isSpace(next) || (_doubledMarkdown.contains(char) && next == char)) {
        // `# Heading`, `##`, `~~`, a lone symbol: plain text. Skip the run.
        while (i < line.length && line[i] == char) {
          i++;
        }
        continue;
      }
      final read = _readValue(line, i + 1);
      final isDate = char != '^' || CaptureDates.isDate(read.value);
      if (read.value.isEmpty || !isDate) {
        i = read.end;
        continue;
      }
      // `#Stato:` with nothing after: a key still to fill in (schema lines).
      final keyOnly = char == '#' &&
          read.end < line.length &&
          line[read.end] == ':' &&
          (read.end + 1 == line.length || _isSpace(line[read.end + 1]));
      if (keyOnly) {
        final key = read.quoted ? '"${read.value}"' : read.value;
        tokens.add(_Token(char, '$key:', lineOffset + i, lineOffset + read.end + 1, false));
        i = read.end + 1;
        continue;
      }
      tokens.add(_Token(char, read.value, lineOffset + i, lineOffset + read.end, read.quoted));
      i = read.end;
    }
    return tokens;
  }

  /// Reads a value starting at [from]: up to a space, with quoted parts kept
  /// whole and trailing punctuation left out.
  static ({String value, int end, bool quoted}) _readValue(String line, int from) {
    if (line[from] == '"') {
      final close = line.indexOf('"', from + 1);
      final end = close == -1 ? line.length : close + 1;
      // `#"Città natale":Roma`: a quoted key followed by a value.
      if (close != -1 && end + 1 < line.length && line[end] == ':' && !_isSpace(line[end + 1])) {
        final rest = _readValue(line, end + 1);
        return (
          value: '${line.substring(from, end)}:${rest.value}',
          end: rest.end,
          quoted: false,
        );
      }
      final inner = line.substring(from + 1, close == -1 ? line.length : close);
      return (value: inner.trim(), end: end, quoted: true);
    }
    var i = from;
    var inQuotes = false;
    while (i < line.length) {
      final c = line[i];
      if (c == '"') inQuotes = !inQuotes;
      if (!inQuotes && _isSpace(c)) break;
      i++;
    }
    var end = i;
    while (end > from && _trailingPunctuation.contains(line[end - 1])) {
      end--;
    }
    return (value: _unescape(line.substring(from, end)), end: end, quoted: false);
  }

  /// [line] without [removed] tokens, escapes resolved, spaces collapsed where
  /// a token was taken out.
  static String _plainText(String line, Iterable<_Token> removed, int lineOffset) {
    final buffer = StringBuffer();
    var i = 0;
    for (final token in removed.toList()..sort((a, b) => a.start.compareTo(b.start))) {
      final start = token.start - lineOffset;
      buffer.write(_unescape(line.substring(i, start)));
      i = token.end - lineOffset;
    }
    buffer.write(_unescape(line.substring(i)));
    var result = buffer.toString();
    if (removed.isNotEmpty) result = result.replaceAll(RegExp(r'[ \t]{2,}'), ' ');
    return result;
  }

  /// [text] with `\#`, `\?`... as the characters they stand for.
  static String unescape(String text) => _unescape(text);

  static String _unescape(String text) =>
      text.replaceAllMapped(RegExp(r'\\([@#<\\!~%^?=$"\[/])'), (m) => m[1]!);

  static String _unquote(String text) {
    final t = text.trim();
    if (t.length >= 2 && t.startsWith('"') && t.endsWith('"')) {
      return t.substring(1, t.length - 1).trim();
    }
    return t.replaceAll('"', '');
  }

  static int _indentOf(String line) {
    var level = 0;
    var spaces = 0;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == '\t') {
        level++;
        spaces = 0;
      } else if (c == ' ') {
        spaces++;
        if (spaces == 2) {
          level++;
          spaces = 0;
        }
      } else {
        break;
      }
    }
    return level;
  }

  static bool _isSpace(String c) => c == ' ' || c == '\t';
}

/// One symbol with its value, where it was written.
class CaptureToken extends Equatable {
  final String symbol;
  final String value;
  final LinkModifier modifier;

  /// The tag of a `#`; null for the other symbols.
  final CaptureTag? tag;
  final bool quoted;
  final int start;
  final int end;

  const CaptureToken({
    required this.symbol,
    required this.value,
    this.modifier = LinkModifier.none,
    this.tag,
    this.quoted = false,
    required this.start,
    required this.end,
  });

  @override
  List<Object?> get props => [symbol, value, modifier, tag, quoted, start, end];
}

class _Token {
  final String symbol;
  final String value;
  final int start;
  final int end;
  final bool quoted;

  const _Token(this.symbol, this.value, this.start, this.end, this.quoted);
}
