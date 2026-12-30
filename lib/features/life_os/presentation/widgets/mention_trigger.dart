import 'package:flutter/services.dart';

/// An '@' being typed: where it starts and what follows it up to the cursor.
class MentionTrigger {
  final int start;
  final String query;

  /// `~` (weak link) or `!` (blocked by), when written right after the '@'.
  final String? modifier;
  const MentionTrigger(this.start, this.query, {this.modifier});
}

/// The '@' mention the cursor is in, if any: the '@' starts the text or follows
/// a space or a newline, and no space or newline comes between it and the cursor.
/// `@~` and `@!` count too, with the symbol left out of the query.
MentionTrigger? detectMentionTrigger(String text, TextSelection selection) {
  if (!selection.isValid || !selection.isCollapsed) return null;
  final cursor = selection.baseOffset;
  if (cursor <= 0 || cursor > text.length) return null;
  final before = text.substring(0, cursor);
  final at = before.lastIndexOf('@');
  if (at < 0) return null;
  final isStart = at == 0 || before[at - 1] == ' ' || before[at - 1] == '\n';
  var query = before.substring(at + 1);
  if (!isStart || query.contains(' ') || query.contains('\n')) return null;
  String? modifier;
  if (query.startsWith('~') || query.startsWith('!')) {
    modifier = query[0];
    query = query.substring(1);
  }
  return MentionTrigger(at, query, modifier: modifier);
}

/// Replaces the '@query' of [trigger] with '@Title ' ([prefix] and title) and returns the new value.
TextEditingValue applyMention(
  TextEditingValue value,
  MentionTrigger trigger,
  String title, {
  String prefix = '@',
}) {
  final text = value.text;
  final cursor = value.selection.baseOffset.clamp(0, text.length);
  final rest = text.substring(cursor);
  final inserted = rest.startsWith(' ') ? '$prefix$title' : '$prefix$title ';
  final updated = text.substring(0, trigger.start) + inserted + rest;
  return TextEditingValue(
    text: updated,
    selection: TextSelection.collapsed(offset: trigger.start + inserted.length),
  );
}
