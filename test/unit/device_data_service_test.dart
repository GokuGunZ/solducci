import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/service/account_deletion_service.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:solducci/service/device_data_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockAuthService extends Mock implements AuthService {}

class _MockClient extends Mock implements SupabaseClient {}

class _MockAuth extends Mock implements GoTrueClient {}

const _sessionKey = 'sb-x-auth-token';

void main() {
  late _MockAuthService authService;
  late _MockAuth auth;
  late DeviceDataService service;
  late Directory folder;
  late int restarts;
  late int alarmsCleared;
  Object? alarmError;

  void signedInAs(String? id) {
    final user = id == null
        ? null
        : User(id: id, appMetadata: {}, userMetadata: {}, aud: '', createdAt: '2026-01-01');
    when(() => auth.currentUser).thenReturn(user);
    when(() => auth.currentSession).thenReturn(
        user == null ? null : Session(accessToken: 'a.b.c', tokenType: 'bearer', user: user));
  }

  Future<SharedPreferences> prefs() => SharedPreferences.getInstance();

  /// As a new process would find the device.
  Future<void> start() async {
    DeviceDataService.forgetOwner();
    await service.settle();
  }

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('device_data');
    Hive.init(folder.path);
    for (final name in AccountDeletionService.boxNames) {
      final box = await Hive.openBox<dynamic>(name);
      await box.put('k', 'anna');
      await box.close();
    }
    SharedPreferences.setMockInitialValues({
      _sessionKey: 'session',
      'expense_views': 'views',
      'solducci_csv_staging_transactions_v1': 'csv',
      'task_custom_order_7': 'order',
      'bento_cache_v1_x': 'cache',
      'last_context': 'context',
      'a_key_nobody_classified': 'x',
    });
    DeviceDataService.forgetOwner();
    restarts = 0;
    alarmsCleared = 0;
    alarmError = null;
    auth = _MockAuth();
    authService = _MockAuthService();
    final client = _MockClient();
    when(() => client.auth).thenReturn(auth);
    when(() => authService.signOut()).thenAnswer((_) async => signedInAs(null));
    service = DeviceDataService(
      authService: authService,
      client: client,
      clearAlarms: () async {
        alarmsCleared++;
        if (alarmError != null) throw alarmError!;
      },
      initHive: () async {},
      restart: () async => restarts++,
      sessionKey: () async => _sessionKey,
    );
    signedInAs('anna');
  });

  tearDown(() async {
    await Hive.close();
    await folder.delete(recursive: true);
  });

  Future<Set<String>> boxesLeft() async => {
        for (final name in AccountDeletionService.boxNames)
          if (await Hive.boxExists(name)) name,
      };

  test('an update from an earlier version loses nothing', () async {
    final before = (await prefs()).getKeys();
    await start();
    expect((await prefs()).getKeys(), {...before, DeviceDataService.ownerKey});
    expect(await boxesLeft(), AccountDeletionService.boxNames.toSet());
    expect(alarmsCleared, 0);
  });

  test('a sign-out keeps only what exists on this device alone', () async {
    await start();
    await service.signOut();
    expect(restarts, 1);
    verify(() => authService.signOut()).called(1);

    await start();
    expect((await prefs()).getKeys(), {
      'expense_views',
      'solducci_csv_staging_transactions_v1',
      'task_custom_order_7',
      DeviceDataService.ownerKey,
    });
    expect(await boxesLeft(), DeviceDataService.keptBoxes);
    expect(alarmsCleared, 1);

    signedInAs('anna');
    expect(await service.claimAfterSignIn(), isFalse);
    expect((await prefs()).getString('expense_views'), 'views');
    expect(restarts, 1);
  });

  test('another account finds nothing, after one restart', () async {
    await start();
    await service.signOut();
    await start();

    signedInAs('bruno');
    expect(DeviceDataService.isForeign('bruno'), isTrue);
    expect(await service.claimAfterSignIn(), isTrue);
    expect(restarts, 2);

    await start();
    expect((await prefs()).getKeys(), {DeviceDataService.ownerKey});
    expect((await prefs()).getString(DeviceDataService.ownerKey), 'bruno');
    expect(await boxesLeft(), isEmpty);
    expect(DeviceDataService.isForeign('bruno'), isFalse);
    expect(await service.claimAfterSignIn(), isFalse);
    expect(restarts, 2);
  });

  test('the same after a session that expired by itself; the new session stays', () async {
    await start();
    signedInAs(null);
    await start();
    expect(alarmsCleared, 0, reason: 'an expired session must not silence the alarms');
    expect((await prefs()).getString('bento_cache_v1_x'), 'cache');

    signedInAs('bruno');
    await start();
    expect((await prefs()).getKeys(), {_sessionKey, DeviceDataService.ownerKey});
    expect(await boxesLeft(), isEmpty);
    expect(alarmsCleared, 1);
  });

  test('a server that fails or does not answer does not stop the sign-out', () async {
    when(() => authService.signOut()).thenAnswer((_) async {
      signedInAs(null);
      throw const SocketException('offline');
    });
    await service.signOut();
    expect(restarts, 1);

    signedInAs('anna');
    when(() => authService.signOut()).thenAnswer((_) {
      signedInAs(null);
      return Completer<void>().future;
    });
    await service.signOut();
    expect(restarts, 2);
  });

  test('closed before the session was removed: the next start signs out', () async {
    (await prefs()).setBool(DeviceDataService.signOutKey, true);
    await start();
    verify(() => authService.signOut()).called(1);
    expect((await prefs()).containsKey(_sessionKey), isFalse);
    expect((await prefs()).containsKey(DeviceDataService.signOutKey), isFalse);
  });

  group('a cleanup that fails', () {
    test('is tried again', () async {
      await start();
      await service.signOut();
      alarmError = Exception('x');
      await start();
      expect((await prefs()).getBool(DeviceDataService.signOutKey), isTrue);
      alarmError = null;
      await start();
      expect((await prefs()).containsKey(DeviceDataService.signOutKey), isFalse);
    });

    test('does not sign out who came back meanwhile', () async {
      await start();
      await service.signOut();
      alarmError = Exception('x');
      await start();
      signedInAs('anna');
      await service.claimAfterSignIn();
      clearInteractions(authService);
      await start();
      verifyNever(() => authService.signOut());
    });

    test('leaves the data to its owner, not to the new account', () async {
      await start();
      signedInAs('bruno');
      alarmError = Exception('x');
      await start();
      expect((await prefs()).getString(DeviceDataService.ownerKey), 'anna');
      expect(DeviceDataService.isForeign('bruno'), isTrue);
    });
  });

  test('a pending sign-out does not sign out another account', () async {
    await start();
    await service.signOut();
    signedInAs('bruno');
    clearInteractions(authService);
    await start();
    verifyNever(() => authService.signOut());
    expect((await prefs()).getKeys(), {_sessionKey, DeviceDataService.ownerKey});
  });

  test('a first sign-in takes the device without a restart', () async {
    signedInAs(null);
    await start();
    signedInAs('anna');
    expect(await service.claimAfterSignIn(), isFalse);
    expect(restarts, 0);
    expect((await prefs()).getString(DeviceDataService.ownerKey), 'anna');
  });

  group('unsent captures', () {
    Future<bool> check(String content) async {
      SharedPreferences.setMockInitialValues({'life_os_fixed_capture': content});
      return service.hasUnsentCaptures();
    }

    test('are found, unless they are of another user', () async {
      String flows(String user) =>
          '{"version":1,"user_id":"$user","draft":null,"flows":{"s":{"a":1}}}';
      expect(await check(flows('anna')), isTrue);
      expect(await check(flows('bruno')), isFalse);
    });
  });

  test('every key and box of the app is either kept on purpose or deleted on purpose', () {
    // Copies of the server, unsent captures and the like: gone with a sign-out.
    const deletedKeys = {
      'account_deletion_pending', 'last_context', 'feedback_trail', //
      'life_os_external_capture', 'life_os_fixed_capture', 'life_os_role_packs_',
      'bento_cache_v1_', DeviceDataService.ownerKey, DeviceDataService.signOutKey,
    };
    const deletedBoxes = {
      'expenses_cache', 'expenses_cache_metadata', 'groups_cache', //
      'groups_cache_metadata', 'profiles_cache', 'profiles_cache_metadata',
      'investment_portfolios_box', 'investment_assets_box',
    };
    expect({...deletedBoxes, ...DeviceDataService.keptBoxes},
        AccountDeletionService.boxNames.toSet());

    final found = <String>{};
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      final code = file.readAsStringSync();
      if (!code.contains('SharedPreferences')) continue;
      for (final pattern in [
        // Constants, constructor initializers, then names written in the call
        RegExp(r"\w*(?:[kK]ey|Prefix)\w*\s*=\s*'([\w:.-]+)'"),
        RegExp(r"""(?:get|set)(?:String|StringList|Bool|Int|Double)\(\s*'([\w:.-]+)"""),
        RegExp(r"return '(habit_done_)"),
      ]) {
        found.addAll(pattern.allMatches(code).map((m) => m[1]!));
      }
    }
    final known = {
      ...deletedKeys,
      ...DeviceDataService.keptKeys,
      ...DeviceDataService.keptPrefixes,
    };
    expect(found.difference(known), isEmpty, reason: 'add them to keptKeys, or here');
    expect(known.difference(found), isEmpty, reason: 'no longer in the app');
  });
}
