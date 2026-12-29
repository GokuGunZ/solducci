import 'package:flutter/material.dart';

/// Underlines the pieces of the text that have been read as something else than
/// words, without moving them from under the fingers.
class ReadingTextController extends TextEditingController {
  final Color color;

  /// The pieces to underline in the current text, in order.
  final List<TextRange> Function() read;

  ReadingTextController({required this.color, required this.read});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final pieces = read();
    // The keyboard underlines the word being written, which may be one of them
    final composing =
        withComposing && value.isComposingRangeValid ? value.composing : TextRange.empty;
    final cuts = {
      0,
      text.length,
      for (final range in [...pieces, if (composing.isValid) composing]) ...[
        range.start,
        range.end,
      ],
    }.toList()
      ..sort();
    return TextSpan(
      style: style,
      children: [
        for (var i = 0; i + 1 < cuts.length; i++)
          TextSpan(
            text: text.substring(cuts[i], cuts[i + 1]),
            style: pieces.any((p) => p.start <= cuts[i] && cuts[i + 1] <= p.end)
                ? _read
                : composing.start <= cuts[i] && cuts[i + 1] <= composing.end
                    ? const TextStyle(decoration: TextDecoration.underline)
                    : null,
          ),
      ],
    );
  }

  late final _read = TextStyle(
    decoration: TextDecoration.underline,
    decorationColor: color,
    decorationThickness: 2,
  );
}
