import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

/// Scaffold interattivo riutilizzabile per i grafici full-width di Solducci (v2).
/// Supporta:
/// - Scrubbing puntuale a 1 dito con haptic differenziato allo zero-crossing
/// - Confronto intervallo (Dual-Finger Range Compare) a 2 dita
/// - Pinch-to-zoom discreto con isteresi e latch monostep
/// - Carosello verticale trasparente per i livelli di zoom in basso a destra
/// - Panning orizzontale con inerzia tramite mini-viewport bar per storici lunghi
class SolducciChartScaffold extends StatefulWidget {
  final int pointCount;
  final int? selectedIndex;
  final ValueChanged<int> onSelectedIndexChanged;
  final void Function(int? startIndex, int? endIndex)? onRangeChanged;
  final bool Function(int prevIndex, int newIndex)? isZeroCrossing;

  final List<String> zoomLabels;
  final int zoomIndex;
  final ValueChanged<int> onZoomIndexChanged;

  /// Se valorizzato insieme a [totalPointCount] > [pointCount], attiva la barra di
  /// panning orizzontale con inerzia per navigare storici lunghi.
  final int? totalPointCount;
  final int windowStart;
  final ValueChanged<int>? onWindowStartChanged;

  final double height;
  final Color accentColor;
  final Widget Function(BuildContext context, double width, double morphValue)
      canvasBuilder;
  final List<Widget> Function(BuildContext context, double width)?
      overlayBuilder;

  const SolducciChartScaffold({
    super.key,
    required this.pointCount,
    required this.selectedIndex,
    required this.onSelectedIndexChanged,
    this.onRangeChanged,
    this.isZeroCrossing,
    required this.zoomLabels,
    required this.zoomIndex,
    required this.onZoomIndexChanged,
    this.totalPointCount,
    this.windowStart = 0,
    this.onWindowStartChanged,
    this.height = 320.0,
    this.accentColor = const Color(0xFF10B981),
    required this.canvasBuilder,
    this.overlayBuilder,
  });

  @override
  State<SolducciChartScaffold> createState() => _SolducciChartScaffoldState();
}

class _SolducciChartScaffoldState extends State<SolducciChartScaffold>
    with TickerProviderStateMixin {
  late AnimationController _morphController;
  late Animation<double> _morphAnimation;
  late AnimationController _flingController;
  late FixedExtentScrollController _zoomWheelController;

  bool _isZoomCarouselOpen = false;
  bool _isAnimatingZoomWheel = false;
  bool _zoomTriggeredInGesture = false;

  int? _rangeAnchorIndex;
  double _panStartWindow = 0.0;

  @override
  void initState() {
    super.initState();
    _zoomWheelController =
        FixedExtentScrollController(initialItem: widget.zoomIndex);
    _morphController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    )..value = 1.0;
    _morphAnimation = CurvedAnimation(
      parent: _morphController,
      curve: Curves.easeOutCubic,
    );
    _flingController = AnimationController.unbounded(vsync: this);
    _flingController.addListener(() {
      if (widget.onWindowStartChanged == null ||
          widget.totalPointCount == null) {
        return;
      }
      final maxStart =
          (widget.totalPointCount! - widget.pointCount).clamp(0, 100000);
      final next = _flingController.value.round().clamp(0, maxStart);
      if (next != widget.windowStart) {
        widget.onWindowStartChanged!(next);
      }
    });
  }

  @override
  void didUpdateWidget(covariant SolducciChartScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.zoomIndex != widget.zoomIndex) {
      _morphController.forward(from: 0.0);
      if (_zoomWheelController.hasClients && !_isAnimatingZoomWheel) {
        _isAnimatingZoomWheel = true;
        _zoomWheelController
            .animateToItem(
              widget.zoomIndex,
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
            )
            .whenComplete(() {
          if (mounted) _isAnimatingZoomWheel = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _flingController.dispose();
    _zoomWheelController.dispose();
    _morphController.dispose();
    super.dispose();
  }

  void _triggerZoom(int newIndex) {
    if (newIndex < 0 ||
        newIndex >= widget.zoomLabels.length ||
        newIndex == widget.zoomIndex) {
      return;
    }
    HapticFeedback.selectionClick();
    widget.onZoomIndexChanged(newIndex);
  }

  void _handleScaleStart(ScaleStartDetails details, double width) {
    _zoomTriggeredInGesture = false;
    if (details.pointerCount >= 2 && widget.pointCount >= 2 && width > 0) {
      final step = width / (widget.pointCount - 1);
      _rangeAnchorIndex = (details.localFocalPoint.dx / step)
          .round()
          .clamp(0, widget.pointCount - 1);
    } else {
      _rangeAnchorIndex = null;
    }
  }

  void _handleScaleUpdate(ScaleUpdateDetails details, double width) {
    if (widget.pointCount < 2 || width <= 0) return;

    if (details.pointerCount >= 2) {
      if (!_zoomTriggeredInGesture) {
        final scale = details.scale;
        if (scale > 1.25 && widget.zoomIndex < widget.zoomLabels.length - 1) {
          _zoomTriggeredInGesture = true;
          _triggerZoom(widget.zoomIndex + 1);
          return;
        } else if (scale < 0.80 && widget.zoomIndex > 0) {
          _zoomTriggeredInGesture = true;
          _triggerZoom(widget.zoomIndex - 1);
          return;
        }
      }

      // Dual-finger range compare quando lo scale non sta cambiando zoom
      if (widget.onRangeChanged != null &&
          (details.scale - 1.0).abs() < 0.18 &&
          _rangeAnchorIndex != null) {
        final step = width / (widget.pointCount - 1);
        final currentIdx = (details.localFocalPoint.dx / step)
            .round()
            .clamp(0, widget.pointCount - 1);
        if (currentIdx != _rangeAnchorIndex) {
          final start =
              currentIdx < _rangeAnchorIndex! ? currentIdx : _rangeAnchorIndex!;
          final end =
              currentIdx > _rangeAnchorIndex! ? currentIdx : _rangeAnchorIndex!;
          widget.onRangeChanged!(start, end);
        }
      }
    } else {
      if (widget.onRangeChanged != null && _rangeAnchorIndex != null) {
        _rangeAnchorIndex = null;
        widget.onRangeChanged!(null, null);
      }

      final step = width / (widget.pointCount - 1);
      final index = (details.localFocalPoint.dx / step)
          .round()
          .clamp(0, widget.pointCount - 1);
      if (widget.selectedIndex != index) {
        final crossed = widget.selectedIndex != null &&
            widget.isZeroCrossing != null &&
            widget.isZeroCrossing!(widget.selectedIndex!, index);
        if (crossed) {
          HapticFeedback.mediumImpact();
        } else {
          HapticFeedback.selectionClick();
        }
        widget.onSelectedIndexChanged(index);
      }
    }
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    _zoomTriggeredInGesture = false;
    if (_rangeAnchorIndex != null) {
      _rangeAnchorIndex = null;
      widget.onRangeChanged?.call(null, null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;

        return GestureDetector(
          onTap: () {
            if (_isZoomCarouselOpen) {
              setState(() => _isZoomCarouselOpen = false);
            }
          },
          onScaleStart: (d) => _handleScaleStart(d, width),
          onScaleUpdate: (d) => _handleScaleUpdate(d, width),
          onScaleEnd: _handleScaleEnd,
          child: Container(
            width: width,
            height: widget.height,
            color: const Color(0xFF09090B),
            child: Stack(
              children: [
                AnimatedBuilder(
                  animation: _morphAnimation,
                  builder: (context, _) {
                    return widget.canvasBuilder(
                      context,
                      width,
                      _morphAnimation.value,
                    );
                  },
                ),
                if (widget.overlayBuilder != null)
                  ...widget.overlayBuilder!(context, width),
                if (widget.totalPointCount != null &&
                    widget.totalPointCount! > widget.pointCount &&
                    widget.onWindowStartChanged != null)
                  Positioned(
                    bottom: 8,
                    left: 16,
                    right: 162,
                    child: _buildViewportPanBar(width - 178),
                  ),
                if (widget.zoomLabels.isNotEmpty)
                  Positioned(
                    bottom: 12,
                    right: 14,
                    child: _buildZoomCarouselOverlay(),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildViewportPanBar(double trackWidth) {
    final total = widget.totalPointCount!;
    final visible = widget.pointCount;
    final maxStart = (total - visible).clamp(1, 100000);
    final thumbFraction = (visible / total).clamp(0.15, 0.85);
    final thumbWidth = (trackWidth * thumbFraction).clamp(28.0, trackWidth);
    final travelWidth = (trackWidth - thumbWidth).clamp(1.0, trackWidth);
    final thumbLeft = (widget.windowStart / maxStart) * travelWidth;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) {
        _flingController.stop();
        _panStartWindow = widget.windowStart.toDouble();
      },
      onHorizontalDragUpdate: (details) {
        final deltaRatio = details.delta.dx / travelWidth;
        _panStartWindow =
            (_panStartWindow + deltaRatio * maxStart).clamp(0.0, maxStart.toDouble());
        final next = _panStartWindow.round().clamp(0, maxStart);
        if (next != widget.windowStart) {
          widget.onWindowStartChanged!(next);
        }
      },
      onHorizontalDragEnd: (details) {
        final velocityPoints = (details.velocity.pixelsPerSecond.dx / travelWidth) * maxStart;
        if (velocityPoints.abs() > 1.0) {
          _flingController.value = widget.windowStart.toDouble();
          _flingController.animateWith(
            FrictionSimulation(0.08, widget.windowStart.toDouble(), velocityPoints),
          );
        }
      },
      child: Container(
        height: 18,
        alignment: Alignment.centerLeft,
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            Container(
              height: 4,
              width: trackWidth,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Positioned(
              left: thumbLeft,
              child: Container(
                height: 6,
                width: thumbWidth,
                decoration: BoxDecoration(
                  color: widget.accentColor.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(3),
                  boxShadow: [
                    BoxShadow(
                      color: widget.accentColor.withValues(alpha: 0.35),
                      blurRadius: 6,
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

  Widget _buildZoomCarouselOverlay() {
    const double itemExtent = 30.0;
    final double targetHeight = _isZoomCarouselOpen ? 124.0 : itemExtent;

    final wheel = ListWheelScrollView.useDelegate(
      controller: _zoomWheelController,
      itemExtent: itemExtent,
      diameterRatio: 1.35,
      perspective: 0.004,
      physics: _isZoomCarouselOpen
          ? const FixedExtentScrollPhysics()
          : const NeverScrollableScrollPhysics(),
      onSelectedItemChanged: (index) {
        if (_isAnimatingZoomWheel) return;
        _triggerZoom(index);
      },
      childDelegate: ListWheelChildBuilderDelegate(
        childCount: widget.zoomLabels.length,
        builder: (context, index) {
          final label = widget.zoomLabels[index];
          final isSel = index == widget.zoomIndex;

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (!_isZoomCarouselOpen) {
                HapticFeedback.selectionClick();
                setState(() => _isZoomCarouselOpen = true);
              } else {
                if (index != widget.zoomIndex) {
                  _triggerZoom(index);
                }
                setState(() => _isZoomCarouselOpen = false);
              }
            },
            child: SizedBox(
              height: itemExtent,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isSel
                            ? widget.accentColor
                            : Colors.white.withValues(alpha: 0.55),
                        fontSize: isSel ? 12.5 : 11.5,
                        fontWeight: isSel ? FontWeight.bold : FontWeight.w500,
                        letterSpacing: 0.3,
                        shadows: const [
                          Shadow(color: Colors.black87, blurRadius: 6),
                        ],
                      ),
                    ),
                  ),
                  if (isSel) ...[
                    const SizedBox(width: 4),
                    Icon(
                      _isZoomCarouselOpen
                          ? Icons.unfold_less_rounded
                          : Icons.unfold_more_rounded,
                      size: 14,
                      color: widget.accentColor.withValues(alpha: 0.85),
                    ),
                  ] else
                    const SizedBox(width: 18),
                ],
              ),
            ),
          );
        },
      ),
    );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      width: 142,
      height: targetHeight,
      clipBehavior: Clip.hardEdge,
      decoration: const BoxDecoration(color: Colors.transparent),
      child: _isZoomCarouselOpen
          ? ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Colors.white,
                  Colors.white,
                  Colors.transparent,
                ],
                stops: [0.0, 0.22, 0.78, 1.0],
              ).createShader(bounds),
              blendMode: BlendMode.dstIn,
              child: wheel,
            )
          : wheel,
    );
  }
}
