import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/external_capture/capture_bridge.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_modes.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/capture_kind_grid.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/entity_capture_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';
import 'package:solducci/features/life_os/presentation/widgets/ring_carousel.dart';
import 'package:solducci/features/life_os/presentation/widgets/chained_capture_overlay.dart';
import 'package:solducci/features/life_os/presentation/widgets/seed_capture_flow.dart';

const _size = 48.0;
const _gap = 8.0;
const _margin = 12.0;

/// From the bar to the middle of the icon.
const _behindIcon = _gap + _size / 2;

/// Room the open wheel takes above and below the front mode.
const _wheelReach = 92.0;

/// A long press that began outside the view, on the bar fixed in the app, and
/// goes on inside it: held and turned in one gesture, as on the floating icon.
class HeldPress extends ChangeNotifier {
  /// How far the finger moved since the press began, and where it is.
  Offset offset = Offset.zero;
  Offset position = Offset.zero;
  bool ended = false;

  void moveTo(Offset offsetFromOrigin, Offset globalPosition) {
    offset = offsetFromOrigin;
    position = globalPosition;
    notifyListeners();
  }

  void end() {
    ended = true;
    notifyListeners();
  }
}

/// The capture window as a continuation of the floating icon: the bar slides out
/// of it, and the icon stays to close everything, to be moved, or, held down, to
/// choose another [CaptureMode] on a wheel.
///
/// The icon here takes the place of the native one, drawn the same way and on the
/// same spot, so that the change cannot be seen. Inside the app the same view
/// opens from the bar fixed at the bottom ([movable] and [slideOut] false).
class BubbleCaptureView extends StatefulWidget {
  final CaptureController controller;
  final BubbleAnchor anchor;
  final Widget destination;
  final Widget? notice;

  /// Whether the icon can be dragged elsewhere.
  final bool movable;

  /// Whether the bar comes out from behind the icon, rather than being there already.
  final bool slideOut;

  /// Opens on the wheel, following this press.
  final HeldPress? held;

  /// Whether "(Life OS)" in the header opens the app: not when already in it.
  final bool opensApp;

  /// Whether the button of the guide goes over the icon, where nothing else is,
  /// rather than in a strip between the bar and the symbols.
  final bool guideOverIcon;

  const BubbleCaptureView({
    super.key,
    required this.controller,
    required this.anchor,
    required this.destination,
    this.notice,
    this.movable = true,
    this.slideOut = true,
    this.held,
    this.opensApp = true,
    this.guideOverIcon = false,
  });

  @override
  State<BubbleCaptureView> createState() => _BubbleCaptureViewState();
}

class _BubbleCaptureViewState extends State<BubbleCaptureView> with TickerProviderStateMixin {
  late final _open = _animation(280);
  late final _pick = _animation(240);

  /// From the place of the icon to beside the composer of the flow.
  late final _flow = _animation(280);
  late final _spin = RingSpin(vsync: this, count: CaptureMode.values.length)
    ..addListener(_onTurned);
  late final _changes = Listenable.merge([_open, _pick, _flow, _spin]);
  /// One for each kind: a field taking the place of another with the same node
  /// would find it focused already, and leave the keyboard closed.
  final _focusNodes = {for (final kind in CaptureKind.values) kind: FocusNode()};

  final _guidePlace = LayerLink();

  late double _height = widget.anchor.height;

  /// Exact place of the native icon, valid until it or the screen changes.
  late Offset? _measured = widget.anchor.offset;
  Size? _measuredFor;

  CaptureMode _mode = CaptureMode.capture;
  int _front = 0;
  bool _picking = false;
  bool _closing = false;

  /// The bar that has already become a flow.
  int? _storedBar;

  /// Where the flow of an opened entity goes back to.
  CaptureMode _openedFrom = CaptureMode.capture;
  double _heldFrom = 0;

  /// Which way the finger went first while held: up or down it turns the wheel,
  /// sideways it goes to the kinds. The same until it is lifted.
  Axis? _heldAxis;
  final _pointer = KindPointer();

  /// Choosing another kind from the header, without the wheel.
  bool _choosingKind = false;

  CaptureController get _controller => widget.controller;
  bool get _inFlow => _storedBar == _controller.barId;

  AnimationController _animation(int ms) =>
      AnimationController(vsync: this, duration: Duration(milliseconds: ms));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        for (final animation in [_open, _pick, _flow]) {
          animation.duration = Duration.zero;
        }
      }
      _open.forward();
      final held = widget.held;
      if (held != null) {
        _holdStarted();
        held.addListener(_followHeld);
        _followHeld();
      }
      // One frame later ours is certainly on screen
      await WidgetsBinding.instance.endOfFrame;
      await _controller.bubbleTaken();
    });
  }

  @override
  void didUpdateWidget(BubbleCaptureView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_inFlow && _flow.value > 0) _flow.reverse();
  }

  @override
  void dispose() {
    widget.held?.removeListener(_followHeld);
    _open.dispose();
    _pick.dispose();
    _flow.dispose();
    _spin.dispose();
    _pointer.dispose();
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  // --- Actions -------------------------------------------------------------

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      await _open.reverse().orCancel;
    } on TickerCanceled {
      return; // The window went away by itself
    }
    await _controller.close();
  }

  /// One step back: from the wheel, from an opened entity, then from a mode, then out.
  void _back() {
    if (_controller.opened != null && !_picking) {
      _controller.leaveFlow();
      _flow.reverse();
      _enter(_openedFrom);
    } else if (_picking) {
      _enter(_mode);
    } else if (_mode != CaptureMode.capture) {
      _enter(CaptureMode.capture);
    } else if (_choosingKind) {
      setState(() => _choosingKind = false);
    } else if (_controller.kind != CaptureKind.seed) {
      _pickKind(CaptureKind.seed);
    } else {
      _close();
    }
  }

  /// Outside the bar: closes it, unless there is a wheel or a mode to leave.
  void _tapScrim() {
    final writing = _mode == CaptureMode.capture && !_picking && _controller.opened == null;
    writing && _controller.kind != CaptureKind.seed ? _close() : _back();
  }

  Future<void> _pickKind(CaptureKind kind) async {
    if (kind != _controller.kind && _wouldLose()) return;
    HapticFeedback.selectionClick();
    // When it cannot change yet the bar says why
    await _controller.changeKind(kind);
    if (!mounted) return;
    _choosingKind = false;
    _enter(CaptureMode.capture);
  }

  void _tapBubble() {
    // The second tap of a double one must not undo the first
    if (_open.status == AnimationStatus.forward) return;
    if (_picking) {
      _enter(CaptureMode.values[_spin.front]);
    } else if (!_wouldLose()) {
      _close();
    }
  }

  /// The bar holds a text already: one left in the flow would have no place.
  bool _wouldLose() {
    if (!_controller.hasUnkept) return false;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text(ChainedCaptureOverlay.unkeptMessage)));
    if (_mode != CaptureMode.capture || _picking) _enter(CaptureMode.capture);
    return true;
  }

  void _startPicking() {
    if (_picking || _closing) return;
    HapticFeedback.mediumImpact();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _picking = true;
      _choosingKind = false;
    });
    _pick.forward();
  }

  void _enter(CaptureMode mode) {
    _spin.bringToFront(mode.index);
    setState(() {
      _mode = mode;
      _picking = false;
    });
    _pick.reverse();
    // Once the field accepts the focus again
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_inFlow && !_picking && _mode == CaptureMode.capture) {
        _focusNodes[_controller.kind]!.requestFocus();
      }
    });
  }

  void _tapMode(CaptureMode mode) {
    if (!_picking) {
      _startPicking();
    } else if (mode.index == _spin.front) {
      _enter(mode);
    } else {
      _spin.bringToFront(mode.index);
    }
  }

  void _onTurned() {
    if (_spin.front == _front) return;
    _front = _spin.front;
    if (_picking) HapticFeedback.selectionClick();
  }

  /// The wheel follows the finger.
  void _turn(double dy) => _spin.turn(-dy / 60);

  void _holdStarted() {
    _heldFrom = 0;
    _heldAxis = null;
    _pointer.point(null);
    _startPicking();
  }

  void _heldMoved(Offset offset, Offset position) {
    if (_heldAxis == null && offset.distance > 12) {
      final sideways = offset.dx.abs() > offset.dy.abs() && _controller.hasKinds;
      _heldAxis = sideways ? Axis.horizontal : Axis.vertical;
      if (sideways) _spin.bringToFront(CaptureMode.capture.index);
    }
    switch (_heldAxis) {
      case Axis.vertical:
        _turn(offset.dy - _heldFrom);
        _heldFrom = offset.dy;
      case Axis.horizontal:
        final before = _pointer.value;
        _pointer.point(position);
        if (_pointer.value != before && _pointer.value != null) HapticFeedback.selectionClick();
      case null:
    }
  }

  /// All in one gesture: letting go chooses the mode turned to, or the kind
  /// pointed at. Otherwise the wheel stays, to be used calmly.
  void _heldEnded() {
    final kind = _pointer.value;
    _pointer.point(null);
    if (_heldAxis == Axis.vertical) {
      _enter(CaptureMode.values[_spin.front]);
    } else if (kind != null) {
      _pickKind(kind);
    } else {
      _spin.settle();
    }
  }

  void _followHeld() {
    final held = widget.held;
    if (held == null || !mounted) return;
    if (held.ended) {
      held.removeListener(_followHeld);
      _heldEnded();
    } else {
      _heldMoved(held.offset, held.position);
    }
  }

  /// [entity] in the flow, as if just written, to add under it.
  void _openInFlow(LifeEntity entity) {
    if (_wouldLose()) return;
    _openedFrom = _mode;
    FocusManager.instance.primaryFocus?.unfocus();
    _controller.openInFlow(entity);
    _storedBar = _controller.barId;
    _spin.bringToFront(CaptureMode.capture.index);
    setState(() {
      _mode = CaptureMode.capture;
      _picking = false;
    });
    _pick.reverse();
    _flow.forward();
  }

  void _moveBubble(DragUpdateDetails details, MediaQueryData screen, double room) {
    if (_picking) return _turn(details.delta.dy);
    if (!widget.movable || room <= 0 || (_inFlow && _mode == CaptureMode.capture)) return;
    final measured = _measured;
    final from = measured == null
        ? _height
        : (measured.dy / screen.devicePixelRatio - screen.viewPadding.top) / room;
    setState(() {
      _measured = null;
      _height = (from + details.delta.dy / room).clamp(0.0, 1.0);
    });
  }

  // --- Layout --------------------------------------------------------------

  static double _between(double value, double low, double high) =>
      value.clamp(low, math.max(low, high));

  @override
  Widget build(BuildContext context) {
    final view = View.of(context);
    final padding = MediaQuery.paddingOf(context);
    return LayoutBuilder(
      builder: (context, constraints) => AnimatedBuilder(
        animation: _changes,
        // The Scaffold around has already taken the keyboard away from the body:
        // of it only the size changes, so the screen is read again here
        builder: (context, _) =>
            _buildAt(MediaQueryData.fromView(view), padding, constraints.biggest),
      ),
    );
  }

  Widget _buildAt(MediaQueryData screen, EdgeInsets padding, Size size) {
    if (_measured != null && (_measuredFor ??= screen.size) != screen.size) _measured = null;
    final insets = screen.viewPadding;
    final room = math.max(0.0, screen.size.height - insets.vertical - _size);
    final onRight = widget.anchor.onRight;
    final docked = _measured != null
        ? _measured! / screen.devicePixelRatio
        : Offset(
            onRight ? screen.size.width - insets.right - _size : insets.left,
            insets.top + _height * room,
          );

    final open = _open.value;
    final pick = Curves.easeOutCubic.transform(_pick.value);
    final isCapture = _mode == CaptureMode.capture;
    final top = padding.top;
    final bottom = size.height - padding.bottom;

    final restY = lerpDouble(
      _between(docked.dy, top, bottom - _gap - _size),
      bottom - _margin - _size,
      isCapture ? Curves.easeInOutCubic.transform(_flow.value) : 0,
    )!;
    final pickY = _between(docked.dy, top + _wheelReach, bottom - _wheelReach - _size);
    final y = lerpDouble(docked.dy, lerpDouble(restY, pickY, pick), open)!;

    // Chips and messages need more room than the seed's bar, and the keyboard may
    // have left little of it under the icon
    final roomBelow = bottom - restY;
    final below = docked.dy - insets.top < 220 &&
        (_controller.kind == CaptureKind.seed ||
            roomBelow >= 220 ||
            roomBelow >= restY + _size - top);

    final left = onRight ? _margin : docked.dx + _size + _gap;
    final right = onRight ? size.width - docked.dx + _gap : _margin;
    final panelBelow = docked.dy + _size / 2 < screen.size.height / 2;
    final panelGap = lerpDouble(_margin, _wheelReach, pick)!;

    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          key: const Key('capture_scrim'),
          onTap: _tapScrim,
          // The icon says "close" to a screen reader
          excludeFromSemantics: true,
          behavior: HitTestBehavior.opaque,
          child: ColoredBox(color: const Color(0xFF09090B).withOpacity(0.8 * open)),
        ),
        _Presence(
          opacity: isCapture ? 1 - pick : 0,
          active: isCapture && !_picking,
          child: _buildCapture(
            y: y,
            left: left,
            right: right,
            top: top,
            bottom: bottom,
            below: below,
            onRight: onRight,
            reveal: Curves.easeOutCubic.transform(open),
            slide: widget.slideOut ? Curves.easeOutCubic.transform(open) : 1,
            hidden: size.width - left - right + _behindIcon,
          ),
        ),
        if (!isCapture || pick > 0) ...[
          Positioned(
            left: _margin,
            right: _margin,
            top: panelBelow ? y + _size + panelGap : top + _gap,
            bottom: panelBelow ? size.height - bottom + _gap : size.height - y + panelGap,
            child: Opacity(opacity: open, child: _buildPanels(panelBelow, pick)),
          ),
          Positioned(
            left: left,
            right: right,
            top: y + _size / 2 - 100,
            height: 200,
            child: Opacity(
              opacity: (isCapture ? pick : 1) * open,
              child: _buildWheel(pick),
            ),
          ),
        ],
        Positioned(
          // Keeps a press going while the wheel appears underneath
          key: const ValueKey('bubble'),
          left: docked.dx,
          top: y,
          child: CompositedTransformTarget(
            link: _guidePlace,
            child: _buildBubble(screen, room, open),
          ),
        ),
      ],
    );
  }

  Widget _buildCapture({
    required double y,
    required double left,
    required double right,
    required double top,
    required double bottom,
    required bool below,
    required bool onRight,
    required double reveal,
    required double slide,
    required double hidden,
  }) {
    final height = math.max(_size, below ? bottom - y : y + _size - top);
    Widget stage({required Widget header, required Widget bar, Widget? notice}) => _buildStage(
          height: height,
          y: y,
          left: left,
          right: right,
          top: top,
          bottom: bottom,
          below: below,
          onRight: onRight,
          reveal: reveal,
          slide: slide,
          hidden: hidden,
          header: header,
          bar: bar,
          notice: notice,
        );
    if (_controller.kind != CaptureKind.seed) {
      return PopScope(
        key: ValueKey(_controller.barId),
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: stage(
          header: _buildKindHeader(height),
          bar: EntityCaptureBar(
            controller: _controller,
            focusNode: _focusNodes[_controller.kind]!,
            below: below,
            onDone: _close,
          ),
          notice: widget.notice,
        ),
      );
    }
    return SeedCaptureFlow(
      key: ValueKey(_controller.barId),
      initialText: '',
      initialDraft: _controller.draft,
      anchorTop: 0,
      availableEntities: _controller.entities,
      collections: _controller.collections,
      mentionStatus: _controller.mentionStatus,
      entityRepository: _controller.entityRepository,
      relationRepository: _controller.relationRepository,
      targetUserId: _controller.userId,
      targetGroupId: _controller.groupId,
      host: _controller,
      taskGateway: _controller.taskStore,
      focusNode: _focusNodes[CaptureKind.seed]!,
      openedEntity: _controller.opened,
      suggestionsBelow: below,
      // Beyond the margin the flow already has
      composerInset: EdgeInsets.only(
        left: onRight ? 0 : math.max(0, left - 16),
        right: onRight ? math.max(0, right - 16) : 0,
      ),
      onTextSyncedBack: (_) {},
      onOpenEntity: _controller.openEntity,
      onOpenApp: widget.opensApp ? _controller.openApp : null,
      title: _controller.hasKinds ? _buildSeedTitle() : null,
      onStored: () {
        _storedBar = _controller.barId;
        _flow.forward();
      },
      onClose: (_) => _back(),
      destination: widget.destination,
      notice: widget.notice,
      stageBuilder: (context, {required header, required bar, notice}) =>
          stage(header: _withKinds(header, height), bar: bar, notice: notice),
    );
  }

  /// Tapped it shows the kinds; held and turned, the wheel, as the icon does.
  Widget _buildKindLabel({
    Key? key,
    required String label,
    required String description,
    required Color color,
    IconData? icon,
  }) {
    void toggle() => setState(() => _choosingKind = !_choosingKind);
    return Semantics(
      button: true,
      expanded: _choosingKind,
      label: description,
      hint: 'Tieni premuto per scegliere la modalità',
      excludeSemantics: true,
      onTap: toggle,
      onLongPress: _startPicking,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: toggle,
        onLongPressStart: (_) => _holdStarted(),
        onLongPressMoveUpdate: (details) =>
            _heldMoved(details.offsetFromOrigin, details.globalPosition),
        onLongPressEnd: (_) => _heldEnded(),
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.only(left: 12, right: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, color: color, size: 16),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Icon(
                _choosingKind ? Icons.arrow_drop_up_rounded : Icons.arrow_drop_down_rounded,
                color: Colors.white70,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPill({Key? key, required Color color, required List<Widget> children}) => Material(
        key: key,
        color: Color.alphaBlend(color.withOpacity(0.18), const Color(0xFF18181B)),
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      );

  Widget _buildSeedTitle() => _buildPill(
        color: CaptureMode.capture.color,
        children: [
          Flexible(
            child: _buildKindLabel(
              key: const Key('capture_title'),
              label: 'Cattura LifeOS',
              description: 'Cattura LifeOS. Tocca per scegliere cosa catturare.',
              color: CaptureMode.capture.color,
            ),
          ),
          if (widget.opensApp)
            IconButton(
              key: const Key('open_app_link'),
              onPressed: _controller.openApp,
              tooltip: 'Apri Life OS',
              icon: const Icon(Icons.open_in_new_rounded, size: 15, color: Color(0xFFA78BFA)),
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              padding: EdgeInsets.zero,
            ),
        ],
      );

  /// The kinds under [header] when asked for. In the [height] of everything they
  /// scroll, or they would push out the very label that closes them.
  Widget _withKinds(Widget header, double height) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (_choosingKind)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Material(
                key: const Key('capture_kinds'),
                color: const Color(0xFF18181B),
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.max(
                      116,
                      height - (_controller.kind == CaptureKind.seed ? 130 : 210),
                    ),
                  ),
                  child: SingleChildScrollView(
                    key: const Key('capture_kinds_scroll'),
                    padding: const EdgeInsets.all(12),
                    child: CaptureKindGrid(selected: _controller.kind, onSelected: _pickKind),
                  ),
                ),
              ),
            ),
        ],
      );

  /// What is being captured, to change it, and where it goes.
  Widget _buildKindHeader(double height) {
    final kind = _controller.kind;
    return _withKinds(Row(
      children: [
        Flexible(
          child: _buildPill(
            key: const Key('capture_kind_pill'),
            color: kind.color,
            children: [
              Flexible(
                child: _buildKindLabel(
                  label: kind.label,
                  description: 'Stai catturando: ${kind.label}. Tocca per cambiare.',
                  color: kind.color,
                  icon: kind.icon,
                ),
              ),
              IconButton(
                onPressed: () => _pickKind(CaptureKind.seed),
                tooltip: 'Torna al seme',
                icon: const Icon(Icons.close_rounded, size: 16, color: Colors.white70),
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Align(alignment: Alignment.centerRight, child: widget.destination),
        ),
      ],
    ), height);
  }

  /// Header, notice and bar, the bar beside the icon and coming out of it.
  Widget _buildStage({
    required double height,
    required double y,
    required double left,
    required double right,
    required double top,
    required double bottom,
    required bool below,
    required bool onRight,
    required double reveal,
    required double slide,
    required double hidden,
    required Widget header,
    required Widget bar,
    Widget? notice,
  }) {
    // Keyed: moving the icon past the middle reorders the column, and the bar
    // must not be rebuilt, or the keyboard closes.
    final sliding = ClipRect(
      key: const ValueKey('capture_bar'),
      clipper: _BesideBubble(onRight: onRight),
      child: Transform.translate(
        offset: Offset((1 - slide) * (onRight ? hidden : -hidden), 0),
        child: widget.guideOverIcon ? GuidePlace(link: _guidePlace, child: bar) : bar,
      ),
    );
    final extras = [
      Opacity(opacity: reveal, child: header),
      if (notice != null) Opacity(opacity: reveal, child: notice),
      const SizedBox(height: 8),
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: left,
          right: right,
          top: below ? y : top,
          height: height,
          // What does not fit scrolls, without going under what is on the keyboard
          child: ClipRect(
            clipper: _AboveKeyboard(below: below),
            child: Align(
              alignment: below ? Alignment.topCenter : Alignment.bottomCenter,
              child: SingleChildScrollView(
                reverse: !below,
                clipBehavior: Clip.none,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: below ? [sliding, ...extras.reversed] : [...extras, sliding],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The panels follow the wheel: one fades out before the next comes in.
  Widget _buildPanels(bool below, double pick) {
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final mode in CaptureMode.values)
          if (_spin.distanceOf(mode.index) case final distance when distance.abs() < 1)
            _Presence(
              key: ValueKey(mode),
              opacity: (1 - 1.8 * distance.abs()) * (mode == CaptureMode.capture ? pick : 1),
              // Only the kinds can be chosen with the wheel still open
              active: mode == CaptureMode.capture
                  ? _picking && _controller.hasKinds && distance.abs() < 0.5
                  : !_picking && mode == _mode,
              child: Transform.translate(
                offset: Offset(0, distance * 56),
                child: Align(
                  alignment: below ? Alignment.topCenter : Alignment.bottomCenter,
                  child: CaptureModePanel(
                    mode: mode,
                    controller: _controller,
                    onOpen: _openInFlow,
                    onKind: _pickKind,
                    kindPointer: _pointer,
                  ),
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildWheel(double pick) {
    return GestureDetector(
      onVerticalDragUpdate: _picking ? (details) => _turn(details.delta.dy) : null,
      onVerticalDragEnd: _picking ? (_) => _spin.settle() : null,
      child: RingCarousel(
        key: const Key('capture_mode_wheel'),
        spin: _spin,
        axis: Axis.vertical,
        radius: 84,
        tilt: 0.9,
        hideBack: true,
        spread: pick,
        itemBuilder: (context, index, isFront) => CaptureModeCard(
          mode: CaptureMode.values[index],
          isFront: isFront,
          onTap: () => _tapMode(CaptureMode.values[index]),
        ),
      ),
    );
  }

  Widget _buildBubble(MediaQueryData screen, double room, double open) {
    final color = _picking || _mode != CaptureMode.capture
        ? CaptureMode.values[_spin.front].color
        : CaptureMode.capture.color;
    return Semantics(
      button: true,
      label: _picking ? 'Conferma la modalità' : 'Chiudi la cattura',
      hint: _picking ? null : 'Tieni premuto per scegliere la modalità',
      child: GestureDetector(
        key: const Key('capture_bubble'),
        onTap: _tapBubble,
        onLongPressStart: (_) => _holdStarted(),
        // From the screen, because the icon itself may be moving
        onLongPressMoveUpdate: (details) =>
            _heldMoved(details.offsetFromOrigin, details.globalPosition),
        onLongPressEnd: (_) => _heldEnded(),
        onVerticalDragUpdate: (details) => _moveBubble(details, screen, room),
        onVerticalDragEnd: (_) {
          if (_picking) {
            _spin.settle();
          } else if (widget.movable) {
            _controller.moveBubble(widget.anchor.onRight, _height);
          }
        },
        child: InfinityIcon(ring: color.withOpacity(open)),
      ),
    );
  }
}

/// Shows or hides [child] without losing what it holds, e.g. a text half written.
class _Presence extends StatelessWidget {
  final double opacity;
  final bool active;
  final Widget child;

  const _Presence({super.key, required this.opacity, required this.active, required this.child});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !active,
      child: ExcludeFocus(
        excluding: !active,
        child: ExcludeSemantics(
          excluding: !active,
          child: Opacity(opacity: opacity.clamp(0.0, 1.0), child: child),
        ),
      ),
    );
  }
}

/// Hides the bar only on the side of the icon, from behind which it comes out.
class _BesideBubble extends CustomClipper<Rect> {
  final bool onRight;
  const _BesideBubble({required this.onRight});

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
        onRight ? -40 : -_behindIcon,
        -40,
        size.width + (onRight ? _behindIcon : 40),
        size.height + 40,
      );

  @override
  bool shouldReclip(_BesideBubble oldClipper) => oldClipper.onRight != onRight;
}

/// Cuts only at the bottom, where the bar has its suggestions under it.
class _AboveKeyboard extends CustomClipper<Rect> {
  final bool below;
  const _AboveKeyboard({required this.below});

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-1000, -1000, size.width + 1000, size.height + (below ? 0 : 40));

  @override
  bool shouldReclip(_AboveKeyboard oldClipper) => oldClipper.below != below;
}

/// The floating icon: the same drawing as the native `ic_capture_seed`, plus
/// the border of the bar. Also the end of the bar fixed in the app.
class InfinityIcon extends StatelessWidget {
  static const size = _size;
  final Color ring;

  const InfinityIcon({super.key, required this.ring});

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size.square(_size), painter: _BubblePainter(ring: ring));
}

class _BubblePainter extends CustomPainter {
  final Color ring;
  const _BubblePainter({required this.ring});

  @override
  void paint(Canvas canvas, Size size) {
    const center = Offset(_size / 2, _size / 2);
    canvas.drawCircle(center, _size / 2, Paint()..color = const Color(0xFF18181B));
    canvas.drawCircle(
      center,
      _size / 2 - 0.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = ring,
    );
    final sign = Path()
      ..moveTo(24, 24)
      ..cubicTo(20, 18, 17, 17, 15.5, 17)
      ..arcToPoint(const Offset(15.5, 31), radius: const Radius.circular(7), clockwise: false)
      ..cubicTo(17, 31, 20, 30, 24, 24)
      ..cubicTo(28, 18, 31, 17, 32.5, 17)
      ..arcToPoint(const Offset(32.5, 31), radius: const Radius.circular(7))
      ..cubicTo(31, 31, 28, 30, 24, 24);
    canvas.drawPath(
      sign,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF8B5CF6),
    );
  }

  @override
  bool shouldRepaint(_BubblePainter oldDelegate) => oldDelegate.ring != ring;
}
