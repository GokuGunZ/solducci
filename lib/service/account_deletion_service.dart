import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Deletes the account of the signed-in user, then every trace of it on the device.
class AccountDeletionService {
  static const _channel = MethodChannel('com.gokugunz.solducci/intent');

  final AuthService _authService;

  AccountDeletionService({AuthService? authService})
      : _authService = authService ?? AuthService();

  /// Deletes the account on the server. Nothing has changed if it throws.
  /// Call [leaveDevice] right after.
  Future<void> deleteAccount(String password) async {
    await _authService.checkCurrentPassword(password);
    final client = Supabase.instance.client;
    final userId = client.auth.currentUser!.id;
    final profile =
        await client.from('profiles').select('avatar_url').eq('id', userId).maybeSingle();
    await client.rpc<void>('delete_my_account');

    // Files are not in the database. The token is still accepted for a while.
    final path = avatarPath(profile?['avatar_url'] as String?);
    if (path == null) return;
    try {
      await client.storage.from('avatars').remove([path]);
    } catch (e) {
      debugPrint('Avatar not removed: $e');
    }
  }

  /// The file behind a public address of the `avatars` bucket, null for any other image.
  @visibleForTesting
  static String? avatarPath(String? url) {
    const marker = '/storage/v1/object/public/avatars/';
    final start = url?.indexOf(marker) ?? -1;
    if (start < 0) return null;
    return Uri.decodeComponent(url!.substring(start + marker.length).split('?').first);
  }

  /// Signs out, wipes local data and restarts: many services keep in memory what
  /// they have read, and the next person to sign in must not see it.
  Future<void> leaveDevice() async {
    for (final step in <Future<void> Function()>[
      _authService.signOut,
      Hive.deleteFromDisk,
      // Opened only by some pages, so the line above may miss them
      () => Hive.deleteBoxFromDisk('canvas_nodes'),
      () => Hive.deleteBoxFromDisk('recent_markdowns'),
      () async => (await SharedPreferences.getInstance()).clear(),
    ]) {
      try {
        await step();
      } catch (e) {
        debugPrint('Local cleanup step failed: $e');
      }
    }
    try {
      await _channel.invokeMethod<void>('restartApp');
    } on MissingPluginException {
      exit(0);
    }
  }
}
