import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/link_reader.dart';
import 'package:solducci/features/space/domain/media_type.dart';

/// How a text and its addresses become resources: one for each address, the
/// text naming the first. Without addresses, one with only a title.
abstract final class ResourceRecipe {
  /// The content of each row, still without id and list. Empty when there is
  /// nothing to store.
  static List<Map<String, dynamic>> read(String text, List<String> links) {
    var (title, description) = _split(text);
    if (links.isEmpty) {
      if (title.isEmpty) (title, description) = _split(text.trim());
      if (title.isEmpty) return const [];
      return [_row(0, title, description, null)];
    }
    return [
      for (final (i, link) in links.indexed)
        i == 0
            ? _row(0, title.isEmpty ? LinkReader.host(link) : title, description, link)
            : _row(i, LinkReader.host(link), '', link),
    ];
  }

  /// The first line, then the rest.
  static (String, String) _split(String text) {
    final end = text.indexOf('\n');
    return end < 0
        ? (text.trim(), '')
        : (text.substring(0, end).trim(), text.substring(end + 1).trim());
  }

  static Map<String, dynamic> _row(int position, String title, String description, String? link) {
    final url = link == null ? null : LinkReader.url(link);
    return {
      'title': title,
      'url': url,
      'description': description.isEmpty ? null : description,
      'media_type': detectMediaType(url),
      'position': position,
    };
  }
}
