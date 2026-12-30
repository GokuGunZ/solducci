import 'dart:math';

import 'package:solducci/models/space_items.dart';

/// A note can hold several rows (each quick add is one): on screen they are a single text.
const _gap = '\n\n';

/// Rows in reading order. The creation date settles equal positions, which older rows all have.
int compareNoteItems(NoteItem a, NoteItem b) {
  final position = a.position.compareTo(b.position);
  if (position != 0) return position;
  final created = a.createdAt.compareTo(b.createdAt);
  return created != 0 ? created : a.id.compareTo(b.id);
}

String appendNoteText(String text, String added) =>
    text.isEmpty || added.isEmpty ? '$text$added' : '$text$_gap$added';

String noteText(Iterable<NoteItem> items) =>
    items.fold('', (text, item) => appendNoteText(text, item.content));

/// [items] after their joined text has been edited into [text]: only the rows the edit
/// touches change. When it spans several, the first takes all of it and the others are
/// left empty, so no row ever has to be deleted.
List<NoteItem> editNoteItems(List<NoteItem> items, String text) {
  final before = noteText(items);
  if (before == text || items.isEmpty) return items;

  final shortest = min(before.length, text.length);
  var prefix = 0;
  while (prefix < shortest && before.codeUnitAt(prefix) == text.codeUnitAt(prefix)) {
    prefix++;
  }
  var suffix = 0;
  while (suffix < shortest - prefix &&
      before.codeUnitAt(before.length - 1 - suffix) == text.codeUnitAt(text.length - 1 - suffix)) {
    suffix++;
  }
  final editEnd = before.length - suffix;

  final touched = <int>[];
  var blockStart = 0;
  var blockEnd = 0;
  var start = 0;
  for (var i = 0; i < items.length; i++) {
    final length = items[i].content.length;
    if (length == 0) continue;
    final end = start + length;
    final isLast = end == before.length;
    // A row is left alone only if the gap towards the edit is intact too.
    final isBefore = !isLast && end + _gap.length <= prefix;
    final isAfter = start > 0 && start - _gap.length >= editEnd;
    if (!isBefore && !isAfter) {
      if (touched.isEmpty) blockStart = start;
      blockEnd = end;
      touched.add(i);
    }
    start = end + _gap.length;
  }
  if (touched.isEmpty) touched.add(0); // Every row was empty.

  final block = text.substring(blockStart, text.length - (before.length - blockEnd));
  return [
    for (var i = 0; i < items.length; i++)
      if (i == touched.first)
        items[i].withContent(block)
      else if (touched.contains(i))
        items[i].withContent('')
      else
        items[i],
  ];
}
