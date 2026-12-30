import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/capture/capture_preview.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/widgets/capture_symbol_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';

final _now = DateTime(2026, 12, 23);

TextEditingValue _v(String text, [int? cursor]) =>
    TextEditingValue(text: text, selection: TextSelection.collapsed(offset: cursor ?? text.length));

CaptureSymbol _sym(String s) => CaptureSymbols.all.firstWhere((x) => x.symbol == s);

void main() {
  group('/ commands', () {
    test('read like their symbols', () {
      final r = CaptureReader.read(
        'Titolo\n/domanda Come?\n/decisione Così\n/task Fare\n/fatto Fatto\n/fonte Libro\n/altro testo\n\\/domanda no',
      );
      expect([for (final l in r.body) (l.kind, l.text)], [
        (CaptureLineKind.question, 'Come?'),
        (CaptureLineKind.decision, 'Così'),
        (CaptureLineKind.task, 'Fare'),
        (CaptureLineKind.doneTask, 'Fatto'),
        (CaptureLineKind.source, 'Libro'),
        (CaptureLineKind.text, '/altro testo'),
        (CaptureLineKind.text, '/domanda no'),
      ]);
    });
  });

  group('CapturePreview.describe', () {
    String? d(String text, {String? owner}) => CapturePreview.describe(text, ownerName: owner, now: _now);

    test('plain seeds have no preview', () {
      expect(d('Comprare il pane'), isNull);
      expect(d('Comprare il pane #Urgente'), isNull);
      expect(d(''), isNull);
    });

    test('spec example', () {
      expect(
        d('@Solducci/Moduli\n!progetto ~esecuzione\nLifeOS\n#Priorità:Alta ^2027-02\n'
            '?Come convivono\n=Collezioni come entità\n[ ] Mappa\nVista\n  Radici\n  In linea'),
        'Nuovo progetto in Solducci › Moduli, in esecuzione, entro il 28 feb, 1 domanda, 1 decisione, 1 task, 3 figli',
      );
    });

    test('addition, several seeds, chip owner, feminine natures', () {
      expect(d('@LifeOS\n?Si vede nel grafo?\n?E nella ricerca?'), 'Aggiunta a LifeOS, 2 domande');
      expect(d('?Si vede?', owner: 'LifeOS'), 'Aggiunta a LifeOS, 1 domanda');
      expect(d('@Solducci\nSpese\n---\nTempo'), '2 semi in Solducci');
      expect(d('!idea\nUn gioco\naltro'), 'Nuova idea, 1 nota');
      expect(d('Seme\n  figlio', owner: 'Casa'), 'Nuovo seme in Casa, 1 figlio');
    });
  });

  group('CapturePreview.marks', () {
    test('every undoable symbol with its offset', () {
      const text = '@Solducci <Moduli\nTitolo #Urgente ^domani\n?Domanda lunga lunga lunga';
      expect(CapturePreview.marks(text), const [
        CaptureMark('@', 'Solducci', 0),
        CaptureMark('<', 'Moduli', 10),
        CaptureMark('#', 'Urgente', 25),
        CaptureMark('^', 'domani', 34),
        CaptureMark('?', ' Domanda lunga lun…', 42),
      ]);
    });

    test('nature, posture and progress too, each with its own value', () {
      const text = '!progetto ~esecuzione %40\nTitolo\n[x] Fatto';
      expect(CapturePreview.marks(text), const [
        CaptureMark('!', 'progetto', 0, nature: SemanticRole.project),
        CaptureMark('~', 'esecuzione', 10, posture: OperationMode.execution),
        CaptureMark('%', '40', 22),
        CaptureMark('[ ]', ' Fatto', 33, written: '[x]'),
      ]);
      final escaped = CaptureSymbols.escape(_v(text), 0).text;
      expect(CaptureReader.read(escaped).nature, isNull);
    });

    test('an expense shows its symbol once', () {
      expect(CapturePreview.marks('Titolo\n\$20 cena').single.label, r'$20 cena');
    });

    test('escaping a mark turns the symbol into text', () {
      const text = 'Titolo\n?Domanda';
      final mark = CapturePreview.marks(text).single;
      final escaped = CaptureSymbols.escape(_v(text), mark.offset);
      expect(escaped.text, 'Titolo\n\\?Domanda');
      expect(escaped.selection.baseOffset, text.length + 1);
      expect(CapturePreview.marks(escaped.text), isEmpty);
      expect(CaptureReader.read(escaped.text).body.single.text, '?Domanda');
    });
  });

  group('CaptureSymbols.insert', () {
    test('inline symbols at the cursor, with a space when needed', () {
      expect(CaptureSymbols.insert(_v('Ciao'), _sym('#')).text, 'Ciao #');
      expect(CaptureSymbols.insert(_v('Ciao '), _sym('#')).text, 'Ciao #');
      expect(CaptureSymbols.insert(_v(''), _sym('@')).text, '@');
      final mid = CaptureSymbols.insert(_v('ab cd', 3), _sym('^'));
      expect(mid.text, 'ab ^cd');
      expect(mid.selection.baseOffset, 4);
    });

    test('line symbols at the start of the line, after the indentation', () {
      final v = CaptureSymbols.insert(_v('Titolo\n  da fare', 12), _sym('[ ]'));
      expect(v.text, 'Titolo\n  [ ] da fare');
      expect(v.selection.baseOffset, 16);
      expect(CaptureSymbols.insert(_v('Come?', 0), _sym('?')).text, '?Come?');
      expect(CaptureSymbols.insert(_v('a\n'), _sym('=')).text, 'a\n=');
    });
  });

  group('DynamicCaptureBar syntax help', () {
    final entities = [
      LifeEntity(
        id: 'auth',
        title: 'Auth',
        semanticRole: SemanticRole.project,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    ];

    Future<TextField> pump(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => KeyboardDock(child: child!),
        home: Scaffold(body: DynamicCaptureBar(availableEntities: entities)),
      ));
      await tester.tap(find.byType(TextField));
      tester.view.viewInsets = const FakeViewPadding(bottom: 900);
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();
      return tester.widget<TextField>(find.byType(TextField));
    }

    testWidgets('symbol bar shows when focused and writes symbols', (tester) async {
      final field = await pump(tester);
      expect(find.byKey(const Key('capture_symbol_bar')), findsOneWidget);
      field.controller!.text = 'Titolo\nda chiarire';
      await tester.pump();
      await tester.tap(find.byKey(const Key('capture_symbol_?')));
      await tester.pump();
      expect(field.controller!.text, 'Titolo\n?da chiarire');
      expect(find.byKey(const Key('capture_preview')), findsOneWidget);
      expect(find.text('Nuovo seme, 1 domanda'), findsOneWidget);
    });

    testWidgets('tapping a chip undoes its symbol', (tester) async {
      final initial = await pump(tester);
      initial.controller!.text = 'Titolo\n?domanda';
      await tester.pump();
      await tester.tap(find.byKey(const Key('capture_mark_7')));
      await tester.pump();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'Titolo\n\\?domanda');
      expect(find.byKey(const Key('capture_mark_7')), findsNothing);
    });

    testWidgets('@! picks an entity as a written blocker, without a chip', (tester) async {
      await pump(tester);
      await tester.enterText(find.byType(TextField), 'Bloccato da @!Au');
      await tester.pump();
      await tester.tap(find.text('Auth'));
      await tester.pump();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'Bloccato da @!Auth ');
      expect(find.text('@!Auth'), findsOneWidget, reason: 'the chip of the symbol');
    });
  });
}
