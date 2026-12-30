import 'package:flutter/services.dart';
import 'package:solducci/features/life_os/domain/capture/capture_choices.dart';

/// The value being written after a symbol, where the cursor is.
ChoiceTrigger? detectTrigger(String text, TextSelection selection) =>
    selection.isValid && selection.isCollapsed ? ChoiceTrigger.at(text, selection.baseOffset) : null;

/// Replaces the '@query' of [trigger] with '@Title ' ([prefix] and title) and returns the new value.
TextEditingValue applyMention(
  TextEditingValue value,
  ChoiceTrigger trigger,
  String title, {
  String prefix = '@',
}) {
  final cursor = value.selection.baseOffset.clamp(0, value.text.length);
  return _replace(value, trigger.start, cursor, '$prefix$title');
}

/// Replaces the whole value of [trigger] with [written]. With [open] its own
/// value comes next, so no space is left after it.
TextEditingValue applyChoice(
  TextEditingValue value,
  ChoiceTrigger trigger,
  String written, {
  bool open = false,
}) =>
    _replace(value, trigger.start, endOfTrigger(value, trigger), written, space: !open);

/// Where the value of [trigger] ends, also past the cursor.
int endOfTrigger(TextEditingValue value, ChoiceTrigger trigger) {
  final text = value.text;
  final cursor = value.selection.baseOffset.clamp(0, text.length);
  var quoted = '"'.allMatches(text.substring(trigger.start, cursor)).length.isOdd;
  final line = text.indexOf('\n', cursor);
  final lineEnd = line < 0 ? text.length : line;
  // A quote never closed holds only what is before the cursor
  if (quoted && !text.substring(cursor, lineEnd).contains('"')) return cursor;
  var end = cursor;
  while (end < lineEnd && (quoted || (text[end] != ' ' && text[end] != '\t'))) {
    if (text[end] == '"') quoted = !quoted;
    end++;
  }
  return end;
}

TextEditingValue _replace(TextEditingValue value, int start, int end, String written, {bool space = true}) {
  final rest = value.text.substring(end);
  final inserted = !space || rest.startsWith(' ') ? written : '$written ';
  return TextEditingValue(
    text: value.text.substring(0, start) + inserted + rest,
    selection: TextSelection.collapsed(offset: start + inserted.length),
  );
}
