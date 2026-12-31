import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/time_management/services/routine_alarm_scheduler.dart';

void main() {
  test('a sign-out removes every kind of alarm; a resync leaves the snoozed ones', () async {
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    messenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (call) async => call.method == 'pendingNotificationRequests' ? <Object>[] : true,
    );
    final cleared = <Object?>[];
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.gokugunz.solducci/alarms'),
      (call) async {
        if (call.method == 'replace') cleared.add((call.arguments as Map)['prefix']);
        return null;
      },
    );

    await RoutineAlarmScheduler().replaceAll(const []);
    expect(cleared, ['routine:', 'clock:']);
    cleared.clear();
    await RoutineAlarmScheduler().clearDevice();
    expect(cleared, ['routine:', 'clock:', 'snooze:']);
  });
}
