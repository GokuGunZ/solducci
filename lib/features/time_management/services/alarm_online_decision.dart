import 'dart:async';

/// Result of a single pre-ring HTTP check.
enum AlarmCheckStatus { ok, notFoundOrDisabled, unauthorizedOrError }

/// Pure, platform-independent coordinator mirroring the native
/// `AlarmOnlineCheck` + `AlarmReceiver` 3-second deadline contract:
/// - Rings at most once.
/// - On deadline expiry, 401, or any error, rings immediately (fail-open).
/// - Late responses after the deadline are ignored and never delete alarms.
/// - Only an in-time definitive `notFoundOrDisabled` suppresses the ring and
///   removes the stale registration.
class AlarmOnlineDecision {
  static const Duration totalTimeout = Duration(seconds: 3);

  static Future<bool> shouldRingWithDeadline({
    required Future<AlarmCheckStatus> Function() check,
    required Future<void> Function() onRemoveStale,
    Duration timeout = totalTimeout,
  }) async {
    final completer = Completer<bool>();
    var cancelled = false;

    final timer = Timer(timeout, () {
      if (!completer.isCompleted) {
        cancelled = true;
        completer.complete(true);
      }
    });

    unawaited(
      check().then((status) async {
        if (cancelled || completer.isCompleted) return;
        timer.cancel();
        if (status == AlarmCheckStatus.notFoundOrDisabled) {
          await onRemoveStale();
          if (!completer.isCompleted) completer.complete(false);
        } else {
          if (!completer.isCompleted) completer.complete(true);
        }
      }).catchError((_) {
        if (cancelled || completer.isCompleted) return;
        timer.cancel();
        completer.complete(true);
      }),
    );

    return completer.future;
  }
}
