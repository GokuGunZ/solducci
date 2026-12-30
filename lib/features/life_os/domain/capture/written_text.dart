import 'package:equatable/equatable.dart';

/// Tells what was written now from what was already saved, character by
/// character, while a saved text is edited. Pure.
///
/// Only the symbols written now mean something: a `#` saved years ago as a
/// plain character stays one, whatever is changed around it.
class WrittenText extends Equatable {
  /// The text as it is stored.
  final String saved;
  final String text;

  /// The parts of [text] written now: (start, end), in order, not touching.
  final List<(int, int)> ranges;

  const WrittenText._(this.saved, this.text, this.ranges);

  /// [text] as stored: nothing in it was written now.
  const WrittenText.saved(String text) : this._(text, text, const []);

  /// Back from [toJson].
  factory WrittenText.fromJson(Map<String, dynamic> json) => WrittenText._(
        json['saved'] as String,
        json['text'] as String,
        [for (final r in json['ranges'] as List) ((r as List)[0] as int, r[1] as int)],
      );

  Map<String, dynamic> toJson() => {
        'saved': saved,
        'text': text,
        'ranges': [for (final (start, end) in ranges) [start, end]],
      };

  bool get isUnchanged => text == saved;

  /// Whether the character at [offset] was written now.
  bool isNew(int offset) => ranges.any((r) => r.$1 <= offset && offset < r.$2);

  /// After one change to the text, which put the cursor at [cursor] if known:
  /// it tells which of two equal characters is the one just written.
  WrittenText edited(String next, {int? cursor}) {
    if (next == text) return this;
    // Undone, or written again the same: nothing is new any more
    if (next == saved) return WrittenText.saved(saved);

    final added = next.length - text.length;
    int start;
    int removedEnd;
    if (added > 0 &&
        cursor != null &&
        cursor >= added &&
        cursor <= next.length &&
        next.substring(0, cursor - added) + next.substring(cursor) == text) {
      start = cursor - added;
      removedEnd = start;
    } else {
      start = 0;
      while (start < text.length && start < next.length && text[start] == next[start]) {
        start++;
      }
      var tail = 0;
      while (tail < text.length - start &&
          tail < next.length - start &&
          text[text.length - 1 - tail] == next[next.length - 1 - tail]) {
        tail++;
      }
      removedEnd = text.length - tail;
    }
    final insertedEnd = removedEnd + added;

    final out = <(int, int)>[];
    void add(int from, int to) {
      if (to <= from) return;
      if (out.isNotEmpty && out.last.$2 >= from) {
        out.last = (out.last.$1, to > out.last.$2 ? to : out.last.$2);
      } else {
        out.add((from, to));
      }
    }

    for (final (from, to) in ranges) {
      add(from, to < start ? to : start);
    }
    add(start, insertedEnd);
    for (final (from, to) in ranges) {
      add((from > removedEnd ? from : removedEnd) + added, to + added);
    }
    return WrittenText._(saved, next, out);
  }

  @override
  List<Object?> get props => [saved, text, ranges];
}
