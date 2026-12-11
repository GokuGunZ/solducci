import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:solducci/models/routine.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Native local notification & alarm scheduler for Time Management routines (M4).
///
/// Safe on non-mobile platforms (Web/Windows tests no-op cleanly).
class RoutineAlarmScheduler {
  static final RoutineAlarmScheduler _instance = RoutineAlarmScheduler._internal();
  factory RoutineAlarmScheduler() => _instance;
  RoutineAlarmScheduler._internal();

  static const String pushChannelId = 'solducci_routine_push';
  static const String alarmChannelId = 'solducci_routine_alarm';
  static const int _maxAlarmsPerRoutine = 20;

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

  /// Generates a deterministic positive 31-bit notification ID for a
  /// `(templateId, dayOfWeek, alarmIndex)` tuple.
  static int notificationIdFor({
    required String templateId,
    required int dayOfWeek,
    required int alarmIndex,
  }) {
    int hash = 2166136261;
    for (final code in templateId.codeUnits) {
      hash ^= code;
      hash = (hash * 16777619) & 0x7FFFFFFF;
    }
    // Keep room for dayOfWeek (1..7) and alarmIndex (0..19)
    final base = (hash % 10000000) * 200;
    return base + (dayOfWeek * _maxAlarmsPerRoutine) + (alarmIndex % _maxAlarmsPerRoutine);
  }

  /// Computes the next local [DateTime] when an alarm should trigger,
  /// respecting [offsetMinutes] relative to [targetTime] and skipping
  /// today if [isPausedForToday] matches the trigger date or if the time passed.
  static DateTime computeNextTriggerTime({
    required DateTime now,
    required int dayOfWeek,
    required TimeOfDay targetTime,
    required int offsetMinutes,
    DateTime? isPausedForToday,
  }) {
    final daysUntil = (dayOfWeek - now.weekday + 7) % 7;
    final targetDay = DateTime(now.year, now.month, now.day)
        .add(Duration(days: daysUntil));

    DateTime trigger = DateTime(
      targetDay.year,
      targetDay.month,
      targetDay.day,
      targetTime.hour,
      targetTime.minute,
    ).add(Duration(minutes: offsetMinutes));

    final isPausedThatDay = isPausedForToday != null &&
        isPausedForToday.year == trigger.year &&
        isPausedForToday.month == trigger.month &&
        isPausedForToday.day == trigger.day;

    if (!trigger.isAfter(now) || isPausedThatDay) {
      trigger = trigger.add(const Duration(days: 7));
    }

    return trigger;
  }

  // ============================================================================
  // SCHEDULING & CANCELLATION
  // ============================================================================

  /// Cancels all scheduled notifications previously registered for [templateId].
  Future<void> cancelRoutineAlarms(String templateId) async {
    if (!_isSupportedPlatform) return;
    await initialize();
    if (!_initialized) return;

    try {
      for (int day = 1; day <= 7; day++) {
        for (int idx = 0; idx < _maxAlarmsPerRoutine; idx++) {
          final id = notificationIdFor(
            templateId: templateId,
            dayOfWeek: day,
            alarmIndex: idx,
          );
          await _plugin.cancel(id);
        }
      }
    } catch (e) {
      debugPrint('RoutineAlarmScheduler.cancelRoutineAlarms warning: $e');
    }
  }

  /// Synchronizes native OS notifications/alarms for [template].
  Future<void> syncRoutineAlarms({
    required RoutineTemplate template,
    required List<RoutineSchedule> schedules,
    required List<RoutineAlarm> alarms,
  }) async {
    if (!_isSupportedPlatform) return;
    await initialize();
    if (!_initialized) return;

    await cancelRoutineAlarms(template.id);
    if (!template.isActive || schedules.isEmpty || alarms.isEmpty) return;

    await requestPermissions(
      needsFullScreen: alarms.any((a) => a.alarmType == 'native_aggressive'),
    );
    final now = DateTime.now();

    for (final schedule in schedules) {
      for (int i = 0; i < alarms.length && i < _maxAlarmsPerRoutine; i++) {
        final alarm = alarms[i];
        final isAggressive = alarm.alarmType == 'native_aggressive';
        final triggerLocal = computeNextTriggerTime(
          now: now,
          dayOfWeek: schedule.dayOfWeek,
          targetTime: schedule.targetTime,
          offsetMinutes: alarm.offsetMinutes,
          isPausedForToday: schedule.isPausedForToday,
        );
        final tzTrigger = tz.TZDateTime.from(triggerLocal, tz.local);

        final id = notificationIdFor(
          templateId: template.id,
          dayOfWeek: schedule.dayOfWeek,
          alarmIndex: i,
        );

        final androidDetails = AndroidNotificationDetails(
          isAggressive ? alarmChannelId : pushChannelId,
          isAggressive ? 'Sveglie Routine' : 'Promemoria Routine',
          channelDescription: isAggressive
              ? 'Sveglie ad alta priorità per le routine di Time Management'
              : 'Notifiche promemoria per le routine di Time Management',
          importance: isAggressive ? Importance.max : Importance.high,
          priority: isAggressive ? Priority.max : Priority.high,
          fullScreenIntent: isAggressive,
          audioAttributesUsage:
              isAggressive ? AudioAttributesUsage.alarm : AudioAttributesUsage.notification,
          category: isAggressive
              ? AndroidNotificationCategory.alarm
              : AndroidNotificationCategory.reminder,
          // FLAG_INSISTENT (4): an alarm keeps ringing until dismissed.
          additionalFlags: isAggressive ? Int32List.fromList([4]) : null,
        );

        const darwinDetails = DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        );

        final details = NotificationDetails(
          android: androidDetails,
          iOS: darwinDetails,
          macOS: darwinDetails,
        );

        try {
          await _plugin.zonedSchedule(
            id,
            template.name,
            alarm.label,
            tzTrigger,
            details,
            androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
            uiLocalNotificationDateInterpretation:
                UILocalNotificationDateInterpretation.absoluteTime,
            matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
          );
        } catch (e) {
          // Graceful fallback if exact alarms permission is denied on Android 14+
          try {
            await _plugin.zonedSchedule(
              id,
              template.name,
              alarm.label,
              tzTrigger,
              details,
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
              uiLocalNotificationDateInterpretation:
                  UILocalNotificationDateInterpretation.absoluteTime,
              matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
            );
          } catch (inner) {
            debugPrint('RoutineAlarmScheduler.zonedSchedule failed: $inner');
          }
        }
      }
    }
  }
}
