import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';

final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$', caseSensitive: false);

/// The page of something captured, for the kinds that have one. Each loads it by
/// its id and saves where it already is, whatever context the app is on.
///
/// Null for anything else: [id] may come from outside the app.
String? capturedRoute(CaptureKind kind, String id) {
  final valid =
      kind == CaptureKind.expense ? RegExp(r'^\d{1,18}$').hasMatch(id) : _uuid.hasMatch(id);
  if (!valid) return null;
  return switch (kind) {
    CaptureKind.resource => '/space/resources/$id',
    CaptureKind.task => '/space/tasks/$id',
    CaptureKind.note => '/space/notes/detail/$id',
    CaptureKind.event => '/space/time_management/scenario/event/$id',
    CaptureKind.expense => '/expense/$id',
    _ => null,
  };
}

/// As [capturedRoute], from what the capture window sent through Android.
String? capturedRouteOf(Object? sent) => switch (sent) {
      {'kind': final String name, 'id': final String id} => switch (
            CaptureKind.values.asNameMap()[name]) {
          final kind? => capturedRoute(kind, id),
          null => null,
        },
      _ => null,
    };
