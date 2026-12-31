import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:solducci/features/time_management/services/alarm_platform.dart';
import 'package:solducci/models/alarm_clock.dart';
import 'package:solducci/models/routine.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Schedules on this device the reminders and alarms of routines ([RoutineAlarm])
/// and the standalone ones ([AlarmClock]).
///
/// Reminders are local notifications. Alarms go to the native alarm clock on
/// Android ([AlarmPlatform]), which rings and opens the full-screen page; on
/// other platforms they fall back to a high-priority notification.
///
/// Safe on non-mobile platforms (Web/Windows tests no-op cleanly).
class RoutineAlarmScheduler {
  static final RoutineAlarmScheduler _instance = RoutineAlarmScheduler._internal();
  factory RoutineAlarmScheduler() => _instance;
  RoutineAlarmScheduler._internal();

  static const String pushChannelId = 'solducci_routine_push';
  static const AlarmPlatform _alarms = AlarmPlatform();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  bool get _isSupportedPlatform {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  /// Initializes timezone database and native notification plugin.
  Future<void> initialize() async {
    if (_initialized || !_isSupportedPlatform) return;

    try {
      tz_data.initializeTimeZones();
      // Align tz.local with device local offset if not already set
      _configureLocalTimezone();

      const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );

      await _plugin.initialize(
        const InitializationSettings(
          android: androidSettings,
          iOS: darwinSettings,
          macOS: darwinSettings,
        ),
      );

      _initialized = true;
    } catch (e) {
      debugPrint('RoutineAlarmScheduler.initialize warning: $e');
    }
  }

  void _configureLocalTimezone() {
    try {
      final now = DateTime.now();
      final later = now.add(const Duration(days: 182));
      final loc = pickLocalLocation(
        tz.timeZoneDatabase.locations.values,
        nowUtc: now.toUtc(),
        laterUtc: later.toUtc(),
        offsetNow: now.timeZoneOffset,
        offsetLater: later.timeZoneOffset,
      );
      if (loc != null) tz.setLocalLocation(loc);
    } catch (_) {
      // Fallback to UTC if timezone database lookup fails
    }
  }

  /// Picks the tz location matching the device offset both now and in ~6
  /// months, so DST transitions are honoured (a plain "same offset today"
  /// match can select a zone without DST and shift alarms by one hour).
  /// Prefers `Europe/Rome` when it matches.
  @visibleForTesting
  static tz.Location? pickLocalLocation(
    Iterable<tz.Location> locations, {
    required DateTime nowUtc,
    required DateTime laterUtc,
    required Duration offsetNow,
    required Duration offsetLater,
  }) {
    bool matches(tz.Location loc) =>
        loc.timeZone(nowUtc.millisecondsSinceEpoch).offset ==
            offsetNow.inMilliseconds &&
        loc.timeZone(laterUtc.millisecondsSinceEpoch).offset ==
            offsetLater.inMilliseconds;

    tz.Location? fallback;
    for (final loc in locations) {
      if (!matches(loc)) continue;
      if (loc.name == 'Europe/Rome') return loc;
      fallback ??= loc;
    }
    return fallback;
  }

  /// Requests OS notification (and Android exact-alarm) permissions.
  ///
  /// The exact-alarm and full-screen settings pages are only opened when the
  /// permission is actually missing, so saving a routine does not bounce the
  /// user to system settings every time.
  Future<bool> requestPermissions({bool needsFullScreen = false}) async {
    if (!_isSupportedPlatform) return false;
    await initialize();

    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final androidImpl = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        if (androidImpl == null) return false;
        final notifGranted =
            await androidImpl.requestNotificationsPermission() ?? true;
        final canExact =
            await androidImpl.canScheduleExactNotifications() ?? true;
        if (!canExact) {
          await androidImpl.requestExactAlarmsPermission();
        }
        if (needsFullScreen) {
          await androidImpl.requestFullScreenIntentPermission();
        }
        return notifGranted;
      }

      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final iosImpl = _plugin.resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();
        return await iosImpl?.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            ) ??
            false;
      }
    } catch (e) {
      debugPrint('RoutineAlarmScheduler.requestPermissions warning: $e');
    }
    return false;
  }

  // ============================================================================
  // PURE DETERMINISTIC HELPERS (Unit-testable)
  // ============================================================================

  static String routinePrefix(String templateId) => 'routine:$templateId:';
  static String clockPrefix(String clockId) => 'clock:$clockId:';

  /// Deterministic positive 31-bit notification id for a [PlannedAlarm.key].
  static int notificationIdForKey(String key) {
    int hash = 2166136261;
    for (final code in key.codeUnits) {
      hash ^= code;
      hash = (hash * 16777619) & 0x7FFFFFFF;
    }
    return hash;
  }

  /// Computes the next local [DateTime] when an alarm should trigger,
  /// respecting [offsetMinutes] relative to [targetTime] and skipping the
  /// occurrence belonging to the paused day.
  static DateTime computeNextTriggerTime({
    required DateTime now,
    required int dayOfWeek,
    required TimeOfDay targetTime,
    required int offsetMinutes,
    DateTime? isPausedForToday,
  }) {
    final daysUntil = (dayOfWeek - now.weekday + 7) % 7;
    // Starts one week back: a positive offset can push last week's occurrence
    // past midnight and still be ahead of now.
    for (int week = -1;; week++) {
      final day = DateTime(now.year, now.month, now.day + daysUntil + week * 7);
      final trigger = DateTime(
        day.year,
        day.month,
        day.day,
        targetTime.hour,
        targetTime.minute + offsetMinutes,
      );
      final isPaused = isPausedForToday != null &&
          isPausedForToday.year == day.year &&
          isPausedForToday.month == day.month &&
          isPausedForToday.day == day.day;
      if (trigger.isAfter(now) && !isPaused) return trigger;
    }
  }

  /// Everything the device must register for [template].
  static List<PlannedAlarm> planRoutine({
    required RoutineTemplate template,
    required List<RoutineSchedule> schedules,
    required List<RoutineAlarm> alarms,
    required DateTime now,
  }) {
    if (!template.isActive) return const [];
    final planned = <String, PlannedAlarm>{};
    for (final schedule in schedules) {
      for (final alarm in alarms) {
        final next = computeNextTriggerTime(
          now: now,
          dayOfWeek: schedule.dayOfWeek,
          targetTime: schedule.targetTime,
          offsetMinutes: alarm.minutesFromStart(template.durationMinutes),
          isPausedForToday: schedule.isPausedForToday,
        );
        final key = '${routinePrefix(template.id)}${next.weekday}:'
            '${next.hour * 60 + next.minute}:${alarm.alarmType}:${alarm.label}';
        planned[key] = PlannedAlarm(
          key: key,
          title: template.name,
          label: alarm.label,
          isFullAlarm: alarm.alarmType == AlarmClock.typeAlarm,
          next: next,
          holdUntilNext: schedule.isPausedForToday != null,
        );
      }
    }
    return planned.values.toList();
  }

  /// Everything the device must register for a standalone [clock].
  static List<PlannedAlarm> planClock(AlarmClock clock, DateTime now) {
    if (!clock.isActiveAt(now)) return const [];
    final title = clock.label.isEmpty ? 'Sveglia' : clock.label;
    if (clock.isOneShot) {
      return [
        PlannedAlarm(
          key: '${clockPrefix(clock.id)}once',
          title: title,
          label: '',
          isFullAlarm: clock.isFullAlarm,
          next: clock.onceAt!,
          weekly: false,
        ),
      ];
    }
    return [
      for (final day in clock.days)
        PlannedAlarm(
          key: '${clockPrefix(clock.id)}$day',
          title: title,
          label: '',
          isFullAlarm: clock.isFullAlarm,
          next: computeNextTriggerTime(
            now: now,
            dayOfWeek: day,
            targetTime: clock.time,
            offsetMinutes: 0,
          ),
        ),
    ];
  }

  // ============================================================================
  // SCHEDULING & CANCELLATION
  // ============================================================================

  Future<void> cancelRoutineAlarms(String templateId) =>
      _apply(routinePrefix(templateId), const []);

  Future<void> cancelClock(String clockId) => _apply(clockPrefix(clockId), const []);

  /// Synchronizes the OS alarms of one routine.
  Future<void> syncRoutineAlarms({
    required RoutineTemplate template,
    required List<RoutineSchedule> schedules,
    required List<RoutineAlarm> alarms,
  }) =>
      _apply(
        routinePrefix(template.id),
        planRoutine(
          template: template,
          schedules: schedules,
          alarms: alarms,
          now: DateTime.now(),
        ),
      );

  Future<void> syncClock(AlarmClock clock) =>
      _apply(clockPrefix(clock.id), planClock(clock, DateTime.now()));

  /// Replaces every alarm on the device, also clearing those deleted from
  /// another device or registered by an older app version.
  Future<void> replaceAll(List<PlannedAlarm> planned) async {
    for (final prefix in ['routine:', 'clock:']) {
      await _apply(
        prefix,
        planned.where((a) => a.key.startsWith(prefix)).toList(),
        askPermissions: false,
      );
    }
  }

  /// For a sign-out: removes the snoozed alarms too, which [replaceAll] leaves.
  Future<void> clearDevice() async {
    await replaceAll(const []);
    await _apply('snooze:', const [], askPermissions: false);
  }

  Future<void> _apply(
    String prefix,
    List<PlannedAlarm> planned, {
    bool askPermissions = true,
  }) async {
    if (!_isSupportedPlatform) return;
    await initialize();
    if (!_initialized) return;

    try {
      final pending = await _plugin.pendingNotificationRequests();
      for (final request in pending) {
        final key = request.payload;
        // Older versions scheduled without a payload: those are stale.
        if (key == null || key.isEmpty || key.startsWith(prefix)) {
          await _plugin.cancel(request.id);
        }
      }
    } catch (e) {
      debugPrint('RoutineAlarmScheduler cancel warning: $e');
    }

    if (askPermissions && planned.isNotEmpty) {
      await requestPermissions(needsFullScreen: planned.any((a) => a.isFullAlarm));
    }

    final native = AlarmPlatform.isSupported
        ? planned.where((a) => a.isFullAlarm).toList()
        : const <PlannedAlarm>[];
    if (AlarmPlatform.isSupported) {
      try {
        await _alarms.replace(prefix, native);
      } catch (e) {
        debugPrint('RoutineAlarmScheduler native alarm warning: $e');
      }
    }
    for (final alarm in planned) {
      if (!native.contains(alarm)) await _scheduleNotification(alarm);
    }
  }

  Future<void> _scheduleNotification(PlannedAlarm alarm) async {
    const androidDetails = AndroidNotificationDetails(
      pushChannelId,
      'Promemoria Routine',
      channelDescription: 'Notifiche promemoria per le routine di Time Management',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
    );
    final darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      interruptionLevel: alarm.isFullAlarm ? InterruptionLevel.timeSensitive : null,
    );
    final details = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
      macOS: darwinDetails,
    );

    Future<void> schedule(AndroidScheduleMode mode) => _plugin.zonedSchedule(
          notificationIdForKey(alarm.key),
          alarm.title,
          alarm.label,
          tz.TZDateTime.from(alarm.next, tz.local),
          details,
          payload: alarm.key,
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents:
              alarm.weekly ? DateTimeComponents.dayOfWeekAndTime : null,
        );

    try {
      await schedule(AndroidScheduleMode.exactAllowWhileIdle);
    } catch (_) {
      // Exact alarms denied: a late reminder is better than none.
      try {
        await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
      } catch (e) {
        debugPrint('RoutineAlarmScheduler.zonedSchedule failed: $e');
      }
    }
  }
}
