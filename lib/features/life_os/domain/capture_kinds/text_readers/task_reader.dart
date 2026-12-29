import 'package:solducci/features/life_os/domain/capture/capture_dates.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/past_date_reader.dart';

/// One line of a text, as a task.
class TaskLine {
  final String title;

  /// The line it is inside of, by its place among the tasks.
  final int? parent;

  /// The day written in it, with its place in the whole text.
  final DateMatch? due;
  const TaskLine({required this.title, this.parent, this.due});
}

/// Reads a task in each line. A line further in than the one above, or with a
/// bullet under one without, is inside it: a list pasted from elsewhere keeps
/// its shape.
abstract final class TaskReader {
  static final _start = RegExp(r'^([ \t]*)((?:[-*•–]|\d{1,2}[.)])\s+)?(\[[ xX]?\]\s*)?');
  static final _marked = RegExp(r'\^([^\s,;]+)');
  static final _last = RegExp(r'(?<=\s)([^\s,;.!]+)[\s,;.!]*$');

  static List<TaskLine> read(String text, DateTime now, [List<String> ignored = const []]) {
    final tasks = <TaskLine>[];
    // The tasks the next line may be inside of, each further in than the last
    final open = <({int level, int index})>[];
    var offset = 0;
    for (final line in text.split('\n')) {
      final start = _start.firstMatch(line)!;
      final body = line.substring(start.end);
      final due = _due(body, now, ignored);
      final title = (due == null ? body : body.replaceRange(due.start, due.end, ' '))
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final bodyAt = offset + start.end;
      offset += line.length + 1;
      if (title.isEmpty) continue;

      final marked = start[2] != null || start[3] != null;
      final level = 2 * start[1]!.replaceAll('\t', '    ').length + (marked ? 1 : 0);
      while (open.isNotEmpty && open.last.level >= level) {
        open.removeLast();
      }
      final parent = open.lastOrNull?.index;
      open.add((level: level, index: tasks.length));
      tasks.add(TaskLine(
        title: title,
        parent: parent,
        due: due == null ? null : DateMatch(bodyAt + due.start, bodyAt + due.end, due.raw, due.day),
      ));
    }
    return tasks;
  }

  /// After a `^`, or as the last word when there is something before it.
  static DateMatch? _due(String line, DateTime now, List<String> ignored) {
    for (final match in _marked.allMatches(line)) {
      final day = CaptureDates.parse(match[1]!, now);
      if (day != null && !ignored.contains(match[0])) {
        return DateMatch(match.start, match.end, match[0]!, day);
      }
    }
    final match = _last.firstMatch(line);
    if (match == null) return null;
    final raw = match[1]!;
    final day = CaptureDates.parse(raw, now);
    if (day == null || ignored.contains(raw)) return null;
    return DateMatch(match.start, match.start + raw.length, raw, day);
  }
}
