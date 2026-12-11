import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/blocs/time_management/focus_timer_cubit.dart';
import 'package:solducci/features/time_management/views/focus_hub_view.dart';
import 'package:solducci/models/focus_session.dart';
import 'package:solducci/service/time_management_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockTimeManagementService extends Mock implements TimeManagementService {}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key-placeholder',
    );
    await initializeDateFormatting('it_IT', null);
  });

  late MockTimeManagementService mockService;

  setUp(() {
    mockService = MockTimeManagementService();
  });

  group('FocusSession & FocusTimerCubit (M3)', () {
    test('FocusSession parses map and formats toInsertMap', () {
      final now = DateTime.utc(2026, 12, 4, 14, 0);
      final session = FocusSession.fromMap({
        'id': 'fs-1',
        'user_id': 'u1',
        'label': 'Deep Work',
        'planned_minutes': 25,
        'actual_seconds': 1500,
        'status': 'completed',
        'started_at': now.subtract(const Duration(minutes: 25)).toIso8601String(),
        'completed_at': now.toIso8601String(),
      });

      expect(session.actualMinutes, 25);
      expect(session.isCompleted, isTrue);
      expect(session.toInsertMap()['label'], 'Deep Work');
    });

    blocTest<FocusTimerCubit, FocusTimerState>(
      'selects preset, starts, ticks down, pauses, and resets cleanly',
      build: () => FocusTimerCubit(service: mockService),
      act: (cubit) async {
        cubit.selectPresetMinutes(15);
        cubit.updateLabel('Studio');
        cubit.start();
        await cubit.tick();
        cubit.pause();
        await cubit.reset();
      },
      verify: (cubit) {
        expect(cubit.state.plannedMinutes, 15);
        expect(cubit.state.remainingSeconds, 15 * 60);
        expect(cubit.state.status, FocusTimerStatus.idle);
        expect(cubit.state.formattedTime, '15:00');
      },
    );

    blocTest<FocusTimerCubit, FocusTimerState>(
      'persists completed session when completeNow is triggered',
      build: () {
        final now = DateTime.now();
        final saved = FocusSession(
          id: 'fs-saved',
          userId: 'u1',
          label: 'Coding',
          plannedMinutes: 25,
          actualSeconds: 600,
          status: 'completed',
          startedAt: now.subtract(const Duration(minutes: 10)),
          completedAt: now,
          createdAt: now,
        );
        when(
          () => mockService.recordFocusSession(
            label: any(named: 'label'),
            plannedMinutes: any(named: 'plannedMinutes'),
            actualSeconds: any(named: 'actualSeconds'),
            startedAt: any(named: 'startedAt'),
            status: 'completed',
          ),
        ).thenAnswer((_) async => saved);

        return FocusTimerCubit(service: mockService);
      },
      act: (cubit) async {
        cubit.updateLabel('Coding');
        cubit.start();
        await cubit.tick();
        cubit.pause();
        await cubit.completeNow();
      },
      verify: (cubit) {
        expect(cubit.state.status, FocusTimerStatus.completed);
        expect(cubit.state.lastSavedSession?.id, 'fs-saved');
        expect(cubit.state.recentSessions.length, 1);
      },
    );
  });

  testWidgets('FocusHubView switches preset, starts and pauses timer',
      (tester) async {
    final cubit = FocusTimerCubit(service: mockService);
    addTearDown(cubit.close);

    await tester.pumpWidget(
      MaterialApp(
        home: FocusHubView(cubit: cubit),
      ),
    );

    expect(find.text('25:00'), findsOneWidget);

    await tester.tap(find.byKey(const Key('focus_preset_50')));
    await tester.pump();
    expect(find.text('50:00'), findsOneWidget);

    await tester.tap(find.byKey(const Key('focus_primary_btn')));
    await tester.pump();
    expect(find.text('PAUSA'), findsOneWidget);
    expect(find.text('IN FOCUS'), findsOneWidget);

    await tester.tap(find.byKey(const Key('focus_primary_btn')));
    await tester.pump();
    expect(find.text('RIPRENDI'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('focus_complete_now_btn')),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const Key('focus_complete_now_btn')), findsOneWidget);
  });
}
