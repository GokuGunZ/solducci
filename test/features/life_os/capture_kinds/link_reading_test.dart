import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/resource_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/link_reader.dart';

void main() {
  const found = {
    'https://a.it/x': ['https://a.it/x'],
    'Guarda https://a.it/x bello': ['https://a.it/x'],
    'vedi negozio.com domani': ['negozio.com'],
    'www.sito.museum': ['www.sito.museum'],
    '(vedi https://a.it/x).': ['https://a.it/x'],
    'https://it.wikipedia.org/wiki/Roma_(film)': ['https://it.wikipedia.org/wiki/Roma_(film)'],
    '(https://it.wikipedia.org/wiki/Roma_(film))': ['https://it.wikipedia.org/wiki/Roma_(film)'],
    'a.it/x, b.com/y': ['a.it/x', 'b.com/y'],
    'HTTPS://A.IT/X': ['HTTPS://A.IT/X'],
    'x.github.io': ['x.github.io'],
    'a.io/x': ['a.io/x'],
    'https://a.it/x?q=1&r=2#z': ['https://a.it/x?q=1&r=2#z'],
    '"https://a.it"': ['https://a.it'],
    'negozio.com.': ['negozio.com'],
    'http://localhost:3000/x': ['http://localhost:3000/x'],
    'prima riga\nhttps://a.it\naltra': ['https://a.it'],
    // Not addresses
    'Ho finito.Io vado': <String>[],
    'preventivo.pdf': <String>[],
    'mario@negozio.com': <String>[],
    'costa 12.50 euro': <String>[],
    'parla di .com e basta': <String>[],
    'https://': <String>[],
    'https://ciao': <String>[],
    'e.g. questo': <String>[],
  };
  found.forEach((text, links) {
    test('links in "$text"', () {
      expect([for (final m in LinkReader.find(text)) m.raw], links);
    });
  });

  test('cutting a link leaves no gap', () {
    String cut(String text) {
      final m = LinkReader.find(text).single;
      return LinkReader.cut(text, m.start, m.end);
    }

    expect(cut('Guarda https://a.it/x bello'), 'Guarda bello');
    expect(cut('https://a.it/x bello'), 'bello');
    expect(cut('Guarda https://a.it/x'), 'Guarda ');
    expect(cut('uno\nhttps://a.it/x\ndue'), 'uno\ndue');
  });

  test('short names for chips and titles', () {
    expect(LinkReader.display('https://www.a.it/x/'), 'a.it/x');
    expect(LinkReader.host('www.a.it/x'), 'a.it');
    expect(LinkReader.url('a.it'), 'https://a.it');
  });

  group('resource', () {
    test('first line is the title, the rest the description', () {
      expect(ResourceRecipe.read('Ricetta\nper domenica\ncon Marco', ['a.it/x.pdf']), [
        {
          'title': 'Ricetta',
          'url': 'https://a.it/x.pdf',
          'description': 'per domenica\ncon Marco',
          'media_type': 'document',
          'position': 0,
        },
      ]);
    });

    test('without a title, the name of the site', () {
      expect(ResourceRecipe.read(' ', ['https://www.a.it/x']).single['title'], 'a.it');
      final described = ResourceRecipe.read('\nper dopo', ['a.it']).single;
      expect((described['title'], described['description']), ('a.it', 'per dopo'));
    });

    test('one for each link; the text belongs to the first', () {
      final rows = ResourceRecipe.read('Due siti', ['a.it', 'https://youtu.be/1']);
      expect([for (final r in rows) (r['title'], r['media_type'], r['position'])],
          [('Due siti', 'link', 0), ('youtu.be', 'video', 1)]);
    });

    test('a title alone is enough, nothing is not', () {
      expect(ResourceRecipe.read('\nLibro', const []).single['title'], 'Libro');
      expect(ResourceRecipe.read('Libro', const []).single['url'], isNull);
      expect(ResourceRecipe.read(' \n ', const []), isEmpty);
    });
  });
}
