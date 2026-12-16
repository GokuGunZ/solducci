import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';
import 'package:solducci/features/time_management/services/alarm_platform.dart';
import 'package:solducci/features/time_management/views/alarm_ringing_screen.dart';
import 'package:solducci/features/time_management/views/alarm_settings_view.dart';
import 'package:solducci/features/time_management/widgets/active_alarm_banner.dart';

class MockAlarmPlatform extends Mock implements AlarmPlatform {}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('it_IT', null);
    registerFallbackValue(const AlarmSoundSettings());
  });

  group('ringing page', () {
    late List<MethodCall> calls;

    Future<void> open(WidgetTester tester) async {
      calls = [];
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        AlarmRingingScreen.channel,
        (call) async {
          calls.add(call);
          return call.method == 'getRinging'
              ? {'title': 'Palestra', 'label': 'Prepara borsa', 'snoozeMinutes': 10}
              : null;
        },
      );
      await tester.pumpWidget(const AlarmRingingApp());
      await tester.pump();
      await tester.pump();
    }

    testWidgets('shows the time and what is ringing, then stops', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('alarm_time')), findsOneWidget);
      expect(find.text('Palestra'), findsOneWidget);
      expect(find.text('Prepara borsa'), findsOneWidget);

      await tester.tap(find.byKey(const Key('alarm_dismiss_btn')));
      await tester.pump();
      expect(calls.last.method, 'dismiss');
    });

    testWidgets('snoozes for the chosen minutes, once', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('alarm_snooze_more')));
      await tester.pump();
      await tester.tap(find.text('Posticipa 15 min'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('alarm_dismiss_btn')));

      final answers = calls.where((c) => c.method != 'getRinging').toList();
      expect(answers.single.method, 'snooze');
      expect(answers.single.arguments, 15);
    });
  });

  group('settings', () {
    late MockAlarmPlatform platform;

    Future<void> open(WidgetTester tester, AlarmSoundSettings settings) async {
      tester.view.physicalSize = const Size(500, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      platform = MockAlarmPlatform();
      when(platform.getSettings).thenAnswer((_) async => settings);
      when(() => platform.saveSettings(any()))
          .thenAnswer((i) async => i.positionalArguments.first as AlarmSoundSettings);
      await tester.pumpWidget(MaterialApp(home: AlarmSettingsView(platform: platform)));
      await tester.pumpAndSettle();
    }

    testWidgets('changes the alarm type and hides sound options', (tester) async {
      await open(tester, const AlarmSoundSettings());
      expect(find.byKey(const Key('alarm_sound_tile')), findsOneWidget);
      expect(find.text('Permessi mancanti'), findsNothing);

      await tester.tap(find.byKey(const Key('alarm_mode_vibrate')));
      await tester.pumpAndSettle();

      final saved = verify(() => platform.saveSettings(captureAny())).captured.single;
      expect((saved as AlarmSoundSettings).mode, 'vibrate');
      expect(find.byKey(const Key('alarm_sound_tile')), findsNothing);
    });

    testWidgets('points out missing permissions', (tester) async {
      await open(tester, const AlarmSoundSettings(canFullScreen: false, canOverlay: false));
      when(() => platform.openPermission(any())).thenAnswer((_) async {});

      await tester.tap(find.text('Consenti lo schermo intero'));
      verify(() => platform.openPermission('fullScreen')).called(1);
      await tester.tap(find.byKey(const Key('alarm_overlay_tile')));
      verify(() => platform.openPermission('overlay')).called(1);
    });
  });

  group('active alarm banner', () {
    const channel = MethodChannel('com.gokugunz.solducci/alarms');

    testWidgets(
      'is hidden when nothing is ringing',
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      (tester) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (call) async => null,
        );
        addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

        await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ActiveAlarmBanner())));
        await tester.pump();
        expect(find.byKey(const Key('active_alarm_banner')), findsNothing);
      },
    );

    testWidgets(
      'shows ringing alarm and forwards open, snooze and dismiss',
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      (tester) async {
        final calls = <MethodCall>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (call) async {
            calls.add(call);
            if (call.method == 'getRinging') {
              return {'title': 'Sveglia notte', 'label': 'Alzati', 'snoozeMinutes': 5};
            }
            return null;
          },
        );
        addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

        await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ActiveAlarmBanner())));
        await tester.pump();

        expect(find.byKey(const Key('active_alarm_banner')), findsOneWidget);
        expect(find.text('Sveglia in corso: Sveglia notte'), findsOneWidget);
        expect(find.text('Alzati'), findsOneWidget);
        expect(find.text('Posticipa 5 min'), findsOneWidget);

        await tester.tap(find.byKey(const Key('active_alarm_snooze')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('active_alarm_dismiss')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('active_alarm_banner')));
        await tester.pump();

        expect(
          calls.where((c) => c.method != 'getRinging').map((c) => c.method).toList(),
          ['snoozeRinging', 'dismissRinging', 'openRinging'],
        );
      },
    );
  });
}
