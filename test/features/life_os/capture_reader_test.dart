import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';

List<String> _names(Iterable<CaptureLink> links) => links.map((l) => l.name).toList();

void main() {
  group('CaptureReader: no symbols', () {
    test('empty and blank text read as empty', () {
      expect(CaptureReader.read('').isEmpty, isTrue);
      expect(CaptureReader.read('  \n\t\n').isEmpty, isTrue);
    });

    test('plain text: first line is the title, the rest is the body', () {
      final r = CaptureReader.read('Comprare il pane\nquello integrale\n\ndal forno sotto casa');
      expect(r.title, 'Comprare il pane');
      expect(r.body, const [
        CaptureLine('quello integrale'),
        CaptureLine('dal forno sotto casa'),
      ]);
      expect(r.links, isEmpty);
      expect(r.tags, isEmpty);
      expect(r.isAddition, isFalse);
    });

    test('Windows line endings are accepted', () {
      final r = CaptureReader.read('@Solducci\r\nLifeOS\r\naltro\r\n');
      expect(r.owner!.name, 'Solducci');
      expect(r.title, 'LifeOS');
      expect(r.body, const [CaptureLine('altro')]);
    });
  });

  group('CaptureReader: header', () {
    test('spec example: new entity in a collection, with tags in the body', () {
      final r = CaptureReader.read('@Solducci\n<Moduli\nLifeOS\n#InCorso #Importante\nAltro contenuto vario');
      expect(r.owner!.name, 'Solducci');
      expect(r.owner!.scope, CaptureScope.header);
      expect(r.collections.single.name, 'Moduli');
      expect(r.collections.single.ownerName, 'Solducci');
      expect(r.title, 'LifeOS');
      expect(r.tags.map((t) => t.value), ['InCorso', 'Importante']);
      expect(r.tags.every((t) => t.scope == CaptureScope.body && t.isLabel), isTrue);
      expect(r.body, const [CaptureLine('Altro contenuto vario')]);
      expect(r.isAddition, isFalse);
    });

    test('@X/Y is @X followed by <Y', () {
      final r = CaptureReader.read('@Solducci/Moduli\nSpese');
      expect(_names(r.links), ['Solducci']);
      expect(r.owner!.name, 'Solducci');
      expect(r.collections.single.name, 'Moduli');
      expect(r.collections.single.ownerName, 'Solducci');
      expect(r.title, 'Spese');
    });

    test('a single @ on a line takes the rest of the line as its name', () {
      final r = CaptureReader.read('@Life OS\nNuova idea');
      expect(r.owner!.name, 'Life OS');
      expect(r.title, 'Nuova idea');
    });

    test('several symbols on a line: names end at a space unless quoted', () {
      final r = CaptureReader.read('@"Life OS" <Moduli #Priorità:Alta\nTitolo');
      expect(r.owner!.name, 'Life OS');
      expect(r.collections.single.name, 'Moduli');
      expect(r.collections.single.ownerName, 'Life OS');
      final tag = r.tags.single;
      expect(tag.key, 'Priorità');
      expect(tag.value, 'Alta');
      expect(tag.scope, CaptureScope.header);
    });

    test('only the first header @ is the owner; < binds to the last @ before it', () {
      final r = CaptureReader.read('@Solducci\n@Spese\n<Moduli\nTitolo');
      expect(_names(r.links), ['Solducci', 'Spese']);
      expect(r.links.map((l) => l.isOwner), [true, false]);
      expect(r.owner!.name, 'Solducci');
      expect(r.collections.single.ownerName, 'Spese');
    });

    test('< without a preceding @ has no owner (the resolver will ask)', () {
      final r = CaptureReader.read('<Moduli\nLifeOS');
      expect(r.collections.single.ownerName, isNull);
      expect(r.owner, isNull);
      expect(r.title, 'LifeOS');
    });

    test('header tags apply to the capture', () {
      final r = CaptureReader.read('#InCorso #"in pausa"\nTitolo');
      expect(r.tags.map((t) => t.value), ['InCorso', 'in pausa']);
      expect(r.tags.every((t) => t.scope == CaptureScope.header), isTrue);
      expect(r.title, 'Titolo');
    });

    test('blank lines inside the header are skipped', () {
      final r = CaptureReader.read('@Solducci\n\n<Moduli\n\nLifeOS');
      expect(r.collections.single.ownerName, 'Solducci');
      expect(r.title, 'LifeOS');
    });
  });

  group('CaptureReader: title', () {
    test('tags are taken out of the title, links stay', () {
      final r = CaptureReader.read('Parlare con @Marco del #Budget domani');
      expect(r.title, 'Parlare con @Marco del domani');
      expect(r.links.single.name, 'Marco');
      expect(r.links.single.scope, CaptureScope.title);
      expect(r.links.single.isOwner, isFalse);
      expect(r.tags.single.value, 'Budget');
      expect(r.tags.single.scope, CaptureScope.title);
    });

    test('symbols after the title start no header', () {
      final r = CaptureReader.read('Titolo\n@Solducci\n<Moduli');
      expect(r.title, 'Titolo');
      expect(r.owner, isNull);
      expect(r.links.single.scope, CaptureScope.body);
      expect(r.collections, isEmpty);
      expect(r.body, const [CaptureLine('@Solducci'), CaptureLine('<Moduli')]);
    });
  });

  group('CaptureReader: body', () {
    test('a body @ is a simple link and stays in the text', () {
      final r = CaptureReader.read('Idea\nNe ho parlato con @Marco, ieri.');
      expect(r.links.single.name, 'Marco');
      expect(r.links.single.scope, CaptureScope.body);
      expect(r.body.single.text, 'Ne ho parlato con @Marco, ieri.');
    });

    test('a tag inside a sentence stays in the text; a tags-only line adds no line', () {
      final r = CaptureReader.read('Idea\nDa rivedere #Importante.\n#Urgente');
      expect(r.tags.map((t) => t.value), ['Importante', 'Urgente']);
      expect(r.body, const [CaptureLine('Da rivedere #Importante.')]);
    });

    test('indentation is kept as a level (tab or two spaces)', () {
      final r = CaptureReader.read('Titolo\nfiglio\n  nipote\n\tnipote2\n    pronipote');
      expect(r.body.map((l) => l.indent), [0, 1, 1, 2]);
      expect(r.body[1].text, 'nipote');
    });
  });

  group('CaptureReader: addition without title', () {
    test('header @ and no title: the body goes to that entity', () {
      final r = CaptureReader.read('@LifeOS\n');
      expect(r.isAddition, isTrue);
      expect(r.title, isNull);
    });

    test('a header with only tags is not an addition', () {
      final r = CaptureReader.read('#Importante');
      expect(r.isAddition, isFalse);
      expect(r.title, isNull);
      expect(r.tags.single.value, 'Importante');
    });
  });

  group('CaptureReader: tags', () {
    test('label, key:value, CamelCase, underscore and quotes', () {
      final r = CaptureReader.read(
          '#Importante #Priorità:Alta #InCorso #in_corso #"in corso" #Stato:"in corso"\nT');
      final tags = r.tags;
      expect(tags[0].isLabel, isTrue);
      expect(tags[0].value, 'Importante');
      expect(tags[1].key, 'Priorità');
      expect(tags[1].value, 'Alta');
      expect(tags[2].value, 'InCorso');
      expect(tags[3].value, 'in_corso');
      expect(tags[4].value, 'in corso');
      expect(tags[4].isLabel, isTrue);
      expect(tags[5].key, 'Stato');
      expect(tags[5].value, 'in corso');
    });

    test('a trailing colon is part of the label, not an empty value', () {
      final r = CaptureReader.read('Titolo #Nota:');
      expect(r.tags.single.isLabel, isTrue);
      expect(r.tags.single.value, 'Nota');
    });
  });

  group('CaptureReader: conflicts and edge cases', () {
    test('Markdown headings are not tags', () {
      final r = CaptureReader.read('# Titolo di sezione\n## Sotto');
      expect(r.tags, isEmpty);
      expect(r.title, '# Titolo di sezione');
      expect(r.body.single.text, '## Sotto');
    });

    test('symbols inside words are text: e-mail, C#', () {
      final r = CaptureReader.read('Scrivere a mario@example.com su C# e C#.');
      expect(r.links, isEmpty);
      expect(r.tags, isEmpty);
      expect(r.title, 'Scrivere a mario@example.com su C# e C#.');
    });

    test('a backslash writes the symbol itself', () {
      final r = CaptureReader.read(r'\@Solducci non è un collegamento \#niente \<x');
      expect(r.links, isEmpty);
      expect(r.tags, isEmpty);
      expect(r.collections, isEmpty);
      expect(r.title, '@Solducci non è un collegamento #niente <x');
    });

    test('a lone symbol is text', () {
      final r = CaptureReader.read('Costo @ 5 euro # circa');
      expect(r.links, isEmpty);
      expect(r.tags, isEmpty);
      expect(r.title, 'Costo @ 5 euro # circa');
    });

    test('< in the title or body is text', () {
      final r = CaptureReader.read('a <b\n3 < 4');
      expect(r.collections, isEmpty);
      expect(r.title, 'a <b');
      expect(r.body.single.text, '3 < 4');
    });

    test('symbols after an opening parenthesis are read', () {
      final r = CaptureReader.read('Idea (@Marco)');
      expect(r.links.single.name, 'Marco');
    });

    test('offsets point at the tokens in the original text', () {
      const text = '@Solducci <Moduli\nLifeOS #Importante';
      final r = CaptureReader.read(text);
      expect(text.substring(r.owner!.start, r.owner!.end), '@Solducci');
      final c = r.collections.single;
      expect(text.substring(c.start, c.end), '<Moduli');
      final t = r.tags.single;
      expect(text.substring(t.start, t.end), '#Importante');
    });

    test('offsets of a single-symbol header line cover the whole name', () {
      const text = 'x\n';
      const header = '@Life OS\nTitolo';
      final r = CaptureReader.read(header);
      expect(header.substring(r.owner!.start, r.owner!.end), '@Life OS');
      expect(CaptureReader.read(text).title, 'x');
    });
  });
}
