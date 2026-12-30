import 'package:solducci/features/life_os/domain/capture/capture_dates.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/past_date_reader.dart';

/// When something starts, and maybe ends, in minutes from midnight.
class TimeMatch {
  final int start;
  final int end;
  final String raw;
  final int from;
  final int? to;
  const TimeMatch(this.start, this.end, this.raw, this.from, this.to);
}

/// Finds the day and the hour of something to come. Unlike a deadline, an event
/// is about them, so whole words count anywhere in the text; short ones, which
/// may be something else (`mar`, `sab`), only at the end or after a `^`.
abstract final class MomentReader {
  static const _hour = r'([01]?\d|2[0-3])(?:[:.]([0-5]\d))?';
  static const _clock = r'([01]?\d|2[0-3]):([0-5]\d)';
  static const _before = r'(?<![\p{L}\d.,:/^€+-])';
  static const _after = r'(?![\p{L}\d:/%€]|[.,]\d|\s?(?:€|euro))';

  static final _range = RegExp(
    '$_before(?:dalle\\s+(?:ore\\s+)?$_hour\\s+alle\\s+(?:ore\\s+)?$_hour|$_clock\\s*[-–]\\s*$_clock)$_after',
    caseSensitive: false,
    unicode: true,
  );
  static final _single = RegExp(
    '$_before(?:(?:(?:alle|dalle)\\s+(?:ore\\s+)?|ore\\s+)$_hour|$_clock)'
    '(?:\\s+(?:di|del)\\s+(mattina|pomeriggio|sera))?$_after',
    caseSensitive: false,
    unicode: true,
  );

  static final _marked = RegExp(r'\^([^\s,;]+)');
  static final _written = RegExp(
    r'(?<![\p{L}\d/^-])(?:il\s+)?(?:(\d{1,2})\s+(gennaio|febbraio|marzo|aprile|maggio|giugno|luglio'
    r'|agosto|settembre|ottobre|novembre|dicembre)(?:\s+(\d{4}))?'
    r'|(oggi|stasera|domani|dopodomani|luned[iì]|marted[iì]|mercoled[iì]|gioved[iì]|venerd[iì]'
    r'|sabato|domenica|\d{1,2}/\d{1,2}(?:/\d{4})?))(?![\p{L}\d/])',
    caseSensitive: false,
    unicode: true,
  );
  static final _last = RegExp(r'(?<=\s)([^\s,;.!]+)[\s,;.!]*$');
  static const _months = [
    'gennaio', 'febbraio', 'marzo', 'aprile', 'maggio', 'giugno', 'luglio', //
    'agosto', 'settembre', 'ottobre', 'novembre', 'dicembre',
  ];

  static TimeMatch? time(String text, [List<String> ignored = const []]) {
    int minutes(String hours, String? rest) =>
        int.parse(hours) * 60 + (rest == null ? 0 : int.parse(rest));
    for (final m in _range.allMatches(text)) {
      if (ignored.contains(m[0])) continue;
      return m[1] != null
          ? TimeMatch(m.start, m.end, m[0]!, minutes(m[1]!, m[2]), minutes(m[3]!, m[4]))
          : TimeMatch(m.start, m.end, m[0]!, minutes(m[5]!, m[6]), minutes(m[7]!, m[8]));
    }
    for (final m in _single.allMatches(text)) {
      if (ignored.contains(m[0])) continue;
      var from = m[1] != null ? minutes(m[1]!, m[2]) : minutes(m[3]!, m[4]);
      final part = m[5]?.toLowerCase();
      if ((part == 'pomeriggio' || part == 'sera') && from < 12 * 60) from += 12 * 60;
      return TimeMatch(m.start, m.end, m[0]!, from, null);
    }
    return null;
  }

  static DateMatch? day(String text, DateTime now, [List<String> ignored = const []]) {
    for (final m in _marked.allMatches(text)) {
      final day = CaptureDates.parse(m[1]!, now);
      if (day != null && !ignored.contains(m[0])) return DateMatch(m.start, m.end, m[0]!, day);
    }
    for (final m in _written.allMatches(text)) {
      if (ignored.contains(m[0])) continue;
      final word = m[4]?.toLowerCase();
      final year = m[3] == null ? '' : '/${m[3]}';
      final day = CaptureDates.parse(
        word == 'stasera'
            ? 'oggi'
            : word ?? '${m[1]}/${_months.indexOf(m[2]!.toLowerCase()) + 1}$year',
        now,
      );
      if (day != null) return DateMatch(m.start, m.end, m[0]!, day);
    }
    final m = _last.firstMatch(text);
    if (m == null || ignored.contains(m[1])) return null;
    final day = CaptureDates.parse(m[1]!, now);
    return day == null ? null : DateMatch(m.start, m.start + m[1]!.length, m[1]!, day);
  }
}
