import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solducci/features/life_os/presentation/widgets/mention_text_field.dart';

void main() {
  TextSelection at(int i) => TextSelection.collapsed(offset: i);

  test('detects @ at start and after space', () {
    expect(detectMentionTrigger('@sol', at(4))!.query, 'sol');
    final t = detectMentionTrigger('ciao @sold', at(10))!;
    expect(t.start, 5);
    expect(t.query, 'sold');
  });

  test('@~ and @! are mentions, without the symbol in the query', () {
    final weak = detectMentionTrigger('vedi @~sol', at(10))!;
    expect((weak.start, weak.query, weak.modifier), (5, 'sol', '~'));
    final blocker = detectMentionTrigger('@!', at(2))!;
    expect((blocker.query, blocker.modifier), ('', '!'));
    expect(detectMentionTrigger('@sol', at(4))!.modifier, isNull);
  });

  test('ignores emails, finished mentions and selections', () {
    expect(detectMentionTrigger('a@b', at(3)), isNull);
    expect(detectMentionTrigger('@sol ciao', at(9)), isNull);
    expect(detectMentionTrigger('@sol', const TextSelection(baseOffset: 0, extentOffset: 4)), isNull);
  });

  test('applyMention replaces the query and keeps the rest', () {
    const value = TextEditingValue(text: 'vedi @sol dopo', selection: TextSelection.collapsed(offset: 9));
    final t = detectMentionTrigger(value.text, value.selection)!;
    final out = applyMention(value, t, 'Solducci');
    expect(out.text, 'vedi @Solducci dopo');
    expect(out.selection.baseOffset, 14);
  });
}
