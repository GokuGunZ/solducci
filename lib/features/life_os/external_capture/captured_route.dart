import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';

final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$', caseSensitive: false);

/// The page of an entity or, given one of its [item]s, the list that item is in,
/// with the item in view.
String entityRoute(String entityId, [MetaEntityItem? item]) => item == null
    ? '/life_os/entity/$entityId'
    : Uri(
        path: '/life_os/entity/$entityId/meta/${item.kind.name}',
        queryParameters: {'item': item.id},
      ).toString();

/// As [entityRoute], from what the capture window sent through Android: an id,
/// or a map with the item too.
String? entityRouteOf(Object? sent) => switch (sent) {
      final String id when _uuid.hasMatch(id) => entityRoute(id),
      {'id': final String id, 'item_kind': final String kind, 'item_id': final String item}
          when _uuid.hasMatch(id) && _uuid.hasMatch(item) =>
        switch (MetaEntityKind.values.asNameMap()[kind]) {
          final kind? => entityRoute(id, (kind: kind, id: item)),
          null => entityRoute(id),
        },
      _ => null,
    };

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
