import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:solducci/features/life_os/presentation/widgets/capture_symbol_bar.dart';

/// Draws the symbols of the field being written in on the top edge of the
/// keyboard, as part of it. One for each window, in `MaterialApp.builder`.
///
/// To everything below, the keyboard is simply taller by that much: pages keep
/// their fields and buttons above it as they do for any keyboard.
class KeyboardDock extends StatefulWidget {
  final Widget child;
  const KeyboardDock({super.key, required this.child});

  @override
  State<KeyboardDock> createState() => _KeyboardDockState();
}

class _KeyboardDockState extends State<KeyboardDock> {
  Object? _owner;

  /// Kept after the owner has left, while they go away.
  List<CaptureSymbol> _symbols = const [];
  ValueChanged<CaptureSymbol>? _onInsert;

  void attach(Object owner, List<CaptureSymbol> symbols, ValueChanged<CaptureSymbol> onInsert) {
    if (_owner == owner && _symbols == symbols) return;
    _owner = owner;
    _symbols = symbols;
    _onInsert = onInsert;
    _changed();
  }

  void detach(Object owner) {
    if (_owner != owner) return;
    _owner = null;
    _onInsert = null;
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
    return TweenAnimationBuilder<double>(
      tween: Tween(end: _owner == null ? 0 : 1),
      duration: media.disableAnimations ? Duration.zero : const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      child: widget.child,
      builder: (context, presence, child) {
        // Comes out with the first points of the keyboard and goes in with the last
        final shown = presence * (_onScreenKeyboard ? math.min(height, keyboard) : height);
        return Stack(
          fit: StackFit.expand,
          children: [
            MediaQuery(
              data: media.copyWith(
                viewInsets: media.viewInsets.copyWith(bottom: keyboard + shown),
              ),
              child: child!,
            ),
            if (shown > 0)
              // Its own overlay, for the help of the symbols: the app's is below
              Overlay.wrap(
                child: Stack(
                  children: [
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
                                symbols: _symbols,
                                onInsert: (symbol) => _onInsert?.call(symbol),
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

/// Puts [symbols] on the keyboard while [focusNode] has the focus.
class DockedSymbols extends StatefulWidget {
  final FocusNode focusNode;
  final List<CaptureSymbol> symbols;
  final ValueChanged<CaptureSymbol> onInsert;
  final Widget child;

  const DockedSymbols({
    super.key,
    required this.focusNode,
    required this.symbols,
    required this.onInsert,
    required this.child,
  });

  @override
  State<DockedSymbols> createState() => _DockedSymbolsState();
}

class _DockedSymbolsState extends State<DockedSymbols> {
  _KeyboardDockState? _dock;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_sync);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dock = context.findAncestorStateOfType<_KeyboardDockState>();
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

  void _sync() => widget.focusNode.hasFocus
      ? _dock?.attach(this, widget.symbols, (symbol) => widget.onInsert(symbol))
      : _dock?.detach(this);

  @override
  Widget build(BuildContext context) => widget.child;
}
