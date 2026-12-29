import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/note_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/product_reader.dart';

void main() {
  const examples = <String, List<(String, double, String?)>>{
    'latte': [('latte', 1, null)],
    '2 latte': [('latte', 2, null)],
    'latte x2': [('latte', 2, null)],
    'latte X 2': [('latte', 2, null)],
    'latte ×2': [('latte', 2, null)],
    'x2 latte': [('latte', 2, null)],
    '2x latte': [('latte', 2, null)],
    '500 g farina': [('farina', 500, 'g')],
    '500g di farina': [('farina', 500, 'g')],
    'farina 1 KG': [('farina', 1, 'kg')],
    'birra x6 conf': [('birra', 6, 'conf')],
    '1,5 l latte': [('latte', 1.5, 'l')],
    '1.5 l latte': [('latte', 1.5, 'l')],
    '1.500 g farina': [('farina', 1500, 'g')],
    'latte, uova, pane': [('latte', 1, null), ('uova', 1, null), ('pane', 1, null)],
    'latte,2 uova\n1,5 l acqua,': [('latte', 1, null), ('uova', 2, null), ('acqua', 1.5, 'l')],
    // Part of the name
    'latte 2': [('latte 2', 1, null)],
    'coca cola 0': [('coca cola 0', 1, null)],
    '7up': [('7up', 1, null)],
    '0 latte': [('0 latte', 1, null)],
    'farina 00': [('farina 00', 1, null)],
    '500 g': [('500 g', 1, null)],
    '2 lamponi': [('lamponi', 2, null)],
    'box 3 giochi': [('box 3 giochi', 1, null)],
    '8001234567890 codice': [('8001234567890 codice', 1, null)],
    ' , \n': [],
  };
  for (final MapEntry(key: text, value: expected) in examples.entries) {
    test('products in "$text"', () {
      final found = ProductReader.read(text);
      expect([for (final p in found) (p.name, p.quantity, p.unit)], expected);
      for (final p in found) {
        expect(text.substring(p.start, p.end), p.raw);
        final written = text.substring(p.quantityStart, p.quantityEnd);
        expect(p.hasQuantity, written.isNotEmpty);
        if (p.hasQuantity) expect(p.raw.replaceFirst(written, ''), p.name);
      }
    });
  }

  test('a piece left as text is only a name', () {
    expect(ProductReader.read('7 up, 2 uova', ['7 up']).map((p) => (p.name, p.quantity)),
        [('7 up', 1), ('uova', 2)]);
  });

  test('what is written is read back the same', () {
    for (final name in ['latte', '7 up', 'latte 2', 'coca cola 0', 'pasta x3', 'farina 00']) {
      for (final quantity in [1.0, 2.0, 0.5, 1.25, 1500.0]) {
        for (final unit in [null, ...ProductReader.units]) {
          final read = ProductReader.read(ProductReader.write(name, quantity, unit)).single;
          expect((read.name, read.quantity, read.unit), (name, quantity, unit));
        }
      }
    }
    expect(ProductReader.write('latte', 1, null), 'latte');
  });

  test('a note: the first line is the title, and nothing is lost', () {
    expect(NoteRecipe.read(' \n '), isNull);
    expect(NoteRecipe.read('Idea'), (title: 'Idea', content: ''));
    expect(NoteRecipe.read('\n Idea \n\n uno\ndue\n'), (title: 'Idea', content: 'uno\ndue'));
    final long = 'parola ' * 20;
    final note = NoteRecipe.read('$long\nseguito')!;
    expect(note.title.length, lessThanOrEqualTo(60));
    expect(note.title, endsWith('parola…'));
    expect(note.content, '$long\nseguito');
  });
}
