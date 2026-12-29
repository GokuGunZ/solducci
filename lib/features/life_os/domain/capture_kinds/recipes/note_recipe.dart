/// How a text becomes a note: the first line is its title, the rest its content.
abstract final class NoteRecipe {
  static const _longestTitle = 60;

  /// Null when there is nothing to store.
  static ({String title, String content})? read(String text) {
    final whole = text.trim();
    if (whole.isEmpty) return null;
    final end = whole.indexOf('\n');
    final first = (end < 0 ? whole : whole.substring(0, end)).trim();
    if (first.length <= _longestTitle) {
      return (title: first, content: end < 0 ? '' : whole.substring(end + 1).trim());
    }
    // Too long for a title: shortened there, and whole in the content
    return (title: shorten(first, _longestTitle), content: whole);
  }

  /// At most [longest] letters, cut between words where possible.
  static String shorten(String text, int longest) {
    if (text.length <= longest) return text;
    final cut = String.fromCharCodes(text.runes.take(longest - 1));
    final space = cut.lastIndexOf(' ');
    return '${(space > longest ~/ 2 ? cut.substring(0, space) : cut).trimRight()}…';
  }
}
