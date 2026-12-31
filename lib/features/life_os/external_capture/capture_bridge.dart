import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';

/// The floating bubble: what the user chose, and whether Android allows it.
class BubbleState {
  final bool supported;
  final bool enabled;
  final bool permitted;

  const BubbleState({required this.supported, required this.enabled, required this.permitted});
}

/// Where the floating icon is when the capture window opens.
class BubbleAnchor {
  final bool onRight;

  /// Share of the available height, from 0 at the top to 1 at the bottom.
  final double height;

  /// Its exact corner in this window, in physical pixels.
  final Offset? offset;

  const BubbleAnchor({required this.onRight, required this.height, this.offset});
}

/// Dart end of the native `SessionBroker` and `CaptureEngineHost`.
///
/// The app and the capture window run in two Flutter engines of one process;
/// the native side is the only thing they share. Where it does not exist (other
/// platforms, tests) every call is a harmless no-op.
class CaptureBridge {
  static const channel = MethodChannel('com.gokugunz.solducci/capture');

  const CaptureBridge();

  bool get isSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    if (!isSupported) return null;
    try {
      return await channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('Capture bridge: $method failed (${e.code})');
      return null;
    }
  }

  void setHandler(Future<Object?> Function(MethodCall call)? handler) {
    if (isSupported) channel.setMethodCallHandler(handler);
  }

  // --- Session lock -------------------------------------------------------

  /// Waits for the right to refresh the session, at most [maxWait]: after that
  /// the lock is taken over. Returns null where there is nobody to coordinate with.
  Future<int?> acquire(Duration maxWait) => _call<int>('acquire', maxWait.inMilliseconds);

  /// False once someone took over the lock: the late result must be dropped.
  Future<bool> isCurrent(int epoch) async => await _call<bool>('isCurrent', epoch) ?? false;

  Future<void> release(int epoch) => _call<void>('release', epoch);

  // --- Called by the app --------------------------------------------------

  Future<void> mainReady() => _call<void>('mainReady');
  Future<void> mainUnavailable() => _call<void>('mainUnavailable');

  /// Stops the capture window, if any: its user is no longer signed in.
  Future<void> signedOut() => _call<void>('signedOut');

  /// Lets the capture engine finish, without any window, what it had left.
  Future<void> resumePending() => _call<void>('resumePending');

  // --- Floating bubble, from the app's settings ----------------------------

  Future<BubbleState> bubbleState() async {
    final state = await _callMap('bubbleState', null) ?? const {};
    return BubbleState(
      supported: state['supported'] == true,
      enabled: state['enabled'] == true,
      permitted: state['permitted'] == true,
    );
  }

  Future<void> setBubbleEnabled(bool enabled) => _call<void>('setBubbleEnabled', enabled);
  Future<void> openOverlaySettings() => _call<void>('openOverlaySettings');
  Future<void> openAppInfo() => _call<void>('openAppInfo');

  /// `version`, `package`, `device` and `system`; empty where not known.
  Future<Map<String, Object?>> appInfo() async => await _callMap('appInfo', null) ?? const {};

  // --- Called by the capture window ---------------------------------------

  /// Null when there is no icon on screen. Waits for the window to be in place.
  Future<BubbleAnchor?> bubbleAnchor() async {
    final anchor = await _callMap('bubbleAnchor', null);
    if (anchor == null) return null;
    return BubbleAnchor(
      onRight: anchor['onRight'] == true,
      height: (anchor['height'] as num).toDouble(),
      offset: Offset((anchor['x'] as num).toDouble(), (anchor['y'] as num).toDouble()),
    );
  }

  /// This window is on screen, with its own icon if needed: the native one hides.
  Future<void> bubbleTaken() => _call<void>('bubbleTaken');

  Future<void> moveBubble({required bool onRight, required double height}) =>
      _call<void>('moveBubble', {'onRight': onRight, 'height': height});

  /// Asks the app for its session. `who` is `main`, `wait` (starting up),
  /// `timeout` or `none`; with `main` the map also carries the app's reply.
  Future<Map<String, Object?>> mainSession({required bool refresh}) async =>
      await _callMap('mainSession', refresh) ?? const {'who': 'none'};

  Future<Map<String, Object?>?> _callMap(String method, Object? arguments) async =>
      (await _call<Map<Object?, Object?>>(method, arguments))?.cast<String, Object?>();

  /// Tells the native side this engine listens. Returns whether a window is open.
  Future<bool> captureStarted() async => await _call<bool>('captureStarted') ?? false;

  /// While busy the engine is kept alive even after its window closes.
  Future<void> setBusy(bool busy) => _call<void>('setBusy', busy);
  Future<void> close() => _call<void>('close');
  Future<void> openApp() => _call<void>('openApp');

  /// Opens the app on an entity, or on one of its items.
  Future<void> openEntity(String entityId, {MetaEntityItem? item}) => _call<void>(
        'openEntity',
        item == null
            ? entityId
            : {'id': entityId, 'item_kind': item.kind.name, 'item_id': item.id},
      );
  Future<void> seedsChanged() => _call<void>('seedsChanged');

  /// Expenses or incomes: what they change is the same.
  Future<void> expensesChanged() => _call<void>('seedsChanged', 'expenses');
  Future<void> eventsChanged() => _call<void>('seedsChanged', 'events');

  /// Whether [openList] leads anywhere.
  bool get canOpenList => true;

  /// Opens in the app what was captured: a list, or the thing itself for the
  /// kinds that live in none.
  Future<void> openList(CaptureKind kind, String id) =>
      _call<void>('openCaptured', {'kind': kind.name, 'id': id});
}
