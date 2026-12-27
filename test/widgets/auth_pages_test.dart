import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:solducci/routes/auth_redirect.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:solducci/views/change_password_page.dart';
import 'package:solducci/views/confirm_email_page.dart';
import 'package:solducci/views/forgot_password_page.dart';
import 'package:solducci/views/login_page.dart';
import 'package:solducci/views/reset_password_page.dart';
import 'package:solducci/views/signup_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockAuthService extends Mock implements AuthService {}

const _email = 'anna@example.com';
const _password = 'Abcdefg1';

void main() {
  late _MockAuthService service;
  late ValueNotifier<bool> signedIn;

  setUp(() {
    service = _MockAuthService();
    signedIn = ValueNotifier(false);
  });

  /// The real pages under the real navigation rules.
  Future<void> open(WidgetTester tester, String location) async {
    final router = GoRouter(
      initialLocation: location,
      refreshListenable: signedIn,
      redirect: (_, state) =>
          authRedirect(isAuthenticated: signedIn.value, location: state.matchedLocation),
      routes: [
        GoRoute(path: '/login', builder: (_, __) => LoginPage(authService: service)),
        GoRoute(path: '/signup', builder: (_, __) => SignupPage(authService: service)),
        GoRoute(
            path: '/forgot_password',
            builder: (_, __) => ForgotPasswordPage(authService: service)),
        GoRoute(
            path: '/confirm_email',
            builder: (_, state) => ConfirmEmailPage(
                args: state.extra! as ConfirmEmailArgs, authService: service)),
        GoRoute(
            path: '/reset_password',
            builder: (_, state) =>
                ResetPasswordPage(email: state.extra! as String, authService: service)),
        GoRoute(
            path: '/change_password',
            builder: (_, __) => ChangePasswordPage(authService: service)),
        GoRoute(
            path: '/home',
            builder: (context, _) => Scaffold(
                body: TextButton(
                    onPressed: () => context.push('/change_password'),
                    child: const Text('HOME')))),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);
  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('sign-up leads to the code, and the code leads home', (tester) async {
    when(() => service.signUpWithPassword(_email, _password, nickname: 'Anna'))
        .thenAnswer((_) async => false);
    when(() => service.confirmSignUp(_email, '123456', password: _password))
        .thenAnswer((_) async => signedIn.value = true);
    await open(tester, '/signup');

    await tester.enterText(field('Nickname'), ' Anna ');
    await tester.enterText(field('Email'), ' $_email ');
    await tester.enterText(field('Password'), _password);
    await tester.enterText(field('Ripeti la password'), _password);
    await tap(tester, find.widgetWithText(FilledButton, 'Registrati'));

    expect(find.textContaining(_email), findsOneWidget);
    await tester.enterText(field('Codice'), '123 456');
    await tap(tester, find.widgetWithText(FilledButton, 'Conferma'));
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('sign-up is not sent with mismatched passwords', (tester) async {
    await open(tester, '/signup');
    await tester.enterText(field('Nickname'), 'Anna');
    await tester.enterText(field('Email'), _email);
    await tester.enterText(field('Password'), _password);
    await tester.enterText(field('Ripeti la password'), 'Abcdefg2');
    await tap(tester, find.widgetWithText(FilledButton, 'Registrati'));
    expect(find.text('Le password non corrispondono'), findsOneWidget);
    verifyNever(() => service.signUpWithPassword(any(), any(), nickname: any(named: 'nickname')));
  });

  testWidgets('login with an unconfirmed address sends a new code', (tester) async {
    when(() => service.signInWithPassword(_email, 'x'))
        .thenThrow(AuthApiException('x', code: 'email_not_confirmed'));
    when(() => service.resendSignUpCode(_email)).thenAnswer((_) async {});
    await open(tester, '/login');
    await tester.enterText(field('Email'), _email);
    await tester.enterText(field('Password'), 'x');
    await tap(tester, find.widgetWithText(FilledButton, 'Accedi'));
    expect(find.text('Conferma email'), findsOneWidget);
    verify(() => service.resendSignUpCode(_email)).called(1);
    expect(find.textContaining('Invia un nuovo codice tra'), findsOneWidget);
  });

  testWidgets('reset: a refused password can be changed without a second code',
      (tester) async {
    when(() => service.resetPasswordForEmail(_email)).thenAnswer((_) async {});
    // As Supabase does: the code signs the user in before the password is saved
    when(() => service.verifyRecoveryCode(_email, '123456'))
        .thenAnswer((_) async => signedIn.value = true);
    when(() => service.updatePassword(_password))
        .thenThrow(AuthApiException('x', code: 'same_password'));
    when(() => service.updatePassword('Abcdefg2')).thenAnswer((_) async => true);

    await open(tester, '/login');
    await tap(tester, find.text('Password dimenticata?'));
    await tester.enterText(field('Email'), _email);
    await tap(tester, find.widgetWithText(FilledButton, 'Invia codice'));

    await tester.enterText(field('Codice'), '123456');
    await tester.enterText(field('Nuova password'), _password);
    await tester.enterText(field('Ripeti la password'), _password);
    await tap(tester, find.widgetWithText(FilledButton, 'Salva password'));
    expect(find.textContaining('diversa da quella attuale'), findsOneWidget);
    expect(field('Codice'), findsNothing);

    await tester.enterText(field('Nuova password'), 'Abcdefg2');
    await tester.enterText(field('Ripeti la password'), 'Abcdefg2');
    await tap(tester, find.widgetWithText(FilledButton, 'Salva password'));
    expect(find.text('HOME'), findsOneWidget);
    verify(() => service.verifyRecoveryCode(_email, '123456')).called(1);
  });

  testWidgets('change password: a wrong current one changes nothing', (tester) async {
    signedIn.value = true;
    when(() => service.checkCurrentPassword('wrong'))
        .thenThrow(AuthApiException('x', code: 'invalid_credentials'));
    await open(tester, '/home');
    await tap(tester, find.text('HOME'));
    await tester.enterText(field('Password attuale'), 'wrong');
    await tester.enterText(field('Nuova password'), _password);
    await tester.enterText(field('Ripeti la password'), _password);
    await tap(tester, find.widgetWithText(FilledButton, 'Salva password'));
    expect(find.text('La password attuale non è corretta.'), findsOneWidget);
    verifyNever(() => service.updatePassword(any()));
  });

  testWidgets('the pages fit a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    for (final path in ['/login', '/signup', '/forgot_password']) {
      await open(tester, path);
      expect(tester.takeException(), isNull, reason: path);
    }
  });
}
