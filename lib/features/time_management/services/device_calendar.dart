import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A calendar known to the phone: local, or synced by one of its accounts
/// (Google, Outlook/Exchange, Samsung, CalDAV...).
@immutable
class DeviceCalendar {
  final int id;
  final String name;
  final String account;
  final String accountType;
  final Color color;
  final bool canWrite;

  const DeviceCalendar({
    required this.id,
    required this.name,
    required this.account,
    required this.accountType,
    required this.color,
    required this.canWrite,
  });

  factory DeviceCalendar.fromMap(Map<dynamic, dynamic> map) => DeviceCalendar(
        id: map['id'] as int,
        name: map['name'] as String? ?? 'Calendario',
        account: map['account'] as String? ?? '',
        accountType: map['accountType'] as String? ?? '',
        color: Color(map['color'] as int).withAlpha(0xFF),
        canWrite: map['canWrite'] as bool,
      );

  String get provider {
    final type = accountType.toLowerCase();
    if (type == 'local') return 'Telefono';
    if (type.contains('google')) return 'Google';
    if (type.contains('outlook') ||
        type.contains('exchange') ||
        type.contains('eas') ||
        type.contains('microsoft')) {
      return 'Outlook / Exchange';
    }
    if (type.contains('samsung') || type.contains('osp')) return 'Samsung';
    if (type.contains('xiaomi')) return 'Xiaomi';
    if (type.contains('dav') || type.contains('icsx5')) return 'CalDAV / ICS';
    return 'Altro account';
  }
}

/// One occurrence of an event of the phone, in local time; [end] is exclusive.
@immutable
class DeviceEvent {
  final int id;
  final String title;
  final String location;
  final String calendarName;
  final Color color;
  final DateTime start;
  final DateTime end;
  final bool allDay;

  const DeviceEvent({
    required this.id,
    required this.title,
    this.location = '',
    this.calendarName = '',
    this.color = const Color(0xFF14B8A6),
    required this.start,
    required this.end,
    this.allDay = false,
  });

  factory DeviceEvent.fromMap(Map<dynamic, dynamic> map) {
    final allDay = map['allDay'] as bool;
    DateTime at(String key) {
      final millis = map[key] as int;
      if (!allDay) return DateTime.fromMillisecondsSinceEpoch(millis);
      // All-day events are stored as midnight UTC of their calendar day.
      final utc = DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
      return DateTime(utc.year, utc.month, utc.day);
    }

    return DeviceEvent(
      id: map['id'] as int,
      title: map['title'] as String? ?? '',
      location: map['location'] as String? ?? '',
      calendarName: map['calendarName'] as String? ?? '',
      color: Color(map['color'] as int).withAlpha(0xFF),
      start: at('begin'),
      end: at('end'),
      allDay: allDay,
    );
  }
}

/// An event written by Solducci in a calendar of the phone.
@immutable
class StoredExport {
  final int eventId;
  final String description;

  const StoredExport(this.eventId, this.description);
}

/// Dart side of `CalendarChannel.kt` (Android only).
class DeviceCalendarPlatform {
  static const _channel = MethodChannel('com.gokugunz.solducci/calendar');

  const DeviceCalendarPlatform();

  Future<bool> hasPermission() async =>
      await _channel.invokeMethod<bool>('hasPermission') ?? false;

  Future<bool> requestPermission() async =>
      await _channel.invokeMethod<bool>('requestPermission') ?? false;

  Future<List<DeviceCalendar>> calendars() async {
    final rows = await _channel.invokeListMethod<Map<dynamic, dynamic>>('calendars');
    return (rows ?? const []).map(DeviceCalendar.fromMap).toList();
  }

  /// Occurrences between two local days ([to] excluded), without those whose
  /// description contains [ownMarker].
  Future<List<DeviceEvent>> events(
    DateTime from,
    DateTime to, {
    required Set<int> calendarIds,
    required String ownMarker,
  }) async {
    if (calendarIds.isEmpty) return [];
    final rows = await _channel.invokeListMethod<Map<dynamic, dynamic>>('events', {
      // All-day events live in UTC: look a day wider, the agenda trims.
      'from': from.subtract(const Duration(days: 1)).millisecondsSinceEpoch,
      'to': to.add(const Duration(days: 1)).millisecondsSinceEpoch,
      'calendarIds': calendarIds.toList(),
      'ownMarker': ownMarker,
    });
    return (rows ?? const []).map(DeviceEvent.fromMap).toList();
  }

  Future<List<StoredExport>> exported(int calendarId, String marker) async {
    final rows = await _channel.invokeListMethod<Map<dynamic, dynamic>>(
      'exported',
      {'calendarId': calendarId, 'marker': marker},
    );
    return [
      for (final r in rows ?? const <Map<dynamic, dynamic>>[])
        StoredExport(r['id'] as int, r['description'] as String? ?? ''),
    ];
  }

  Future<void> apply(
    int calendarId, {
    List<Map<String, Object?>> inserts = const [],
    Map<int, Map<String, Object?>> updates = const {},
    List<int> deletes = const [],
  }) =>
      _channel.invokeMethod('apply', {
        'calendarId': calendarId,
        'inserts': inserts,
        'updates': [
          for (final e in updates.entries) {...e.value, 'id': e.key},
        ],
        'deletes': deletes,
      });

  /// Asks the accounts of the phone to sync their calendars now.
  Future<void> requestSync() => _channel.invokeMethod('requestSync');

  Future<void> openEvent(DeviceEvent event) => _channel.invokeMethod('openEvent', {
        'id': event.id,
        'begin': event.start.millisecondsSinceEpoch,
        'end': event.end.millisecondsSinceEpoch,
      });

  /// `addAccount` or `appSettings`.
  Future<void> openSettings(String page) => _channel.invokeMethod('openSettings', page);
}
