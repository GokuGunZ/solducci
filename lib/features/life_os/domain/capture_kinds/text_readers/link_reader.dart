/// An address found in a text.
class LinkMatch {
  final int start;
  final int end;

  /// As written.
  final String raw;
  const LinkMatch(this.start, this.end, this.raw);
}

/// Finds web addresses in what the user writes.
abstract final class LinkReader {
  /// Known endings, so that `file.pdf` or a missing space after a full stop are
  /// not taken for a site.
  static const _endings = {
    'com',
    'org',
    'net',
    'it',
    'eu',
    'edu',
    'gov',
    'info',
    'app',
    'dev',
    'tv',
    'blog',
    'shop',
    'store',
    'online',
    'site',
    'news',
    'cloud',
    'tech',
    'uk',
    'de',
    'fr',
    'ch',
    'us',
    'nl',
    'at',
    'pt',
    'pl',
    'jp',
    'br',
    'ca',
    'au',
    'xyz',
    'gg',
    'page',
  };

  /// Also ordinary words: only with something more, as in `a.io/x` or `x.github.io`.
  static const _wordEndings = {'io', 'me', 'ai', 'la', 'to', 'so', 'ly', 'be', 'es', 'se', 'co'};

  static final _candidate = RegExp(r'''[^\s<>"“”«»]+''');
  static final _web = RegExp(r'^https?://[^/?#]*[^/?#.]\.[^/?#.]+', caseSensitive: false);
  static final _local = RegExp(r'^https?://(localhost|\[)', caseSensitive: false);
  static final _bare = RegExp(
    r'^((?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+)([a-z]{2,})(?::\d+)?([/?#].*)?$',
    caseSensitive: false,
  );

  static List<LinkMatch> find(String text) {
    final found = <LinkMatch>[];
    for (final match in _candidate.allMatches(text)) {
      var start = match.start;
      while (start < match.end && '([{\'‘'.contains(text[start])) {
        start++;
      }
      final raw = _withoutClosing(text.substring(start, match.end));
      if (isLink(raw)) found.add(LinkMatch(start, start + raw.length, raw));
    }
    return found;
  }

  static bool isLink(String raw) {
    if (_web.hasMatch(raw) || _local.hasMatch(raw)) return host(raw).isNotEmpty;
    final bare = _bare.firstMatch(raw);
    if (bare == null) return false;
    final names = bare[1]!.split('.').length - 1;
    if (names > 1 && bare[1]!.toLowerCase().startsWith('www.')) return true;
    final ending = bare[2]!.toLowerCase();
    if (_wordEndings.contains(ending)) return names > 1 || (bare[3]?.length ?? 0) > 1;
    return _endings.contains(ending);
  }

  /// Leaves out the punctuation of the sentence, but not the bracket of an
  /// address such as `/wiki/Roma_(film)`.
  static String _withoutClosing(String raw) {
    var end = raw.length;
    while (end > 0) {
      final last = raw[end - 1];
      final open = switch (last) { ')' => '(', ']' => '[', '}' => '{', _ => null };
      if (open != null) {
        final kept = raw.substring(0, end);
        if (open.allMatches(kept).length >= last.allMatches(kept).length) break;
      } else if (!'.,;:!?\'’…*'.contains(last)) {
        break;
      }
      end--;
    }
    return raw.substring(0, end);
  }

  /// The address to open.
  static String url(String raw) =>
      RegExp(r'^https?://', caseSensitive: false).hasMatch(raw) ? raw : 'https://$raw';

  /// The name of the site.
  static String host(String raw) {
    final host = Uri.tryParse(url(raw))?.host ?? '';
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  /// Short, for a chip.
  static String display(String raw) => raw
      .replaceFirst(RegExp(r'^https?://', caseSensitive: false), '')
      .replaceFirst(RegExp(r'^www\.', caseSensitive: false), '')
      .replaceFirst(RegExp(r'/$'), '');

  /// [text] without the piece from [start] to [end], nor the gap it leaves.
  static String cut(String text, int start, int end) {
    final before = text.substring(0, start);
    var after = text.substring(end);
    final gapBefore = before.isEmpty || before.endsWith(' ') || before.endsWith('\n');
    final lineBefore = before.isEmpty || before.endsWith('\n');
    if ((gapBefore && after.startsWith(' ')) || (lineBefore && after.startsWith('\n'))) {
      after = after.substring(1);
    }
    return before + after;
  }
}
