import 'package:solducci/features/life_os/domain/capture/capture_dates.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/event_choices.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/moment_reader.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/past_date_reader.dart';

/// What a text says of an event, together with what was chosen by hand.
class EventReading {
  final String title;

  /// As written in the text, if they are.
  final DateMatch? writtenDay;
  final TimeMatch? writtenTime;

  /// With a time and no day it is the next time the clock says so.
  final DateTime? day;
  final int? time;
  final int? endTime;

  const EventReading({
    required this.title,
    required this.writtenDay,
    required this.writtenTime,
    required this.day,
    required this.time,
    required this.endTime,
  });

  DateTime? get start =>
      day == null || time == null ? null : DateTime(day!.year, day!.month, day!.day, 0, time!);

  /// After midnight when it is earlier than the start.
  DateTime? get end => start == null || endTime == null
      ? null
      : DateTime(day!.year, day!.month, day!.day + (endTime! <= time! ? 1 : 0), 0, endTime!);

  String? get problem {
    if (title.isEmpty) return 'Scrivi che cosa succede.';
    if (time == null && day == null) return 'Quando? Per esempio: venerdì alle 20:30.';
    if (time == null) return 'A che ora? Tocca Ora o scrivi: alle 20:30.';
    return null;
  }
}

/// How a text becomes an event. Day and time leave the title only here.
abstract final class EventRecipe {
  static final _edges = RegExp(r'^[\s,;:-]+|[\s,;:-]+$');

  static EventReading read(
    String text,
    List<String> ignored,
    EventChoices choices,
    DateTime now,
  ) {
    var rest = text;
    // Same length, so that what is found next is where it is in the text
    void leave(int start, int end) => rest = rest.replaceRange(start, end, ' ' * (end - start));
    final time = choices.time == null ? MomentReader.time(rest, ignored) : null;
    if (time != null) leave(time.start, time.end);
    final day = choices.day == null ? MomentReader.day(rest, now, ignored) : null;
    if (day != null) leave(day.start, day.end);

    final minutes = choices.time ?? time?.from;
    var when = choices.day ?? day?.day;
    if (when == null && minutes != null) {
      final passed = minutes <= now.hour * 60 + now.minute;
      when = DateTime(now.year, now.month, now.day + (passed ? 1 : 0));
    }
    return EventReading(
      title: rest.replaceAll(RegExp(r'\s+'), ' ').replaceAll(_edges, ''),
      writtenDay: day,
      writtenTime: time,
      day: when,
      time: minutes,
      endTime: time?.to,
    );
  }

  /// As the app itself would write it.
  static Map<String, dynamic> row(EventReading reading, EventChoices choices) => {
        'scenario_type': 'event',
        // UTC: without an offset the server would read local time as if it were UTC
        'start_date': reading.start!.toUtc().toIso8601String(),
        'end_date': reading.end?.toUtc().toIso8601String(),
        'location': choices.location,
        'visibility_scope': <String, dynamic>{},
        'has_countdown': true,
        'metadata': {'title': reading.title},
      };

  static String clock(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  static String describe(Map<String, dynamic> row, DateTime now) {
    final start = DateTime.parse(row['start_date'] as String).toLocal();
    final day = CaptureDates.label(DateTime(start.year, start.month, start.day), now);
    return '$day alle ${clock(start.hour * 60 + start.minute)}';
  }
}
