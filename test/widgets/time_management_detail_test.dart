import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/blocs/time_management/scenario_detail_bloc.dart';
import 'package:solducci/features/time_management/views/event_detail_view.dart';
import 'package:solducci/features/time_management/views/outing_detail_view.dart';
import 'package:solducci/features/time_management/views/trip_detail_view.dart';
import 'package:solducci/models/time_scenario.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockScenarioDetailBloc
    extends MockBloc<ScenarioDetailEvent, ScenarioDetailState>
    implements ScenarioDetailBloc {}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key-placeholder',
    );
    await initializeDateFormatting('it_IT', null);
    registerFallbackValue(const UpdateRsvpRequested('attending'));
    registerFallbackValue(const TogglePollVoteRequested('opt-1'));
    registerFallbackValue(
      UpdateScenarioRequested(
        TimeScenario(
          id: 'fallback',
          documentId: 'doc-fallback',
          scenarioType: 'event',
          startDate: DateTime(2026, 12, 1),
          createdAt: DateTime(2026, 12, 1),
          updatedAt: DateTime(2026, 12, 1),
        ),
      ),
    );
  });

  final now = DateTime.utc(2026, 12, 20, 19, 0);

  testWidgets('TripDetailView renders live RSVP, expenses, Ghost Pantry and zero placeholder copy',
      (tester) async {
    final bloc = MockScenarioDetailBloc();
    final trip = TimeScenario(
      id: 'trip-1',
      documentId: 'doc-1',
      scenarioType: 'trip',
      startDate: now,
      location: 'Roma',
      hasCountdown: true,
      metadata: const {'title': 'Capodanno a Roma'},
      createdAt: now,
      updatedAt: now,
    );

    whenListen(
      bloc,
      const Stream<ScenarioDetailState>.empty(),
      initialState: ScenarioDetailLoaded(
        scenario: trip,
        currentUserId: 'u1',
        participants: [
          TimeScenarioParticipant(
            timeScenarioId: trip.id,
            userId: 'u1',
            rsvpStatus: 'maybe',
            createdAt: now,
            updatedAt: now,
          ),
        ],
        linkedExpenses: [
          LinkedScenarioExpense(
            id: 'e1',
            description: 'Treno',
            amount: 75.0,
            date: now,
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: TripDetailView(scenarioId: trip.id, bloc: bloc),
      ),
    );

    expect(find.text('Capodanno a Roma'), findsWidgets);
    expect(find.text('Roma'), findsOneWidget);
    expect(find.text('Treno'), findsOneWidget);
    expect(find.textContaining('Qui andranno'), findsNothing);
    expect(find.textContaining('Qui vivrà'), findsNothing);

    await tester.tap(find.byKey(const Key('rsvp_btn_attending')));
    await tester.pump();
    verify(() => bloc.add(const UpdateRsvpRequested('attending'))).called(1);

    // Open edit sheet via AppBar edit icon and save updated title
    await tester.tap(find.byKey(const Key('edit_scenario_appbar_btn')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('edit_scenario_title_field')),
      'Capodanno a Firenze',
    );
    await tester.tap(find.byKey(const Key('edit_scenario_save_btn')));
    await tester.pumpAndSettle();
    verify(() => bloc.add(any(that: isA<UpdateScenarioRequested>()))).called(1);
  });

  testWidgets('EventDetailView renders graceful fallback when scenario is not found',
      (tester) async {
    final bloc = MockScenarioDetailBloc();
    whenListen(
      bloc,
      const Stream<ScenarioDetailState>.empty(),
      initialState: ScenarioDetailNotFound(),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: EventDetailView(scenarioId: 'missing', bloc: bloc),
      ),
    );

    expect(find.text('Scenario non trovato'), findsOneWidget);
    expect(find.text('Torna indietro'), findsOneWidget);
  });

  testWidgets('OutingDetailView renders interactive Time Polling and respects closed state',
      (tester) async {
    final bloc = MockScenarioDetailBloc();
    final outing = TimeScenario(
      id: 'out-1',
      documentId: 'doc-out-1',
      scenarioType: 'outing',
      startDate: now,
      metadata: const {'title': 'Aperitivo'},
      createdAt: now,
      updatedAt: now,
    );
    final openPoll = TimePollWithOptions(
      poll: TimePoll(
        id: 'p-open',
        documentId: outing.documentId,
        title: 'Dove ci vediamo?',
        isClosed: false,
        createdAt: now,
        updatedAt: now,
      ),
      options: [
        TimePollOption(
          id: 'opt-open',
          pollId: 'p-open',
          proposedStartTime: now,
          label: 'Navigli',
          createdAt: now,
        ),
      ],
      votesByOptionId: {'opt-open': const []},
    );
    final closedPoll = TimePollWithOptions(
      poll: TimePoll(
        id: 'p-closed',
        documentId: outing.documentId,
        title: 'Orario',
        isClosed: true,
        createdAt: now,
        updatedAt: now,
      ),
      options: [
        TimePollOption(
          id: 'opt-closed',
          pollId: 'p-closed',
          proposedStartTime: now,
          label: '20:30',
          createdAt: now,
        ),
      ],
      votesByOptionId: {
        'opt-closed': [
          TimePollVote(optionId: 'opt-closed', userId: 'u1', createdAt: now),
        ],
      },
    );

    whenListen(
      bloc,
      const Stream<ScenarioDetailState>.empty(),
      initialState: ScenarioDetailLoaded(
        scenario: outing,
        currentUserId: 'u1',
        polls: [openPoll, closedPoll],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: OutingDetailView(scenarioId: outing.id, bloc: bloc),
      ),
    );

    expect(find.text('APERTO'), findsOneWidget);
    expect(find.text('CHIUSO'), findsOneWidget);

    await tester.tap(find.byKey(const Key('poll_opt_opt-open')));
    await tester.pump();
    verify(() => bloc.add(const TogglePollVoteRequested('opt-open'))).called(1);

    await tester.tap(find.byKey(const Key('poll_opt_opt-closed')));
    await tester.pump();
    verifyNever(() => bloc.add(const TogglePollVoteRequested('opt-closed')));
  });
}
