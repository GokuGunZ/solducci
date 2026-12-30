import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:solducci/features/life_os/presentation/widgets/capture_symbol_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_guide.dart';

/// Draws the symbols of the field being written in on the top edge of the
/// keyboard, as part of it, and the button of the guide: right above them, or
/// where [GuidePlace] says. One for each window, in `MaterialApp.builder`.
///
/// To everything below, the keyboard is simply taller by that much: pages keep
/// their fields and buttons above it as they do for any keyboard.
class KeyboardDock extends StatefulWidget {
  final Widget child;
  const KeyboardDock({super.key, required this.child});

  /// The most it adds to the keyboard: the symbols and the guide.
  static const maxHeight = CaptureSymbolBar.height + _KeyboardDockState._guideRoom;

  @override
  State<KeyboardDock> createState() => _KeyboardDockState();
}

class _KeyboardDockState extends State<KeyboardDock> {
  /// The field being written in, and the last one while its symbols go away.
  _DockedSymbolsState? _owner;
  DockedSymbols? _shown;
  LayerLink? _guidePlace;

  void attach(_DockedSymbolsState owner) {
    final before = _shown;
    _shown = owner.widget;
    if (_owner == owner &&
        before?.symbols == owner.widget.symbols &&
        (before?.onNewLine == null) == (owner.widget.onNewLine == null) &&
        (before?.onIndent == null) == (owner.widget.onIndent == null) &&
        _guidePlace == owner.guidePlace) {
      return;
    }
    _owner = owner;
    _guidePlace = owner.guidePlace;
    _changed();
  }

  void detach(_DockedSymbolsState owner) {
    if (_owner != owner) return;
    _owner = null;
    _changed();
  }

  /// A field can come and go while the tree is being built.
  void _changed() {
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else if (mounted) {
      setState(() {});
    }
  }

  static const _guideRoom = 48.0;

  /// For the page above the keyboard.
  static const _leastRoom = 160.0;

  /// The same, where the guide takes none of it: for the guide and its place.
  static const _leastRoomOverPlace = 112.0;

  /// Elsewhere there is no keyboard on the screen to wait for: the symbols sit
  /// at the bottom of the window.
  static bool get _onScreenKeyboard =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    const height = CaptureSymbolBar.height;
    final place = _guidePlace;
    // Without a place of its own the guide has a strip, so that it never covers
    // anything. On a very small screen it gives it up for the text, and becomes
    // a key.
    final room = media.size.height - media.padding.top - keyboard - height;
    final roomy =
        place != null ? room >= _leastRoomOverPlace : room - _guideRoom >= _leastRoom;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: _owner == null ? 0 : 1),
      duration: media.disableAnimations ? Duration.zero : const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      child: widget.child,
      builder: (context, presence, child) {
        // Comes out with the first points of the keyboard and goes in with the last
        final shown = presence * (_onScreenKeyboard ? math.min(height, keyboard) : height);
        final out = shown / height;
        final guideRoom = roomy && place == null ? _guideRoom * out : 0.0;
        final guide = Opacity(
          opacity: out,
          child: TextFieldTapRegion(
            child: ExcludeFocus(
              child: _GuideBubble(onTap: () => _owner?.openGuide()),
            ),
          ),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            MediaQuery(
              data: media.copyWith(
                viewInsets: media.viewInsets.copyWith(bottom: keyboard + shown + guideRoom),
              ),
              child: child!,
            ),
            if (shown > 0)
              // Its own overlay, for the help of the symbols: the app's is below
              Overlay.wrap(
                child: Stack(
                  children: [
                    if (roomy && place != null)
                      Positioned(
                        left: 0,
                        top: 0,
                        width: _guideRoom,
                        height: _guideRoom,
                        child: CompositedTransformFollower(
                          link: place,
                          showWhenUnlinked: false,
                          targetAnchor: Alignment.topCenter,
                          followerAnchor: Alignment.bottomCenter,
                          child: guide,
                        ),
                      )
                    else if (roomy)
                      Positioned(
                        right: media.padding.right + 4,
                        bottom: keyboard + shown,
                        width: _guideRoom,
                        height: guideRoom,
                        child: guide,
                      ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: keyboard,
                      height: shown,
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.topCenter,
                          minHeight: height,
                          maxHeight: height,
                          child: TextFieldTapRegion(
                            child: ExcludeFocus(
                              child: CaptureSymbolBar(
                                symbols: _shown?.symbols ?? const [],
                                onInsert: (symbol) => _owner?.widget.onInsert(symbol),
                                onNewLine: _shown?.onNewLine == null
                                    ? null
                                    : () => _owner?.widget.onNewLine?.call(),
                                onIndent: _shown?.onIndent == null
                                    ? null
                                    : () => _owner?.widget.onIndent?.call(),
                                onGuide: roomy ? null : () => _owner?.openGuide(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The guide's button: small to the eye, 48 points to the finger.
class _GuideBubble extends StatelessWidget {
  final VoidCallback onTap;
  const _GuideBubble({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: const Key('capture_guide'),
      button: true,
      label: 'Guida ai simboli',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: const Color(0xFF27272A),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white24),
              boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 8)],
            ),
            child: const Icon(Icons.info_outline_rounded, size: 19, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// Around a field that has a free place for the button of the guide: over the
/// target of [link], which must stay clear. No strip is kept for it then.
class GuidePlace extends InheritedWidget {
  final LayerLink link;
  const GuidePlace({super.key, required this.link, required super.child});

  @override
  bool updateShouldNotify(GuidePlace oldWidget) => oldWidget.link != link;
}

/// Puts [symbols] on the keyboard while [focusNode] has the focus.
class DockedSymbols extends StatefulWidget {
  final FocusNode focusNode;
  final List<CaptureSymbol> symbols;
  final ValueChanged<CaptureSymbol> onInsert;

  /// Where the text can have more lines: writes a new one.
  final VoidCallback? onNewLine;

  /// Moves the line one step to the right, under the one above.
  final VoidCallback? onIndent;
  final Widget child;

  const DockedSymbols({
    super.key,
    required this.focusNode,
    required this.symbols,
    required this.onInsert,
    this.onNewLine,
    this.onIndent,
    required this.child,
  });

  @override
  State<DockedSymbols> createState() => _DockedSymbolsState();
}

class _DockedSymbolsState extends State<DockedSymbols> {
  _KeyboardDockState? _dock;
  LayerLink? guidePlace;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_sync);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dock = context.findAncestorStateOfType<_KeyboardDockState>();
    guidePlace = context.dependOnInheritedWidgetOfExactType<GuidePlace>()?.link;
    _sync();
  }

  @override
  void didUpdateWidget(DockedSymbols oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_sync);
      widget.focusNode.addListener(_sync);
    }
    _sync();
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_sync);
    _dock?.detach(this);
    super.dispose();
  }

  void _sync() => widget.focusNode.hasFocus ? _dock?.attach(this) : _dock?.detach(this);

  bool _guideOpen = false;

  /// Over the page, which stays as it is; then back to writing.
  Future<void> openGuide() async {
    if (_guideOpen) return;
    _guideOpen = true;
    await LifeOsGuide.show(context);
    _guideOpen = false;
    if (mounted) widget.focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
