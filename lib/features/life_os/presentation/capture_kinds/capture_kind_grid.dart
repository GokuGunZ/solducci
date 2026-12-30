import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';

/// The kind under a finger that is already down, e.g. since it opened the wheel.
class KindPointer extends ValueNotifier<CaptureKind?> {
  KindPointer() : super(null);

  final _keys = {for (final kind in CaptureKind.values) kind: GlobalKey()};

  /// [position] on the screen; null for nowhere.
  void point(Offset? position) => value = position == null
      ? null
      : _keys.entries.where((e) => _isAt(e.value, position)).firstOrNull?.key;

  static bool _isAt(GlobalKey key, Offset position) {
    final context = key.currentContext;
    if (context == null) return false;
    final list = Scrollable.maybeOf(context)?.context;
    // Not where it is cut off by the edge of its list
    return _covers(context, position) && (list == null || _covers(list, position));
  }

  static bool _covers(BuildContext context, Offset position) {
    final box = context.findRenderObject();
    return box is RenderBox && box.hasSize && box.size.contains(box.globalToLocal(position));
  }
}

/// Everything the bar can create, always in the same order so that the hand
/// learns where each one is.
class CaptureKindGrid extends StatelessWidget {
  final CaptureKind selected;
  final ValueChanged<CaptureKind> onSelected;

  /// Lights up what is under a finger already down.
  final KindPointer? pointer;

  const CaptureKindGrid({
    super.key,
    required this.selected,
    required this.onSelected,
    this.pointer,
  });

  @override
  Widget build(BuildContext context) {
    final pointer = this.pointer;
    if (pointer == null) return _build(null);
    return ValueListenableBuilder(
      valueListenable: pointer,
      builder: (context, pointed, _) => _build(pointed),
    );
  }

  Widget _build(CaptureKind? pointed) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final kind in CaptureKind.values)
          Semantics(
            button: true,
            selected: kind == selected,
            label: 'Cattura: ${kind.label}',
            excludeSemantics: true,
            onTap: () => onSelected(kind),
            child: InkWell(
              key: ValueKey('capture_kind_${kind.name}'),
              onTap: () => onSelected(kind),
              borderRadius: BorderRadius.circular(24),
              child: Container(
                key: pointer?._keys[kind],
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: kind.color
                      .withOpacity(kind == pointed ? 0.7 : (kind == selected ? 0.35 : 0.1)),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: kind == pointed
                        ? Colors.white
                        : kind.color.withOpacity(kind == selected ? 0.9 : 0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(kind.icon, color: kind.color, size: 18),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        kind.label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
