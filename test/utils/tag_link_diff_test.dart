import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/utils/tag_link_diff.dart';

void main() {
  group('tagLinkDiff', () {
    test('keeps unchanged links untouched', () {
      final diff = tagLinkDiff(['mine', 'theirs'], ['theirs', 'mine']);
      expect(diff.toAdd, isEmpty);
      expect(diff.toRemove, isEmpty);
    });

    test('adds only new tags and removes only dropped ones', () {
      final diff = tagLinkDiff(['theirs', 'old'], ['theirs', 'new']);
      expect(diff.toAdd, ['new']);
      expect(diff.toRemove, ['old']);
    });

    test('handles empty lists and duplicates', () {
      expect(tagLinkDiff([], ['a', 'a']).toAdd, ['a']);
      expect(tagLinkDiff(['a'], []).toRemove, ['a']);
    });
  });
}
