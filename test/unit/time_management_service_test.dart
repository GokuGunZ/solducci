import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/models/expense_view.dart';
import 'package:solducci/models/group.dart';
import 'package:solducci/models/routine.dart';
import 'package:solducci/models/time_scenario.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/service/time_management_service.dart';

void main() {
  group('TimeManagementService pure helpers (M0)', () {
    test('formatDateOnly formats single-digit month and day as YYYY-MM-DD', () {
      expect(
        TimeManagementService.formatDateOnly(DateTime(2026, 4, 7, 23, 59)),
        '2026-04-07',
      );
      expect(
        TimeManagementService.formatDateOnly(DateTime(2026, 12, 3, 8, 0)),
        '2026-12-03',
      );
    });

    test('isPausedOnDate matches calendar day only', () {
      final ref = DateTime(2026, 12, 3, 14, 30);
      expect(TimeManagementService.isPausedOnDate(null, ref), isFalse);
      expect(
        TimeManagementService.isPausedOnDate(DateTime(2026, 12, 3, 0, 0), ref),
        isTrue,
      );
      expect(
        TimeManagementService.isPausedOnDate(DateTime(2026, 12, 2, 23, 59), ref),
        isFalse,
      );
    });

    test('scheduleForWeekday returns matching schedule or null when unscheduled', () {
      final now = DateTime(2026, 12, 3);
      final mon = RoutineSchedule(
        id: 's1',
        routineTemplateId: 'r1',
        targetTime: const TimeOfDay(hour: 8, minute: 0),
        dayOfWeek: 1,
        createdAt: now,
        updatedAt: now,
      );
      final thu = RoutineSchedule(
        id: 's4',
        routineTemplateId: 'r1',
        targetTime: const TimeOfDay(hour: 8, minute: 0),
        dayOfWeek: 4,
        createdAt: now,
        updatedAt: now,
      );

      expect(TimeManagementService.scheduleForWeekday([mon, thu], 4)?.id, 's4');
      expect(TimeManagementService.scheduleForWeekday([mon, thu], 6), isNull);
    });

    test('resolveTargetOwnership enforces explicit target in View context', () {
      final now = DateTime(2026, 12, 3);
      final personalCtx = ExpenseContext.personal();
      final group = ExpenseGroup(
        id: 'grp-1',
        name: 'Casa',
        createdBy: 'u1',
        createdAt: now,
        updatedAt: now,
      );
      final groupCtx = ExpenseContext.group(group);
      final view = ExpenseView(
        id: 'view-1',
        name: 'Tutto',
        includePersonal: true,
        groupIds: const ['grp-1'],
        groups: [group],
        createdAt: now,
        updatedAt: now,
      );
      final viewCtx = ExpenseContext.view(view);

      final personalRes = TimeManagementService.resolveTargetOwnership(
        context: personalCtx,
        currentUserId: 'u1',
      );
      expect(personalRes.userId, 'u1');
      expect(personalRes.groupId, isNull);

      final groupRes = TimeManagementService.resolveTargetOwnership(
        context: groupCtx,
        currentUserId: 'u1',
      );
      expect(groupRes.userId, isNull);
      expect(groupRes.groupId, 'grp-1');

      // View context without explicit target MUST throw
      expect(
        () => TimeManagementService.resolveTargetOwnership(
          context: viewCtx,
          currentUserId: 'u1',
        ),
        throwsStateError,
      );

      // View context with explicit group target succeeds
      final viewGroupRes = TimeManagementService.resolveTargetOwnership(
        context: viewCtx,
        currentUserId: 'u1',
        explicitGroupId: 'grp-1',
      );
      expect(viewGroupRes.userId, isNull);
      expect(viewGroupRes.groupId, 'grp-1');

      // View context with explicit personal target succeeds
      final viewPersonalRes = TimeManagementService.resolveTargetOwnership(
        context: viewCtx,
        currentUserId: 'u1',
        explicitUserId: 'u1',
      );
      expect(viewPersonalRes.userId, 'u1');
      expect(viewPersonalRes.groupId, isNull);
    });
  });

  group('TimePoll & LinkedScenarioExpense models (M1)', () {
    test('TimePollOption round-trips label and timestamps', () {
      final now = DateTime.utc(2026, 12, 5, 20, 0);
      final map = {
        'id': 'opt-1',
        'poll_id': 'poll-1',
        'proposed_start_time': now.toIso8601String(),
        'proposed_end_time': null,
        'label': 'Sushi in centro',
        'created_at': now.toIso8601String(),
      };

      final opt = TimePollOption.fromMap(map);
      expect(opt.label, 'Sushi in centro');
      expect(opt.toMap()['label'], 'Sushi in centro');
    });

    test('TimePollWithOptions calculates vote counts and leadingOption', () {
      final now = DateTime.utc(2026, 12, 5, 20, 0);
      final poll = TimePoll(
        id: 'p1',
        documentId: 'd1',
        title: 'Dove andiamo?',
        createdAt: now,
        updatedAt: now,
      );
      final optA = TimePollOption(
        id: 'a',
        pollId: 'p1',
        proposedStartTime: now,
        label: 'Sushi',
        createdAt: now,
      );
      final optB = TimePollOption(
        id: 'b',
        pollId: 'p1',
        proposedStartTime: now.add(const Duration(hours: 1)),
        label: 'Pub',
        createdAt: now,
      );

      final bundle = TimePollWithOptions(
        poll: poll,
        options: [optA, optB],
        votesByOptionId: {
          'a': [TimePollVote(optionId: 'a', userId: 'u1', createdAt: now)],
          'b': [
            TimePollVote(optionId: 'b', userId: 'u1', createdAt: now),
            TimePollVote(optionId: 'b', userId: 'u2', createdAt: now),
          ],
        },
      );

      expect(bundle.totalVotes, 3);
      expect(bundle.voteCountFor('a'), 1);
      expect(bundle.voteCountFor('b'), 2);
      expect(bundle.hasUserVoted('b', 'u2'), isTrue);
      expect(bundle.hasUserVoted('a', 'u2'), isFalse);
      expect(bundle.leadingOption?.id, 'b');
    });

    test('LinkedScenarioExpense parses money_flow and description safely', () {
      final exp = LinkedScenarioExpense.fromMap({
        'id': 42,
        'description': 'Volo A/R',
        'money_flow': -129.5,
        'date': '2026-12-03T10:00:00Z',
        'type': 'Viaggi',
      });

      expect(exp.id, '42');
      expect(exp.description, 'Volo A/R');
      expect(exp.amount, -129.5);
      expect(exp.category, 'Viaggi');
    });
  });

  group('RoutineCompletion & Streak calculation (M2)', () {
    test('RoutineCompletion round-trips map and formats dateKey', () {
      final completion = RoutineCompletion.fromMap({
        'id': 'c1',
        'routine_template_id': 'r1',
        'user_id': 'u1',
        'completed_date': '2026-12-04',
        'created_at': '2026-12-04T08:00:00Z',
      });

      expect(completion.dateKey, '2026-12-04');
      expect(completion.toMap()['completed_date'], '2026-12-04');
    });

    test('lastSevenDays returns 7 consecutive calendar days ending today', () {
      final days = RoutineCompletion.lastSevenDays(DateTime(2026, 12, 4, 15, 30));
      expect(days.length, 7);
      expect(TimeManagementService.formatDateOnly(days.first), '2026-11-28');
      expect(TimeManagementService.formatDateOnly(days.last), '2026-12-04');
    });

    test('calculateConsecutiveStreak handles today, yesterday-active, gaps, and empty', () {
      final ref = DateTime(2026, 12, 4);

      expect(RoutineCompletion.calculateConsecutiveStreak({}, ref), 0);

      // Completed today + 2 prior days -> 3
      expect(
        RoutineCompletion.calculateConsecutiveStreak(
          {'2026-12-04', '2026-12-03', '2026-12-02', '2026-11-30'},
          ref,
        ),
        3,
      );

      // Not yet completed today, but yesterday + day before -> active streak of 2
      expect(
        RoutineCompletion.calculateConsecutiveStreak(
          {'2026-12-03', '2026-12-02'},
          ref,
        ),
        2,
      );

      // Gap yesterday and today -> 0
      expect(
        RoutineCompletion.calculateConsecutiveStreak(
          {'2026-12-02', '2026-12-01'},
          ref,
        ),
        0,
      );
    });
  });
}
