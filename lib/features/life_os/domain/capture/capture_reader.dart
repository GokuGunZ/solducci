import 'package:equatable/equatable.dart';

/// Where a symbol was written in a capture.
enum CaptureScope {
  /// The first lines starting with a symbol: they apply to the whole capture.
  header,

  /// The first line without a leading symbol.
  title,

  /// Everything after the title.
  body,
}

/// A `@Name` reference, not resolved to an entity yet.
class CaptureLink extends Equatable {
  final String name;
  final CaptureScope scope;

  /// The first `@` of the header: the owner of what is captured (`partOf`),
  /// or the entity that receives the blocks when there is no title.
  final bool isOwner;

  /// Offsets of the whole token (symbol included) in the captured text.
  final int start;
  final int end;

  const CaptureLink({
    required this.name,
    required this.scope,
    this.isOwner = false,
    required this.start,
    required this.end,
  });

  @override
  List<Object?> get props => [name, scope, isOwner, start, end];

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

/// One line of the body, with its indentation level (a tab or two spaces).
class CaptureLine extends Equatable {
  final String text;
  final int indent;

  const CaptureLine(this.text, {this.indent = 0});

  @override
  List<Object?> get props => [text, indent];

  @override
  String toString() => 'CaptureLine(${'  ' * indent}$text)';
}

/// What a capture says, before any name is resolved.
class CaptureReading extends Equatable {
  final String? title;
  final List<CaptureLine> body;
  final List<CaptureLink> links;
  final List<CaptureCollectionRef> collections;
  final List<CaptureTag> tags;

  const CaptureReading({
    this.title,
    this.body = const [],
    this.links = const [],
    this.collections = const [],
    this.tags = const [],
  });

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
      title == null && body.isEmpty && links.isEmpty && collections.isEmpty && tags.isEmpty;

  @override
  List<Object?> get props => [title, body, links, collections, tags];
}

/// Reads the LifeOS capture syntax (`@ < #` for now) out of plain text.
///
/// Pure: no I/O, no entity lookup. Every symbol is optional, and text without
/// symbols is a valid capture whose first line is the title.
///
/// - **Header**: the first lines starting with `@`, `<` or `#`.
///   `@Name` alone on a line takes the rest of the line as its name; with more
///   symbols on the line, names end at a space unless quoted (`@"Life OS"`).
///   `@X/Y` is `@X` followed by `<Y`. `<` binds to the last `@` before it.
/// - **Title**: the first line that does not start with a symbol. Its tags
///   are taken out of it.
/// - **Body**: the rest. `@` and `#` inside it are read; a line made only of
///   tags adds tags and no line. `<` is plain text outside the header.
/// - `\@`, `\#`, `\<` write the character itself; `# Heading` (with a space)
///   and `##` are Markdown, not tags; `a@b.com` and `C#` are not symbols.
class CaptureReader {
  const CaptureReader._();

  static const _headerSymbols = {'@', '<', '#'};
  static const _inlineSymbols = {'@', '#'};
  static const _trailingPunctuation = '.,;:!?)]}';

  static CaptureReading read(String text) {
    if (text.trim().isEmpty) return CaptureReading.empty;

    final links = <CaptureLink>[];
    final collections = <CaptureCollectionRef>[];
    final tags = <CaptureTag>[];
    final body = <CaptureLine>[];
    String? title;
    var inHeader = true;
    String? lastHeaderLink;

    var offset = 0;
    for (final rawLine in text.split('\n')) {
      final lineOffset = offset;
      offset += rawLine.length + 1;
      final line = rawLine.endsWith('\r') ? rawLine.substring(0, rawLine.length - 1) : rawLine;
      if (line.trim().isEmpty) continue;

      if (inHeader && title == null && _startsWithSymbol(line)) {
        for (final token in _headerTokens(line, lineOffset)) {
          switch (token.symbol) {
            case '@':
              final slash = token.quoted ? -1 : token.value.indexOf('/');
              final name = slash > 0 ? token.value.substring(0, slash).trim() : token.value;
              final isOwner = !links.any((l) => l.isOwner);
              links.add(CaptureLink(
                name: name,
                scope: CaptureScope.header,
                isOwner: isOwner,
                start: token.start,
                end: token.end,
              ));
              lastHeaderLink = name;
              final collection = slash > 0 ? token.value.substring(slash + 1).trim() : '';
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
          }
        }
        continue;
      }
      inHeader = false;

      final scope = title == null ? CaptureScope.title : CaptureScope.body;
      final tokens = _scan(line, lineOffset, _inlineSymbols);
      for (final token in tokens) {
        if (token.symbol == '@') {
          links.add(CaptureLink(
            name: token.value,
            scope: scope,
            start: token.start,
            end: token.end,
          ));
        } else {
          tags.add(_tag(token, scope));
        }
      }

      if (scope == CaptureScope.title) {
        title = _plainText(line, tokens.where((t) => t.symbol == '#'), lineOffset).trim();
        continue;
      }
      final onlyTags = tokens.isNotEmpty &&
          tokens.every((t) => t.symbol == '#') &&
          _plainText(line, tokens, lineOffset).trim().isEmpty;
      if (onlyTags) continue;

      final indent = _indentOf(line);
      body.add(CaptureLine(
        _plainText(line, const [], lineOffset).trimLeft(),
        indent: indent,
      ));
    }

    return CaptureReading(
      title: title == null || title.isEmpty ? null : title,
      body: body,
      links: links,
      collections: collections,
      tags: tags,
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

  static bool _startsWithSymbol(String line) {
    final trimmed = line.trimLeft();
    final start = line.length - trimmed.length;
    return _scan(line, 0, _headerSymbols).any((t) => t.start == start);
  }

  /// Header tokens, with the "rest of the line is the name" rule for a line
  /// holding a single unquoted `@` or `<`.
  static List<_Token> _headerTokens(String line, int lineOffset) {
    final tokens = _scan(line, lineOffset, _headerSymbols);
    if (tokens.length == 1 && tokens.first.symbol != '#' && !tokens.first.quoted) {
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
      if (_isSpace(next) || (char == '#' && next == '#')) {
        // `# Heading`, `##`, a lone symbol: plain text. Skip a run of `#`.
        while (i < line.length && line[i] == char) {
          i++;
        }
        continue;
      }
      final read = _readValue(line, i + 1);
      if (read.value.isEmpty) {
        i = read.end;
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

  static String _unescape(String text) =>
      text.replaceAllMapped(RegExp(r'\\([@#<\\])'), (m) => m[1]!);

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

class _Token {
  final String symbol;
  final String value;
  final int start;
  final int end;
  final bool quoted;

  const _Token(this.symbol, this.value, this.start, this.end, this.quoted);
}
