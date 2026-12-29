import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/domain/services/seed_flow_writer.dart';
import 'package:solducci/features/life_os/external_capture/capture_bridge.dart';
import 'package:solducci/features/life_os/external_capture/capture_destinations.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/features/life_os/external_capture/capture_week.dart';
import 'package:solducci/features/life_os/presentation/widgets/seed_capture_flow.dart';

enum CapturePhase {
  /// No window, or the user is not known yet.
  hidden,
  signedOut,
  ready,
}

enum LoadStatus { loading, ready, failed }

/// Runs the capture window: who is capturing, where to, and what is not stored.
///
/// Lives as long as the capture engine, across many openings of the window, so
/// closing the window never interrupts what is being stored.
class CaptureController extends ChangeNotifier implements SeedCaptureHost {
  static const _draftDelay = Duration(milliseconds: 300);

  final CaptureBridge _bridge;
  final CaptureIdentity _session;
  final CaptureStore _store;
  final CaptureDestinationRepository _destinationRepository;
  final LifeEntityRepository entityRepository;
  final EntityRelationRepository relationRepository;

  /// The week's focuses. Without it that mode stays empty.
  final CaptureWeek? week;
  late final SeedCaptureService _service = SeedCaptureService(
    entityRepository: entityRepository,
    relationRepository: relationRepository,
  );

  CapturePhase phase = CapturePhase.hidden;
  String? userId;

  /// Identifies the bar on screen: a new value starts it over from [draft].
  int barId = 0;
  CaptureDraft draft = const CaptureDraft();
  String? notice;

  /// The existing entity the bar has opened in its flow, if any.
  LifeEntity? opened;

  /// The floating icon this window grows from; null when opened another way.
  BubbleAnchor? anchor;

  List<LifeEntity> entities = const [];
  LoadStatus entitiesStatus = LoadStatus.loading;
  List<CaptureDestination> destinations = const [];

  /// The focuses chosen for the week, from every destination.
  List<LifeEntity> weekFocus = const [];
  LoadStatus weekStatus = LoadStatus.loading;
  LoadStatus destinationsStatus = LoadStatus.loading;

  final Map<String, SeedFlowWriter> _writers = {};
  Timer? _draftTimer;
  int _capturing = 0;
  bool _resuming = false;
  bool _busy = false;
  int _openings = 0;

  /// Identifies the window on screen.
  int get windowId => _openings;
  bool _windowFocused = false;

  CaptureController({
    required CaptureIdentity session,
    required CaptureStore store,
    required CaptureDestinationRepository destinationRepository,
    required this.entityRepository,
    required this.relationRepository,
    this.week,
    CaptureBridge bridge = const CaptureBridge(),
  })  : _session = session,
        _store = store,
        _destinationRepository = destinationRepository,
        _bridge = bridge;

  /// Null means personal.
  String? get groupId => draft.groupId;

  String get destinationName {
    if (groupId == null) return 'Personale';
    for (final destination in destinations) {
      if (destination.groupId == groupId) return destination.name;
    }
    return 'Gruppo';
  }

  List<LifeEntity> get recentEntities =>
      (List.of(entities)..sort((a, b) => b.updatedAt.compareTo(a.updatedAt))).take(20).toList();

  List<LifeEntity> get favoriteEntities => entities.where((e) => e.isFavorite).toList();

  /// Seeds, the longest untouched first: those are the ones that need a look.
  List<LifeEntity> get seedsToTend =>
      entities.where((e) => e.isSeed).toList()..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));

  /// Where one can leave a note on where one stopped: anything but seeds.
  List<LifeEntity> get resumable => recentEntities.where((e) => !e.isSeed).toList();

  /// Changes to earlier flows that could not be stored.
  int get failedCount => _writers.values.fold(0, (sum, w) => sum + w.failedCount);

  String? get mentionStatus => switch (entitiesStatus) {
        LoadStatus.loading => 'Carico i collegamenti…',
        LoadStatus.failed => 'Collegamenti non disponibili',
        LoadStatus.ready => null,
      };

  Future<void> start() async {
    _bridge.setHandler((MethodCall call) async {
      switch (call.method) {
        case 'opened':
          await open();
        case 'closed':
          await closed();
        case 'focused':
          _windowFocused = true;
          await _showKeyboard();
      }
      return null;
    });
    if (await _bridge.captureStarted()) {
      await open();
    } else {
      final user = await _session.currentUserId();
      if (user != null && userId == null) await _load(user);
    }
    _updateBusy(force: true);
  }

  /// Asked too early, i.e. before the window has focus, Android ignores it. The
  /// bar may be ready before or after that moment, so this runs at both.
  Future<void> _showKeyboard() async {
    if (_windowFocused && phase == CapturePhase.ready) {
      await SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    }
  }

  /// A new window: shows the bar as soon as the user is known, then loads the
  /// rest. Nothing here waits for the network.
  Future<void> open() async {
    final opening = ++_openings;
    _session.reset();
    notice = null;
    final anchoring = _findAnchor();
    final user = await _session.currentUserId();
    if (opening != _openings) return;
    if (user == null) {
      phase = CapturePhase.signedOut;
      notifyListeners();
      unawaited(_bridge.bubbleTaken());
      return;
    }
    await _flushDraft();
    await _load(user);
    final found = await anchoring;
    if (opening != _openings) return;
    anchor = found;
    // Outside the app nothing reminds the user of a group chosen earlier.
    if (draft.isEmpty) draft = const CaptureDraft();
    _writers.removeWhere((_, w) => !w.hasPending && !w.hasFailures);
    opened = null;
    barId++;
    phase = CapturePhase.ready;
    notifyListeners();
    unawaited(_loadDestinations());
    unawaited(_loadEntities());
    unawaited(_loadWeek());
    // Once the bar is on screen and its field has the focus
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showKeyboard();
      // With an anchor it is up to the view, which draws the icon in its place
      if (anchor == null) _bridge.bubbleTaken();
    });
  }

  /// Never worth delaying the bar for long.
  Future<BubbleAnchor?> _findAnchor() =>
      _bridge.bubbleAnchor().timeout(const Duration(milliseconds: 500), onTimeout: () => null);

  Future<void> bubbleTaken() => _bridge.bubbleTaken();

  Future<void> moveBubble(bool onRight, double height) =>
      _bridge.moveBubble(onRight: onRight, height: height);

  Future<void> _load(String user) async {
    if (userId != user) {
      // Another account signed in: nothing of the previous one may remain.
      _writers.clear();
      draft = const CaptureDraft();
      entities = const [];
      destinations = const [];
      userId = user;
      final saved = await _store.load(user);
      draft = saved.draft ?? const CaptureDraft();
      for (final MapEntry(key: rootId, value: snapshot) in saved.flows.entries) {
        try {
          _own(SeedFlowWriter.restore(
            snapshot,
            entityRepository: entityRepository,
            relationRepository: relationRepository,
            onPersist: _keeperOf(rootId),
          ));
        } catch (e) {
          debugPrint('Unreadable seed flow dropped: $e');
          await _store.saveFlow(rootId, null);
        }
      }
    }
    unawaited(retryFailed());
  }

  /// The window is gone, for whatever reason.
  Future<void> closed() async {
    _openings++;
    _windowFocused = false;
    phase = CapturePhase.hidden;
    entities = const [];
    notifyListeners();
    await _flushDraft();
    await _bridge.seedsChanged();
  }

  Future<void> close() async {
    await _flushDraft();
    await _bridge.close();
  }

  Future<void> openApp() async {
    await _flushDraft();
    await _bridge.openApp();
  }

  Future<void> openEntity(LifeEntity entity) async {
    await _flushDraft();
    await _bridge.openEntity(entity.id);
  }

  /// Changes destination. Links are dropped, with a notice: they belong to the old one.
  Future<void> moveTo(String? newGroupId) async {
    if (newGroupId == groupId) return;
    notice = draft.mentions.isEmpty
        ? null
        : 'Collegamenti rimossi: appartengono a "$destinationName".';
    _restartBar(draft.movedTo(newGroupId));
    unawaited(_loadEntities());
    await _flushDraft();
  }

  /// Shows [entity] in the flow, as if it had just been written. What is in the
  /// bar stays there for later.
  void openInFlow(LifeEntity entity) {
    _restartBar(draft);
    opened = entity;
  }

  /// Back to the bar from the flow of an [opened] entity.
  void leaveFlow() => _restartBar(draft);

  /// Takes [seed] out of the seeds to tend, without losing it: paused, it waits
  /// in the app until it is taken up again.
  Future<bool> letRest(LifeEntity seed) async {
    try {
      final current = await entityRepository.getEntityById(seed.id) ?? seed;
      await entityRepository.updateEntity(current.copyWith(
        lifecycleState: LifecycleState.paused,
        updatedAt: DateTime.now(),
      ));
    } catch (_) {
      return false;
    }
    entities = entities.where((e) => e.id != seed.id).toList();
    notifyListeners();
    return true;
  }

  /// Leaves on [entity] where the user stopped, the first thing shown when it
  /// is opened again. An empty [text] removes it.
  Future<bool> saveResumeNote(LifeEntity entity, String text) async {
    final LifeEntity updated;
    try {
      final current = await entityRepository.getEntityById(entity.id) ?? entity;
      updated = current.copyWith(
        customMetadata: ResumeNote.writeInto(
          current.customMetadata,
          text.trim().isEmpty ? null : ResumeNote(text.trim(), DateTime.now(), userId),
        ),
      );
      await entityRepository.updateEntity(updated);
    } catch (_) {
      return false;
    }
    entities = [for (final e in entities) e.id == entity.id ? updated : e];
    notifyListeners();
    return true;
  }

  /// Adds [entity] to the week's focuses or takes it away.
  Future<bool> toggleWeek(LifeEntity entity) async {
    final repository = week;
    final user = userId;
    if (repository == null || user == null) return false;
    final inWeek = weekFocus.any((e) => e.id == entity.id);
    try {
      await repository.set(userId: user, entityId: entity.id, inWeek: !inWeek);
    } catch (_) {
      return false;
    }
    weekFocus = inWeek
        ? weekFocus.where((e) => e.id != entity.id).toList()
        : [...weekFocus, entity];
    notifyListeners();
    return true;
  }

  Future<void> reloadWeek() => _loadWeek();

  Future<void> retryFailed() async {
    _resuming = true;
    _updateBusy();
    try {
      await Future.wait([for (final writer in _writers.values.toList()) writer.retryFailed()]);
    } finally {
      _resuming = false;
      _updateBusy();
      notifyListeners();
    }
  }

  Future<void> reloadDestinations() => _loadDestinations();
  Future<void> reloadEntities() => _loadEntities();

  // --- SeedCaptureHost ----------------------------------------------------

  @override
  void draftChanged(CaptureDraft changed) {
    draft = changed;
    _draftTimer?.cancel();
    _draftTimer = Timer(_draftDelay, _flushDraft);
  }

  @override
  Future<SeedCaptureResult> capture(SeedDraft seed, {required bool isRetry}) async {
    final bar = barId;
    _capturing++;
    _updateBusy();
    try {
      // On disk before anything is sent: if the process dies now, the next
      // attempt uses the same identity.
      draft = CaptureDraft(
        text: draft.text,
        mentions: seed.mentions,
        groupId: seed.groupId,
        seedId: seed.seedId,
      );
      await _flushDraft();

      if (seed.groupId != null && !await _isStillMember(seed.groupId!)) {
        return const SeedCaptureResult.failed();
      }

      final result = await _service.capture(seed, isRetry: isRetry);
      final stored = result.seed;
      if (stored == null) return result;

      if (result.failedMentions.isNotEmpty) {
        writerFor(stored).reportFailedLinks(result.failedMentions);
      }
      if (draft.seedId == seed.seedId) {
        draft = CaptureDraft(groupId: draft.groupId);
        await _flushDraft();
        if (bar != barId && phase == CapturePhase.ready) {
          // Reopened meanwhile: the bar is showing a text that is now a seed.
          notice = 'Il seme precedente è stato salvato.';
          _restartBar(draft);
        }
      }
      unawaited(_bridge.seedsChanged());
      return result;
    } finally {
      _capturing--;
      _updateBusy();
    }
  }

  /// False when the user left the group, or when it cannot be told. Never saves
  /// silently somewhere else: the user confirms the new destination.
  Future<bool> _isStillMember(String group) async {
    try {
      if (await _destinationRepository.isMember(userId: userId!, groupId: group)) return true;
    } catch (_) {
      return false;
    }
    notice = 'Non fai più parte di "$destinationName". Destinazione: Personale.';
    _restartBar(draft.movedTo(null));
    unawaited(_loadDestinations());
    unawaited(_loadEntities());
    await _flushDraft();
    return false;
  }

  @override
  SeedFlowWriter writerFor(LifeEntity root) =>
      _writers[root.id] ??
      _own(SeedFlowWriter(
        root: root,
        entityRepository: entityRepository,
        relationRepository: relationRepository,
        onPersist: _keeperOf(root.id),
      ));

  @override
  String get failureMessage => switch (_session.lastFailure) {
        CaptureSessionFailure.signInNeeded =>
          'Accesso scaduto: apri Solducci per accedere. Il testo è al sicuro qui.',
        _ => 'Non salvato. Il testo è al sicuro qui.',
      };

  // ------------------------------------------------------------------------

  /// A writer still running after an account switch must not leave its data to
  /// the next user.
  Future<void> Function(Map<String, dynamic>?) _keeperOf(String rootId) {
    final owner = userId;
    return (flow) async {
      if (owner == userId) await _store.saveFlow(rootId, flow);
    };
  }

  SeedFlowWriter _own(SeedFlowWriter writer) {
    _writers[writer.rootId] = writer;
    writer.addListener(() {
      _updateBusy();
      if (!writer.hasPending) unawaited(_bridge.seedsChanged());
      notifyListeners();
    });
    return writer;
  }

  void _restartBar(CaptureDraft content) {
    draft = content;
    opened = null;
    barId++;
    notifyListeners();
  }

  Future<void> _flushDraft() async {
    _draftTimer?.cancel();
    if (userId == null) return;
    try {
      await _store.saveDraft(draft);
    } catch (e) {
      debugPrint('Draft not kept on the device: $e');
    }
  }

  Future<void> _loadEntities() async {
    final group = groupId;
    entitiesStatus = LoadStatus.loading;
    entities = const [];
    notifyListeners();
    try {
      final loaded =
          await entityRepository.getEntities(groupId: group, isPersonal: group == null);
      if (group != groupId || phase != CapturePhase.ready) return;
      entities = loaded.where((e) => e.isActive).toList();
      entitiesStatus = LoadStatus.ready;
    } catch (_) {
      if (group != groupId) return;
      entitiesStatus = LoadStatus.failed;
    }
    notifyListeners();
  }

  Future<void> _loadWeek() async {
    final repository = week;
    final user = userId;
    if (repository == null || user == null) {
      weekStatus = LoadStatus.ready;
      return;
    }
    final opening = _openings;
    weekStatus = LoadStatus.loading;
    notifyListeners();
    try {
      final ids = await repository.focusIds(user);
      final found = await Future.wait([for (final id in ids) entityRepository.getEntityById(id)]);
      if (opening != _openings) return;
      weekFocus = [
        for (final entity in found)
          if (entity != null && entity.isActive) entity,
      ];
      weekStatus = LoadStatus.ready;
    } catch (_) {
      if (opening != _openings) return;
      weekStatus = LoadStatus.failed;
    }
    notifyListeners();
  }

  Future<void> _loadDestinations() async {
    destinationsStatus = LoadStatus.loading;
    notifyListeners();
    try {
      destinations = await _destinationRepository.forUser(userId!);
      destinationsStatus = LoadStatus.ready;
    } catch (_) {
      destinationsStatus = LoadStatus.failed;
    }
    notifyListeners();
  }

  void _updateBusy({bool force = false}) {
    final busy = _capturing > 0 || _resuming || _writers.values.any((w) => w.hasPending);
    if (busy == _busy && !force) return;
    _busy = busy;
    unawaited(_bridge.setBusy(busy));
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    super.dispose();
  }
}
