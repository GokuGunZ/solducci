import 'package:solducci/utils/currency_input_helper.dart';

/// A number in a text that may be how much was paid.
class AmountMatch {
  final int start;
  final int end;

  /// As written, with its euro sign if any.
  final String raw;

  /// In whole cents.
  final double value;
  const AmountMatch(this.start, this.end, this.raw, this.value);
}

/// Finds how much was paid. Never guesses between two numbers as good as each
/// other: it returns both.
abstract final class AmountReader {
  static const _most = 99999999.99;

  // Not part of a word, of a date, of a time or of a longer number
  static final _number = RegExp(
    r'(?<![\p{L}\d.,:/^€-])(?:€\s?)?(\d{1,3}(?:\.\d{3})+(?:,\d+)?|\d+(?:[.,]\d+)?)'
    r'(?:€|\s€(?!\s?\d)|\s?(?:euro|eur)(?!\p{L}))?(?![\p{L}\d/%€]|[.,:/-]\d)',
    caseSensitive: false,
    unicode: true,
  );
  static final _nextSign = RegExp(r'\s€');
  static final _currency = RegExp('€|eur', caseSensitive: false);
  static final _thousands = RegExp(r'^\d{1,3}(\.\d{3})+(,\d+)?$');

  /// The best candidates in [text]: those with the euro, else those with
  /// decimals, else every number. The pieces in [ignored] are ordinary text.
  static List<AmountMatch> find(String text, [List<String> ignored = const []]) {
    final ranks = [<AmountMatch>[], <AmountMatch>[], <AmountMatch>[]];
    for (final match in _number.allMatches(text)) {
      final raw = match[0]!;
      if (ignored.contains(raw)) continue;
      final number = match[1]!;
      final value = _value(number);
      if (value == null || value <= 0 || value > _most) continue;
      final plain = _thousands.hasMatch(number) ? number.replaceAll('.', '') : number;
      // `iphone 15 € 800`: the sign may be of either
      final rank = _currency.hasMatch(raw) || text.startsWith(_nextSign, match.end)
          ? 0
          : plain.contains(RegExp('[.,]'))
              ? 1
              : 2;
      ranks[rank].add(AmountMatch(match.start, match.end, raw, value));
    }
    final best = ranks.firstWhere((found) => found.isNotEmpty, orElse: () => const []);
    // Nothing to choose between two that are the same: `2 caffè 2`
    return best.length > 1 && best.every((a) => a.value == best.first.value) ? [best.last] : best;
  }

  static double? _value(String number) {
    // As written in Italy `1.250` is not one and a quarter
    final plain = _thousands.hasMatch(number) ? number.replaceAll('.', '') : number;
    final value = CurrencyInputHelper.parse(plain);
    return value == null ? null : (value * 100).round() / 100;
  }

  /// `12,50 €`, or `12 €`.
  static String format(double value) {
    final cents = (value * 100).round();
    return cents % 100 == 0
        ? '${cents ~/ 100} €'
        : '${(cents / 100).toStringAsFixed(2).replaceFirst('.', ',')} €';
  }
}
