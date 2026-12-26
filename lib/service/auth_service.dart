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

  /// Creates the account. Returns false when the address must still be confirmed
  /// with the code sent by email.
  ///
  /// If the address already has an account Supabase answers in the same way, on
  /// purpose, and sends nothing.
  Future<bool> signUpWithPassword(String email, String password, {String? nickname}) async {
    final response = await _supabaseClient.auth.signUp(
      email: email,
      password: password,
      data: nickname == null ? null : {'nickname': nickname},
    );
    return response.session != null;
  }

  /// Confirms the address and signs the user in.
  Future<void> confirmSignUp(String email, String code) async {
    await _supabaseClient.auth.verifyOTP(email: email, token: code, type: OtpType.signup);
  }

  Future<void> resendSignUpCode(String email) async {
    await _supabaseClient.auth.resend(email: email, type: OtpType.signup);
  }

  Future<void> resetPasswordForEmail(String email) async {
    await _supabaseClient.auth.resetPasswordForEmail(email);
  }

  /// Signs the user in with the code of the recovery email. The code works once:
  /// follow with [updatePassword].
  Future<void> verifyRecoveryCode(String email, String code) async {
    await _supabaseClient.auth.verifyOTP(email: email, token: code, type: OtpType.recovery);
  }

  /// Throws the `invalid_credentials` error when [password] is not the current one.
  Future<void> checkCurrentPassword(String password) async {
    final email = currentEmail;
    if (email == null) throw AuthSessionMissingException();
    await signInWithPassword(email, password);
  }

  /// Saves the new password, then signs out every other device. Returns false if
  /// the password was saved but the other devices could not be signed out.
  Future<bool> updatePassword(String password) async {
    await _supabaseClient.auth.updateUser(UserAttributes(password: password));
    try {
      await _supabaseClient.auth.signOut(scope: SignOutScope.others);
      return true;
    } catch (_) {
      return false;
    }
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

  String? get currentEmail => _supabaseClient.auth.currentUser?.email;

  String? get currentUserId => _supabaseClient.auth.currentUser?.id;
}
