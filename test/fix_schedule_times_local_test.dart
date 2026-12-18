import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/blocs/time_management/focus_timer_cubit.dart';
import 'package:solducci/models/focus_session.dart';

void main() {
  group('A1: Schedule & Focus local/UTC handling', () {
    test('FocusSession.toInsertMap writes started_at and completed_at in UTC', () {
      final started = DateTime(2026, 12, 18, 10, 0);
      final completed = DateTime(2026, 12, 18, 10, 25);
      final session = FocusSession(
        id: 'fs-1',
        userId: 'u1',
        label: 'Focus',
        plannedMinutes: 25,
        actualSeconds: 1500,
        startedAt: started,
        completedAt: completed,
        createdAt: completed,
      );

      final map = session.toInsertMap();
      expect(map['started_at'], started.toUtc().toIso8601String());
      expect(map['completed_at'], completed.toUtc().toIso8601String());
      expect((map['started_at'] as String).endsWith('Z'), isTrue);
      expect((map['completed_at'] as String).endsWith('Z'), isTrue);
    });

    test('FocusTimerState.todayCompletedMinutes uses local day of completedAt', () {
      // 23:30 UTC on Dec 18 is 00:30 Dec 19 in UTC+1 (local).
      final utcCompleted = DateTime.utc(2026, 12, 18, 23, 30);
      final localCompleted = utcCompleted.toLocal();
      final ref = DateTime(
        localCompleted.year,
        localCompleted.month,
        localCompleted.day,
        12,
        0,
      );

      final session = FocusSession(
        id: 'fs-utc',
        userId: 'u1',
        label: 'Late Focus',
        plannedMinutes: 30,
        actualSeconds: 1800,
        status: 'completed',
        startedAt: utcCompleted.subtract(const Duration(minutes: 30)),
        completedAt: utcCompleted,
        createdAt: utcCompleted,
      );

      final state = FocusTimerState(recentSessions: [session]);
      expect(state.todayCompletedMinutes(ref), 30);
    });
  });
}
