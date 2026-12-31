import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:solducci/core/config/supabase_config.dart';
import 'package:solducci/features/life_os/external_capture/capture_bridge.dart';
import 'package:solducci/features/life_os/external_capture/capture_destinations.dart';

const config = SupabaseConfig(url: 'http://demo.example.test', anonKey: 'anon');

/// Stands in for the Kotlin side: the lock, and the app's answers.
class FakeNative {
  final calls = <String>[];
  int epoch = 0;
  bool held = false;

  /// What `mainSession` answers; `none` when the app is not running.
  Map<String, Object?> Function(bool refresh) main = (_) => {'who': 'none'};

  Map<String, Object?> bubble = {'supported': true, 'enabled': false, 'permitted': false};

  /// The app and the device, as Android tells them.
  Map<String, Object?>? info;

  /// Where the floating icon is; null when there is none.
  Map<String, Object?>? anchor;

  /// Runs when the lock is granted, e.g. to take it over.
  void Function()? onAcquired;

  void install() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(CaptureBridge.channel, _handle);
    addTearDown(() => messenger.setMockMethodCallHandler(CaptureBridge.channel, null));
  }

  Future<Object?> _handle(MethodCall call) async {
    calls.add(call.method);
    switch (call.method) {
      case 'acquire':
        held = true;
        final granted = ++epoch;
        onAcquired?.call();
        return granted;
      case 'isCurrent':
        return call.arguments == epoch;
      case 'release':
        if (call.arguments == epoch) held = false;
      case 'mainSession':
        return main(call.arguments as bool);
      case 'bubbleAnchor':
        return anchor;
      case 'appInfo':
        return info;
      case 'bubbleState':
        return bubble;
      case 'setBubbleEnabled':
        bubble = {...bubble, 'enabled': call.arguments};
      case 'captureStarted':
        return true;
    }
    return null;
  }

  /// Calls Dart the way the native side does.
  Future<Object?> send(String method, [Object? arguments]) async {
    final codec = CaptureBridge.channel.codec;
    final reply = Completer<Object?>();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
      CaptureBridge.channel.name,
      codec.encodeMethodCall(MethodCall(method, arguments)),
      (data) => reply.complete(data == null ? null : codec.decodeEnvelope(data)),
    );
    return reply.future;
  }
}

String _jwt(String user, DateTime expiry) {
  String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  final claims = {'sub': user, 'exp': expiry.millisecondsSinceEpoch ~/ 1000};
  return '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part(claims)}.c2ln';
}

Map<String, dynamic> sessionJson({
  String user = 'user-1',
  required String refreshToken,
  Duration validFor = const Duration(hours: 1),
}) =>
    {
      'access_token': _jwt(user, DateTime.now().add(validFor)),
      'token_type': 'bearer',
      'expires_in': validFor.inSeconds,
      'refresh_token': refreshToken,
      'user': {
        'id': user,
        'aud': 'authenticated',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'created_at': '2026-01-01T00:00:00Z',
      },
    };

/// Counts refreshes and answers them with [reply].
class FakeAuthServer {
  int refreshes = 0;
  FutureOr<http.Response> Function() reply =
      () => http.Response(jsonEncode(sessionJson(refreshToken: 'rt2')), 200);

  late final client = MockClient((request) async {
    expect(request.url.path, '/auth/v1/token');
    refreshes++;
    return reply();
  });
}

class FakeDestinations extends Fake implements CaptureDestinationRepository {
  List<CaptureDestination> groups;
  bool offline = false;
  FakeDestinations([this.groups = const []]);

  @override
  Future<List<CaptureDestination>> forUser(String userId) async {
    if (offline) throw Exception('offline');
    return groups;
  }

  @override
  Future<bool> isMember({required String userId, required String groupId}) async {
    if (offline) throw Exception('offline');
    return groups.any((g) => g.groupId == groupId);
  }
}
