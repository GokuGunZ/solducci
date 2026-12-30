import 'dart:math' as math;

import 'package:equatable/equatable.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';

enum CollectionMatchKind {
  /// One collection has that name.
  existing,

  /// None has it: storing the capture creates it.
  creates,

  /// More than one has it: the user has to say which.
  ambiguous,
}

/// What the name after `<` (or after the `/` of `@Owner/Name`) stands for. The
/// bar and the service that stores the capture both decide it here, so what the
/// chip says is what happens.
class CollectionMatch extends Equatable {
  final CollectionMatchKind kind;
  final String name;

  /// The one found; null unless [kind] is [CollectionMatchKind.existing].
  final LifeEntity? collection;

  /// To choose from when ambiguous; when creating, the existing ones the user
  /// may have meant.
  final List<LifeEntity> options;

  const CollectionMatch._(this.kind, this.name, {this.collection, this.options = const []});

  /// [among] can hold any entity. [ownersOf] gives what each collection is part
  /// of, needed only when [needsOwners]. With [explicit] the text says
  /// `@Owner/Name`: one of the same name inside something else is not it.
  factory CollectionMatch.of(
    String name,
    Iterable<LifeEntity> among, {
    String? ownerId,
    bool explicit = false,
    Map<String, Set<String>> ownersOf = const {},
  }) {
    final same = named(name, among);
    Set<String> owners(LifeEntity e) => ownersOf[e.id] ?? const {};
    if (ownerId != null) {
      final inside = same.where((e) => owners(e).contains(ownerId)).toList();
      if (inside.length == 1) {
        return CollectionMatch._(CollectionMatchKind.existing, name, collection: inside.single);
      }
      if (explicit && inside.isEmpty && same.isNotEmpty && same.every((e) => owners(e).isNotEmpty)) {
        return CollectionMatch._(CollectionMatchKind.creates, name, options: same);
      }
    }
    if (same.length == 1) {
      return CollectionMatch._(CollectionMatchKind.existing, name, collection: same.single);
    }
    if (same.length > 1) {
      return CollectionMatch._(CollectionMatchKind.ambiguous, name, options: same);
    }
    return CollectionMatch._(CollectionMatchKind.creates, name, options: _similar(name, among));
  }

  /// The collections called [name], whatever its case, accents and spaces.
  static List<LifeEntity> named(String name, Iterable<LifeEntity> among) {
    final key = TagResolver.normalize(name);
    return [
      for (final e in among)
        if (_usable(e) && TagResolver.normalize(e.title) == key) e,
    ];
  }

  /// Whether the answer depends on what those of the same name are part of.
  static bool needsOwners(List<LifeEntity> same, {String? ownerId, bool explicit = false}) =>
      same.length > 1 || (same.isNotEmpty && explicit && ownerId != null);

  static bool isExplicit(CaptureReading reading, CaptureCollectionRef ref) =>
      reading.links.any((l) => l.start == ref.start);

  static bool _usable(LifeEntity e) => e.isCollection && !e.isArchived;

  static List<LifeEntity> _similar(String name, Iterable<LifeEntity> among) {
    final key = TagResolver.normalize(name);
    if (key.length < 3) return const [];
    final found = <(int, LifeEntity)>[];
    for (final e in among) {
      if (!_usable(e)) continue;
      final other = TagResolver.normalize(e.title);
      if (other.length < 3) continue;
      final distance = _distance(key, other);
      final near = distance <= (math.min(key.length, other.length) >= 7 ? 2 : 1);
      if (near || other.startsWith(key) || key.startsWith(other)) found.add((distance, e));
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final f in found.take(3)) f.$2];
  }

  /// How many letters to change, add or remove to get from [a] to [b].
  static int _distance(String a, String b) {
    var previous = List.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final row = [i];
      for (var j = 1; j <= b.length; j++) {
        row.add(math.min(
          math.min(row[j - 1], previous[j]) + 1,
          previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
        ));
      }
      previous = row;
    }
    return previous.last;
  }

  @override
  List<Object?> get props => [kind, name, collection, options];
}
