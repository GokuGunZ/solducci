import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/presentation/widgets/mention_trigger.dart';

void main() {
  TextSelection at(int i) => TextSelection.collapsed(offset: i);

  test('detects @ at start and after space', () {
    expect(detectTrigger('@sol', at(4))!.query, 'sol');
    final t = detectTrigger('ciao @sold', at(10))!;
    expect(t.start, 5);
    expect(t.query, 'sold');
  });

  test('@~ and @! are mentions, without the symbol in the query', () {
    final weak = detectTrigger('vedi @~sol', at(10))!;
    expect((weak.start, weak.query, weak.modifier), (5, 'sol', '~'));
    final blocker = detectTrigger('@!', at(2))!;
    expect((blocker.query, blocker.modifier), ('', '!'));
    expect(detectTrigger('@sol', at(4))!.modifier, isNull);
  });

  test('ignores emails, finished mentions and selections', () {
    expect(detectTrigger('a@b', at(3)), isNull);
    expect(detectTrigger('@sol ciao', at(9)), isNull);
    expect(detectTrigger('@sol', const TextSelection(baseOffset: 0, extentOffset: 4)), isNull);
  });

  test('applyMention replaces the query and keeps the rest', () {
    const value = TextEditingValue(text: 'vedi @sol dopo', selection: TextSelection.collapsed(offset: 9));
    final t = detectTrigger(value.text, value.selection)!;
    final out = applyMention(value, t, 'Solducci');
    expect(out.text, 'vedi @Solducci dopo');
    expect(out.selection.baseOffset, 14);
  });
}
