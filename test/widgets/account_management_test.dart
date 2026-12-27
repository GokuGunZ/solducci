import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/service/account_deletion_service.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:solducci/views/change_email_page.dart';
import 'package:solducci/views/delete_account_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockAuthService extends Mock implements AuthService {}

class _MockDeletion extends Mock implements AccountDeletionService {}

class _MockClient extends Mock implements SupabaseClient {}

class _MockAuth extends Mock implements GoTrueClient {}

const _old = 'old@example.com';
const _new = 'new@example.com';

Finder _field(String label) => find.widgetWithText(TextFormField, label);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, Widget page) async {
  final router = GoRouter(routes: [
    GoRoute(
      path: '/',
      builder: (context, _) => Scaffold(
        body: TextButton(onPressed: () => context.push('/page'), child: const Text('PROFILE')),
      ),
    ),
    GoRoute(path: '/page', builder: (_, __) => page),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await _tap(tester, find.text('PROFILE'));
}

void main() {
  setUpAll(() => registerFallbackValue(OtpType.emailChange));

  group('confirmEmailChange', () {
    late _MockAuth auth;
    late AuthService service;
    void answer(Object error) => when(() => auth.verifyOTP(
        email: any(named: 'email'),
        token: any(named: 'token'),
        type: any(named: 'type'))).thenThrow(error);

    setUp(() {
      auth = _MockAuth();
      final client = _MockClient();
      when(() => client.auth).thenReturn(auth);
      service = AuthService(client: client);
    });

    test('an answer without session means the other code is missing', () async {
      answer(const AuthException('An error occurred on token verification.'));
      expect(await service.confirmEmailChange(_new, '123456'), isFalse);
    });

    test('sign-up saves the password just chosen, whoever signed up first', () async {
      registerFallbackValue(UserAttributes());
      when(() => auth.verifyOTP(
          email: any(named: 'email'),
          token: any(named: 'token'),
          type: any(named: 'type'))).thenAnswer((_) async => AuthResponse());
      when(() => auth.updateUser(any()))
          .thenThrow(AuthApiException('x', code: 'same_password'));
      await service.confirmSignUp(_new, '123456', password: 'Chosen123');
      final sent = verify(() => auth.updateUser(captureAny())).captured.single as UserAttributes;
      expect(sent.password, 'Chosen123');
    });

    test('a wrong code or a network problem is an error', () async {
      for (final error in [
        AuthApiException('x', statusCode: '403', code: 'otp_expired'),
        AuthRetryableFetchException(),
      ]) {
        answer(error);
        await expectLater(service.confirmEmailChange(_new, '1'), throwsA(same(error)));
      }
    });
  });

  testWidgets('email change: an accepted code is not sent twice', (tester) async {
    final service = _MockAuthService();
    when(() => service.currentEmail).thenReturn(_old);
    when(() => service.checkCurrentPassword('pw')).thenAnswer((_) async {});
    when(() => service.requestEmailChange(_new)).thenAnswer((_) async {});
    when(() => service.confirmEmailChange(_new, '111111')).thenAnswer((_) async => false);
    when(() => service.confirmEmailChange(_old, '000000'))
        .thenThrow(AuthApiException('x', code: 'otp_expired'));
    when(() => service.confirmEmailChange(_old, '222222')).thenAnswer((_) async => true);

    await _open(tester, ChangeEmailPage(authService: service));
    await tester.enterText(_field('Nuova email'), 'OLD@example.com');
    await _tap(tester, find.text('Invia i codici'));
    expect(find.text('È già la tua email'), findsOneWidget);
    await tester.enterText(_field('Nuova email'), _new);
    await tester.enterText(_field('Password'), 'pw');
    await _tap(tester, find.text('Invia i codici'));

    await tester.enterText(_field('Codice nuova email'), '111111');
    await tester.enterText(_field('Codice email attuale'), '000000');
    await _tap(tester, find.text('Conferma'));
    expect(find.text('$_new: confermato'), findsOneWidget);
    expect(_field('Codice nuova email'), findsNothing);

    await tester.enterText(_field('Codice email attuale'), '222222');
    await _tap(tester, find.text('Conferma'));
    expect(find.text('PROFILE'), findsOneWidget);
    verify(() => service.confirmEmailChange(_new, any())).called(1);
  });

  group('account deletion', () {
    late _MockDeletion service;
    setUp(() {
      service = _MockDeletion();
      when(() => service.leaveDevice()).thenAnswer((_) async {});
    });

    testWidgets('needs the explicit consent', (tester) async {
      await _open(tester, DeleteAccountPage(service: service));
      await tester.enterText(_field('Password'), 'pw');
      await _tap(tester, find.text('Elimina definitivamente'));
      verifyNever(() => service.deleteAccount(any()));
    });

    testWidgets('a refusal leaves the device as it is', (tester) async {
      when(() => service.deleteAccount('no'))
          .thenThrow(AuthApiException('x', code: 'invalid_credentials'));
      await _open(tester, DeleteAccountPage(service: service));
      await tester.enterText(_field('Password'), 'no');
      await _tap(tester, find.byType(CheckboxListTile));
      await _tap(tester, find.text('Elimina definitivamente'));
      expect(find.text('La password non è corretta.'), findsOneWidget);
      verifyNever(() => service.leaveDevice());
    });

    testWidgets('cleans the device once the account is gone', (tester) async {
      when(() => service.deleteAccount('pw')).thenAnswer((_) async {});
      await _open(tester, DeleteAccountPage(service: service));
      await tester.enterText(_field('Password'), 'pw');
      await _tap(tester, find.byType(CheckboxListTile));
      await tester.ensureVisible(find.text('Elimina definitivamente'));
      await tester.tap(find.text('Elimina definitivamente'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      verifyNever(() => service.leaveDevice());
      await tester.tap(find.text('OK'));
      await tester.pump(const Duration(milliseconds: 500));
      verify(() => service.leaveDevice()).called(1);
    });

    test('every box of the app is wiped', () {
      final names = <String>{};
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart')) continue;
        final code = file.readAsStringSync();
        if (!code.contains('Hive') && !code.contains('PersistentCacheableService')) continue;
        for (final m in RegExp(r"[bB]oxName\s*(?:=>|=)\s*'(\w+)'").allMatches(code)) {
          names.add(m[1]!);
        }
      }
      expect(names, hasLength(8));
      expect(AccountDeletionService.boxNames, containsAll(names));
    });

    group('whose answer is lost', () {
      late _MockAuthService auth;
      late AccountDeletionService deletion;
      late bool deletedOnServer;
      late int passwordChecks;

      setUp(() {
        SharedPreferences.setMockInitialValues({});
        auth = _MockAuthService();
        deletedOnServer = false;
        passwordChecks = 0;
        when(() => auth.checkCurrentPassword(any())).thenAnswer((_) async => passwordChecks++);
        when(() => auth.signOut()).thenAnswer((_) async {});
        final goTrue = _MockAuth();
        const user = User(
            id: 'u', appMetadata: {}, userMetadata: {}, aud: '', createdAt: '2026-01-01');
        when(() => goTrue.currentUser).thenReturn(user);
        when(() => goTrue.currentSession)
            .thenReturn(Session(accessToken: 'a.b.c', tokenType: 'bearer', user: user));
        final rest = SupabaseClient(
          'http://localhost',
          'key',
          accessToken: () async => 'token',
          httpClient: http_testing.MockClient((request) async {
            if (request.url.path.endsWith('delete_my_account')) throw Exception('offline');
            return http.Response(
              jsonEncode([{'deleted_at': deletedOnServer ? '2026-12-27' : null}]),
              200,
              request: request,
              headers: {'content-type': 'application/json'},
            );
          }),
        );
        final client = _MockClient();
        when(() => client.auth).thenReturn(goTrue);
        when(() => client.from(any())).thenAnswer((i) => rest.from(i.positionalArguments[0] as String));
        when(() => client.rpc<dynamic>(any())).thenAnswer((i) => rest.rpc<dynamic>(i.positionalArguments[0] as String));
        deletion = AccountDeletionService(authService: auth, client: client);
      });

      Future<bool> pending() async =>
          (await SharedPreferences.getInstance()).getBool('account_deletion_pending') ?? false;

      test('counts as done if the server did it, and is remembered', () async {
        deletedOnServer = true;
        await deletion.deleteAccount('pw');
        expect(await pending(), isTrue);
        await deletion.deleteAccount('pw');
        expect(passwordChecks, 1, reason: 'the password no longer exists');
      });

      test('is an error if nothing happened, and is forgotten', () async {
        await expectLater(deletion.deleteAccount('pw'), throwsA(anything));
        expect(await pending(), isFalse);
      });

      test('startup leaves the device alone without a pending deletion', () async {
        deletedOnServer = true;
        await deletion.finishInterrupted();
        verifyNever(() => auth.signOut());
      });
    });
  });
}
