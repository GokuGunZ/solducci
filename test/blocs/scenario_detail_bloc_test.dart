import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:solducci/blocs/time_management/scenario_detail_bloc.dart';
import 'package:solducci/features/space/services/cross_space_link_service.dart';
import 'package:solducci/models/time_scenario.dart';
import 'package:solducci/service/time_management_service.dart';

class MockTimeManagementService extends Mock implements TimeManagementService {}
class MockCrossSpaceLinkService extends Mock implements CrossSpaceLinkService {}

void main() {
  late MockTimeManagementService mockService;
  late MockCrossSpaceLinkService mockCrossSpace;
  final now = DateTime.utc(2026, 12, 10, 18, 0);

  TimeScenario sampleTrip() => TimeScenario(
        id: 'trip-1',
        documentId: 'doc-trip-1',
        scenarioType: 'trip',
        startDate: now,
        endDate: now.add(const Duration(days: 3)),
        location: 'Lisbona',
        hasCountdown: true,
        metadata: const {'title': 'Weekend a Lisbona', 'ghost_pantry_enabled': true},
        createdAt: now,
        updatedAt: now,
      );

  TimeScenario sampleOuting() => TimeScenario(
        id: 'out-1',
        documentId: 'doc-out-1',
        scenarioType: 'outing',
        startDate: now,
        metadata: const {'title': 'Cena venerdì'},
        createdAt: now,
        updatedAt: now,
      );

  setUp(() {
    mockService = MockTimeManagementService();
    mockCrossSpace = MockCrossSpaceLinkService();
    when(() => mockService.currentUserId).thenReturn('u1');
    when(() => mockCrossSpace.getLinkedDocumentsForSource(any()))
        .thenAnswer((_) async => const []);
  });

  group('ScenarioDetailBloc (M1)', () {
    blocTest<ScenarioDetailBloc, ScenarioDetailState>(
      'emits ScenarioDetailNotFound when scenario does not exist',
      build: () {
        when(() => mockService.getScenarioById('missing'))
            .thenAnswer((_) async => null);
        return ScenarioDetailBloc(
          service: mockService,
          crossSpaceService: mockCrossSpace,
        );
      },
      act: (bloc) => bloc.add(const LoadScenarioDetail('missing')),
      expect: () => [
        isA<ScenarioDetailLoading>(),
        isA<ScenarioDetailNotFound>(),
      ],
    );

    blocTest<ScenarioDetailBloc, ScenarioDetailState>(
      'loads Trip with expenses and participants, and updates RSVP',
      build: () {
        final trip = sampleTrip();
        final exp = LinkedScenarioExpense(
          id: 'e1',
          description: 'Hotel',
          amount: 180.0,
          date: now,
        );
        final participants = [
          TimeScenarioParticipant(
            timeScenarioId: trip.id,
            userId: 'u1',
            rsvpStatus: 'attending',
            createdAt: now,
            updatedAt: now,
          ),
        ];

        when(() => mockService.getScenarioById(trip.id))
            .thenAnswer((_) async => trip);
        when(() => mockService.getLinkedExpenses(trip.id))
            .thenAnswer((_) async => [exp]);
        when(() => mockService.watchScenarioById(trip.id))
            .thenAnswer((_) => const Stream.empty());
        when(() => mockService.getParticipantsStream(trip.id))
            .thenAnswer((_) => Stream.value(participants));
        when(() => mockService.updateRsvp(trip.id, 'maybe'))
            .thenAnswer((_) async {});

        return ScenarioDetailBloc(
          service: mockService,
          crossSpaceService: mockCrossSpace,
        );
      },
      act: (bloc) async {
        bloc.add(const LoadScenarioDetail('trip-1'));
        await Future<void>.delayed(Duration.zero);
        bloc.add(const UpdateRsvpRequested('maybe'));
      },
      verify: (bloc) {
        verify(() => mockService.updateRsvp('trip-1', 'maybe')).called(1);
        final state = bloc.state as ScenarioDetailLoaded;
        expect(state.totalLinkedExpenses, 180.0);
        expect(state.attendingCount, 1);
      },
    );

    blocTest<ScenarioDetailBloc, ScenarioDetailState>(
      'loads Outing polls, toggles vote, and closes poll with winning option',
      build: () {
        final outing = sampleOuting();
        final poll = TimePoll(
          id: 'poll-1',
          documentId: outing.documentId,
          title: 'Dove?',
          createdAt: now,
          updatedAt: now,
        );
        final opt = TimePollOption(
          id: 'opt-1',
          pollId: 'poll-1',
          proposedStartTime: now,
          label: 'Sushi',
          createdAt: now,
        );
        final bundle = TimePollWithOptions(
          poll: poll,
          options: [opt],
          votesByOptionId: {'opt-1': const []},
        );

        when(() => mockService.getScenarioById(outing.id))
            .thenAnswer((_) async => outing);
        when(() => mockService.watchScenarioById(outing.id))
            .thenAnswer((_) => const Stream.empty());
        when(() => mockService.getParticipantsStream(outing.id))
            .thenAnswer((_) => Stream.value(const []));
        when(() => mockService.watchPollsForDocument(outing.documentId))
            .thenAnswer((_) => Stream.value([bundle]));
        when(() => mockService.togglePollVote('opt-1'))
            .thenAnswer((_) async {});
        when(
          () => mockService.closePoll(
            'poll-1',
            scenarioToUpdate: outing,
            winningOption: opt,
          ),
        ).thenAnswer((_) async {});

        return ScenarioDetailBloc(
          service: mockService,
          crossSpaceService: mockCrossSpace,
        );
      },
      act: (bloc) async {
        bloc.add(const LoadScenarioDetail('out-1'));
        await Future<void>.delayed(Duration.zero);
        bloc.add(const TogglePollVoteRequested('opt-1'));
        await Future<void>.delayed(Duration.zero);
        final loaded = bloc.state as ScenarioDetailLoaded;
        bloc.add(
          ClosePollRequested(
            pollId: 'poll-1',
            winningOption: loaded.polls.first.options.first,
          ),
        );
      },
      verify: (_) {
        verify(() => mockService.togglePollVote('opt-1')).called(1);
        verify(
          () => mockService.closePoll(
            'poll-1',
            scenarioToUpdate: any(named: 'scenarioToUpdate'),
            winningOption: any(named: 'winningOption'),
          ),
        ).called(1);
      },
    );

    blocTest<ScenarioDetailBloc, ScenarioDetailState>(
      'opens or creates Ghost Pantry document and emits openedGhostPantryDocId',
      build: () {
        final trip = sampleTrip();
        when(() => mockService.getScenarioById(trip.id))
            .thenAnswer((_) async => trip);
        when(() => mockService.getLinkedExpenses(trip.id))
            .thenAnswer((_) async => const []);
        when(() => mockService.watchScenarioById(trip.id))
            .thenAnswer((_) => const Stream.empty());
        when(() => mockService.getParticipantsStream(trip.id))
            .thenAnswer((_) => const Stream.empty());
        when(() => mockService.ensureGhostPantryDocument(trip))
            .thenAnswer((_) async => 'pantry-doc-99');

        return ScenarioDetailBloc(
          service: mockService,
          crossSpaceService: mockCrossSpace,
        );
      },
      act: (bloc) async {
        bloc.add(const LoadScenarioDetail('trip-1'));
        await Future<void>.delayed(Duration.zero);
        bloc.add(const OpenOrCreateGhostPantryRequested());
      },
      verify: (bloc) {
        final state = bloc.state as ScenarioDetailLoaded;
        expect(state.openedGhostPantryDocId, 'pantry-doc-99');
      },
    );

    blocTest<ScenarioDetailBloc, ScenarioDetailState>(
      'deletes current scenario and emits isDeleted true',
      build: () {
        final trip = sampleTrip();
        when(() => mockService.getScenarioById(trip.id))
            .thenAnswer((_) async => trip);
        when(() => mockService.getLinkedExpenses(trip.id))
            .thenAnswer((_) async => const []);
        when(() => mockService.watchScenarioById(trip.id))
            .thenAnswer((_) => const Stream.empty());
        when(() => mockService.getParticipantsStream(trip.id))
            .thenAnswer((_) => const Stream.empty());
        when(() => mockService.deleteTimeScenario(trip.id))
            .thenAnswer((_) async {});

        return ScenarioDetailBloc(
          service: mockService,
          crossSpaceService: mockCrossSpace,
        );
      },
      act: (bloc) async {
        bloc.add(const LoadScenarioDetail('trip-1'));
        await Future<void>.delayed(Duration.zero);
        bloc.add(const DeleteCurrentScenarioRequested());
      },
      verify: (bloc) {
        verify(() => mockService.deleteTimeScenario('trip-1')).called(1);
        final state = bloc.state as ScenarioDetailLoaded;
        expect(state.isDeleted, isTrue);
      },
    );

    blocTest<ScenarioDetailBloc, ScenarioDetailState>(
      'reloads linked expenses after the standard add-expense modal',
      build: () {
        final trip = sampleTrip();
        var calls = 0;
        when(() => mockService.getScenarioById(trip.id))
            .thenAnswer((_) async => trip);
        when(() => mockService.getLinkedExpenses(trip.id)).thenAnswer((_) async {
          calls++;
          return calls == 1
              ? const []
              : [
                  LinkedScenarioExpense(
                    id: 'e9',
                    description: 'Benzina',
                    amount: 60,
                    date: now,
                  ),
                ];
        });
        when(() => mockService.watchScenarioById(trip.id))
            .thenAnswer((_) => const Stream.empty());
        when(() => mockService.getParticipantsStream(trip.id))
            .thenAnswer((_) => const Stream.empty());

        return ScenarioDetailBloc(
          service: mockService,
          crossSpaceService: mockCrossSpace,
        );
      },
      act: (bloc) async {
        bloc.add(const LoadScenarioDetail('trip-1'));
        await Future<void>.delayed(Duration.zero);
        bloc.add(const RefreshLinkedExpensesRequested());
      },
      verify: (bloc) {
        final state = bloc.state as ScenarioDetailLoaded;
        expect(state.linkedExpenses.map((e) => e.id), ['e9']);
      },
    );
  });
}
