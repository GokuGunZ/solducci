import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:solducci/features/time_management/models/radar_availability.dart';
import 'package:solducci/features/time_management/widgets/radar_availability_modal.dart';
import 'package:solducci/features/time_management/widgets/radar_mosaic_tile.dart';
import 'package:solducci/models/time_scenario.dart';
import 'package:solducci/service/time_management_service.dart';

class MockTimeManagementService extends Mock implements TimeManagementService {}

void main() {
  final now = DateTime.utc(2026, 12, 4, 18, 0);

  TimeScenario sampleRadarScenario() => TimeScenario(
        id: 'rad-1',
        documentId: 'doc-rad-1',
        scenarioType: 'availability',
        startDate: now,
        metadata: const {
          'title': 'Caffè · Birretta · Cena',
          'activities': ['Caffè', 'Birretta', 'Cena'],
          'timeframe_label': 'Stasera',
          'user_id': 'u-creator',
          'userName': 'Alessio',
          'activity_votes': {
            'Caffè': ['u-creator'],
            'Birretta': ['u-creator', 'u-other'],
            'Cena': ['u-creator'],
          },
          'proposed_slots': [
            {
              'id': 'initial',
              'label': 'Stasera',
              'proposed_by': 'u-creator',
              'votes': ['u-creator'],
            },
          ],
        },
        createdAt: now,
        updatedAt: now,
      );

  group('RadarAvailabilityData pure logic', () {
    test('parses multi-activity list, votes, and proposed slots', () {
      final data = RadarAvailabilityData.fromScenario(sampleRadarScenario());

      expect(data.activities, ['Caffè', 'Birretta', 'Cena']);
      expect(data.timeframeLabel, 'Stasera');
      expect(data.creatorName, 'Alessio');
      expect(data.voteCountForActivity('Birretta'), 2);
      expect(data.proposedSlots.length, 1);
      expect(data.proposedSlots.first.label, 'Stasera');
    });

    test('applyUserResponse updates activity votes and appends new proposed time slot', () {
      final data = RadarAvailabilityData.fromScenario(sampleRadarScenario());
      final updatedMeta = data.applyUserResponse(
        userId: 'u-me',
        selectedActivities: {'Caffè', 'Cena'},
        newProposedSlotLabel: '20:30',
        newSlotId: 'slot-2030',
      );

      final reparsed = RadarAvailabilityData.fromScenario(
        data.scenario.copyWith(metadata: updatedMeta),
      );

      expect(reparsed.voteCountForActivity('Caffè'), 2);
      expect(reparsed.voteCountForActivity('Birretta'), 2);
      expect(reparsed.voteCountForActivity('Cena'), 2);
      expect(reparsed.proposedSlots.length, 2);
      expect(reparsed.proposedSlots.last.label, '20:30');
      expect(reparsed.proposedSlots.last.voterIds, ['u-me']);
    });
  });

  group('RadarMosaicTile & Modal UI', () {
    testWidgets('RadarMosaicTile displays mosaic, bottom-right avatar badge, and distinct-color timeframe + name',
        (tester) async {
      final data = RadarAvailabilityData.fromScenario(sampleRadarScenario());
      bool tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RadarMosaicTile(
              data: data,
              onTap: () => tapped = true,
            ),
          ),
        ),
      );

      expect(find.byType(RadarActivityMosaic), findsOneWidget);
      expect(find.byKey(const Key('radar_avatar_rad-1')), findsOneWidget);

      final timeWidget = tester.widget<Text>(find.byKey(const Key('radar_time_rad-1')));
      final nameWidget = tester.widget<Text>(find.byKey(const Key('radar_name_rad-1')));
      expect(timeWidget.data, 'Stasera');
      expect(nameWidget.data, 'Alessio');
      expect(timeWidget.style?.color, isNot(equals(nameWidget.style?.color)));

      await tester.tap(find.byKey(const Key('radar_tile_rad-1')));
      expect(tapped, isTrue);
    });

    testWidgets('RadarAvailabilityModal lets user vote activities, propose time slot, and confirm in bottom bar',
        (tester) async {
      final mockService = MockTimeManagementService();
      final scenario = sampleRadarScenario();
      final data = RadarAvailabilityData.fromScenario(scenario);

      when(() => mockService.currentUserId).thenReturn('u-me');
      when(
        () => mockService.submitRadarResponse(
          scenario: scenario,
          selectedActivities: any(named: 'selectedActivities'),
          selectedSlotId: any(named: 'selectedSlotId'),
          newProposedSlotLabel: any(named: 'newProposedSlotLabel'),
        ),
      ).thenAnswer((_) async => scenario);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showRadarAvailabilityModal(
                  context,
                  data: data,
                  service: mockService,
                ),
                child: const Text('Apri Radar'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Apri Radar'));
      await tester.pumpAndSettle();

      expect(find.text('Possibilità proposte'), findsOneWidget);
      expect(find.text('Orari proposti'), findsOneWidget);
      expect(find.byKey(const Key('radar_modal_confirm_btn')), findsOneWidget);

      await tester.tap(find.byKey(const Key('radar_modal_act_Birretta')));
      await tester.pump();

      await tester.enterText(
        find.byKey(const Key('radar_modal_new_slot_field')),
        '19:45',
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('radar_modal_confirm_btn')));
      await tester.pumpAndSettle();

      verify(
        () => mockService.submitRadarResponse(
          scenario: scenario,
          selectedActivities: {'Birretta'},
          selectedSlotId: null,
          newProposedSlotLabel: '19:45',
        ),
      ).called(1);
    });
  });
}
