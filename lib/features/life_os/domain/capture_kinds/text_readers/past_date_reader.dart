import 'package:solducci/features/life_os/domain/capture/capture_dates.dart';

class DateMatch {
  final int start;
  final int end;
  final String raw;
  final DateTime day;
  const DateMatch(this.start, this.end, this.raw, this.day);
}

/// Finds the day something happened, only as the last word or after a `^`: in
/// the middle of a sentence it may well be part of it.
abstract final class PastDateReader {
  static final _marked = RegExp(r'\^([^\s,;]+)');
  static final _last = RegExp(r'([^\s,;.!]+)[\s,;.!]*$');

  static DateMatch? find(String text, DateTime now, [List<String> ignored = const []]) {
    for (final match in _marked.allMatches(text)) {
      final day = CaptureDates.parsePast(match[1]!, now);
      if (day != null && !ignored.contains(match[0])) {
        return DateMatch(match.start, match.end, match[0]!, day);
      }
    }
    final match = _last.firstMatch(text);
    if (match == null) return null;
    final raw = match[1]!;
    final day = CaptureDates.parsePast(raw, now);
    if (day == null || ignored.contains(raw)) return null;
    return DateMatch(match.start, match.start + raw.length, raw, day);
  }
}
