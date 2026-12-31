import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:solducci/service/auth_service.dart';
import 'package:solducci/service/device_data_service.dart';
import 'package:solducci/views/confirm_email_page.dart';
import 'package:solducci/views/login_page.dart';
import 'package:solducci/views/reset_password_page.dart';
import 'package:solducci/views/signup_page.dart';
import 'package:solducci/widgets/auth/sign_out_dialog.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MockAuthService extends Mock implements AuthService {}

class _MockDeviceData extends Mock implements DeviceDataService {}

const _email = 'anna@example.com';
const _password = 'Abcdefg1';

void main() {
  late _MockDeviceData device;
  setUp(() {
    device = _MockDeviceData();
    when(() => device.hasUnsentCaptures()).thenAnswer((_) async => false);
  });

  group('sign-out dialog', () {
    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSignOutDialog(context, service: device),
            child: const Text('OPEN'),
          ),
        ),
      ));
      await tester.tap(find.text('OPEN'));
      await tester.pumpAndSettle();
    }

    testWidgets('leaving it changes nothing', (tester) async {
      await open(tester);
      expect(find.textContaining('sveglie non suoneranno'), findsOneWidget);
      expect(find.textContaining('cattura non ancora salvata'), findsNothing);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(find.byType(SignOutDialog), findsNothing);

      await tester.tap(find.text('OPEN'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byType(SignOutDialog), findsNothing);
      verifyNever(() => device.signOut());
    });

    testWidgets('signs out once and cannot be closed meanwhile', (tester) async {
      when(() => device.signOut()).thenAnswer((_) => Completer<void>().future);
      await open(tester);
      final button = find.text('Esci');
      await tester.tap(button);
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();
      await tester.tapAt(const Offset(5, 5));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SignOutDialog), findsOneWidget);
      expect(button, findsNothing);
      verify(() => device.signOut()).called(1);
    });

    testWidgets('warns of a capture that would be lost', (tester) async {
      when(() => device.hasUnsentCaptures()).thenAnswer((_) async => true);
      await open(tester);
      expect(find.textContaining('cattura non ancora salvata'), findsOneWidget);
    });

    testWidgets('says when it could not finish', (tester) async {
      when(() => device.signOut()).thenThrow(Exception('x'));
      await open(tester);
      await tester.tap(find.text('Esci'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Uscita non completata'), findsOneWidget);
    });

    testWidgets('fits a small screen with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      when(() => device.hasUnsentCaptures()).thenAnswer((_) async => true);
      await open(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Esci').hitTestable(), findsOneWidget);
    });
  });

  group('signing in on the device of another user restarts only once it is complete', () {
    late _MockAuthService auth;
    late List<String> calls;
    setUp(() {
      auth = _MockAuthService();
      calls = [];
      when(() => device.claimAfterSignIn()).thenAnswer((_) async {
        calls.add('claim');
        return true; // restarting: the page must not go on
      });
    });

    /// Without a router: going to another page would be an error.
    Future<void> submit(
        WidgetTester tester, Widget page, Map<String, String> fields, String button) async {
      await tester.pumpWidget(MaterialApp(home: page));
      for (final field in fields.entries) {
        await tester.enterText(find.widgetWithText(TextFormField, field.key), field.value);
      }
      final submit = find.widgetWithText(FilledButton, button);
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsNothing);
    }

    testWidgets('login', (tester) async {
      when(() => auth.signInWithPassword(_email, _password)).thenAnswer((_) async {
        calls.add('login');
        return AuthResponse();
      });
      await submit(tester, LoginPage(authService: auth, deviceData: device),
          {'Email': _email, 'Password': _password}, 'Accedi');
      expect(calls, ['login', 'claim']);
    });

    testWidgets('password reset', (tester) async {
      when(() => auth.verifyRecoveryCode(_email, '123456'))
          .thenAnswer((_) async => calls.add('code'));
      when(() => auth.updatePassword(_password)).thenAnswer((_) async {
        calls.add('password');
        return true;
      });
      await submit(
          tester,
          ResetPasswordPage(email: _email, authService: auth, deviceData: device),
          {'Codice': '123456', 'Nuova password': _password, 'Ripeti la password': _password},
          'Salva password');
      expect(calls, ['code', 'password', 'claim']);
    });

    testWidgets('confirmed sign-up', (tester) async {
      when(() => auth.confirmSignUp(_email, '123456', password: _password))
          .thenAnswer((_) async => calls.add('confirm'));
      await submit(
          tester,
          ConfirmEmailPage(
              args: const ConfirmEmailArgs(_email, password: _password),
              authService: auth,
              deviceData: device),
          {'Codice': '123456'},
          'Conferma');
      expect(calls, ['confirm', 'claim']);
    });

    testWidgets('sign-up without a code', (tester) async {
      when(() => auth.signUpWithPassword(_email, _password, nickname: 'Anna'))
          .thenAnswer((_) async {
        calls.add('signup');
        return true;
      });
      await submit(
          tester,
          SignupPage(authService: auth, deviceData: device),
          {
            'Nickname': 'Anna',
            'Email': _email,
            'Password': _password,
            'Ripeti la password': _password,
          },
          'Registrati');
      expect(calls, ['signup', 'claim']);
    });
  });
}
