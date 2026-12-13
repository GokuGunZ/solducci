import 'package:solducci/features/life_os/external_capture/main_session_host.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthService {
  final SupabaseClient _supabaseClient = Supabase.instance.client;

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

  Future<void> signOut() async {
    await MainSessionHost.clearForSignOut();
    return await _supabaseClient.auth.signOut();
  }

  String? get currentUserId => _supabaseClient.auth.currentUser?.id;

 }