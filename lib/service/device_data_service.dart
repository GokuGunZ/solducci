import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/core/config/supabase_config.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/features/time_management/services/routine_alarm_scheduler.dart';
import 'package:solducci/service/account_deletion_service.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Signs the user out, and keeps what is stored on this device from being shown
/// to another account: neither the Hive boxes nor most preferences are kept
/// apart by user, and many services hold in memory what they have read.
///
/// The cleanup therefore runs at startup, in [settle], before anything is read;
/// signing out, or signing in with another account, only leads to a restart.
class DeviceDataService {
  static const _channel = MethodChannel('com.gokugunz.solducci/intent');

  /// The user the data on this device belongs to. Outlives the sign-out.
  static const ownerKey = 'device_data_owner';

  /// Set from the user's request to the end of the cleanup.
  static const signOutKey = 'sign_out_pending';

  /// Longest wait for the server, which only needs to be told.
  static const signOutTimeout = Duration(seconds: 3);

  /// What exists only on this device: a sign-out keeps it for when the same user
  /// comes back. Anything not listed is deleted, so that a forgotten key is lost
  /// rather than shown to somebody else.
  static const keptKeys = {
    'expense_views',
    'group_preferences',
    'solducci_csv_staging_transactions_v1',
    'solducci_csv_staging_metadata_v1',
    'solducci_merchant_rules_v1',
    'solducci_notes_custom_folders',
    'solducci_custom_bento_presets',
    'calendar_sync_enabled',
    'calendar_sync_hidden_ids',
    'calendar_sync_target_id',
    'calendar_sync_kinds',
    'md_setting_default_expanded',
    'md_setting_font_size',
    'md_setting_readonly_lock',
  };
  static const keptPrefixes = ['task_custom_order_', 'habit_done_'];

  /// As [keptKeys]. `canvas_nodes` may hold changes the server never received.
  static const keptBoxes = {
    'investment_target_allocation_box',
    'recent_markdowns',
    'canvas_nodes',
  };

  static String? _owner;

  final AuthService _authService;
  final SupabaseClient? _client;
  final Future<void> Function() _clearAlarms;
  final Future<void> Function() _initHive;
  final Future<void> Function() _restart;
  final Future<String> Function() _sessionKey;

  DeviceDataService({
    AuthService? authService,
    SupabaseClient? client,
    Future<void> Function()? clearAlarms,
    Future<void> Function()? initHive,
    Future<void> Function()? restart,
    Future<String> Function()? sessionKey,
  })  : _authService = authService ?? AuthService(client: client),
        _client = client,
        _clearAlarms = clearAlarms ?? (() => RoutineAlarmScheduler().clearDevice()),
        _initHive = initHive ?? Hive.initFlutter,
        _restart = restart ?? restartApp,
        _sessionKey = sessionKey ?? (() async => (await SupabaseConfig.load()).sessionStorageKey);

  GoTrueClient get _auth => (_client ?? Supabase.instance.client).auth;

  /// Whether [userId] signed in while the device still holds the data of another
  /// user. Until the restart the app must behave as if nobody were signed in.
  static bool isForeign(String? userId) =>
      userId != null && _owner != null && userId != _owner;

  /// Signs out, then restarts. If interrupted, [settle] completes it.
  Future<void> signOut() async {
    final prefs = await SharedPreferences.getInstance();
    final userId = _auth.currentUser?.id;
    if (userId != null) await prefs.setString(ownerKey, userId);
    await prefs.setBool(signOutKey, true);
    await _endSession();
    await _restart();
  }

  /// Whether the user has something captured that a sign-out would lose. When it
  /// cannot be told, says so to be safe.
  Future<bool> hasUnsentCaptures() async {
    try {
      final userId = _auth.currentUser?.id;
      if (userId == null) return false;
      for (final store in [CaptureStore(), CaptureStore.app()]) {
        final saved = await store.load(userId);
        if (saved.draft != null || saved.flows.isNotEmpty) return true;
      }
      return false;
    } catch (e) {
      debugPrint('Unsent captures not checked: $e');
      return true;
    }
  }

  /// To call once a sign-in is complete, new password included: a restart before
  /// that would lose it, and the code of the email works only once.
  ///
  /// Returns true if the app is restarting, because the data here is of another user.
  Future<bool> claimAfterSignIn() async {
    try {
      final userId = _auth.currentUser?.id;
      if (userId == null) return false;
      if (isForeign(userId)) {
        await _restart();
        return true;
      }
      final prefs = await SharedPreferences.getInstance();
      await _own(prefs, userId);
      // A cleanup that did not succeed must not sign out who has just come back
      await prefs.remove(signOutKey);
    } catch (e) {
      debugPrint('Owner of the local data not saved: $e');
    }
    return false;
  }

  /// At startup, before anything reads local data: completes a sign-out, or
  /// deletes what another user left. What fails is tried again next time.
  Future<void> settle() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _owner = prefs.getString(ownerKey);

      if (prefs.getBool(signOutKey) == true && !isForeign(_auth.currentUser?.id)) {
        await _finishSignOut(prefs);
      }

      final userId = _auth.currentUser?.id;
      if (userId == null) return;
      if (isForeign(userId)) {
        final sessionKey = await _sessionKey();
        final done = await _wipe(
          prefs,
          keepKey: (key) => key == sessionKey,
          boxes: AccountDeletionService.boxNames,
        );
        if (!done) return;
        await prefs.remove(signOutKey);
      }
      await _own(prefs, userId);
    } catch (e) {
      debugPrint('Local data not settled: $e');
    }
  }

  Future<void> _finishSignOut(SharedPreferences prefs) async {
    if (_auth.currentSession != null) await _endSession();
    if (_auth.currentSession != null) return;
    final done = await _wipe(
      prefs,
      keepKey: (key) => keptKeys.contains(key) || keptPrefixes.any(key.startsWith),
      boxes: AccountDeletionService.boxNames.where((name) => !keptBoxes.contains(name)),
    );
    if (done) await prefs.remove(signOutKey);
  }

  /// Offline the server cannot be told, but the session leaves the device anyway.
  Future<void> _endSession() async {
    try {
      await _authService.signOut().timeout(signOutTimeout);
    } catch (e) {
      debugPrint('Sign-out not confirmed: $e');
    }
  }

  Future<void> _own(SharedPreferences prefs, String userId) async {
    if (_owner == userId) return;
    await prefs.setString(ownerKey, userId);
    _owner = userId;
  }

  /// Returns whether every step succeeded. Leaves [ownerKey] and [signOutKey] to
  /// the caller: without them, what an interruption left would seem to be of the
  /// next user.
  Future<bool> _wipe(
    SharedPreferences prefs, {
    required bool Function(String key) keepKey,
    required Iterable<String> boxes,
  }) async {
    var done = true;
    for (final step in <Future<void> Function()>[
      _clearAlarms,
      _initHive,
      for (final name in boxes) () => Hive.deleteBoxFromDisk(name),
      for (final key in prefs.getKeys())
        if (key != ownerKey && key != signOutKey && !keepKey(key)) () => prefs.remove(key),
    ]) {
      try {
        await step();
      } catch (e) {
        done = false;
        debugPrint('Local cleanup step failed: $e');
      }
    }
    return done;
  }

  /// Starts the app again in a new process, the only way to empty its memory.
  static Future<void> restartApp() async {
    try {
      await _channel.invokeMethod<void>('restartApp');
    } on MissingPluginException {
      exit(0);
    }
  }

  @visibleForTesting
  static void forgetOwner() => _owner = null;
}
