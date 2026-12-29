/// Where somebody stopped on an entity, so that taking it up again starts from
/// there instead of from memory. Kept among the entity's own metadata.
class ResumeNote {
  static const key = 'resume_note';

  final String text;
  final DateTime at;

  /// Who left it; null if not known.
  final String? by;

  const ResumeNote(this.text, this.at, this.by);

  /// The note in [metadata], or null if there is none or it cannot be read.
  static ResumeNote? readFrom(Map<String, dynamic> metadata) {
    final raw = metadata[key];
    if (raw is! Map) return null;
    final text = raw['text'];
    final at = DateTime.tryParse('${raw['at']}');
    if (text is! String || text.trim().isEmpty || at == null) return null;
    return ResumeNote(text, at, raw['by'] as String?);
  }

  /// [metadata] with [note] in place of the previous one; null removes it.
  static Map<String, dynamic> writeInto(Map<String, dynamic> metadata, ResumeNote? note) {
    final result = Map<String, dynamic>.from(metadata);
    if (note == null) {
      result.remove(key);
    } else {
      result[key] = {
        'text': note.text,
        'at': note.at.toUtc().toIso8601String(),
        if (note.by != null) 'by': note.by,
      };
    }
    return result;
  }
}
