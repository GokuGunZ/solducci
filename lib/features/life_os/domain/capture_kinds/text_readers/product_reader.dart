/// One thing to buy, as read in a piece of the text.
class ProductMatch {
  /// Where the piece is in the text.
  final int start;
  final int end;

  /// Where its quantity is written, empty when it is not.
  final int quantityStart;
  final int quantityEnd;

  /// The piece as written.
  final String raw;
  final String name;
  final double quantity;
  final String? unit;

  const ProductMatch({
    required this.start,
    required this.end,
    this.quantityStart = 0,
    this.quantityEnd = 0,
    required this.raw,
    required this.name,
    this.quantity = 1,
    this.unit,
  });

  bool get hasQuantity => quantityEnd > quantityStart;
}

/// Reads products and their quantities: `latte, 2 uova, 1,5 l acqua, pane x3`.
abstract final class ProductReader {
  static const units = ['g', 'kg', 'ml', 'l', 'pz', 'conf'];

  // A comma between two digits is a decimal one
  static final _separator = RegExp(r'\n|(?<!\d),|,(?!\d)');
  static const _number = r'(\d{1,3}(?:\.\d{3})+|\d{1,5}(?:[.,]\d{1,3})?)';
  static final _unit = '(${units.join('|')})';

  static RegExp _pattern(String source) => RegExp(source, caseSensitive: false);

  // Number, unit if any, and name, wherever each of them is
  static final _timesAfter = _pattern('^(.*\\S)\\s+[x×]\\s?$_number(?:\\s*$_unit\\b\\.?)?\$');
  static final _unitBefore = _pattern('^$_number\\s*$_unit\\b\\.?\\s+(?:di\\s+)?(\\S.*)\$');
  static final _unitAfter = _pattern('^(.*\\S)\\s+$_number\\s*$_unit\\b\\.?\$');
  static final _timesBefore = _pattern('^(?:[x×]\\s?$_number|$_number\\s?[x×])\\s+(\\S.*)\$');
  static final _numberBefore = _pattern('^$_number\\s+(\\S.*)\$');
  static final _onlyUnit = _pattern('^$_unit\\.?\$');

  /// The products in [text]. The pieces in [ignored] are names as they are.
  static List<ProductMatch> read(String text, [List<String> ignored = const []]) {
    final products = <ProductMatch>[];
    var from = 0;
    void add(int to) {
      final piece = text.substring(from, to);
      final raw = piece.trim();
      if (raw.isEmpty) return;
      final start = from + piece.indexOf(raw);
      products.add(_read(raw, start, ignored.contains(raw)));
    }

    for (final separator in _separator.allMatches(text)) {
      add(separator.start);
      from = separator.end;
    }
    add(text.length);
    return products;
  }

  static ProductMatch _read(String raw, int start, bool asIs) {
    ProductMatch? found(String name, String number, String? unit, {required bool before}) {
      final quantity = _parse(number);
      if (quantity <= 0 || _onlyUnit.hasMatch(name)) return null;
      final end = start + raw.length;
      return ProductMatch(
        start: start,
        end: end,
        quantityStart: before ? start : start + name.length,
        quantityEnd: before ? end - name.length : end,
        raw: raw,
        name: name,
        quantity: quantity,
        unit: unit?.toLowerCase(),
      );
    }

    ProductMatch? read() {
      if (_timesAfter.firstMatch(raw) case final m?) {
        return found(m[1]!, m[2]!, m[3], before: false);
      }
      if (_unitBefore.firstMatch(raw) case final m?) {
        return found(m[3]!, m[1]!, m[2], before: true);
      }
      if (_unitAfter.firstMatch(raw) case final m?) {
        return found(m[1]!, m[2]!, m[3], before: false);
      }
      if (_timesBefore.firstMatch(raw) case final m?) {
        return found(m[3]!, m[1] ?? m[2]!, null, before: true);
      }
      if (_numberBefore.firstMatch(raw) case final m?) {
        return found(m[2]!, m[1]!, null, before: true);
      }
      return null;
    }

    return (asIs ? null : read()) ??
        ProductMatch(start: start, end: start + raw.length, raw: raw, name: raw);
  }

  /// `1.500` is one thousand five hundred, `1.5` is one and a half.
  static double _parse(String number) => RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(number)
      ? double.parse(number.replaceAll('.', ''))
      : double.parse(number.replaceAll(',', '.'));

  /// How to write [name] so that it is read with this quantity.
  static String write(String name, double quantity, String? unit) {
    if (quantity == 1 && unit == null) {
      final alone = read(name);
      if (alone.length == 1 && !alone.single.hasQuantity) return name;
    }
    return '$name x${number(quantity)}${unit == null ? '' : ' $unit'}';
  }

  /// Without the decimals that are not there, and with the comma.
  static String number(double quantity) => quantity == quantity.roundToDouble()
      ? '${quantity.round()}'
      : quantity.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '').replaceFirst('.', ',');

  /// For chips and messages: `×2`, or `500 g`.
  static String amount(double quantity, String? unit) =>
      unit == null ? '×${number(quantity)}' : '${number(quantity)} $unit';
}
