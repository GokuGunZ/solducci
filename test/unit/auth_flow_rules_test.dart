import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:solducci/routes/auth_redirect.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:solducci/utils/auth_error_messages.dart';
import 'package:solducci/utils/auth_rules.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockClient extends Mock implements SupabaseClient {}

class _MockAuth extends Mock implements GoTrueClient {}

void main() {
  group('authRedirect', () {
    test('signed out: account pages are open, the rest leads to login', () {
      for (final path in [
        '/', '/login', '/signup', '/confirm_email', '/forgot_password', '/reset_password', //
      ]) {
        expect(authRedirect(isAuthenticated: false, location: path), isNull, reason: path);
      }
      for (final path in ['/home', '/profile', '/change_password']) {
        expect(authRedirect(isAuthenticated: false, location: path), '/login', reason: path);
      }
    });

    test('signed in: account pages lead home, except the password reset', () {
      for (final path in ['/', '/login', '/signup', '/confirm_email', '/forgot_password']) {
        expect(authRedirect(isAuthenticated: true, location: path), '/home', reason: path);
      }
      for (final path in ['/reset_password', '/change_password', '/profile']) {
        expect(authRedirect(isAuthenticated: true, location: path), isNull, reason: path);
      }
    });
  });

  group('authErrorMessage', () {
    test('tells apart network, rate limit and existing account', () {
      final network = authErrorMessage(AuthRetryableFetchException());
      expect(authErrorMessage(const SocketException('x')), network);
      final limit =
          authErrorMessage(AuthApiException('x', code: 'over_email_send_rate_limit'));
      final exists = authErrorMessage(AuthApiException('x', code: 'user_already_exists'));
      expect({network, limit, exists}, hasLength(3));
    });

    test('never shows the raw error', () {
      expect(authErrorMessage(AuthApiException('raw detail', code: 'new_code')),
          isNot(contains('raw')));
      expect(authErrorMessage(Exception('raw detail')), isNot(contains('raw')));
    });
  });

  test('field rules', () {
    expect(isPasswordSafe('Abcdefg1'), isTrue);
    for (final weak in ['Abcdef1', 'abcdefg1', 'ABCDEFG1', 'Abcdefgh']) {
      expect(isPasswordSafe(weak), isFalse, reason: weak);
    }
    expect(validateEmail(' a@b.it '), isNull);
    expect(validateEmail('a b@c.it'), isNotNull);
    expect(validateCode('123456'), isNull);
    expect(validateCode('12345'), isNotNull);
  });

  group('AuthService.updatePassword', () {
    late _MockAuth auth;
    late AuthService service;

    setUpAll(() => registerFallbackValue(UserAttributes()));
    setUp(() {
      auth = _MockAuth();
      final client = _MockClient();
      when(() => client.auth).thenReturn(auth);
      service = AuthService(client: client);
      when(() => auth.updateUser(any())).thenAnswer((_) async => UserResponse.fromJson({}));
    });

    test('signs out the other devices only after saving', () async {
      when(() => auth.signOut(scope: SignOutScope.others)).thenAnswer((_) async {});
      expect(await service.updatePassword('Abcdefg1'), isTrue);
      verifyInOrder([
        () => auth.updateUser(any()),
        () => auth.signOut(scope: SignOutScope.others),
      ]);
    });

    test('a failed sign-out of the others does not look like a failed save', () async {
      when(() => auth.signOut(scope: SignOutScope.others)).thenThrow(const AuthException('x'));
      expect(await service.updatePassword('Abcdefg1'), isFalse);
    });

    test('a refused password is reported and signs nobody out', () async {
      when(() => auth.updateUser(any()))
          .thenThrow(AuthApiException('x', code: 'same_password'));
      await expectLater(service.updatePassword('Abcdefg1'), throwsA(isA<AuthException>()));
      verifyNever(() => auth.signOut(scope: SignOutScope.others));
    });
  });
}
