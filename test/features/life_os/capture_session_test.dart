import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/external_seed_changes.dart';
import 'package:solducci/features/life_os/external_capture/main_session_host.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'external_capture_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeNative native;
  late FakeAuthServer server;
  late CaptureSession session;

  const expired = Duration(minutes: -1);

  void store(Map<String, dynamic>? value) => SharedPreferences.setMockInitialValues({
        if (value != null) config.sessionStorageKey: jsonEncode(value),
      });

  Future<String?> storedRefreshToken() async {
    final raw = (await SharedPreferences.getInstance()).getString(config.sessionStorageKey);
    return raw == null ? null : jsonDecode(raw)['refresh_token'] as String;
  }

  Matcher failsWith(CaptureSessionFailure failure) =>
      throwsA(isA<CaptureSessionException>().having((e) => e.failure, 'failure', failure));

  setUp(() {
    native = FakeNative()..install();
    server = FakeAuthServer();
    session = CaptureSession(config: config, httpClient: server.client);
  });

  group('while the app is running', () {
    test('the app provides the token, nothing is refreshed here', () async {
      store(sessionJson(refreshToken: 'rt1', validFor: expired));
      native.main = (refresh) =>
          {'who': 'main', 'status': 'signedIn', 'userId': 'user-1', if (refresh) 'token': 'T'};
      expect(await session.accessToken(), 'T');
      expect(await session.currentUserId(), 'user-1');
      expect(server.refreshes, 0);
      expect(native.calls, isNot(contains('acquire')));
    });

    test('waits for an app that is starting up', () async {
      store(sessionJson(refreshToken: 'rt1'));
      var polls = 0;
      native.main = (_) => ++polls < 3
          ? {'who': 'wait'}
          : {'who': 'main', 'status': 'signedIn', 'userId': 'user-1', 'token': 'T'};
      expect(await session.accessToken(), 'T');
    });

    test('no answer means offline, never a refresh of its own', () async {
      store(sessionJson(refreshToken: 'rt1', validFor: expired));
      native.main = (_) => {'who': 'timeout'};
      await expectLater(session.accessToken(), failsWith(CaptureSessionFailure.unavailable));
      expect(server.refreshes, 0);
      expect(await session.currentUserId(), 'user-1');
    });

    test('a signed-out app means nobody is signed in', () async {
      store(null);
      native.main = (_) => {'who': 'main', 'status': 'signedOut'};
      expect(await session.currentUserId(), isNull);
      await expectLater(session.accessToken(), failsWith(CaptureSessionFailure.signInNeeded));
    });
  });

  group('while the app is closed', () {
    test('a valid stored session needs no refresh', () async {
      store(sessionJson(refreshToken: 'rt1'));
      expect(await session.accessToken(), isNotEmpty);
      expect(server.refreshes, 0);
      expect(native.held, isFalse);
    });

    test('an expired one is refreshed once, however many requests need it', () async {
      store(sessionJson(refreshToken: 'rt1', validFor: expired));
      final tokens = await Future.wait([for (var i = 0; i < 4; i++) session.accessToken()]);
      expect(tokens.toSet(), hasLength(1));
      expect(server.refreshes, 1);
      expect(await storedRefreshToken(), 'rt2');
      expect(native.held, isFalse);
    });

    test('a result arriving after the lock was taken over is dropped', () async {
      store(sessionJson(refreshToken: 'rt1', validFor: expired));
      server.reply = () {
        native.epoch++; // the app took over
        return http.Response(jsonEncode(sessionJson(refreshToken: 'late')), 200);
      };
      await expectLater(session.accessToken(), failsWith(CaptureSessionFailure.unavailable));
      expect(await storedRefreshToken(), 'rt1');
    });

    test('offline leaves the session as it was', () async {
      store(sessionJson(refreshToken: 'rt1', validFor: expired));
      server.reply = () => throw http.ClientException('offline');
      await expectLater(session.accessToken(), failsWith(CaptureSessionFailure.unavailable));
      expect(session.lastFailure, CaptureSessionFailure.unavailable);
      expect(await storedRefreshToken(), 'rt1');
      expect(native.held, isFalse);
    }, timeout: const Timeout(Duration(seconds: 40)));

    test('a refused session asks to sign in, without signing out', () async {
      store(sessionJson(refreshToken: 'rt1', validFor: expired));
      server.reply = () => http.Response(
          jsonEncode({'code': 400, 'error_code': 'refresh_token_not_found', 'msg': 'no'}), 400);
      await expectLater(session.accessToken(), failsWith(CaptureSessionFailure.signInNeeded));
      expect(await storedRefreshToken(), 'rt1');
    });

    test('unreadable session data counts as signed out', () async {
      SharedPreferences.setMockInitialValues({config.sessionStorageKey: '{broken'});
      expect(await session.currentUserId(), isNull);
    });
  });

  group('the app side', () {
    late GoTrueClient auth;
    late MainSessionHost host;

    setUp(() {
      auth = GoTrueClient(
        url: '${config.url}/auth/v1',
        autoRefreshToken: false,
        httpClient: server.client,
        flowType: AuthFlowType.implicit,
      );
      host = MainSessionHost(auth: () => auth);
    });

    test('starts holding the lock, and registers before releasing it', () async {
      await host.initializeSession(() async {
        expect(native.held, isTrue);
        native.calls.add('initialize');
      });
      expect(native.calls, ['acquire', 'initialize', 'mainReady', 'release']);
    });

    test('a failed start is reported and leaves the lock free', () async {
      await expectLater(
          host.initializeSession(() async => throw Exception('no config')), throwsException);
      expect(native.calls, ['acquire', 'mainUnavailable', 'release']);
    });

    test('answers with its own session, refreshing it only when asked', () async {
      await host.initializeSession(() async {});
      expect(await native.send('getSession', true), {'status': 'signedOut'});

      await auth.setInitialSession(
          jsonEncode(sessionJson(refreshToken: 'rt1', validFor: expired)));
      expect(await native.send('getSession', false), {'status': 'signedIn', 'userId': 'user-1'});
      expect(server.refreshes, 0);

      final answer = await native.send('getSession', true) as Map;
      expect(answer['token'], auth.currentSession!.accessToken);
      expect(server.refreshes, 1);

      // What was captured outside is told to who shows it, and only to them
      var seeds = 0, expenses = 0, events = 0;
      void countSeeds() => seeds++;
      void countExpenses() => expenses++;
      void countEvents() => events++;
      ExternalSeedChanges.instance.addListener(countSeeds);
      ExternalSeedChanges.expenses.addListener(countExpenses);
      ExternalSeedChanges.events.addListener(countEvents);
      addTearDown(() {
        ExternalSeedChanges.instance.removeListener(countSeeds);
        ExternalSeedChanges.expenses.removeListener(countExpenses);
        ExternalSeedChanges.events.removeListener(countEvents);
      });
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await native.send('seedsChanged', 'expenses');
      expect((seeds, expenses), (0, 1));
      await native.send('seedsChanged', null);
      expect((seeds, expenses), (1, 1));
      await native.send('seedsChanged', 'events');
      expect((seeds, expenses, events), (1, 1, 1));
    });
  });

  testWidgets('seeds created outside are announced once, when the app is back', (tester) async {
    var reloads = 0;
    void count() => reloads++;
    ExternalSeedChanges.instance.addListener(count);
    addTearDown(() => ExternalSeedChanges.instance.removeListener(count));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    ExternalSeedChanges.instance.report();
    ExternalSeedChanges.instance.report();
    expect(reloads, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(reloads, 1);
  });
}
