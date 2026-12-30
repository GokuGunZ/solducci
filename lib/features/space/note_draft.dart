import 'package:solducci/features/space/note_text.dart';
import 'package:solducci/features/space/services/space_service.dart';
import 'package:solducci/models/space_items.dart';

/// The text of a note while it is being edited, with the rows it comes from.
class NoteDraft {
  NoteDraft(this.documentId, {List<NoteItem> items = const [], this.onReceived})
      : _items = items,
        text = noteText(items) {
    _savedText = text;
  }

  final String documentId;

  /// Called when rows added elsewhere have lengthened [text].
  final void Function()? onReceived;

  /// What the editor shows.
  String text;

  List<NoteItem> _items;
  late String _savedText;
  List<NoteItem>? _waiting;
  Future<void>? _saving;

  List<NoteItem> get items => _items;
  bool get isSaving => _saving != null;
  bool get hasChanges => text != _savedText;

  /// Appends the rows not known yet. Known ones keep the text being edited.
  void receive(List<NoteItem> rows) {
    if (isSaving) {
      // One of them may be the row this very save is creating.
      _waiting = rows;
      return;
    }
    final known = {for (final item in _items) item.id};
    final added = rows.where((row) => !known.contains(row.id)).toList();
    if (added.isEmpty) return;
    _items = [..._items, ...added];
    final addedText = noteText(added);
    text = appendNoteText(text, addedText);
    _savedText = appendNoteText(_savedText, addedText);
    if (addedText.isNotEmpty) onReceived?.call();
  }

  /// Writes the pending changes, one save at a time.
  Future<void> save() async {
    if (hasChanges) _saving ??= _save();
    await _saving;
  }

  Future<void> _save() async {
    try {
      while (hasChanges) {
        final sent = text;
        _items = await SpaceService().saveNoteText(documentId, _items, sent);
        _savedText = sent;
      }
    } finally {
      _saving = null;
      final waiting = _waiting;
      _waiting = null;
      if (waiting != null) receive(waiting);
    }
  }
}
