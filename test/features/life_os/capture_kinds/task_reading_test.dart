import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/task_reader.dart';

void main() {
  final now = DateTime(2026, 12, 29, 15); // Tuesday

  void reads(String text, List<(String, int?)> expected) => test(
        text.replaceAll('\n', r'\n'),
        () => expect([for (final t in TaskReader.read(text, now)) (t.title, t.parent)], expected),
      );

  reads('', []);
  reads(' \n\n', []);
  reads('Chiamare Marco', [('Chiamare Marco', null)]);
  reads('Uno\n\nDue', [('Uno', null), ('Due', null)]);
  reads('- Uno\n- Due', [('Uno', null), ('Due', null)]);
  reads('Spesa\n- latte\n- uova\nBanca',
      [('Spesa', null), ('latte', 0), ('uova', 0), ('Banca', null)]);
  reads('A\n  B\n    C\n  D\nE', [('A', null), ('B', 0), ('C', 1), ('D', 0), ('E', null)]);
  reads('- A\n\t- B', [('A', null), ('B', 0)]);
  reads('1. A\n2) B\n- [ ] C\n[x] D', [('A', null), ('B', null), ('C', null), ('D', null)]);
  reads('  A\nB', [('A', null), ('B', null)]);
  // Part of the title
  reads('-5 kg', [('-5 kg', null)]);
  reads('2 uova', [('2 uova', null)]);

  void due(String text, String title, DateTime? day) => test('due: $text', () {
        final task = TaskReader.read(text, now).single;
        expect((task.title, task.due?.day), (title, day));
        if (task.due case final due?) expect(text.substring(due.start, due.end), due.raw);
      });

  due('Chiamare Marco domani', 'Chiamare Marco', DateTime(2026, 12, 30));
  due('Chiamare Marco domani.', 'Chiamare Marco .', DateTime(2026, 12, 30));
  due('Pagare ^ven la bolletta', 'Pagare la bolletta', DateTime(2027));
  due('- Dentista 15/01', 'Dentista', DateTime(2027, 1, 15));
  due('domani', 'domani', null);
  due('Domani chiamare Marco', 'Domani chiamare Marco', null);
  due('Piano ^boh', 'Piano ^boh', null);

  test('a day refused stays in the title', () {
    final task = TaskReader.read('Libro sul mar', now, ['mar']).single;
    expect((task.title, task.due), ('Libro sul mar', null));
  });

  test('the place of a day is the one in the whole text', () {
    const text = 'Uno\n  - Due oggi';
    final due = TaskReader.read(text, now).last.due!;
    expect(text.substring(due.start, due.end), 'oggi');
  });
}
