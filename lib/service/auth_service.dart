import 'package:flutter/foundation.dart';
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
  ///
  /// Supabase keeps the password of the first sign-up when an address never
  /// confirmed signs up again, whoever made it. [password], the one just chosen,
  /// is therefore saved now that the address is proven.
  Future<void> confirmSignUp(String email, String code, {String? password}) async {
    await _supabaseClient.auth.verifyOTP(email: email, token: code, type: OtpType.signup);
    if (password == null) return;
    try {
      await updatePassword(password);
    } on AuthException catch (e) {
      if (e.code == 'same_password') return;
      // Do not leave open an account that may have someone else's password.
      await signOut();
      throw const PasswordNotSavedException();
    }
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

  /// Sends a code to the current address and one to [newEmail].
  Future<void> requestEmailChange(String newEmail) async {
    await _supabaseClient.auth.updateUser(UserAttributes(email: newEmail));
  }

  /// Confirms one of the two addresses of an email change, with its own code.
  /// Returns true once the change is complete, false if the other code is missing.
  Future<bool> confirmEmailChange(String email, String code) async {
    try {
      await _supabaseClient.auth
          .verifyOTP(email: email, token: code, type: OtpType.emailChange);
      return true;
    } on AuthException catch (e) {
      // After the first code Supabase answers without a session, and the SDK turns
      // that into this bare exception. Real refusals are subclasses with a code.
      if (e.runtimeType == AuthException && e.code == null && e.statusCode == null) {
        return false;
      }
      rethrow;
    }
  }

  /// Signs the user out intentionally and clears local device alarms and sync
  /// credentials. A passive session drop must not clear alarms (handled in
  /// `main.dart`).
  Future<void> signOut() async {
    for (final step in [
      if (_onClearAlarms == null) MainSessionHost.clearForSignOut,
      _onClearAlarms ?? RoutineAlarmScheduler().clearDevice,
      _onClearSyncConfig ?? const AlarmPlatform().clearSyncConfig,
    ]) {
      try {
        await step();
      } catch (e) {
        // Must not leave the user signed in
        debugPrint('Sign-out cleanup step failed: $e');
      }
    }
    return await _supabaseClient.auth.signOut();
  }

  String? get currentEmail => _supabaseClient.auth.currentUser?.email;

  String? get currentUserId => _supabaseClient.auth.currentUser?.id;
}

/// The address is confirmed, but the account may not have the password just chosen.
class PasswordNotSavedException implements Exception {
  const PasswordNotSavedException();
}
