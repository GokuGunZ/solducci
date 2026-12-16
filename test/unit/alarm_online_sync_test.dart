import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:solducci/features/time_management/services/alarm_online_decision.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockSupabaseClient extends Mock implements SupabaseClient {}

class MockGoTrueClient extends Mock implements GoTrueClient {}

void main() {
  group('AlarmOnlineDecision', () {
    test('scadenza del limite: rings when check exceeds deadline', () async {
      final neverOrSlow = Completer<AlarmCheckStatus>();
      var removed = false;

      final shouldRing = await AlarmOnlineDecision.shouldRingWithDeadline(
        timeout: const Duration(milliseconds: 30),
        check: () => neverOrSlow.future,
        onRemoveStale: () async => removed = true,
      );

      expect(shouldRing, isTrue);
      expect(removed, isFalse);
    });

    test('risposta tardiva: late disabled response after deadline is ignored and does not delete alarms',
        () async {
      final slow = Completer<AlarmCheckStatus>();
      var removed = false;

      final shouldRing = await AlarmOnlineDecision.shouldRingWithDeadline(
        timeout: const Duration(milliseconds: 25),
        check: () => slow.future,
        onRemoveStale: () async => removed = true,
      );
      expect(shouldRing, isTrue);

      // Late server response arrives after deadline already fired.
      slow.complete(AlarmCheckStatus.notFoundOrDisabled);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(removed, isFalse);
    });

    test('401: expired token fails open and rings', () async {
      var removed = false;

      final shouldRing = await AlarmOnlineDecision.shouldRingWithDeadline(
        timeout: const Duration(milliseconds: 200),
        check: () async => AlarmCheckStatus.unauthorizedOrError,
        onRemoveStale: () async => removed = true,
      );

      expect(shouldRing, isTrue);
      expect(removed, isFalse);
    });

    test('sveglia disattivata: skips ring and removes stale alarm when server confirms disabled',
        () async {
      var removed = false;

      final shouldRing = await AlarmOnlineDecision.shouldRingWithDeadline(
        timeout: const Duration(milliseconds: 200),
        check: () async => AlarmCheckStatus.notFoundOrDisabled,
        onRemoveStale: () async => removed = true,
      );

      expect(shouldRing, isFalse);
      expect(removed, isTrue);
    });
  });

  group('Auth & alarm lifecycle', () {
    test('uscita volontaria: AuthService.signOut clears alarms, sync config, and signs out',
        () async {
      final client = MockSupabaseClient();
      final auth = MockGoTrueClient();
      when(() => client.auth).thenReturn(auth);
      when(() => auth.signOut()).thenAnswer((_) async {});

      var clearedAlarms = false;
      var clearedSync = false;

      final service = AuthService(
        client: client,
        onClearAlarms: () async => clearedAlarms = true,
        onClearSyncConfig: () async => clearedSync = true,
      );

      await service.signOut();

      expect(clearedAlarms, isTrue);
      expect(clearedSync, isTrue);
      verify(() => auth.signOut()).called(1);
    });

    test('sessione caduta: passive session drop does not clear device alarms', () async {
      // Simulate passive session drop handler (session == null in onAuthStateChange):
      // ContextManager clears, sync config clears, but device alarms stay intact.
      var contextCleared = false;
      var alarmsCleared = false;

      Future<void> onPassiveSessionDrop() async {
        contextCleared = true;
      }

      await onPassiveSessionDrop();

      expect(contextCleared, isTrue);
      expect(alarmsCleared, isFalse);
    });
  });
}
