import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/time_management/widgets/scenario_responders_sheets.dart';
import 'package:solducci/models/time_scenario.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final now = DateTime(2026, 12, 12, 20);

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('it_IT', null);
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key-placeholder',
    );
  });

  TimeScenarioParticipant participant(String userId, String status) =>
      TimeScenarioParticipant(
        timeScenarioId: 's1',
        userId: userId,
        rsvpStatus: status,
        createdAt: now,
        updatedAt: now,
      );

  TimePollOption option(String id, {String? label}) => TimePollOption(
        id: id,
        pollId: 'p1',
        proposedStartTime: now,
        label: label,
        createdAt: now,
      );

  test('pollVoteSections lists labelled proposals first, then time-only slots', () {
    final bundle = TimePollWithOptions(
      poll: TimePoll(id: 'p1', documentId: 'd1', title: 'Quando?', createdAt: now, updatedAt: now),
      options: [option('t1'), option('a', label: 'Navigli'), option('t2'), option('b', label: 'Brera')],
      votesByOptionId: const {},
    );

    final sections = pollVoteSections(bundle);

    expect(sections.map((s) => s.title).toList(),
        ['Proposta 1', 'Proposta 2', 'Orario 1', 'Orario 2']);
    expect(sections.map((s) => s.option.id).toList(), ['a', 'b', 't1', 't2']);
  });

  testWidgets('RSVP responders sheet switches answer via chips', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RsvpRespondersSheet(
          participants: [
            participant('u-yes', 'attending'),
            participant('u-maybe', 'maybe'),
            participant('u-no', 'declined'),
          ],
        ),
      ),
    ));
    await tester.pump();

    expect(find.text('Confermati · 1'), findsOneWidget);
    expect(find.byKey(const Key('responder_u-yes')), findsOneWidget);

    await tester.tap(find.byKey(const Key('rsvp_tab_declined')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('responder_u-no')), findsOneWidget);
    expect(find.byKey(const Key('responder_u-yes')), findsNothing);
  });

  testWidgets('Poll votes sheet groups voters under each proposal', (tester) async {
    final bundle = TimePollWithOptions(
      poll: TimePoll(id: 'p1', documentId: 'd1', title: 'Quando?', createdAt: now, updatedAt: now),
      options: [option('a', label: 'Navigli'), option('t1')],
      votesByOptionId: {
        'a': [TimePollVote(optionId: 'a', userId: 'u1', createdAt: now)],
      },
    );

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PollVotesSheet(bundle: bundle))));
    await tester.pump();

    expect(find.text('PROPOSTA 1'), findsOneWidget);
    expect(find.text('ORARIO 1'), findsOneWidget);
    expect(find.byKey(const Key('responder_u1')), findsOneWidget);
    expect(find.text('Nessun voto'), findsOneWidget);
  });
}
