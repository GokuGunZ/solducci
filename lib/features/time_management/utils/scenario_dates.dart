import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:solducci/models/time_scenario.dart';

/// Colour, icon and name of each kind of scenario.
({String label, IconData icon, Color color}) scenarioStyle(String type) => switch (type) {
      'trip' => (
          label: 'Viaggio',
          icon: Icons.flight_takeoff,
          color: const Color(0xFF6366F1)
        ),
      'outing' => (
          label: 'Uscita',
          icon: Icons.local_bar,
          color: const Color(0xFFF43F5E)
        ),
      'availability' => (
          label: 'Radar',
          icon: Icons.radar,
          color: const Color(0xFF8B5CF6)
        ),
      _ => (label: 'Evento', icon: Icons.event, color: const Color(0xFF10B981)),
    };

/// Only these have a page of their own.
String scenarioRoute(TimeScenario s) =>
    const {'trip', 'event', 'outing'}.contains(s.scenarioType)
        ? '/space/time_management/scenario/${s.scenarioType}/${s.id}'
        : '/space/time_management';

/// Local calendar days covered by [s], both included. A tentative outing covers
/// the period it was proposed for, counted from the day of the proposal.
({DateTime first, DateTime last}) scenarioDays(TimeScenario s) {
  if (s.isDateTentative) {
    final c = s.createdAt.toLocal();
    DateTime day(int delta) => DateTime(c.year, c.month, c.day + delta);
    switch (s.metadata['timeframe']) {
      case 'Stasera':
        return (first: day(0), last: day(0));
      case 'Domani':
        return (first: day(1), last: day(1));
      case 'Questo Weekend':
        // On Sunday only that day is left of the weekend.
        if (c.weekday == DateTime.sunday) return (first: day(0), last: day(0));
        final saturday = DateTime.saturday - c.weekday;
        return (first: day(saturday), last: day(saturday + 1));
      case 'Prossima Settimana':
        final monday = 8 - c.weekday;
        return (first: day(monday), last: day(monday + 6));
    }
  }
  final start = s.startDate.toLocal();
  final end = s.endDate?.toLocal() ?? start;
  final first = DateUtils.dateOnly(start);
  final last = DateUtils.dateOnly(end);
  return (first: first, last: last.isBefore(first) ? first : last);
}

/// "sab 19 dic · 20:30", "19 – 22 dic", "12 – 13 dic · da decidere".
String describeScenarioDate(TimeScenario s, {DateTime? now}) {
  final days = scenarioDays(s);
  final year = (now ?? DateTime.now()).year;
  String format(String pattern, DateTime d) =>
      DateFormat(d.year == year ? pattern : '$pattern yyyy', 'it_IT').format(d);

  final String text;
  if (days.first != days.last) {
    final sameMonth =
        days.first.month == days.last.month && days.first.year == days.last.year;
    text = '${sameMonth ? days.first.day : format('d MMM', days.first)}'
        ' – ${format('d MMM', days.last)}';
  } else {
    text = format('EEE d MMM', days.first);
  }
  if (s.isDateTentative) return '$text · da decidere';

  final start = s.startDate.toLocal();
  final hasTime = start.hour != 0 || start.minute != 0;
  return hasTime && days.first == days.last
      ? '$text · ${DateFormat('HH:mm').format(start)}'
      : text;
}

/// Programmes not over yet, soonest first; radars are not programmes.
List<TimeScenario> upcomingScenarios(List<TimeScenario> all, DateTime now) {
  final today = DateUtils.dateOnly(now);
  return all
      .where((s) => s.scenarioType != 'availability' && s.scenarioType != 'focus_mode')
      .where((s) => !scenarioDays(s).last.isBefore(today))
      .toList()
    ..sort((a, b) {
      final byDay = scenarioDays(a).first.compareTo(scenarioDays(b).first);
      return byDay != 0 ? byDay : a.startDate.compareTo(b.startDate);
    });
}
