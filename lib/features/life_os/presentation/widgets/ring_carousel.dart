import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Which item of a [RingCarousel] faces the user, with the ring between two
/// items while it turns.
class RingSpin extends ChangeNotifier {
  int count;

  /// Index facing the user. Fractional while turning, and not wrapped.
  double position;

  late final AnimationController _snap;
  double _from = 0;
  double _to = 0;

  RingSpin({required TickerProvider vsync, required this.count, int initial = 0})
      : position = initial.toDouble() {
    _snap = AnimationController(vsync: vsync, duration: const Duration(milliseconds: 240))
      ..addListener(() {
        position = _from + (_to - _from) * Curves.easeOutCubic.transform(_snap.value);
        notifyListeners();
      });
  }

  int get front => count == 0 ? 0 : position.round() % count;

  /// How far item [index] is from the front, the short way round.
  double distanceOf(int index) {
    if (count <= 1) return 0;
    final distance = (index - position) % count;
    return distance > count / 2 ? distance - count : distance;
  }

  /// Turns the ring by a number of items.
  void turn(double items) {
    if (count <= 1) return;
    _snap.stop();
    position += items;
    notifyListeners();
  }

  void settle() => _animateTo(position.roundToDouble());

  void bringToFront(int index) => _animateTo((position + distanceOf(index)).roundToDouble());

  void _animateTo(double target) {
    if (count <= 1 || target == position) return;
    _from = position;
    _to = target;
    _snap.forward(from: 0);
  }

  @override
  void dispose() {
    _snap.dispose();
    super.dispose();
  }
}

/// Items on a ring seen in perspective, the front one at full size. With a
/// horizontal [axis] the ring lies flat; with a vertical one it is a wheel seen
/// from its side, turning up and down.
class RingCarousel extends StatelessWidget {
  final RingSpin spin;
  final Axis axis;
  final double radius;

  /// How much the items at the back are raised.
  final double lift;

  /// Turn of the items away from the front, in radians.
  final double tilt;

  /// 1 is the open ring; at 0 only the front item is left.
  final double spread;

  /// Leaves out the far side, where without [lift] items end up behind others.
  final bool hideBack;
  final Widget Function(BuildContext context, int index, bool isFront) itemBuilder;

  const RingCarousel({
    super.key,
    required this.spin,
    this.axis = Axis.horizontal,
    required this.radius,
    this.lift = 0,
    this.tilt = 0.42,
    this.spread = 1,
    this.hideBack = false,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final count = spin.count;
    final items = [
      for (var i = 0; i < count; i++)
        (index: i, angle: 2 * math.pi / count * spin.distanceOf(i)),
    ]..sort((a, b) => math.cos(a.angle).compareTo(math.cos(b.angle)));

    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [for (final item in items) _buildItem(context, item.index, item.angle)],
    );
  }

  Widget _buildItem(BuildContext context, int index, double angle) {
    final depth = math.cos(angle);
    final nearness = (depth + 1) / 2; // 0 (back) .. 1 (front)
    final along = radius * math.sin(angle) * spread;
    final raised = -lift * (1 - depth);
    final turned = math.sin(angle) * tilt;

    final matrix = Matrix4.identity()..setEntry(3, 2, 0.0016);
    if (axis == Axis.horizontal) {
      matrix
        ..translate(along, raised)
        ..rotateY(-turned);
    } else {
      matrix
        ..translate(0.0, along + raised)
        ..rotateX(turned);
    }
    matrix.scale(0.5 + 0.5 * nearness);

    // Keep back items faint and distant until rotated forward.
    var open = spin.count == 1 ? 1.0 : 0.14 + 0.86 * math.pow(nearness, 1.6);
    if (hideBack) open *= (2 * depth + 0.5).clamp(0.0, 1.0);
    final closed = index == spin.front ? 1.0 : 0.0;
    final opacity = (closed + (open - closed) * spread).clamp(0.0, 1.0);

    return Transform(
      alignment: Alignment.center,
      transform: matrix,
      child: Opacity(
        opacity: opacity,
        child: IgnorePointer(
          ignoring: opacity < 0.28,
          child: itemBuilder(context, index, depth > 0.85),
        ),
      ),
    );
  }
}
