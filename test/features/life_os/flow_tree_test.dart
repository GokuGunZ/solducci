import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/domain/services/flow_tree.dart';

void main() {
  // a            0
  //   a1         1
  //     a1x      2
  //   a2         1
  // b            0
  const tree = FlowTree(
    rootId: 'root',
    order: ['a', 'b', 'a1', 'a2', 'a1x'],
    parents: {'a': 'root', 'b': 'root', 'a1': 'a', 'a2': 'a', 'a1x': 'a1'},
  );

  String draw(FlowTree t) => t.rows.map((r) => '${'-' * r.depth}${r.id}').join(' ');

  test('every level is listed, each thought followed by its content', () {
    expect(draw(tree), 'a -a1 --a1x -a2 b');
  });

  test('a thought moves with everything it contains', () {
    expect(draw(tree.move('a1', tree.inside('a1', 'b')!)), 'a -a2 b -a1 --a1x');
    expect(draw(tree.move('a', tree.inside('a', 'b')!)), 'b -a --a1 ---a1x --a2');
  });

  test('nothing goes inside itself or its own content', () {
    expect(tree.inside('a', 'a'), isNull);
    expect(tree.inside('a', 'a1x'), isNull);
  });

  test('between two rows the depth is limited by its neighbours', () {
    // Between a1x (2) and a2 (1)
    expect(tree.gap('b', 'a2', 0).depth, 1);
    expect(draw(tree.move('b', tree.gap('b', 'a2', 1))), 'a -a1 --a1x -b -a2');
    expect(draw(tree.move('b', tree.gap('b', 'a2', 2))), 'a -a1 --a1x --b -a2');
    expect(draw(tree.move('b', tree.gap('b', 'a2', 9))), 'a -a1 --a1x ---b -a2');
    // Above everything
    expect(draw(tree.move('b', tree.gap('b', 'a', 5))), 'b a -a1 --a1x -a2');
  });

  test('at the end it can come out to any level', () {
    expect(draw(tree.move('a1', tree.gap('a1', null, 0))), 'a -a2 b a1 -a1x');
    expect(draw(tree.move('a1', tree.gap('a1', null, 1))), 'a -a2 b -a1 --a1x');
  });

  test('in place, left goes out after its container and right goes into the one above', () {
    expect(draw(tree.move('a1', tree.shift('a1', 0))), 'a -a2 a1 -a1x b');
    expect(draw(tree.move('a1x', tree.shift('a1x', 0))), 'a -a1 -a2 a1x b');
    expect(draw(tree.move('a1x', tree.shift('a1x', 1))), 'a -a1 -a1x -a2 b');
    expect(draw(tree.move('a2', tree.shift('a2', 2))), 'a -a1 --a1x --a2 b');
    expect(tree.shift('a1x', -3).depth, 0);
  });

  test('a loop through a parent given by a mention is seen', () {
    const mentioned = {'b': ['a1']};
    expect(tree.wouldLoop('a', 'b', mentioned), isTrue);
    expect(tree.wouldLoop('a', 'b', const {}), isFalse);
    expect(tree.wouldLoop('a2', 'b', mentioned), isFalse);
    expect(tree.wouldLoop('a', 'root', mentioned), isFalse);
  });

  test('its own place is recognised', () {
    for (final row in tree.rows) {
      expect(tree.isAt(row.id, tree.shift(row.id, row.depth)), isTrue, reason: row.id);
    }
    expect(tree.isAt('a1', tree.inside('a1', 'a')!), isFalse, reason: 'a1 is not the last');
    expect(tree.isAt('a2', tree.inside('a2', 'a')!), isTrue);
  });

  test('every possible drop keeps all thoughts, without loops', () {
    for (final dragged in tree.order) {
      final places = [
        for (final target in ['root', ...tree.order]) tree.inside(dragged, target),
        for (var depth = 0; depth < 5; depth++) ...[
          tree.shift(dragged, depth),
          tree.gap(dragged, null, depth),
          for (final next in tree.order) tree.gap(dragged, next, depth),
        ],
      ];
      for (final place in places.nonNulls) {
        final moved = tree.move(dragged, place);
        expect(moved.rows.map((r) => r.id).toSet(), tree.order.toSet());
        expect(moved.depthOf(dragged), place.depth);
        expect(moved.subtreeOf(dragged), tree.subtreeOf(dragged));
      }
    }
  });
}
