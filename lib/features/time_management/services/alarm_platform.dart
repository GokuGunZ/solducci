import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// One alarm or reminder to register on the device.
@immutable
class PlannedAlarm {
  /// Stable identity, e.g. `routine:<id>:...` or `clock:<id>:...`.
  final String key;
  final String title;
  final String label;

  /// true = full-screen alarm, false = plain notification.
  final bool isFullAlarm;

  /// Next instant it must strike.
  final DateTime next;

  /// true = repeats every week on the weekday and time of [next].
  final bool weekly;

  /// Nothing may strike before [next] (the routine is paused for today).
  final bool holdUntilNext;

  const PlannedAlarm({
    required this.key,
    required this.title,
    required this.label,
    required this.isFullAlarm,
    required this.next,
    this.weekly = true,
    this.holdUntilNext = false,
  });

  Map<String, dynamic> toNative() => {
        'key': key,
        'title': title,
        'label': label,
        'weekday': weekly ? next.weekday : 0,
        'minuteOfDay': next.hour * 60 + next.minute,
        'onceAt': weekly ? 0 : next.millisecondsSinceEpoch,
        'notBefore': holdUntilNext ? next.millisecondsSinceEpoch : 0,
      };
}

/// How alarms ring on this phone, plus the state of the OS permissions.
@immutable
class AlarmSoundSettings {
  final String mode; // sound_vibrate | sound | vibrate
  final String soundTitle;
  final bool crescendo;
  final int snoozeMinutes;
  final int autoSilenceMinutes;
  final double volume;
  final bool canNotify;
  final bool canExact;
  final bool canFullScreen;
  final bool canOverlay;

  const AlarmSoundSettings({
    this.mode = 'sound_vibrate',
    this.soundTitle = 'Predefinito del telefono',
    this.crescendo = true,
    this.snoozeMinutes = 10,
    this.autoSilenceMinutes = 10,
    this.volume = 1,
    this.canNotify = true,
    this.canExact = true,
    this.canFullScreen = true,
    this.canOverlay = true,
  });

  factory AlarmSoundSettings.fromMap(Map<dynamic, dynamic> m) => AlarmSoundSettings(
        mode: m['mode'] as String,
        soundTitle: m['soundTitle'] as String,
        crescendo: m['crescendo'] as bool,
        snoozeMinutes: m['snoozeMinutes'] as int,
        autoSilenceMinutes: m['autoSilenceMinutes'] as int,
        volume: (m['volume'] as num).toDouble(),
        canNotify: m['canNotify'] as bool,
        canExact: m['canExact'] as bool,
        canFullScreen: m['canFullScreen'] as bool,
        canOverlay: m['canOverlay'] as bool,
      );

  AlarmSoundSettings copyWith({
    String? mode,
    bool? crescendo,
    int? snoozeMinutes,
    int? autoSilenceMinutes,
    double? volume,
  }) =>
      AlarmSoundSettings(
        mode: mode ?? this.mode,
        soundTitle: soundTitle,
        crescendo: crescendo ?? this.crescendo,
        snoozeMinutes: snoozeMinutes ?? this.snoozeMinutes,
        autoSilenceMinutes: autoSilenceMinutes ?? this.autoSilenceMinutes,
        volume: volume ?? this.volume,
        canNotify: canNotify,
        canExact: canExact,
        canFullScreen: canFullScreen,
        canOverlay: canOverlay,
      );
}

typedef NextAlarm = ({DateTime at, String title, String label});

/// The alarm ringing right now.
typedef RingingAlarm = ({String title, String label, int snoozeMinutes});

RingingAlarm? _ringingFromMap(Object? raw) {
  if (raw is! Map) return null;
  return (
    title: raw['title'] as String? ?? '',
    label: raw['label'] as String? ?? '',
    snoozeMinutes: raw['snoozeMinutes'] as int? ?? 10,
  );
}

/// Bridge to the native Android alarm clock (see `AlarmChannel.kt`).
class AlarmPlatform {
  static const _channel = MethodChannel('com.gokugunz.solducci/alarms');

  const AlarmPlatform();

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Replaces every registered alarm whose key starts with [prefix].
  Future<void> replace(String prefix, List<PlannedAlarm> alarms) =>
      _channel.invokeMethod('replace', {
        'prefix': prefix,
        'alarms': [for (final a in alarms) a.toNative()],
      });

  Future<NextAlarm?> nextAlarm() async {
    final m = await _channel.invokeMapMethod<String, dynamic>('nextAlarm');
    if (m == null) return null;
    return (
      at: DateTime.fromMillisecondsSinceEpoch(m['at'] as int),
      title: m['title'] as String,
      label: m['label'] as String,
    );
  }

  Future<AlarmSoundSettings> getSettings() async =>
      AlarmSoundSettings.fromMap((await _channel.invokeMapMethod('getSettings'))!);

  Future<AlarmSoundSettings> saveSettings(AlarmSoundSettings s) async =>
      AlarmSoundSettings.fromMap((await _channel.invokeMapMethod('setSettings', {
        'mode': s.mode,
        'crescendo': s.crescendo,
        'snoozeMinutes': s.snoozeMinutes,
        'autoSilenceMinutes': s.autoSilenceMinutes,
      }))!);

  Future<void> setVolume(double volume) => _channel.invokeMethod('setVolume', volume);

  /// Opens the system ringtone picker, which previews each sound.
  Future<AlarmSoundSettings> pickSound() async =>
      AlarmSoundSettings.fromMap((await _channel.invokeMapMethod('pickSound'))!);

  Future<void> openPermission(String kind) =>
      _channel.invokeMethod('openPermission', kind);

  /// Rings a real alarm after [seconds].
  Future<void> test({int seconds = 5}) => _channel.invokeMethod('test', seconds);

  static final _ringing = ValueNotifier<RingingAlarm?>(null);
  static bool _listening = false;

  /// The alarm ringing right now (null = silence), kept up to date by the
  /// native side. Call [refreshRinging] when the app comes back to the front.
  ValueListenable<RingingAlarm?> get ringing {
    if (!_listening && isSupported) {
      _listening = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'ringingChanged') {
          _ringing.value = _ringingFromMap(call.arguments);
        }
      });
      refreshRinging();
    }
    return _ringing;
  }

  Future<void> refreshRinging() async {
    if (!isSupported) return;
    try {
      _ringing.value = _ringingFromMap(await _channel.invokeMethod('getRinging'));
    } catch (e) {
      debugPrint('AlarmPlatform.refreshRinging: $e');
    }
  }

  /// Opens the full-screen page of the ringing alarm.
  Future<void> openRinging() => _channel.invokeMethod('openRinging');

  Future<void> dismissRinging() => _channel.invokeMethod('dismissRinging');

  /// [minutes] null = the snooze length chosen in the settings.
  Future<void> snoozeRinging([int? minutes]) =>
      _channel.invokeMethod('snoozeRinging', minutes);

  /// Stores the Supabase session details natively so cached alarms can verify
  /// online state right before ringing, even in background.
  Future<void> setSyncConfig({
    required String url,
    required String anonKey,
    required String accessToken,
    required String refreshToken,
  }) async {
    if (!isSupported) return;
    await _channel.invokeMethod('setSyncConfig', {
      'url': url,
      'anonKey': anonKey,
      'accessToken': accessToken,
      'refreshToken': refreshToken,
    });
  }

  Future<void> clearSyncConfig() async {
    if (!isSupported) return;
    await _channel.invokeMethod('clearSyncConfig');
  }
}
