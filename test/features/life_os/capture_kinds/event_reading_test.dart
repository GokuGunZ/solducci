import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/event_choices.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/event_recipe.dart';
import 'package:solducci/features/life_os/external_capture/captured_route.dart';

void main() {
  // A Wednesday, at three in the afternoon
  final now = DateTime(2026, 12, 30, 15);
  EventReading read(String text, [List<String> ignored = const []]) =>
      EventRecipe.read(text, ignored, const EventChoices(), now);

  void says(String text, String title, DateTime? start, [DateTime? end]) => test(text, () {
        final reading = read(text);
        expect((reading.title, reading.start, reading.end), (title, start, end));
      });

  says('Cena con Marco venerdì alle 20:30', 'Cena con Marco', DateTime(2027, 1, 1, 20, 30));
  says('domani alle 8 dentista', 'dentista', DateTime(2026, 12, 31, 8));
  says('Stasera alle 21 cinema', 'cinema', DateTime(2026, 12, 30, 21));
  says('Riunione 9:00-10:30 domani', 'Riunione', DateTime(2026, 12, 31, 9),
      DateTime(2026, 12, 31, 10, 30));
  says(
      'Festa domani dalle 22 alle 2', 'Festa', DateTime(2026, 12, 31, 22), DateTime(2027, 1, 1, 2));
  says('Visita il 15 gennaio ore 10', 'Visita', DateTime(2027, 1, 15, 10));
  says('Visita 15/1 alle 10.15', 'Visita', DateTime(2027, 1, 15, 10, 15));
  says('Palestra domani alle 6 di sera', 'Palestra', DateTime(2026, 12, 31, 18));
  // Without a day it is the next time the clock says so
  says('Aperitivo alle 18', 'Aperitivo', DateTime(2026, 12, 30, 18));
  says('Colazione alle 9', 'Colazione', DateTime(2026, 12, 31, 9));
  says('Cena domani', 'Cena', null);

  test('prices, names and numbers are not hours', () {
    for (final text in ['Regalo 20.30 euro', 'Leggere pagina 12', 'Volo AZ20:3', 'Pagare 10:30€']) {
      expect(read(text).time, isNull, reason: text);
    }
  });

  test('what is said to be ordinary text stays in the title', () {
    final reading = read('Film domani alle 21', ['domani']);
    expect((reading.title, reading.day), ('Film domani', DateTime(2026, 12, 30)));
  });

  test('says what is missing', () {
    expect(read('alle 20').problem, contains('che cosa'));
    expect(read('Cena').problem, contains('Quando'));
    expect(read('Cena domani').problem, contains('che ora'));
    expect(read('Cena alle 20').problem, isNull);
  });

  group('what can be opened from outside the app', () {
    const id = '0b9f7c62-1f3e-4a77-9c0f-2a3b4c5d6e7f';
    test('a kind with a page, and an id made as its own are', () {
      expect(capturedRouteOf({'kind': 'note', 'id': id}), '/space/notes/detail/$id');
      expect(capturedRouteOf({'kind': 'expense', 'id': '42'}), '/expense/42');
      expect(capturedRoute(CaptureKind.event, id), endsWith('/event/$id'));
    });
    test('nothing else', () {
      for (final sent in [
        null,
        'note',
        {'kind': 'note'},
        {'kind': 'note', 'id': '../../login'},
        {'kind': 'note', 'id': '42'},
        {'kind': 'expense', 'id': id},
        {'kind': 'seed', 'id': id},
        {'kind': 'income', 'id': id},
        {'kind': 'other', 'id': id},
      ]) {
        expect(capturedRouteOf(sent), isNull, reason: '$sent');
      }
    });
    test('every kind that offers "Apri" has a page', () {
      for (final kind in CaptureKind.values) {
        final route = capturedRoute(kind, kind == CaptureKind.expense ? '1' : id);
        expect(route != null, kind.canOpen, reason: kind.name);
      }
    });
  });
}
