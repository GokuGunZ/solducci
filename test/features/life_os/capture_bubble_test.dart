import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/external_capture/capture_bubble_view.dart';
import 'package:solducci/features/life_os/external_capture/main_session_host.dart';

import 'external_capture_fakes.dart';

void main() {
  late FakeNative native;

  setUp(() => native = FakeNative());

  Future<void> show(WidgetTester tester) async {
    native.install();
    await tester.pumpWidget(const MaterialApp(home: CaptureBubbleView()));
    await tester.pumpAndSettle();
  }

  Future<void> backFromAndroidSettings(WidgetTester tester) async {
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  }

  bool isOn(WidgetTester tester) => tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value;

  final android = TargetPlatformVariant.only(TargetPlatform.android);

  testWidgets('is off until the user switches it on', variant: android, (tester) async {
    native.bubble = {'supported': true, 'enabled': false, 'permitted': true};
    await show(tester);
    expect(isOn(tester), isFalse);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(isOn(tester), isTrue);
    expect(native.calls, isNot(contains('openOverlaySettings')));
  });

  testWidgets('asks for the permission first, then switches itself on', variant: android,
      (tester) async {
    await show(tester);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(native.calls, contains('openOverlaySettings'));
    expect(native.calls, isNot(contains('setBubbleEnabled')));

    native.bubble = {...native.bubble, 'permitted': true};
    await backFromAndroidSettings(tester);
    expect(isOn(tester), isTrue);
  });

  testWidgets('explains how to unblock a permission that was not granted', variant: android,
      (tester) async {
    await show(tester);
    expect(find.text('Informazioni app'), findsNothing);
    await tester.tap(find.byType(SwitchListTile));
    await backFromAndroidSettings(tester);
    expect(isOn(tester), isFalse);
    expect(native.calls, isNot(contains('setBubbleEnabled')));
    await tester.tap(find.text('Informazioni app'));
    expect(native.calls, contains('openAppInfo'));

    // Granted later for another reason: nothing was asked this time.
    native.bubble = {...native.bubble, 'permitted': true};
    await backFromAndroidSettings(tester);
    expect(isOn(tester), isFalse);
  });

  testWidgets('says when the permission was revoked', variant: android, (tester) async {
    native.bubble = {'supported': true, 'enabled': true, 'permitted': false};
    await show(tester);
    expect(isOn(tester), isFalse);
    expect(find.textContaining('è stato tolto'), findsOneWidget);
  });

  testWidgets('follows the bubble when it is dropped on the X', variant: android, (tester) async {
    native.bubble = {'supported': true, 'enabled': true, 'permitted': true};
    await show(tester);
    expect(isOn(tester), isTrue);
    native.bubble = {...native.bubble, 'enabled': false};
    MainSessionHost.bubbleChanges.value++;
    await tester.pumpAndSettle();
    expect(isOn(tester), isFalse);
  });

  testWidgets('cannot be switched on where it does not exist',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS), (tester) async {
    await show(tester);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged, isNull);
    expect(native.calls, isEmpty);
  });
}
