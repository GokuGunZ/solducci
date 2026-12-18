/// Which tag links to add and remove to go from [current] to [wanted].
///
/// Saving only the difference leaves unchanged links alone: a tag of another
/// member already on a shared item is kept without being written again,
/// which the database would not allow.
({List<String> toAdd, List<String> toRemove}) tagLinkDiff(
  Iterable<String> current,
  Iterable<String> wanted,
) {
  final currentSet = current.toSet();
  final wantedSet = wanted.toSet();
  return (
    toAdd: wantedSet.difference(currentSet).toList(),
    toRemove: currentSet.difference(wantedSet).toList(),
  );
}
