import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/core/config/supabase_config.dart';
import 'package:solducci/features/life_os/external_capture/capture_bridge.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum CaptureSessionFailure {
  /// No network, or the app did not answer in time. The session is intact.
  unavailable,

  /// Nobody is signed in, or the server refused the session: the user has to
  /// open the app. Only the app declares a sign-out.
  signInNeeded,
}

class CaptureSessionException implements Exception {
  final CaptureSessionFailure failure;
  const CaptureSessionException(this.failure);

  @override
  String toString() => 'CaptureSessionException(${failure.name})';
}

/// Who is capturing, as the capture controller needs it: the bubble asks the
/// app through [CaptureSession], the app itself asks its own auth.
abstract interface class CaptureIdentity {
  /// Who is signed in, without any network request. Null when nobody is.
  Future<String?> currentUserId();

  /// Why the last token request failed; null after a success.
  CaptureSessionFailure? get lastFailure;

  /// Forgets what was kept in memory, e.g. because time passed with the window closed.
  void reset();
}

/// The session as seen by the capture window.
///
/// While the app is alive it asks the app for a token and never refreshes.
/// Otherwise it refreshes the stored session itself, holding the native lock.
class CaptureSession implements CaptureIdentity {
  /// Shorter than `MainSessionHost.maxLockWait`.
  static const refreshTimeout = Duration(seconds: 8);
  static const _startupPoll = Duration(milliseconds: 200);
  static const _startupPolls = 60;

  final SupabaseConfig _config;
  final CaptureBridge _bridge;
  final http.Client? _httpClient;
  Session? _ownSession;
  Future<String>? _refreshing;

  @override
  CaptureSessionFailure? lastFailure;

  CaptureSession({
    required SupabaseConfig config,
    CaptureBridge bridge = const CaptureBridge(),
    http.Client? httpClient,
  })  : _config = config,
        _bridge = bridge,
        _httpClient = httpClient;

  @override
  Future<String?> currentUserId() async {
    final reply = await _bridge.mainSession(refresh: false);
    if (reply['who'] == 'main') return reply['userId'] as String?;
    return (await _storedSession())?.user.id;
  }

  /// For `SupabaseClient(accessToken:)`. Throws [CaptureSessionException] so
  /// that no request leaves without the user's identity.
  Future<String> accessToken() async {
    try {
      final token = await _resolveToken();
      lastFailure = null;
      return token;
    } on CaptureSessionException catch (e) {
      lastFailure = e.failure;
      rethrow;
    }
  }

  @override
  void reset() {
    _ownSession = null;
    lastFailure = null;
  }

  Future<String> _resolveToken() async {
    for (var i = 0; i < _startupPolls; i++) {
      final reply = await _bridge.mainSession(refresh: true);
      switch (reply['who']) {
        case 'main':
          _ownSession = null;
          return switch (reply['status']) {
            'signedIn' => reply['token'] as String,
            'signedOut' => throw const CaptureSessionException(CaptureSessionFailure.signInNeeded),
            _ => throw const CaptureSessionException(CaptureSessionFailure.unavailable),
          };
        case 'wait':
          await Future<void>.delayed(_startupPoll);
        case 'none':
          // Requests sent together share one refresh.
          return _refreshing ??= _ownToken().whenComplete(() => _refreshing = null);
        default:
          throw const CaptureSessionException(CaptureSessionFailure.unavailable);
      }
    }
    throw const CaptureSessionException(CaptureSessionFailure.unavailable);
  }

  Future<String> _ownToken() async {
    final kept = _ownSession;
    if (kept != null && !kept.isExpired) return kept.accessToken;

    final epoch = await _bridge.acquire(refreshTimeout + const Duration(seconds: 2));
    try {
      var session = await _storedSession();
      if (session == null) {
        throw const CaptureSessionException(CaptureSessionFailure.signInNeeded);
      }
      if (session.isExpired) {
        session = await _refresh(session);
        if (epoch != null && !await _bridge.isCurrent(epoch)) {
          throw const CaptureSessionException(CaptureSessionFailure.unavailable);
        }
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_config.sessionStorageKey, jsonEncode(session.toJson()));
      }
      _ownSession = session;
      return session.accessToken;
    } finally {
      if (epoch != null) await _bridge.release(epoch);
    }
  }

  /// Uses a throwaway client: a failure here must not touch the stored session.
  Future<Session> _refresh(Session session) async {
    final client = GoTrueClient(
      url: '${_config.url}/auth/v1',
      headers: {'apikey': _config.anonKey, 'Authorization': 'Bearer ${_config.anonKey}'},
      autoRefreshToken: false,
      httpClient: _httpClient,
      flowType: AuthFlowType.implicit,
    );
    try {
      final response = await client.setSession(session.refreshToken!).timeout(refreshTimeout);
      return response.session!;
    } on AuthRetryableFetchException {
      throw const CaptureSessionException(CaptureSessionFailure.unavailable);
    } on AuthException {
      throw const CaptureSessionException(CaptureSessionFailure.signInNeeded);
    } catch (_) {
      throw const CaptureSessionException(CaptureSessionFailure.unavailable);
    }
  }

  Future<Session?> _storedSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload(); // the app writes from another engine
    final raw = prefs.getString(_config.sessionStorageKey);
    if (raw == null) return null;
    try {
      final session = Session.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      return session?.refreshToken == null ? null : session;
    } catch (_) {
      return null;
    }
  }
}
