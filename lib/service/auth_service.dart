import 'package:solducci/features/life_os/external_capture/main_session_host.dart';
import 'package:solducci/features/time_management/services/alarm_platform.dart';
import 'package:solducci/features/time_management/services/routine_alarm_scheduler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthService {
  final SupabaseClient? _client;
  final Future<void> Function()? _onClearAlarms;
  final Future<void> Function()? _onClearSyncConfig;

  AuthService({
    SupabaseClient? client,
    Future<void> Function()? onClearAlarms,
    Future<void> Function()? onClearSyncConfig,
  })  : _client = client,
        _onClearAlarms = onClearAlarms,
        _onClearSyncConfig = onClearSyncConfig;

  SupabaseClient get _supabaseClient => _client ?? Supabase.instance.client;

  Future<AuthResponse> signInWithPassword(String email, String password) async {
    return await _supabaseClient.auth.signInWithPassword(
      email: email,
      password: password,
    );
  }

  Future<AuthResponse> signUpWithPassword(String email, String password) async {
    return await _supabaseClient.auth.signUp(
      email: email,
      password: password,
    );
  }

  Future<void> resetPasswordForEmail(String email) async {
    await _supabaseClient.auth.resetPasswordForEmail(email);
  }

  /// Signs the user out intentionally and clears local device alarms and sync
  /// credentials. A passive session drop must not clear alarms (handled in
  /// `main.dart`).
  Future<void> signOut() async {
    if (_onClearAlarms == null) {
      await MainSessionHost.clearForSignOut();
    }
    await (_onClearAlarms?.call() ?? RoutineAlarmScheduler().replaceAll(const []));
    await (_onClearSyncConfig?.call() ?? const AlarmPlatform().clearSyncConfig());
    return await _supabaseClient.auth.signOut();
  }

  String? get currentUserId => _supabaseClient.auth.currentUser?.id;
}
