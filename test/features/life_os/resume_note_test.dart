import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';

void main() {
  test('a note is written beside the other metadata and read back', () {
    final at = DateTime.utc(2026, 12, 18, 9, 30);
    final metadata = ResumeNote.writeInto({'other': 1}, ResumeNote('Da qui', at, 'u'));
    expect(metadata['other'], 1);
    final note = ResumeNote.readFrom(metadata)!;
    expect(note.text, 'Da qui');
    expect(note.at, at);
    expect(note.by, 'u');
    expect(ResumeNote.readFrom(ResumeNote.writeInto(metadata, null)), isNull);
  });

  test('what cannot be read is no note', () {
    expect(ResumeNote.readFrom({}), isNull);
    expect(ResumeNote.readFrom({'resume_note': 'testo'}), isNull);
    expect(ResumeNote.readFrom({'resume_note': {'text': ' ', 'at': '2026-01-01'}}), isNull);
    expect(ResumeNote.readFrom({'resume_note': {'text': 'x', 'at': 'ieri'}}), isNull);
  });
}
