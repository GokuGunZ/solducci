import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/life_os/data/capture_kinds/entity_capture_gateway.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/entity_draft.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_destinations.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';

import '../external_capture_fakes.dart';
import '../seed_capture_fakes.dart';
import 'fake_rest.dart';

class _User implements CaptureIdentity {
  @override
  Future<String?> currentUserId() async => 'user-1';
  @override
  CaptureSessionFailure? get lastFailure => null;
  @override
  void reset() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeRest rest;
  late FakeServer server;
  late FakeDestinations destinations;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeNative().install();
    rest = FakeRest();
    server = FakeServer();
    destinations = FakeDestinations([const CaptureDestination(groupId: 'g1', name: 'Casa')]);
  });

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

  Future<CaptureController> open() async {
    final controller = CaptureController(
      session: _User(),
      store: CaptureStore(),
      destinationRepository: destinations,
      entityRepository: server.entityRepository,
      relationRepository: server.relationRepository,
      gateway: EntityCaptureGateway(rest.client),
    );
    await controller.open();
    await settle();
    return controller;
  }

  Future<CaptureController> openOn(CaptureKind kind) async {
    final controller = await open();
    expect(await controller.changeKind(kind), isTrue);
    await settle();
    return controller;
  }

  Future<CaptureController> openOnLink() => openOn(CaptureKind.resource);

  void write(CaptureController c, String text, [List<String> links = const []]) =>
      c.entityChanged(text: text, links: links, ignored: const []);

  test('a link goes to the last touched list, and the bar is ready for another', () async {
    rest.addList('l1', 'Da leggere');
    final c = await openOnLink();
    write(c, 'Ricetta\nper domenica', ['a.it/x']);
    expect(await c.storeEntity(), isTrue);

    final row = rest.resources.single;
    expect((row['document_id'], row['title'], row['url'], row['description']),
        ('l1', 'Ricetta', 'https://a.it/x', 'per domenica'));
    expect(c.draft.isEmpty, isTrue);
    expect(c.kind, CaptureKind.resource);
    expect(c.receipt!.message, 'Ricetta in Da leggere');
  });

  test('without lists one is created, only on sending, and undo takes both away', () async {
    final c = await openOnLink();
    expect(c.captureList, const CaptureList(title: 'Risorse'));
    write(c, 'Libro');
    expect(rest.documents, isEmpty);
    await c.storeEntity();
    expect(rest.documents.single['user_id'], 'user-1');
    expect(rest.documents.single['group_id'], isNull);

    // The next one goes in the same list
    final first = c.receipt!;
    write(c, 'Altro');
    await c.storeEntity();
    expect(rest.documents, hasLength(1));
    await c.undoStored();
    expect(rest.resources.single['title'], 'Libro');
    expect(c.receipt, isNull);

    c.receipt = first;
    await c.undoStored();
    expect(rest.resources, isEmpty);
    expect(rest.documents, isEmpty);
  });

  test('undo keeps a new list where something else was put meanwhile', () async {
    final c = await openOnLink();
    write(c, 'Libro');
    await c.storeEntity();
    rest.resources.add({'id': 'other', 'document_id': rest.documents.single['id'], 'title': 'X'});
    await c.undoStored();
    expect(rest.documents, hasLength(1));
    expect(rest.resources.single['id'], 'other');
  });

  for (final table in ['documents', 'resource_items']) {
    test('answer lost while writing $table: trying again adds nothing twice', () async {
      final c = await openOnLink();
      rest.loseAnswers[table] = 1;
      write(c, 'Due siti', ['a.it', 'b.com']);
      expect(await c.storeEntity(), isFalse);
      expect(c.entityFailure, contains('al sicuro'));
      expect(await c.storeEntity(), isTrue);
      expect(rest.documents, hasLength(1));
      expect(rest.resources, hasLength(2));
    });
  }

  test('answer lost, process closed, reopened: still nothing twice', () async {
    final c = await openOnLink();
    rest.loseAnswers['resource_items'] = 1;
    write(c, 'Libro', ['a.it']);
    await c.storeEntity();
    await settle();

    final again = await open();
    expect(again.kind, CaptureKind.resource);
    expect(again.draft.text, 'Libro');
    expect(again.entity.links, ['a.it']);
    expect(await again.storeEntity(), isTrue);
    expect(rest.resources, hasLength(1));
    expect(rest.documents, hasLength(1));
  });

  test('changed after an attempt that had arrived: said, and kept as a new one', () async {
    rest.addList('l1', 'Da leggere');
    final c = await openOnLink();
    rest.loseAnswers['resource_items'] = 1;
    write(c, 'Libro');
    await c.storeEntity();
    write(c, 'Libro bello');
    expect(await c.storeEntity(), isFalse);
    expect(c.receipt!.message, 'La versione precedente è già salvata');
    expect(c.draft.text, 'Libro bello');
    expect(await c.storeEntity(), isTrue);
    expect([for (final r in rest.resources) r['title']], ['Libro', 'Libro bello']);
  });

  test('a list deleted meanwhile: nothing stored, another one is proposed', () async {
    rest.addList('l1', 'Da leggere');
    final c = await openOnLink();
    rest.documents.clear();
    write(c, 'Libro');
    expect(await c.storeEntity(), isFalse);
    expect(c.entityFailure, contains('non esiste più'));
    await settle();
    expect(c.captureList!.id, isNull);
    expect(c.draft.text, 'Libro');
    expect(await c.storeEntity(), isTrue);
  });

  test('lists cannot be read: the last one used is enough, otherwise it waits', () async {
    rest.addList('l1', 'Da leggere');
    rest.addList('l2', 'Video');
    var c = await openOnLink();
    await c.chooseList(const CaptureList(id: 'l2', title: 'Video'));
    write(c, 'Uno');
    await c.storeEntity();
    expect(c.captureList!.id, 'l2', reason: 'remembered');
    await settle();

    rest.before = (request) async {
      if (request.method == 'GET' && request.url.queryParameters.containsKey('document_type')) {
        throw Exception('no lists');
      }
    };
    c = await openOnLink();
    expect(c.listsStatus, LoadStatus.failed);
    write(c, 'Due');
    expect(await c.storeEntity(), isTrue);
    expect(rest.resources.last['document_id'], 'l2');

    await c.moveTo('g1');
    await settle();
    write(c, 'Tre');
    expect(await c.storeEntity(), isFalse, reason: 'never the list of another destination');
    expect(c.entityFailure, contains('liste'));
    expect(rest.resources, hasLength(2));
  });

  test('in a group the list belongs to the group; out of it nothing is sent', () async {
    final c = await openOnLink();
    await c.moveTo('g1');
    await settle();
    write(c, 'Libro');
    await c.storeEntity();
    expect(rest.documents.single['group_id'], 'g1');
    expect(rest.documents.single['user_id'], isNull);

    destinations.groups = const [];
    write(c, 'Altro');
    expect(await c.storeEntity(), isFalse);
    expect(rest.resources, hasLength(1));
    expect(c.groupId, isNull);
    expect((c.draft.text, c.kind), ('Altro', CaptureKind.resource));
    expect(c.notice, contains('Non fai più parte'));
  });

  test('back to a seed the link returns to the text, never left behind', () async {
    final c = await openOnLink();
    write(c, 'Guarda', ['a.it/x']);
    await c.changeKind(CaptureKind.seed);
    expect(c.draft.text, 'Guarda a.it/x');
    expect(c.entity.links, isEmpty);
  });

  test('changing kind after an uncertain attempt checks it first', () async {
    rest.addList('l1', 'Da leggere');
    final c = await openOnLink();
    rest.loseAnswers['resource_items'] = 1;
    write(c, 'Libro');
    await c.storeEntity();

    rest.offline = true;
    expect(await c.changeKind(CaptureKind.seed), isFalse);
    expect(c.kind, CaptureKind.resource);
    expect(c.notice, contains('connessione'));

    rest.offline = false;
    expect(await c.changeKind(CaptureKind.seed), isTrue);
    expect(c.draft.text, isEmpty, reason: 'it was already stored');
  });

  test('without a draft it opens on the seed; with one, where it was', () async {
    var c = await openOnLink();
    await settle();
    c = await open();
    expect(c.kind, CaptureKind.seed);

    await c.changeKind(CaptureKind.resource);
    write(c, '', ['a.it']);
    await c.closed();
    c = await open();
    expect((c.kind, c.entity.links.single), (CaptureKind.resource, 'a.it'));
  });

  group('products', () {
    test('several in one sending, each with its quantity; one undo for all', () async {
      rest.addList('s1', 'Casa', type: 'shopping_list');
      final c = await openOn(CaptureKind.product);
      write(c, 'latte, 2 uova, 1,5 l acqua');
      expect(await c.storeEntity(), isTrue);
      final rows = rest.tables['shopping_list_items']!;
      expect([
        for (final r in rows) (r['document_id'], r['name'], r['quantity'], r['unit'])
      ], [
        ('s1', 'latte', 1, null),
        ('s1', 'uova', 2, null),
        ('s1', 'acqua', 1.5, 'l'),
      ]);
      expect([for (final r in rows) r['position']], [0, 1, 2]);
      expect(c.receipt!.message, '3 prodotti in Casa');
      await c.undoStored();
      expect(rows, isEmpty);
      expect(rest.documents, hasLength(1));
    });

    test('says what is already to buy, not what was bought, and only in that list', () async {
      rest.addList('s1', 'Casa', type: 'shopping_list');
      rest.addList('s2', 'Mare', type: 'shopping_list');
      rest.tables['shopping_list_items']!.addAll([
        {'id': 'a', 'document_id': 's1', 'name': 'Latte ', 'is_bought': false},
        {'id': 'b', 'document_id': 's1', 'name': 'Pane', 'is_bought': true},
      ]);
      final c = await openOn(CaptureKind.product);
      expect((c.isToBuy('latte'), c.isToBuy('pane')), (true, false));
      write(c, 'pane x2');
      await c.storeEntity();
      await settle();
      expect(c.isToBuy('pane'), isTrue);
      expect(c.receipt!.message, 'pane ×2 in Casa');
      await c.undoStored();
      await settle();
      expect((c.isToBuy('latte'), c.isToBuy('pane')), (true, false));
      await c.chooseList(const CaptureList(id: 's2', title: 'Mare'));
      await settle();
      expect(c.isToBuy('latte'), isFalse);
    });
  });

  test('an asterisk keeps its lines, in a list of its own kind', () async {
    rest.addList('l1', 'Da leggere');
    final c = await openOn(CaptureKind.asterisk);
    write(c, ' ferie\ndi agosto, 2 settimane ');
    await c.storeEntity();
    expect(rest.tables['asterisk_items']!.single['content'], 'ferie\ndi agosto, 2 settimane');
    expect(rest.documents.last['document_type'], 'asterisk');
    expect(c.receipt!.message, 'ferie di agosto, 2 settimane in Asterischi');
  });

  group('notes', () {
    List<Map<String, dynamic>> items() => rest.tables['note_items']!;

    test('each one is a new document, outside folders unless one is chosen', () async {
      rest.addList('n1', 'Vecchia', type: 'note', folder: 'Progetti/Casa');
      final c = await openOn(CaptureKind.note);
      expect([for (final f in c.lists) f.id], ['Progetti', 'Progetti/Casa']);
      expect(c.captureList, CaptureList.noFolder);
      write(c, 'Idea\nprima riga\nseconda');
      expect(await c.storeEntity(), isTrue);
      final note = rest.documents.last;
      expect((note['title'], note['document_type'], note['user_id'], note['metadata']),
          ('Idea', 'note', 'user-1', null));
      expect((items().single['document_id'], items().single['content'], items().single['position']),
          (note['id'], 'prima riga\nseconda', 0));
      expect(c.receipt!.message, 'Idea in Note');

      await c.chooseList(const CaptureList(title: ' Viaggi / Estate '));
      write(c, 'Mare');
      await c.storeEntity();
      expect(rest.documents.last['metadata'], {'folder': 'Viaggi/Estate'});
      expect(c.captureList!.id, 'Viaggi/Estate', reason: 'remembered');
      expect(rest.documents, hasLength(3));

      await c.undoStored();
      expect(rest.documents, hasLength(2));
      expect(items(), hasLength(1));
    });

    test('folders made in the app and still empty are there', () async {
      SharedPreferences.setMockInitialValues({
        'solducci_notes_custom_folders': ['Ricette'],
      });
      final c = await openOn(CaptureKind.note);
      expect(c.lists.single.id, 'Ricette');
      await c.chooseList(const CaptureList(title: 'Ricette'));
      expect(c.entity.list!.id, 'Ricette', reason: 'the same one, not a new one');
    });

    for (final table in ['documents', 'note_items']) {
      test('answer lost while writing $table: one note, whole', () async {
        final c = await openOn(CaptureKind.note);
        rest.loseAnswers[table] = 1;
        write(c, 'Idea\ntesto');
        expect(await c.storeEntity(), isFalse);
        expect(await c.storeEntity(), isTrue);
        expect(rest.documents, hasLength(1));
        expect(items().single['content'], 'testo');
      });
    }

    test('changed after an attempt that stopped halfway: one note, as it is now', () async {
      final c = await openOn(CaptureKind.note);
      await c.chooseList(const CaptureList(title: 'Viaggi'));
      rest.loseAnswers['documents'] = 1;
      write(c, 'Idea\ntesto');
      expect(await c.storeEntity(), isFalse);
      await c.chooseList(CaptureList.noFolder);
      write(c, 'Idea migliore\naltro');
      expect(await c.storeEntity(), isTrue);
      final note = rest.documents.single;
      expect(note['title'], 'Idea migliore');
      expect(note['metadata'], isEmpty);
      expect(items().single['content'], 'altro');
    });

    test('without the folders it can be stored anyway', () async {
      rest.before = (request) async {
        if (request.method == 'GET' && request.url.queryParameters.containsKey('document_type')) {
          throw Exception('no folders');
        }
      };
      final c = await openOn(CaptureKind.note);
      write(c, 'Idea');
      expect(await c.storeEntity(), isTrue);
      expect(items().single['content'], isEmpty);
    });

    test('undo keeps a note where something was added meanwhile', () async {
      final c = await openOn(CaptureKind.note);
      write(c, 'Idea\ntesto');
      await c.storeEntity();
      items().add({'id': 'x', 'document_id': rest.documents.single['id'], 'content': 'altro'});
      await c.undoStored();
      expect(rest.documents, hasLength(1));
      expect(items().single['id'], 'x');
    });
  });

  test('a list chosen for a kind stays with it, also through another one', () async {
    rest.addList('l1', 'Da leggere');
    rest.addList('l2', 'Video');
    final c = await openOnLink();
    await c.chooseList(const CaptureList(id: 'l2', title: 'Video'));
    write(c, 'Spaghetti');
    await c.changeKind(CaptureKind.product);
    await settle();
    expect(c.captureList, const CaptureList(title: 'Spesa'));
    expect(c.draft.text, 'Spaghetti');
    await c.closed();

    final again = await open();
    await again.changeKind(CaptureKind.resource);
    await settle();
    expect(again.captureList!.id, 'l2');
  });

  group('drafts on the device', () {
    Future<CaptureDraft?> load(Map<String, Object?> draft) async {
      SharedPreferences.setMockInitialValues({
        'life_os_external_capture':
            jsonEncode({'version': 1, 'user_id': 'user-1', 'draft': draft, 'flows': {}}),
      });
      return (await CaptureStore().load('user-1')).draft;
    }

    const old = {'text': 'pensiero', 'mentions': [], 'group_id': null, 'seed_id': 's1'};

    test('of the previous version is a seed, intact', () async {
      expect(await load(old), const CaptureDraft(text: 'pensiero', seedId: 's1'));
    });

    test('of a kind not known here keeps its text', () async {
      final draft = await load({
        ...old,
        'entity': {
          'kind': 'future',
          'links': [],
          'ignored': [],
          'lists': {
            'future': {'id': 'x', 'title': 'X'},
          },
          'plan': null,
        },
      });
      expect((draft!.text, draft.kind), ('pensiero', CaptureKind.seed));
      expect((await load({...old, 'entity': 'nonsense'}))!.text, 'pensiero');
    });
  });
}
