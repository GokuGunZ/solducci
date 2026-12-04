import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/time_management/views/habit_hub_view.dart';
import 'package:solducci/features/time_management/views/routine_detail_view.dart';
import 'package:solducci/models/routine.dart';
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
  });

  late MockTimeManagementService mockService;
  final refDate = DateTime(2026, 12, 4, 10, 0);

  setUp(() {
    mockService = MockTimeManagementService();
  });

  testWidgets('RoutineDetailView loads routine and saves updated name',
      (tester) async {
    final routine = RoutineTemplate(
      id: 'r1',
      userId: 'u1',
      name: 'Palestra',
      description: 'Allenamento mattina',
      isActive: true,
      createdAt: refDate,
      updatedAt: refDate,
    );
    final schedule = RoutineSchedule(
      id: 's1',
      routineTemplateId: 'r1',
      targetTime: const TimeOfDay(hour: 7, minute: 30),
      dayOfWeek: 1,
      createdAt: refDate,
      updatedAt: refDate,
    );
    final alarm = RoutineAlarm(
      id: 'a1',
      routineTemplateId: 'r1',
      offsetMinutes: -20,
      label: 'Prepara borsa',
      alarmType: 'push',
      createdAt: refDate,
      updatedAt: refDate,
    );

    when(() => mockService.getRoutineById('r1'))
        .thenAnswer((_) async => routine);
    when(() => mockService.getSchedulesForTemplate('r1'))
        .thenAnswer((_) async => [schedule]);
    when(() => mockService.getAlarmsForTemplate('r1'))
        .thenAnswer((_) async => [alarm]);
    when(
      () => mockService.updateRoutineTemplate(
        templateId: 'r1',
        name: any(named: 'name'),
        description: any(named: 'description'),
        isActive: any(named: 'isActive'),
        schedules: any(named: 'schedules'),
        alarms: any(named: 'alarms'),
      ),
    ).thenAnswer((_) async {});

    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: RoutineDetailView(routineId: 'r1', service: mockService),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Palestra'), findsOneWidget);
    expect(find.text('Prepara borsa'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('routine_name_field')),
      'Palestra Mattutina',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save_routine_btn')));
    await tester.pumpAndSettle();

    verify(
      () => mockService.updateRoutineTemplate(
        templateId: 'r1',
        name: 'Palestra Mattutina',
        description: 'Allenamento mattina',
        isActive: true,
        schedules: any(named: 'schedules'),
        alarms: any(named: 'alarms'),
      ),
    ).called(1);
  });

  testWidgets('RoutineDetailView shows fallback when routine is not found',
      (tester) async {
    when(() => mockService.getRoutineById('missing'))
        .thenAnswer((_) async => null);

    await tester.pumpWidget(
      MaterialApp(
        home: RoutineDetailView(routineId: 'missing', service: mockService),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Routine non trovata'), findsOneWidget);
  });

  testWidgets('HabitHubView shows real streak and toggles completion on tap',
      (tester) async {
    // Name length is 10 -> old mock formula would have yielded (10 % 5) + 1 = 1
    // Real completions have 2 consecutive days -> must display '2 giorni'
    final routine = RoutineTemplate(
      id: 'r-habit',
      userId: 'u1',
      name: 'Meditazion',
      isActive: true,
      createdAt: refDate,
      updatedAt: refDate,
    );
    final completions = [
      RoutineCompletion(
        id: 'c1',
        routineTemplateId: 'r-habit',
        userId: 'u1',
        completedDate: DateTime(2026, 12, 4),
        createdAt: refDate,
      ),
      RoutineCompletion(
        id: 'c2',
        routineTemplateId: 'r-habit',
        userId: 'u1',
        completedDate: DateTime(2026, 12, 3),
        createdAt: refDate,
      ),
    ];

    when(() => mockService.routinesStream)
        .thenAnswer((_) => Stream.value([routine]));
    when(() => mockService.watchRoutineCompletions('r-habit'))
        .thenAnswer((_) => Stream.value(completions));
    when(() => mockService.toggleRoutineCompletionForDate('r-habit', any()))
        .thenAnswer((_) async => false);

    await tester.pumpWidget(
      MaterialApp(
        home: HabitHubView(
          service: mockService,
          referenceDate: refDate,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2 giorni'), findsOneWidget);

    await tester.tap(find.byKey(const Key('habit_day_r-habit_2026-12-04')));
    await tester.pump();

    verify(
      () => mockService.toggleRoutineCompletionForDate('r-habit', DateTime(2026, 12, 4)),
    ).called(1);
  });
}
