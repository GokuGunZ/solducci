import 'dart:async';

import 'package:flutter/material.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/features/feedback/feedback.dart';
import 'package:solducci/features/feedback/feedback_origin.dart';
import 'package:solducci/features/life_os/data/capture_kinds/entity_capture_gateway.dart';
import 'package:solducci/features/life_os/data/repositories/task_service_entity_tasks.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/external_capture/bubble_capture_view.dart';
import 'package:solducci/features/life_os/external_capture/capture_app.dart';
import 'package:solducci/features/life_os/external_capture/capture_bridge.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/external_capture/capture_destinations.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/features/life_os/external_capture/capture_week.dart';
import 'package:solducci/features/life_os/external_capture/external_seed_changes.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/service/task_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Pages without the bar: before signing in there is nobody to capture for.
const fixedInfinityHiddenOn = {'/', '/login', '/signup', '/forgot_password'};

/// The bridge of the bar fixed in the app: no window and no floating icon,
/// so nothing reaches the native side.
class AppCaptureBridge extends CaptureBridge {
  /// The capture view asked to be closed.
  VoidCallback? onClose;

  /// The capture view asked to show an entity in the app.
  void Function(String entityId, {MetaEntityItem? item})? onOpenEntity;

  /// The capture view asked to show a list in the app.
  void Function(CaptureKind kind, String listId)? onOpenList;

  AppCaptureBridge();

  @override
  bool get isSupported => false;

  @override
  Future<void> close() async => onClose?.call();

  @override
  Future<void> openEntity(String entityId, {MetaEntityItem? item}) async =>
      onOpenEntity?.call(entityId, item: item);

  @override
  bool get canOpenList => onOpenList != null;

  @override
  Future<void> openList(CaptureKind kind, String listId) async => onOpenList?.call(kind, listId);

  /// The app is in front: the screens showing seeds reload at once.
  @override
  Future<void> seedsChanged() async => ExternalSeedChanges.instance.report();

  @override
  Future<void> expensesChanged() async => ExternalSeedChanges.expenses.report();

  @override
  Future<void> eventsChanged() async => ExternalSeedChanges.events.report();
}

/// Inside the app the user is whoever the app's own auth says.
class AppCaptureIdentity implements CaptureIdentity {
  const AppCaptureIdentity();

  @override
  Future<String?> currentUserId() async => Supabase.instance.client.auth.currentUser?.id;

  /// The app's client refreshes its session by itself.
  @override
  CaptureSessionFailure? get lastFailure => null;

  @override
  void reset() {}
}

/// The one capture controller of the app's bar, kept across openings like the
/// bubble's: closing never interrupts what is being stored.
class FixedInfinity {
  FixedInfinity._();

  static final bridge = AppCaptureBridge();
  static CaptureController? _controller;

  static CaptureController controller() {
    final client = Supabase.instance.client;
    return _controller ??= CaptureController(
      session: const AppCaptureIdentity(),
      store: CaptureStore.app(),
      destinationRepository: CaptureDestinationRepository(client),
      entityRepository: getIt<LifeEntityRepository>(),
      relationRepository: getIt<EntityRelationRepository>(),
      week: SupabaseCaptureWeek(client),
      gateway: EntityCaptureGateway(client),
      taskStore: TaskServiceEntityTasks(taskService: getIt<TaskService>()),
      bridge: bridge,
      feedbackSender: SupabaseFeedbackSender(client),
      feedbackOrigin: AppFeedbackOrigin(activeContext: _activeContext),
    );
  }

  static Map<String, Object?> _activeContext() {
    final active = ContextManager();
    return {'name': active.contextDisplayName, 'group_id': active.currentGroupId};
  }

  /// After a sign-out asked by the user: nothing of theirs stays in memory.
  /// Not disposed: the bar on screen may still be listening to it.
  static void forget() => _controller = null;
}

/// Puts the bar fixed at the bottom under every page of the app: the same bar
/// as the floating bubble, at rest until it is touched. Meant for
/// `MaterialApp.builder`, around the app's navigator.
class FixedInfinityFrame extends StatefulWidget {
  final Widget child;

  /// The navigator over which the capture opens.
  final GlobalKey<NavigatorState> navigatorKey;

  /// Notifies when [currentPath] may have changed.
  final Listenable routeChanges;
  final String Function() currentPath;

  /// The page on screen, also when [currentPath] is still the one under it.
  final String Function()? currentPlace;

  final CaptureController Function() controller;
  final AppCaptureBridge bridge;

  /// Shows an entity in the app.
  final ValueChanged<String> openEntity;

  /// Shows one of its questions, tasks...; by default, the entity.
  final void Function(String entityId, MetaEntityItem item)? openItem;

  /// Shows in the app the list something was put in.
  final void Function(CaptureKind kind, String listId)? openList;

  const FixedInfinityFrame({
    super.key,
    required this.child,
    required this.navigatorKey,
    required this.routeChanges,
    required this.currentPath,
    this.currentPlace,
    required this.controller,
    required this.bridge,
    required this.openEntity,
    this.openItem,
    this.openList,
  });

  @override
  State<FixedInfinityFrame> createState() => _FixedInfinityFrameState();
}

class _FixedInfinityFrameState extends State<FixedInfinityFrame> {
  final _iconKey = GlobalKey();
  Route<void>? _route;
  HeldPress? _held;
  late bool _available = _isAvailable();

  bool _isAvailable() => !fixedInfinityHiddenOn.contains(widget.currentPath());

  @override
  void initState() {
    super.initState();
    _noteVisit();
    widget.routeChanges.addListener(_routeChanged);
    widget.bridge
      ..onClose = _closed
      ..onOpenEntity = _openEntity
      ..onOpenList = _openList;
  }

  @override
  void didUpdateWidget(FixedInfinityFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.routeChanges != widget.routeChanges) {
      oldWidget.routeChanges.removeListener(_routeChanged);
      widget.routeChanges.addListener(_routeChanged);
    }
    widget.bridge
      ..onClose = _closed
      ..onOpenEntity = _openEntity
      ..onOpenList = _openList;
  }

  @override
  void dispose() {
    widget.routeChanges.removeListener(_routeChanged);
    super.dispose();
  }

  void _noteVisit() {
    if (_isAvailable()) AppTrail.instance.visit((widget.currentPlace ?? widget.currentPath)());
  }

  void _routeChanged() {
    _noteVisit();
    final available = _isAvailable();
    if (available != _available && mounted) setState(() => _available = available);
  }

  // --- Opening and closing ------------------------------------------------

  /// Opens the capture over the page, its icon exactly where the bar's is.
  Future<void> _open({HeldPress? held}) async {
    final navigator = widget.navigatorKey.currentState;
    final icon = _iconKey.currentContext?.findRenderObject() as RenderBox?;
    if (_route != null || navigator == null || icon == null || !icon.attached) return;
    final corner = icon.localToGlobal(Offset.zero);
    final controller = widget.controller();
    if (controller.feedbackOrigin case final AppFeedbackOrigin origin) origin.look(navigator.context);
    final view = View.of(context);
    final screen = MediaQueryData.fromView(view);
    final room = screen.size.height - screen.viewPadding.vertical - InfinityIcon.size;
    final anchor = BubbleAnchor(
      onRight: true,
      height: room <= 0 ? 1 : ((corner.dy - screen.viewPadding.top) / room).clamp(0.0, 1.0),
      offset: corner * view.devicePixelRatio,
    );
    final route = PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (context, _, __) =>
          _FixedCapture(controller: controller, anchor: anchor, held: held),
    );
    setState(() {
      _route = route;
      _held = held;
    });
    unawaited(controller.open());
    await navigator.push(route);
    // Gone some other way, e.g. back pressed before the bar was ready
    if (_route == route) _forget(route);
  }

  void _forget(Route<void> route) {
    if (!mounted) return;
    setState(() {
      _route = null;
      _held = null;
    });
  }

  /// The capture view is done: away with its page.
  void _closed() {
    final route = _route;
    if (route != null) {
      if (route.isActive) route.navigator?.removeRoute(route);
      _forget(route);
    }
    unawaited(widget.controller().closed());
  }

  void _openEntity(String entityId, {MetaEntityItem? item}) {
    _closed();
    final openItem = widget.openItem;
    if (item != null && openItem != null) {
      openItem(entityId, item);
    } else {
      widget.openEntity(entityId);
    }
  }

  void Function(CaptureKind, String)? get _openList {
    final open = widget.openList;
    if (open == null) return null;
    return (kind, listId) {
      _closed();
      open(kind, listId);
    };
  }

  void _holdStarted() {
    if (_route != null) return;
    _open(held: HeldPress());
  }

  // --- Layout --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // Another field has the keyboard: the bar would only be under it
    final typingElsewhere = media.viewInsets.bottom > 0 && _route == null;
    final shown = _available && _route == null && !typingElsewhere;
    return Column(
      children: [
        Expanded(
          // Always the same widgets around the navigator, which must never be rebuilt
          child: MediaQuery(
            data: shown ? media.removePadding(removeBottom: true) : media,
            child: widget.child,
          ),
        ),
        // Folded away rather than removed: a press that opened the wheel goes on here
        ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: shown ? 1 : 0,
            child: _available
                ? ListenableBuilder(
                    listenable: widget.controller(),
                    builder: (context, _) => FixedInfinityBar(
                      iconKey: _iconKey,
                      draftText: widget.controller().draft.preview,
                      kind: widget.controller().kind,
                      bottomPadding: media.padding.bottom,
                      onTap: _open,
                      onHoldStart: _holdStarted,
                      onHoldMove: (details) =>
                          _held?.moveTo(details.offsetFromOrigin, details.globalPosition),
                      onHoldEnd: () => _held?.end(),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ),
      ],
    );
  }
}

/// The page over the app while capturing: the same view as the floating bubble.
class _FixedCapture extends StatelessWidget {
  final CaptureController controller;
  final BubbleAnchor anchor;
  final HeldPress? held;

  const _FixedCapture({required this.controller, required this.anchor, this.held});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      // Keeps the bar above the keyboard, which is almost always open here
      resizeToAvoidBottomInset: true,
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => controller.phase == CapturePhase.ready
            ? BubbleCaptureView(
                key: ValueKey(controller.windowId),
                controller: controller,
                anchor: anchor,
                destination: CaptureDestinationChip(controller: controller),
                notice: captureNotice(controller),
                movable: false,
                slideOut: false,
                held: held,
                opensApp: false,
                guideOverIcon: true,
              )
            : const SizedBox.expand(),
      ),
    );
  }
}

/// The bar at rest: looks like the capture bar, but only opens it. A tap opens
/// it to write; holding the icon opens the wheel of modes, as on the bubble.
class FixedInfinityBar extends StatelessWidget {
  static const hint = 'Cattura un pensiero, seme o @entità...';

  final Key iconKey;
  final String draftText;

  /// What [draftText] is going to be.
  final CaptureKind kind;
  final double bottomPadding;
  final VoidCallback onTap;
  final VoidCallback onHoldStart;
  final ValueChanged<LongPressMoveUpdateDetails> onHoldMove;
  final VoidCallback onHoldEnd;

  const FixedInfinityBar({
    super.key,
    required this.iconKey,
    required this.draftText,
    this.kind = CaptureKind.seed,
    required this.bottomPadding,
    required this.onTap,
    required this.onHoldStart,
    required this.onHoldMove,
    required this.onHoldEnd,
  });

  @override
  Widget build(BuildContext context) {
    final hasDraft = draftText.trim().isNotEmpty;
    return Material(
      key: const Key('fixed_infinity'),
      color: const Color(0xFF09090B),
      child: Padding(
        // As the bubble's bar beside its icon, docked on the right edge
        // and as high as the open view keeps it above the system bar
        padding: EdgeInsets.fromLTRB(12, 4, 0, 8 + bottomPadding),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                label: hasDraft ? 'Riprendi a scrivere: $draftText' : 'Cattura un seme',
                excludeSemantics: true,
                child: GestureDetector(
                  key: const Key('fixed_infinity_field'),
                  onTap: onTap,
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: InfinityIcon.size),
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF18181B),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: Colors.white.withOpacity(0.12), width: 1.2),
                    ),
                    child: Row(
                      children: [
                        if (hasDraft && kind != CaptureKind.seed) ...[
                          Icon(kind.icon, color: kind.color, size: 18),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            hasDraft ? draftText.replaceAll('\n', ' ') : hint,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: hasDraft ? Colors.white70 : Colors.white30,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Semantics(
              button: true,
              label: 'Cattura un seme',
              hint: 'Tieni premuto per scegliere la modalità',
              child: GestureDetector(
                key: const Key('fixed_infinity_icon'),
                onTap: onTap,
                onLongPressStart: (_) => onHoldStart(),
                onLongPressMoveUpdate: onHoldMove,
                onLongPressEnd: (_) => onHoldEnd(),
                onLongPressCancel: onHoldEnd,
                child: InfinityIcon(key: iconKey, ring: Colors.transparent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
