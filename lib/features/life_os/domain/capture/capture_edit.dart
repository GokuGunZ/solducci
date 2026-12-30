part of 'capture_reader.dart';

/// A saved text that can be changed.
enum CaptureField { title, description, block, answer, note }

/// What a change to a saved text means. Only the symbols [written] now are
/// read; the others are characters like any other, as when they were saved.
///
/// - `#`, `^`, `@`, `<`, `!`, `~`, `%` say something of the entity, as anywhere.
///   A line made only of them goes; in a title, `#` and `^` go too.
/// - A line starting with `?`, `=`, `[ ]`, `"` becomes a part of the entity and
///   leaves the text, with the lines written under it.
/// - At the start of a block, `?`, `=` and `"` change what the block is.
///   A title has no typed lines. An answer and a note are never left empty by
///   this: they keep the words of what they became.
class CaptureEdit extends Equatable {
  /// What the text is now. Null when only symbols were written over it: the
  /// saved one stays.
  final String? text;

  /// What the block becomes; null when it stays what it is.
  final BlockKind? kind;

  /// The whole block became something else (a task).
  final bool isGone;

  /// The symbols written now; its body are the parts to add to the entity.
  final CaptureReading reading;

  /// The same, with the line that says what the block becomes.
  final CaptureReading marked;

  const CaptureEdit._({
    required this.text,
    required this.reading,
    required this.marked,
    this.kind,
    this.isGone = false,
  });

  /// Whether there is something more than a new text.
  bool get hasSymbols => kind != null || !marked.isEmpty;

  static final _escaped = RegExp(r'[@#<\\!~%^?=$"\[/]');

  factory CaptureEdit.of(
    String text,
    CaptureField field, {
    required bool Function(int offset) written,
  }) {
    final links = <CaptureLink>[];
    final collections = <CaptureCollectionRef>[];
    final tags = <CaptureTag>[];
    final dates = <CaptureDate>[];
    final values = <CaptureToken>[];
    final items = <CaptureLine>[];
    final kept = <String>[];
    SemanticRole? nature;
    OperationMode? posture;
    int? progress;
    CaptureLine? turned;
    BlockKind? kind;
    String? lastLink;

    /// How deep the part being read is; null outside one.
    int? itemIndent;
    var isFirst = true;

    void link(_Token token, CaptureScope scope) {
      final (modifier, value) = CaptureReader._modifierOf(token);
      final slash = token.quoted || scope != CaptureScope.header ? -1 : value.indexOf('/');
      final name = slash > 0 ? value.substring(0, slash).trim() : value;
      if (name.isEmpty) return;
      links.add(CaptureLink(
        name: name,
        scope: scope,
        modifier: modifier,
        start: token.start,
        end: token.end,
      ));
      if (scope != CaptureScope.header) return;
      lastLink = name;
      final collection = slash > 0 ? value.substring(slash + 1).trim() : '';
      if (collection.isEmpty) return;
      collections.add(CaptureCollectionRef(
        name: collection,
        ownerName: name,
        start: token.start,
        end: token.end,
      ));
    }

    /// [line] from [from] on, without [removed] and the `\` written now.
    String clean(String line, int lineOffset, int from, List<_Token> removed) {
      final out = StringBuffer();
      var i = from;
      while (i < line.length) {
        final token = removed.where((t) => t.start - lineOffset == i).firstOrNull;
        if (token != null) {
          i = token.end - lineOffset;
          final atWord = out.isEmpty || out.toString().endsWith(' ');
          if (atWord && i < line.length && line[i] == ' ') i++;
          continue;
        }
        final escape = line[i] == r'\' &&
            written(lineOffset + i) &&
            i + 1 < line.length &&
            _escaped.hasMatch(line[i + 1]);
        if (escape) i++;
        out.write(line[i]);
        i++;
      }
      return removed.isEmpty ? out.toString() : out.toString().trimRight();
    }

    var offset = 0;
    for (final line in text.split('\n')) {
      final lineOffset = offset;
      offset += line.length + 1;
      if (line.trim().isEmpty) {
        if (itemIndent == null) kept.add(line);
        continue;
      }

      final header =
          CaptureReader._headerLine(line, lineOffset, into: true, counts: written);
      for (final token in header?.tokens ?? const <_Token>[]) {
        switch (token.symbol) {
          case '@':
            link(token, CaptureScope.header);
          case '<':
            collections.add(CaptureCollectionRef(
              name: token.value,
              ownerName: lastLink,
              start: token.start,
              end: token.end,
            ));
          case '#':
            tags.add(CaptureReader._tag(token, CaptureScope.header));
          case '^':
            dates.add(CaptureReader._date(token, CaptureScope.header, onEntity: true));
          default:
            values.add(CaptureToken(
              symbol: token.symbol,
              value: token.value,
              start: token.start,
              end: token.end,
            ));
            if (token.symbol == '!') nature = CaptureReader.natureOf(token.value);
            if (token.symbol == '~') posture = CaptureReader.postureOf(token.value);
            if (token.symbol == '%') progress = int.parse(token.value);
        }
      }
      if (header != null && header.rest == null) continue;

      final from = header?.rest ?? line.length - line.trimLeft().length;
      final indent = CaptureReader._indentOf(line);
      final content = line.substring(from);
      final isNew = written(lineOffset + from);
      var (lineKind, marker) =
          isNew ? CaptureReader._kindOf(content) : (CaptureLineKind.text, 0);
      if (field == CaptureField.title || lineKind == CaptureLineKind.expense) {
        (lineKind, marker) = (CaptureLineKind.text, 0);
      }

      final scope = field == CaptureField.title ? CaptureScope.title : CaptureScope.body;
      final tokens = [
        for (final t in CaptureReader._scan(line, lineOffset, CaptureReader._inlineSymbols))
          if (t.start >= lineOffset + from && written(t.start)) t,
      ];
      for (final token in tokens) {
        switch (token.symbol) {
          case '@':
            link(token, scope);
          case '#':
            final tag = CaptureReader._tag(token, scope);
            tags.add(tag.key != null && tag.value.isEmpty
                ? CaptureTag(
                    raw: tag.key!,
                    value: tag.key!,
                    scope: scope,
                    start: tag.start,
                    end: tag.end,
                  )
                : tag);
          case '^':
            dates.add(CaptureReader._date(token, scope, onEntity: field == CaptureField.title));
        }
      }

      final isPart = lineKind != CaptureLineKind.text;
      final inPart = itemIndent != null && indent > itemIndent && isNew;
      final turns = isPart && isFirst && field == CaptureField.block && !lineKind.isTask;
      isFirst = false;
      if (!turns && (isPart || inPart)) {
        final dateTokens = tokens.where((t) => t.symbol == '^').toList();
        var words = clean(line, lineOffset, from + marker, lineKind.isTask ? dateTokens : const []);
        if (content.startsWith('"') && lineKind == CaptureLineKind.source) {
          words = _withoutClosingQuote(words);
        }
        items.add(CaptureLine(
          words.trim(),
          indent: indent,
          kind: lineKind,
          dates: [for (final t in dateTokens) t.value],
          start: lineOffset + from,
        ));
        if (!inPart) itemIndent = indent;
        continue;
      }
      itemIndent = null;

      final before = line.substring(0, line.length - line.trimLeft().length);
      final removed = field == CaptureField.title
          ? tokens.where((t) => t.symbol != '@').toList()
          : const <_Token>[];
      var words = clean(line, lineOffset, from + (turns ? marker : 0), removed);
      if (turns) {
        if (content.startsWith('"')) words = _withoutClosingQuote(words);
        kind = switch (lineKind) {
          CaptureLineKind.question => BlockKind.question,
          CaptureLineKind.decision => BlockKind.decision,
          _ => BlockKind.source,
        };
        turned = CaptureLine(words.trim(), kind: lineKind, start: lineOffset + from);
      }
      kept.add('$before$words');
    }

    CaptureReading read(List<CaptureLine> body) => CaptureReading(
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
    final reading = read(items);
    final words = kept.join('\n').trim();
    final onlySymbols = words.isEmpty && text.trim().isNotEmpty;
    return CaptureEdit._(
      text: switch (field) {
        _ when !onlySymbols => words,
        CaptureField.description => '',
        CaptureField.title || CaptureField.block => null,
        CaptureField.answer || CaptureField.note => items.firstOrNull?.text,
      },
      kind: kind,
      isGone: field == CaptureField.block && onlySymbols && items.isNotEmpty,
      reading: reading,
      marked: turned == null ? reading : read([turned, ...items]),
    );
  }

  static String _withoutClosingQuote(String text) {
    final t = text.trimRight();
    return t.endsWith('"') ? t.substring(0, t.length - 1) : text;
  }

  @override
  List<Object?> get props => [text, kind, isGone, reading, marked];
}
