import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/life_os/domain/services/flow_tree.dart';

/// Picking up a card of a [FlowTree] with a long press and dropping it before,
/// after or inside another: where it would land, and the list scrolling by
/// itself near its edges.
///
/// Around the list goes a `DragTarget` with [flowAreaKey], around each card one
/// of the [flowRowKeys].
mixin FlowDrag<T extends StatefulWidget> on State<T> {
  /// Sideways travel that changes the depth by one level.
  static const double _levelStep = 32;
  static const double _scrollEdge = 56;

  final flowAreaKey = GlobalKey();
  final flowRowKeys = <String, GlobalKey>{};

  /// Where it would land; null for nowhere new.
  final dropPlace = ValueNotifier<FlowPlace?>(null);
  String? draggedId;
  Offset? _start;
  Offset? _position;
  Timer? _scrolling;

  FlowTree get flowTree;
  ScrollController get flowScroll;

  /// [place] when it may go there and that changes something, else null.
  FlowPlace? allowedPlace(FlowTree tree, String dragged, FlowPlace? place) =>
      place == null || tree.isAt(dragged, place) ? null : place;

  /// What is above the rows, if [position] is there.
  ({FlowPlace? place})? placeAboveRows(FlowTree tree, String dragged, Offset position) => null;

  @override
  void dispose() {
    _scrolling?.cancel();
    dropPlace.dispose();
    super.dispose();
  }

  void flowDragStarted(String id) {
    setState(() => draggedId = id);
    _scrolling = Timer.periodic(const Duration(milliseconds: 16), (_) => _scrollTick());
  }

  void flowDragUpdate(DragUpdateDetails details) {
    _position = details.globalPosition;
    _start ??= details.globalPosition - details.delta;
    _updatePlace();
  }

  void flowDragEnd() {
    _scrolling?.cancel();
    _scrolling = null;
    _start = null;
    _position = null;
    // The card may have gone away with its list
    if (!mounted) return;
    dropPlace.value = null;
    setState(() => draggedId = null);
  }

  /// Keeps scrolling while the finger rests near the top or bottom edge.
  void _scrollTick() {
    final position = _position;
    final area = rectOf(flowAreaKey);
    if (position == null || area == null || !flowScroll.hasClients) return;
    final edge = math.min(_scrollEdge, area.height / 5);
    final above = area.top + edge - position.dy;
    final below = position.dy - (area.bottom - edge);
    final speed = above > 0 ? -above : (below > 0 ? below : 0.0);
    if (speed == 0) return;
    final scroll = flowScroll.position;
    final target = (scroll.pixels + (speed / 6).clamp(-10.0, 10.0))
        .clamp(scroll.minScrollExtent, scroll.maxScrollExtent);
    if (target == scroll.pixels) return;
    flowScroll.jumpTo(target);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updatePlace();
    });
  }

  Rect? rectOf(GlobalKey? key) {
    final box = key?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  void _updatePlace() {
    final id = draggedId;
    final position = _position;
    if (id == null || position == null) return;
    final tree = flowTree;
    final next = allowedPlace(tree, id, _placeAt(tree, id, position));
    if (next == dropPlace.value) return;
    if (next != null) HapticFeedback.selectionClick();
    setState(() => dropPlace.value = next);
  }

  /// The middle of a card means inside it, its edges mean before or after it;
  /// moving sideways makes the level deeper or shallower.
  FlowPlace? _placeAt(FlowTree tree, String id, Offset position) {
    final area = rectOf(flowAreaKey);
    if (area == null || !area.contains(position)) return null;
    final above = placeAboveRows(tree, id, position);
    if (above != null) return above.place;

    final levels = ((position.dx - _start!.dx) / _levelStep).truncate();
    final moving = tree.subtreeOf(id);
    final rows = tree.rows;
    for (final (i, row) in rows.indexed) {
      final rect = rectOf(flowRowKeys[row.id]);
      if (rect == null || position.dy > rect.bottom) continue;
      if (moving.contains(row.id)) return tree.shift(id, tree.depthOf(id) + levels);

      final along = (position.dy - rect.top) / rect.height;
      if (along < 0.28) return tree.gap(id, row.id, row.depth + levels);
      if (along <= 0.72) return tree.inside(id, row.id);
      final after = rows.skip(i + 1).where((r) => !moving.contains(r.id)).firstOrNull;
      return tree.gap(id, after?.id, row.depth + levels);
    }
    return tree.gap(id, null, levels);
  }

  /// The same moves without dragging, for screen readers.
  Map<CustomSemanticsAction, VoidCallback> flowMoveActions(
    String id,
    void Function(FlowPlace place) move, {
    required String insidePrevious,
  }) {
    final tree = flowTree;
    final depth = tree.depthOf(id);
    final parent = tree.parentOf(id);
    final siblings = tree.childrenOf(parent);
    final index = siblings.indexOf(id);
    FlowPlace before(String? sibling) =>
        FlowPlace(parentId: parent, beforeId: sibling, depth: depth);
    final moves = {
      if (index > 0) 'Sposta su': before(siblings[index - 1]),
      if (index < siblings.length - 1) 'Sposta giù': before(siblings.elementAtOrNull(index + 2)),
      if (index > 0) insidePrevious: tree.inside(id, siblings[index - 1]),
      if (depth > 0) 'Porta fuori di un livello': tree.shift(id, depth - 1),
    };
    return {
      for (final MapEntry(key: label, value: place) in moves.entries)
        if (allowedPlace(tree, id, place) != null)
          CustomSemanticsAction(label: label): () => move(place!),
    };
  }
}

/// A card of a flow being dragged.
class DraggedFlowRow {
  final String id;
  const DraggedFlowRow(this.id);
}

/// What follows the finger: the card, and where it would go.
class FlowDragFeedback extends StatelessWidget {
  final String title;
  final Color color;
  final ValueListenable<FlowPlace?> place;
  final String Function(FlowPlace place) describe;

  const FlowDragFeedback({
    super.key,
    required this.title,
    required this.color,
    required this.place,
    required this.describe,
  });

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: const Offset(-28, -76), // above the finger, not under it
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 260),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xFF27272F),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color, width: 1.2),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 14)],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              ValueListenableBuilder<FlowPlace?>(
                valueListenable: place,
                builder: (context, place, _) => Text(
                  place == null ? 'Resta dov\'è' : describe(place),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: place == null ? Colors.white54 : Color.lerp(color, Colors.white, 0.3),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows between two cards, at the depth the dragged one would have.
class FlowDropLine extends StatelessWidget {
  final Color color;
  const FlowDropLine({super.key, required this.color});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Row(
        children: [
          Container(
            width: 8,
            height: 4,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
          ),
          Expanded(child: Container(height: 2, color: color)),
        ],
      ),
    );
  }
}
