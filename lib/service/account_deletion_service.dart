import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Deletes the account of the signed-in user, then every trace of it on the device.
class AccountDeletionService {
  static const _channel = MethodChannel('com.gokugunz.solducci/intent');

  /// Set from the request to the end of the local cleanup, so that a lost answer or
  /// a closed app does not leave the data on the device.
  static const _pendingKey = 'account_deletion_pending';

  /// Every Hive box of the app: `deleteFromDisk` only knows the open ones.
  @visibleForTesting
  static const boxNames = [
    'expenses_cache',
    'expenses_cache_metadata',
    'groups_cache',
    'groups_cache_metadata',
    'profiles_cache',
    'profiles_cache_metadata',
    'investment_portfolios_box',
    'investment_assets_box',
    'investment_target_allocation_box',
    'canvas_nodes',
    'recent_markdowns',
  ];

  final AuthService _authService;
  final SupabaseClient? _injectedClient;

  AccountDeletionService({AuthService? authService, SupabaseClient? client})
      : _authService = authService ?? AuthService(),
        _injectedClient = client;

  SupabaseClient get _client => _injectedClient ?? Supabase.instance.client;

  /// Deletes the account on the server. Call [leaveDevice] right after.
  Future<void> deleteAccount(String password) async {
    final prefs = await SharedPreferences.getInstance();
    // An earlier attempt may have worked without us knowing: the password is gone then.
    final alreadyDeleted = prefs.getBool(_pendingKey) == true && await _isDeleted() == true;

    var files = const <String>[];
    if (!alreadyDeleted) await _authService.checkCurrentPassword(password);
    await prefs.setBool(_pendingKey, true);
    try {
      files = List<String>.from(await _client.rpc<dynamic>('delete_my_account') as List);
    } catch (_) {
      final deleted = alreadyDeleted ? true : await _isDeleted();
      if (deleted == false) await prefs.remove(_pendingKey);
      if (deleted != true) rethrow;
    }

    // Files are not in the database. The token is still accepted for a while.
    if (files.isEmpty) return;
    try {
      await _client.storage.from('avatars').remove(files);
    } catch (e) {
      debugPrint('Pictures not removed: $e');
    }
  }

  /// Null when it cannot be told, e.g. offline.
  Future<bool?> _isDeleted() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) return null;
    try {
      final profile = await _client
          .from('profiles')
          .select('deleted_at')
          .eq('id', userId)
          .maybeSingle()
          .timeout(const Duration(seconds: 5));
      return profile == null ? null : profile['deleted_at'] != null;
    } on PostgrestException catch (e) {
      // The database does not have deletion yet
      return e.code == '42703' ? false : null;
    } catch (_) {
      return null;
    }
  }

  /// At startup: completes a deletion whose local part did not run.
  Future<void> finishInterrupted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_pendingKey) != true) return;
      final deleted = _client.auth.currentSession == null ? true : await _isDeleted();
      if (deleted == true) {
        await Hive.initFlutter();
        await _wipe();
      } else if (deleted == false) {
        await prefs.remove(_pendingKey);
      }
    } catch (e) {
      debugPrint('Interrupted deletion not completed: $e');
    }
  }

  /// Signs out, wipes local data and restarts: many services keep in memory what
  /// they have read, and the next person to sign in must not see it.
  Future<void> leaveDevice() async {
    await _wipe();
    try {
      await _channel.invokeMethod<void>('restartApp');
    } on MissingPluginException {
      exit(0);
    }
  }

  Future<void> _wipe() async {
    for (final step in <Future<void> Function()>[
      _authService.signOut,
      for (final name in boxNames) () => Hive.deleteBoxFromDisk(name),
      // Last: it also forgets that a deletion was pending
      () async => (await SharedPreferences.getInstance()).clear(),
    ]) {
      try {
        await step();
      } catch (e) {
        debugPrint('Local cleanup step failed: $e');
      }
    }
  }
}
