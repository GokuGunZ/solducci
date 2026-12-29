import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/text_readers/product_reader.dart';

/// Changes how much of a product, in the place of the chips so that the
/// keyboard stays open.
class QuantityStepper extends StatelessWidget {
  final ProductMatch product;
  final Color color;
  final void Function(double quantity, String? unit) onChanged;
  final VoidCallback onDone;

  const QuantityStepper({
    super.key,
    required this.product,
    required this.color,
    required this.onChanged,
    required this.onDone,
  });

  /// Grams and millilitres go by fifty.
  double get _step => product.unit == 'g' || product.unit == 'ml' ? 50 : 1;

  /// To the next round amount.
  double get _more => ((product.quantity / _step).floor() + 1) * _step;
  double get _less => math.max(0, ((product.quantity / _step).ceil() - 1) * _step);

  @override
  Widget build(BuildContext context) {
    final amount = ProductReader.amount(product.quantity, product.unit);
    return Align(
      alignment: Alignment.centerLeft,
      heightFactor: 1,
      child: Material(
        key: const Key('quantity_stepper'),
        color: const Color(0xFF18181B),
        shape: StadiumBorder(side: BorderSide(color: color.withOpacity(0.7))),
        clipBehavior: Clip.antiAlias,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _button(Icons.check_rounded, 'Fatto', onDone),
            Flexible(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _button(
                      Icons.remove_rounded,
                      'Meno ${product.name}',
                      _less > 0 ? () => onChanged(_less, product.unit) : null,
                    ),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        amount,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    ),
                    _button(
                      Icons.add_rounded,
                      'Più ${product.name}',
                      () => onChanged(_more, product.unit),
                    ),
                    for (final unit in [null, ...ProductReader.units])
                      Semantics(
                        selected: unit == product.unit,
                        child: TextButton(
                          onPressed: () => onChanged(product.quantity, unit),
                          style: TextButton.styleFrom(
                            minimumSize: const Size.square(44),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            foregroundColor: unit == product.unit ? color : Colors.white60,
                            textStyle: TextStyle(
                              fontSize: 12.5,
                              fontWeight: unit == product.unit ? FontWeight.bold : FontWeight.w500,
                              decoration: unit == product.unit ? TextDecoration.underline : null,
                            ),
                          ),
                          child: Text(unit ?? '×', semanticsLabel: unit ?? 'senza unità'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _button(IconData icon, String tooltip, VoidCallback? onPressed) => IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        icon: Icon(icon, size: 18),
        color: Colors.white,
        disabledColor: Colors.white24,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        padding: EdgeInsets.zero,
      );
}
