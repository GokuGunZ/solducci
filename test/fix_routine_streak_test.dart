import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/models/routine.dart';

void main() {
  group('A2: Non-daily routine consecutive streak', () {
    test('weekly routine (Fridays only) counts consecutive Fridays across weeks', () {
      // 2026-12-18 is Friday (weekday 5)
      final ref = DateTime(2026, 12, 18);
      final completed = {
        '2026-12-18', // Fri
        '2026-12-11', // Fri
        '2026-12-04', // Fri
      };

      final streak = RoutineCompletion.calculateConsecutiveStreak(
        completed,
        ref,
        scheduledWeekdays: const {DateTime.friday},
      );
      expect(streak, 3);
    });

    test('custom-days routine (Mon/Wed/Fri) skips unscheduled days and breaks on missed scheduled day', () {
      // 2026-12-18 is Friday (weekday 5)
      final ref = DateTime(2026, 12, 18);
      final completed = {
        '2026-12-16', // Wed (today Fri not yet completed -> grace)
        '2026-12-14', // Mon
        '2026-12-11', // Fri
        // Missed Wed 2026-12-09
        '2026-12-07', // Mon
      };

      final streak = RoutineCompletion.calculateConsecutiveStreak(
        completed,
        ref,
        scheduledWeekdays: const {
          DateTime.monday,
          DateTime.wednesday,
          DateTime.friday,
        },
      );
      expect(streak, 3);
    });

    test('returns 0 when previous scheduled occurrence was missed', () {
      // 2026-12-18 is Friday, scheduled Mon/Wed/Fri
      // Wed 2026-12-16 was missed, today Fri not completed
      final ref = DateTime(2026, 12, 18);
      final completed = {'2026-12-14'}; // Mon

      final streak = RoutineCompletion.calculateConsecutiveStreak(
        completed,
        ref,
        scheduledWeekdays: const {
          DateTime.monday,
          DateTime.wednesday,
          DateTime.friday,
        },
      );
      expect(streak, 0);
    });
  });
}
