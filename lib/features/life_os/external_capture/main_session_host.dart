import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/feedback/feedback_origin.dart';
import 'package:solducci/features/life_os/external_capture/capture_bridge.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/features/life_os/external_capture/external_seed_changes.dart';
import 'package:solducci/features/life_os/external_capture/fixed_infinity.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The app's side of the session shared with the capture window.
///
/// While the app is alive it is the only one that refreshes the session: the
/// refresh token rotates, and two independent refreshers sign the user out.
class MainSessionHost {
  /// Longer than [CaptureSession.refreshTimeout], so that in practice the app
  /// never overtakes a refresh that may still succeed.
  static const maxLockWait = Duration(seconds: 12);

  /// Notified when the bubble is switched off outside the app, e.g. on its X.
  static final bubbleChanges = ValueNotifier<int>(0);

  final CaptureBridge _bridge;
  final GoTrueClient Function() _auth;

  MainSessionHost({CaptureBridge bridge = const CaptureBridge(), GoTrueClient Function()? auth})
      : _bridge = bridge,
        _auth = auth ?? (() => Supabase.instance.client.auth);

  /// Runs [initialize], which reads and may refresh the stored session, while
  /// the capture window is not refreshing it. Never blocks the app's startup:
  /// the native side grants the lock after [maxLockWait] at the latest.
  Future<void> initializeSession(Future<void> Function() initialize) async {
    _bridge.setHandler(_handle);
    final epoch = await _bridge
        .acquire(maxLockWait)
        .timeout(maxLockWait + const Duration(seconds: 3), onTimeout: () => null);
    try {
      await initialize();
      await _bridge.mainReady();
    } catch (_) {
      await _bridge.mainUnavailable();
      rethrow;
    } finally {
      if (epoch != null) await _bridge.release(epoch);
    }
  }

  /// Follows sign-in and sign-out. Call once, after [initializeSession].
  ///
  /// A sign-out seen here may just be an expired session, so what the user did
  /// not manage to store is kept for when they come back; see [clearForSignOut].
  StreamSubscription<AuthState> watchAuth() {
    return _auth().onAuthStateChange.listen((data) async {
      if (data.event == AuthChangeEvent.signedOut) {
        await _bridge.signedOut();
      } else if (data.event == AuthChangeEvent.signedIn ||
          data.event == AuthChangeEvent.passwordRecovery) {
        await resumePendingCaptures();
      }
    }, onError: (_) {});
  }

  /// For a sign-out asked by the user: deletes what they captured and did not store.
  /// The rest is up to `DeviceDataService`.
  static Future<void> clearForSignOut({CaptureBridge bridge = const CaptureBridge()}) async {
    // The window first: it could write the draft again.
    await bridge.signedOut();
    await CaptureStore().clear();
    FixedInfinity.forget();
    await CaptureStore.app().clear();
    await AppTrail.instance.clear();
  }

  /// Completes what a capture window left unfinished, e.g. when Android closed it.
  /// Data left by another user is deleted.
  Future<void> resumePendingCaptures() async {
    final userId = _auth().currentUser?.id;
    if (userId == null || !_bridge.isSupported) return;
    final saved = await CaptureStore().load(userId);
    if (saved.flows.isNotEmpty) await _bridge.resumePending();
  }

  Future<Object?> _handle(MethodCall call) async {
    switch (call.method) {
      case 'getSession':
        return _session(refresh: call.arguments == true);
      case 'seedsChanged':
        final changed = switch (call.arguments) {
          'expenses' => ExternalSeedChanges.expenses,
          'events' => ExternalSeedChanges.events,
          _ => ExternalSeedChanges.instance,
        };
        changed.report();
      case 'bubbleChanged':
        bubbleChanges.value++;
    }
    return null;
  }

  Future<Map<String, Object?>> _session({required bool refresh}) async {
    final auth = _auth();
    if (auth.currentSession == null) return const {'status': 'signedOut'};
    try {
      if (refresh && auth.currentSession!.isExpired) await auth.refreshSession();
    } on AuthRetryableFetchException {
      return const {'status': 'unavailable'};
    } on AuthException {
      return const {'status': 'signedOut'};
    } catch (_) {
      return const {'status': 'unavailable'};
    }
    final session = auth.currentSession;
    if (session == null) return const {'status': 'signedOut'};
    return {
      'status': 'signedIn',
      'userId': session.user.id,
      if (refresh) 'token': session.accessToken,
    };
  }
}
