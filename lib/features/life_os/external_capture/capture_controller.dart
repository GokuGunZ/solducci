import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solducci/features/feedback/feedback.dart';
import 'package:solducci/features/feedback/feedback_origin.dart';
import 'package:solducci/features/life_os/data/capture_kinds/entity_capture_gateway.dart';
import 'package:solducci/features/life_os/data/capture_kinds/expense_capture_gateway.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/entity_draft.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/event_choices.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/expense_choices.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/capture_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/expense_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/income_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/recipes/note_recipe.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/task_choices.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/flow_tree.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/domain/services/seed_flow_writer.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_input.dart';
import 'package:solducci/features/life_os/external_capture/capture_bridge.dart';
import 'package:solducci/features/life_os/external_capture/capture_destinations.dart';
import 'package:solducci/features/life_os/external_capture/capture_session.dart';
import 'package:solducci/features/life_os/external_capture/capture_store.dart';
import 'package:solducci/features/life_os/external_capture/capture_week.dart';
import 'package:solducci/features/life_os/presentation/widgets/seed_capture_flow.dart';
import 'package:solducci/features/space/services/note_folder_service.dart';
import 'package:solducci/models/expense_form.dart';
import 'package:solducci/models/income_category.dart';
import 'package:uuid/uuid.dart';

enum CapturePhase {
  /// No window, or the user is not known yet.
  hidden,
  signedOut,
  ready,
}

enum LoadStatus { loading, ready, failed }

/// What has just been stored besides seeds, and can still be taken back.
class CaptureReceipt {
  final EntityCapturePlan plan;
  final String message;
  final bool undoing;
  final bool undoFailed;

  const CaptureReceipt(this.plan, this.message, {this.undoing = false, this.undoFailed = false});
}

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

  /// Creates what is not a seed. Without it only seeds can be captured.
  final EntityCaptureGateway? gateway;

  /// Stores the `[ ]` lines of a seed as tasks. Without it they stay text.
  final CapturedTaskStore? taskStore;

  /// Sends feedback on the app, from where [feedbackOrigin] says.
  final FeedbackSender? feedbackSender;
  final FeedbackOrigin? feedbackOrigin;
  late final SeedCaptureService _service = SeedCaptureService(
    entityRepository: entityRepository,
    relationRepository: relationRepository,
    taskGateway: taskStore,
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
  List<LifeEntity> _collections = const [];

  /// The collections of this destination, null while they are not known.
  List<LifeEntity>? get collections =>
      entitiesStatus == LoadStatus.ready ? _collections : null;
  List<CaptureDestination> destinations = const [];

  /// The focuses chosen for the week, from every destination.
  List<LifeEntity> weekFocus = const [];
  LoadStatus weekStatus = LoadStatus.loading;
  LoadStatus destinationsStatus = LoadStatus.loading;

  final Map<String, SeedFlowWriter> _writers = {};
  Timer? _draftTimer;

  /// The bar's own draft, empty, while [draft] is what is being written in the
  /// flow.
  CaptureDraft? _beforeFlow;

  /// Something is written in the flow that has no place here: the bar holds
  /// another text.
  bool hasUnkept = false;
  int _capturing = 0;
  bool _resuming = false;

  /// The lists the current kind can go in, for this destination. For notes, the
  /// folders.
  List<CaptureList> lists = const [];
  LoadStatus listsStatus = LoadStatus.loading;
  Future<void>? _loadingLists;

  /// What is still to buy in the chosen shopping list, to say what is there already.
  Set<String> _toBuy = const {};

  /// What an expense needs to know of this destination; null while it is read.
  ExpenseSurroundings? surroundings;

  /// The tasks written since the bar was opened on this list.
  List<CapturedTask> tasks = const [];

  /// The list all of [tasks] are in.
  CaptureList? tasksList;

  /// Whether the first of [tasks] created [tasksList].
  bool _tasksCreatedList = false;

  bool isStoring = false;
  String? entityFailure;
  CaptureReceipt? receipt;
  bool _busy = false;
  int _openings = 0;

  FeedbackDraft feedbackDraft = FeedbackDraft.fresh();
  bool sendingFeedback = false;
  bool feedbackSent = false;
  String? feedbackFailure;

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
    this.gateway,
    this.taskStore,
    this.feedbackSender,
    this.feedbackOrigin,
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
    _beforeFlow = null;
    hasUnkept = false;
    opened = null;
    receipt = null;
    entityFailure = null;
    feedbackSent = false;
    feedbackFailure = null;
    tasks = const [];
    if (gateway == null && kind != CaptureKind.seed) draft = draft.as(CaptureKind.seed);
    barId++;
    phase = CapturePhase.ready;
    notifyListeners();
    reloadLists();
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
      feedbackDraft = FeedbackDraft.fresh();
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
            taskStore: taskStore,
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
    tasks = const [];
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

  Future<void> openEntity(LifeEntity entity, {MetaEntityItem? item}) async {
    await _flushDraft();
    await _bridge.openEntity(entity.id, item: item);
  }

  /// Changes destination. Links are dropped, with a notice: they belong to the old one.
  Future<void> moveTo(String? newGroupId) async {
    if (newGroupId == groupId) return;
    if (isStoring) return;
    notice = draft.mentions.isNotEmpty && kind == CaptureKind.seed
        ? 'Collegamenti rimossi: appartengono a "$destinationName".'
        : draft.entity.list != null && kind != CaptureKind.seed
            ? 'La ${kind.hasFolder ? 'cartella' : 'lista'} scelta appartiene a "$destinationName": controlla quella nuova.'
            : kind.isMovement && entity.expense != entity.expense.elsewhere
                ? kind == CaptureKind.income
                    ? 'Il portafoglio appartiene a "$destinationName": controlla quello nuovo.'
                    : 'Portafoglio e divisione appartengono a "$destinationName": controlla quelli nuovi.'
                : null;
    tasks = const [];
    _restartBar(draft.movedTo(newGroupId));
    unawaited(_loadEntities());
    reloadLists();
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
  /// Stores the note written on [entity], and what its symbols say of it.
  Future<bool> saveResumeNote(LifeEntity entity, SeedSubmission note) async {
    final result = await _service.capture(
      note.draftInto(entity, userId: userId),
      isRetry: note.isRetry,
    );
    final updated = result.appendedTo;
    if (updated != null) {
      entities = [for (final e in entities) e.id == entity.id ? updated : e];
      notifyListeners();
      if (result.createdCollections.isNotEmpty) unawaited(_loadEntities());
    }
    return result.isDone && result.failedMentions.isEmpty;
  }

  /// The names a field of [entity] can use.
  SymbolSource symbolsFor(LifeEntity entity) => SymbolSource.of(
        entityRepository,
        relationRepository,
        groupId: entity.groupId,
        except: entity.id,
      );

  Future<bool> removeResumeNote(LifeEntity entity) async {
    final LifeEntity updated;
    try {
      final current = await entityRepository.getEntityById(entity.id) ?? entity;
      updated = current.copyWith(
        customMetadata: ResumeNote.writeInto(current.customMetadata, null),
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

  // --- Feedback -------------------------------------------------------------

  void changeFeedback(FeedbackDraft changed) {
    feedbackDraft = changed;
    feedbackFailure = null;
    notifyListeners();
  }

  void writeAnotherFeedback() {
    feedbackSent = false;
    notifyListeners();
  }

  /// What goes with a feedback. Of what is being captured only the kind, never
  /// the text.
  Future<Map<String, Object?>> describeFeedback() async => {
        ...?await feedbackOrigin?.describe(),
        'capture': {
          'kind': kind.label,
          'destination': destinationName,
          'has_draft': !draft.isEmpty,
        },
      };

  Future<bool> sendFeedback() async {
    final sending = feedbackDraft;
    if (sendingFeedback || sending.isEmpty) return false;
    sendingFeedback = true;
    feedbackFailure = null;
    // Closing the window must not interrupt it
    _capturing++;
    _updateBusy();
    notifyListeners();
    try {
      final context = await describeFeedback();
      await feedbackSender!.send(sending, context).timeout(const Duration(seconds: 20));
      if (feedbackDraft.id == sending.id) feedbackDraft = FeedbackDraft.fresh();
      feedbackSent = true;
      return true;
    } catch (e) {
      debugPrint('Feedback not sent: $e');
      feedbackFailure = _session.lastFailure == CaptureSessionFailure.signInNeeded
          ? 'Accesso scaduto: apri Solducci per accedere. Il testo è ancora qui.'
          : 'Non inviato: controlla la connessione e riprova. Il testo è ancora qui.';
      return false;
    } finally {
      sendingFeedback = false;
      _capturing--;
      _updateBusy();
      notifyListeners();
    }
  }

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
    _beforeFlow = null;
    // The bar of the seeds knows nothing of what other kinds keep aside
    _keep(changed.copyWith(entity: draft.entity));
  }

  @override
  bool keepUnsent(CaptureDraft unsent) {
    final before = _beforeFlow ?? (draft.isEmpty ? draft : null);
    if (before == null) {
      hasUnkept = !unsent.isEmpty;
      return !hasUnkept;
    }
    if (unsent.isEmpty) {
      // Sent or deleted: at once, or the next opening would offer it again
      if (_beforeFlow != null) draft = before;
      _beforeFlow = null;
      unawaited(_flushDraft());
      return true;
    }
    _beforeFlow = before;
    _keep(CaptureDraft(text: unsent.text, mentions: unsent.mentions, groupId: groupId));
    return true;
  }

  void _keep(CaptureDraft changed) {
    draft = changed;
    _draftTimer?.cancel();
    _draftTimer = Timer(_draftDelay, _flushDraft);
  }

  @override
  Future<SeedCaptureResult> capture(SeedDraft seed, {required bool isRetry}) async {
    // Before asking anything of the network, which may not be there
    if (seed.refusal(now: DateTime.now()) case final refusal?) {
      return SeedCaptureResult.refused(refusal);
    }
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
        entity: draft.entity,
      );
      await _flushDraft();

      if (seed.groupId != null && !await _isStillMember(seed.groupId!)) {
        return const SeedCaptureResult.failed();
      }

      final result = await _service.capture(seed, isRetry: isRetry);
      final stored = result.seed;
      if (stored == null) return result;
      if (seed.groupId == groupId && result.createdCollections.isNotEmpty) {
        final known = {for (final c in _collections) c.id};
        final added = result.createdCollections.where((c) => !known.contains(c.id));
        entities = [...entities, ...added];
        _collections = [..._collections, ...added];
      }
      if (result.isIncomplete) {
        // The draft stays, on the device too: sent again it adds what is missing
        unawaited(_bridge.seedsChanged());
        if (draft.seedId == seed.seedId && bar != barId && phase == CapturePhase.ready) {
          notice = SeedCaptureResult.incompleteMessage;
          _restartBar(draft);
        }
        return result;
      }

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
    reloadLists();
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
        taskStore: taskStore,
        onPersist: _keeperOf(root.id),
      ));

  @override
  String get failureMessage => switch (_session.lastFailure) {
        CaptureSessionFailure.signInNeeded =>
          'Accesso scaduto: apri Solducci per accedere. Il testo è al sicuro qui.',
        _ => 'Non salvato. Il testo è al sicuro qui.',
      };

  // --- Everything but seeds -------------------------------------------------

  CaptureKind get kind => draft.kind;
  EntityDraft get entity => draft.entity;

  /// Whether there is more than seeds to choose from.
  bool get hasKinds => gateway != null;

  /// Shows what was stored, where there is a way to.
  void Function(EntityCapturePlan plan)? get openStored => _bridge.canOpenList
      ? (plan) async {
          await _flushDraft();
          var id = plan.list.id!;
          if (plan.kind == CaptureKind.expense) {
            try {
              id = '${(await gateway!.expenses.idOf(plan))!}';
            } catch (_) {
              return _tell('Non riesco ad aprirla: serve la connessione.');
            }
          }
          if (plan.kind == CaptureKind.event) id = plan.ids.single;
          await _bridge.openList(plan.kind, id);
        }
      : null;

  /// Where it goes: chosen now, else the last used here, else the last touched,
  /// else a new one. Null while that cannot be told.
  ///
  /// For notes it is a folder, and without one a note goes outside all of them.
  CaptureList? get captureList {
    if (kind.list == null) return null;
    if (kind == CaptureKind.event) return CaptureList.noFolder; // by itself
    if (entity.list != null) return entity.list;
    // The next of a chain goes with the others
    if (kind == CaptureKind.task && tasks.isNotEmpty) return tasksList;
    final last = _store.lastList(kind, groupId);
    if (kind.hasFolder) {
      final gone = listsStatus == LoadStatus.ready && !lists.any((l) => l.id == last?.id);
      return last == null || gone ? CaptureList.noFolder : last;
    }
    if (listsStatus != LoadStatus.ready) return last;
    for (final list in lists) {
      if (list.id == last?.id) return list;
    }
    return lists.firstOrNull ?? CaptureList(title: kind.list!.newTitle!);
  }

  /// The same text captured as something else. False when it has to wait.
  Future<bool> changeKind(CaptureKind next) async {
    if (next == kind) return true;
    if (_capturing > 0 || !hasKinds) {
      _tell('Sto ancora salvando. Riprova tra un attimo.');
      return false;
    }
    notice = null;
    // The last attempt may have arrived: as something else it would be there twice
    final seedId = draft.seedId;
    final plan = entity.plan;
    if (seedId != null || plan != null) {
      final from = draft;
      final bool stored;
      try {
        stored = plan != null
            ? await gateway!.isStored(plan)
            : await entityRepository.getEntityById(seedId!) != null;
      } catch (_) {
        _tell('Prima devo sapere se l\'ultimo invio è arrivato: serve la connessione.');
        return false;
      }
      if (draft.groupId != from.groupId || kind != from.kind) return false;
      if (stored) {
        draft = CaptureDraft(groupId: groupId, entity: EntityDraft(kind: kind));
        notice = 'L\'ultimo invio era arrivato: è già salvato.';
      }
    }
    entityFailure = null;
    receipt = null;
    tasks = const [];
    _restartBar(draft.as(next));
    reloadLists();
    await _flushDraft();
    return true;
  }

  void _tell(String text) {
    notice = text;
    notifyListeners();
  }

  void entityChanged({
    required String text,
    required List<String> links,
    required List<String> ignored,
  }) {
    if (isStoring) return;
    entityFailure = null;
    _keep(draft.copyWith(
      text: text,
      entity: entity.copyWith(links: List.of(links), ignored: List.of(ignored)),
    ));
  }

  Future<void> chooseList(CaptureList list) async {
    if (isStoring) return;
    if (kind.hasFolder && list.id == null) list = _folder(list.title);
    if (kind == CaptureKind.task && list.id != captureList?.id) {
      // Those written so far stay in theirs
      tasks = const [];
      draft = draft.copyWith(entity: entity.copyWith(task: entity.task.elsewhere));
    }
    draft = draft.copyWith(entity: entity.copyWith(list: () => list));
    entityFailure = null;
    unawaited(_loadToBuy());
    notifyListeners();
    await _flushDraft();
  }

  Future<void> chooseForExpense(ExpenseChoices choices) async {
    if (isStoring) return;
    draft = draft.copyWith(entity: entity.copyWith(expense: choices));
    entityFailure = null;
    notifyListeners();
    await _flushDraft();
  }

  Future<void> chooseForEvent(EventChoices choices) async {
    if (isStoring) return;
    draft = draft.copyWith(entity: entity.copyWith(event: choices));
    entityFailure = null;
    notifyListeners();
    await _flushDraft();
  }

  // --- Tasks ----------------------------------------------------------------

  Future<void> chooseForTask(TaskChoices choices) async {
    if (isStoring) return;
    draft = draft.copyWith(entity: entity.copyWith(task: choices));
    entityFailure = null;
    notifyListeners();
    await _flushDraft();
  }

  /// The id above every task of the chain.
  static const _chain = '';

  FlowTree get taskTree {
    final ids = {for (final task in tasks) task.id};
    return FlowTree(
      rootId: _chain,
      order: [for (final task in tasks) task.id],
      parents: {
        for (final task in tasks)
          if (ids.contains(task.parentId)) task.id: task.parentId!,
      },
    );
  }

  /// [tasks] as a tree: each one followed by what is inside it, with how much
  /// that is.
  List<({CapturedTask task, int depth, int inside})> get taskRows {
    final tree = taskTree;
    final byId = {for (final task in tasks) task.id: task};
    return [
      for (final row in tree.rows)
        (task: byId[row.id]!, depth: row.depth, inside: tree.subtreeOf(row.id).length - 1),
    ];
  }

  /// Puts [task], with what is inside it, somewhere else in the chain.
  Future<void> moveTask(CapturedTask task, FlowPlace place) => _changeTasks(() async {
        final user = userId;
        final moved = taskTree.move(task.id, place);
        final byId = {for (final task in tasks) task.id: task};
        // The places its new siblings already have, in their new order
        final siblings = moved.childrenOf(place.parentId);
        final places = [for (final id in siblings) byId[id]!.position]..sort();
        for (var i = 1; i < places.length; i++) {
          if (places[i] <= places[i - 1]) places[i] = places[i - 1] + 1;
        }
        // Outside the chain it may be inside another task already there
        final parent = place.parentId == _chain
            ? (byId.containsKey(task.parentId) ? null : task.parentId)
            : place.parentId;
        for (final (i, id) in siblings.indexed) {
          final sibling = byId[id]!;
          if (id == task.id || sibling.position == places[i]) continue;
          final next = sibling.placed(parentId: sibling.parentId, position: places[i]);
          await gateway!.placeTask(next);
          if (user != userId) return;
          tasks = [for (final t in tasks) t.id == id ? next : t];
        }
        final next = task.placed(parentId: parent, position: places[siblings.indexOf(task.id)]);
        await gateway!.placeTask(next);
        if (user != userId) return;
        final now = {for (final t in tasks) t.id: t, task.id: next};
        tasks = [for (final id in moved.order) now[id]!];
      }, 'Non spostata: serve la connessione.');

  /// The task [id] and everything inside it.
  List<CapturedTask> _subtree(String id) => [
        for (final task in tasks)
          if (task.id == id) task else if (task.parentId == id) ..._subtree(task.id),
      ];

  int get _nextPosition =>
      tasks.fold(0, (next, task) => task.position < next ? next : task.position + 1);

  void _addTasks(EntityCapturePlan plan) {
    if (kind != plan.kind || groupId != plan.groupId) return;
    if (tasks.isEmpty || plan.list.id != tasksList?.id) {
      tasks = const [];
      tasksList = plan.list;
      _tasksCreatedList = plan.createsList;
    }
    tasks = [...tasks, for (final row in plan.rows) CapturedTask.fromRow(row)];
  }

  void _forgetTasks(Set<String> ids) {
    tasks = [
      for (final task in tasks)
        if (!ids.contains(task.id)) task,
    ];
    if (ids.contains(entity.task.parent?.id)) {
      draft = draft.copyWith(entity: entity.copyWith(task: entity.task.copyWith(parent: () => null)));
    }
  }

  /// Takes back [task], with what was written inside it.
  Future<void> removeTask(CapturedTask task) => _changeTasks(() async {
        final ids = {for (final gone in _subtree(task.id)) gone.id};
        final user = userId!;
        final list = tasksList!;
        final all = ids.length == tasks.length;
        await gateway!.undo(EntityCapturePlan(
          kind: CaptureKind.task,
          userId: user,
          groupId: groupId,
          list: list,
          createsList: all && _tasksCreatedList,
          rows: [
            for (final id in ids) {'id': id},
          ],
        ));
        if (user != userId) return;
        _forgetTasks(ids);
        if (all && _tasksCreatedList) reloadLists();
      }, 'Non eliminata: serve la connessione.');

  Future<void> renameTask(CapturedTask task, String title) async {
    final name = title.trim();
    if (name.isEmpty || name == task.title) return;
    await _changeTasks(() async {
      await gateway!.renameTask(task.id, name);
      tasks = [for (final t in tasks) t.id == task.id ? t.renamed(name) : t];
      final parent = entity.task.parent;
      if (parent?.id == task.id) {
        draft = draft.copyWith(
          entity: entity.copyWith(
            task: entity.task.copyWith(parent: () => TaskParent(id: task.id, title: name)),
          ),
        );
      }
    }, 'Titolo non cambiato: serve la connessione.');
  }

  /// One change at a time, never while something is being stored.
  Future<void> _changeTasks(Future<void> Function() change, String failure) async {
    if (isStoring) return;
    isStoring = true;
    notice = null;
    _capturing++;
    _updateBusy();
    notifyListeners();
    try {
      await change();
    } catch (_) {
      notice = failure;
    } finally {
      isStoring = false;
      _capturing--;
      _updateBusy();
      notifyListeners();
      unawaited(_flushDraft());
    }
  }

  /// Opens the list they were written in, where there is a way to.
  VoidCallback? get openTasks {
    final list = tasksList?.id;
    if (!_bridge.canOpenList || list == null) return null;
    return () async {
      await _flushDraft();
      await _bridge.openList(CaptureKind.task, list);
    };
  }

  /// A folder from its name; a slash puts one inside another, as in the notes.
  CaptureList _folder(String name) {
    final path = [
      for (final part in name.split('/'))
        if (part.trim().isNotEmpty) part.trim(),
    ].join('/');
    if (path.isEmpty || path == NoteFolderService.defaultFolderName) return CaptureList.noFolder;
    for (final folder in lists) {
      if (folder.id == path) return folder;
    }
    return CaptureList(title: path);
  }

  Future<List<CaptureList>> _loadFolders(String user, String? group) async {
    final paths = <String>{};
    final prefs = await SharedPreferences.getInstance();
    for (final path in [
      ...await gateway!.folders(userId: user, groupId: group),
      // Those still empty are known only to this device
      ...?prefs.getStringList(NoteFolderService.customFoldersKey),
    ]) {
      final parts = path.split('/');
      for (var i = 1; i <= parts.length; i++) {
        paths.add(parts.take(i).join('/'));
      }
    }
    return [
      for (final path in paths.toList()..sort()) CaptureList(id: path, title: path),
    ];
  }

  /// Whether a product with this name is waiting in the chosen list.
  bool isToBuy(String name) => kind == CaptureKind.product && _toBuy.contains(_sameName(name));

  static String _sameName(String name) => name.trim().toLowerCase();

  /// Only a hint: when it cannot be read, nothing is said.
  Future<void> _loadToBuy() async {
    _toBuy = const {};
    if (kind != CaptureKind.product) return;
    final list = captureList?.id;
    if (list == null) return;
    try {
      final names = await gateway!.productsToBuy(list);
      if (kind != CaptureKind.product || captureList?.id != list) return;
      _toBuy = names.map(_sameName).toSet();
      notifyListeners();
    } catch (e) {
      debugPrint('Products to buy not read: $e');
    }
  }

  void reloadLists() => unawaited(_loadingLists = _loadLists());

  Future<void> _loadLists() async {
    final wanted = kind;
    final group = groupId;
    final user = userId;
    lists = const [];
    _toBuy = const {};
    surroundings = null;
    if (gateway == null || user == null || wanted == CaptureKind.seed) return;
    listsStatus = LoadStatus.loading;
    notifyListeners();
    bool current() => wanted == kind && group == groupId && user == userId;
    if (wanted == CaptureKind.event) {
      listsStatus = LoadStatus.ready;
      return notifyListeners();
    }
    if (wanted.isMovement) {
      final read = wanted == CaptureKind.income
          ? await gateway!.expenses.incomeSurroundings(userId: user, groupId: group)
          : await gateway!.expenses.surroundings(userId: user, groupId: group);
      if (!current()) return;
      surroundings = read;
      listsStatus = LoadStatus.ready;
      return notifyListeners();
    }
    try {
      final loaded = wanted.hasFolder
          ? await _loadFolders(user, group)
          : await gateway!.lists(wanted, userId: user, groupId: group);
      if (!current()) return;
      lists = loaded;
      listsStatus = LoadStatus.ready;
    } catch (_) {
      if (!current()) return;
      listsStatus = LoadStatus.failed;
    }
    notifyListeners();
    await _loadToBuy();
  }

  /// Stores the draft. True once it is safe, and the bar can take the next one.
  Future<bool> storeEntity() async {
    if (isStoring) return false;
    final bar = barId;
    isStoring = true;
    entityFailure = null;
    receipt = null;
    notice = null;
    _capturing++;
    _updateBusy();
    notifyListeners();
    try {
      return await _storeEntity(bar);
    } on CaptureListGone {
      tasks = const [];
      draft = draft.copyWith(
        entity: entity.copyWith(list: () => null, plan: () => null, task: entity.task.elsewhere),
      );
      entityFailure = 'Quella lista non esiste più. Controlla quella nuova e invia di nuovo.';
      reloadLists();
      return false;
    } on CaptureParentGone {
      final gone = entity.task.parent;
      if (gone != null) _forgetTasks({for (final task in _subtree(gone.id)) task.id, gone.id});
      draft = draft.copyWith(entity: entity.copyWith(plan: () => null));
      entityFailure = 'La task che la conteneva non esiste più. Inviando di nuovo andrà da sola.';
      return false;
    } on ExpenseCaptureUnavailable {
      draft = draft.copyWith(entity: entity.copyWith(plan: () => null));
      entityFailure = 'La Spesa da qui non è ancora attiva. Il testo è al sicuro qui.';
      return false;
    } on ExpenseSharesRefused {
      draft = draft.copyWith(entity: entity.copyWith(plan: () => null));
      entityFailure = 'Non salvata: le quote non sono state accettate. '
          'Controlla chi partecipa e invia di nuovo.';
      reloadLists();
      return false;
    } catch (_) {
      entityFailure = failureMessage;
      return false;
    } finally {
      isStoring = false;
      _capturing--;
      _updateBusy();
      notifyListeners();
      unawaited(_flushDraft());
    }
  }

  Future<bool> _storeEntity(int bar) async {
    final user = userId!;
    final earlier = entity.plan;
    final plan = kind.isMovement
        ? await _planMovement(user, earlier)
        : await _planInList(user, earlier);
    if (plan == null) return false;

    final arrived = earlier != null && await gateway!.isStored(earlier);
    if (arrived && !_sameContent(plan, earlier)) {
      // Changed after an attempt that had arrived: what is written now is another thing
      draft = draft.copyWith(entity: entity.copyWith(plan: () => null));
      if (earlier.kind == CaptureKind.task) {
        _addTasks(earlier);
        notice = 'La versione precedente è già salvata: è nell\'elenco.';
      } else {
        receipt = CaptureReceipt(earlier, 'La versione precedente è già salvata');
      }
      _reportStored(earlier);
      return false;
    }
    if (arrived) return _stored(earlier, user, bar);

    // A movement not there yet is written as the chips say now, not as they said
    final sent =
        earlier != null && !plan.isMovement && _sameContent(plan, earlier) ? earlier : plan;
    // On disk before anything is sent: the next attempt writes the same rows
    draft = draft.copyWith(entity: entity.copyWith(plan: () => sent));
    await _flushDraft();
    if (sent.groupId != null && !await _isStillMember(sent.groupId!)) {
      if (groupId == sent.groupId) entityFailure = failureMessage;
      return false;
    }
    await gateway!.store(sent, isRetry: earlier != null);
    return _stored(sent, user, bar);
  }

  void _reportStored(EntityCapturePlan plan) {
    if (plan.isMovement) unawaited(_bridge.expensesChanged());
    if (plan.kind == CaptureKind.event) unawaited(_bridge.eventsChanged());
  }

  /// [plan] is on the server: the bar is free for the next one.
  Future<bool> _stored(EntityCapturePlan plan, String user, int bar) async {
    _reportStored(plan);
    if (user != userId) return false;
    final folder = plan.folder;
    final place = plan.isMovement || plan.kind == CaptureKind.event
        ? null
        : !plan.kind.hasFolder
            ? plan.list
            : folder == null
                ? CaptureList.noFolder
                : CaptureList(id: folder, title: folder);
    if (kind == plan.kind && groupId == plan.groupId) {
      if (plan.isExpense) {
        final row = plan.rows.single;
        surroundings = surroundings?.remembering(
          row['description'] as String,
          Tipologia.values.byName(row['type'] as String),
        );
      }
      if (plan.kind == CaptureKind.income) {
        final row = plan.rows.single;
        surroundings = surroundings?.rememberingIncome(
          row['description'] as String,
          IncomeCategory.fromDb(row['category'] as String),
        );
      }
      if (place != null && place != CaptureList.noFolder && !lists.any((l) => l.id == place.id)) {
        lists = [place, ...lists];
      }
    }
    if (entity.plan == plan) {
      draft = CaptureDraft(
        groupId: groupId,
        // The next one goes to the same place
        entity: EntityDraft(kind: kind, task: TaskChoices(parent: entity.task.parent)),
      );
      if (bar != barId && phase == CapturePhase.ready) _restartBar(draft);
    }
    if (plan.kind == CaptureKind.task) {
      _addTasks(plan);
    } else {
      receipt = CaptureReceipt(plan, CaptureRecipe.describe(plan));
    }
    if (place == null) return true;
    try {
      await _store.saveLastList(plan.kind, plan.groupId, place);
    } catch (e) {
      debugPrint('Last list not remembered: $e');
    }
    unawaited(_loadToBuy());
    return true;
  }

  Future<EntityCapturePlan?> _planInList(String user, EntityCapturePlan? earlier) async {
    if (CaptureRecipe.problem(draft.text, entity) case final problem?) {
      entityFailure = problem;
      return null;
    }
    if (captureList == null) await _loadingLists;
    final list = captureList;
    if (list != null) return _planFor(list, user, earlier);
    entityFailure = 'Non riesco a leggere le liste: serve la connessione. Il testo è al sicuro qui.';
    return null;
  }

  Future<EntityCapturePlan?> _planMovement(String user, EntityCapturePlan? earlier) async {
    if (surroundings == null) await _loadingLists;
    final around = surroundings;
    if (around == null || around.members == null) {
      entityFailure = 'Membri non disponibili: senza non posso dividere la spesa. '
          'Il testo è al sicuro qui.';
      reloadLists();
      return null;
    }
    final now = DateTime.now();
    final choices = entity.expense;
    final reading = ExpenseRecipe.read(draft.text, entity.ignored, choices, now);
    final isIncome = kind == CaptureKind.income;
    final problem = (isIncome ? IncomeRecipe.problem(reading) : reading.problem) ??
        (!isIncome &&
                groupId != null &&
                ExpenseRecipe.sharers(choices, around.members!).isEmpty
            ? 'Scegli chi partecipa alla spesa.'
            : null);
    if (problem != null) {
      entityFailure = problem;
      return null;
    }
    final built = isIncome
        ? (
            row: IncomeRecipe.build(
              reading: reading,
              choices: choices,
              around: around,
              userId: user,
              groupId: groupId,
            ),
            splits: const <Map<String, dynamic>>[],
          )
        : ExpenseRecipe.build(
            reading: reading,
            choices: choices,
            around: around,
            userId: user,
            groupId: groupId,
            now: now,
          );
    // Until it has arrived it is still the same movement, even if changed: with
    // the same id the server cannot take both
    final id = earlier != null && earlier.kind == kind ? earlier.ids.single : const Uuid().v4();
    return EntityCapturePlan(
      kind: kind,
      userId: user,
      groupId: groupId,
      list: CaptureList(id: '', title: destinationName),
      createsList: false,
      rows: [
        {'id': id, ...built.row},
      ],
      splits: built.splits,
      source: jsonEncode([draft.text, entity.ignored, choices.toJson()]),
    );
  }

  EntityCapturePlan _planFor(CaptureList list, String user, EntityCapturePlan? earlier) {
    const uuid = Uuid();
    final rows = [
      for (final row in CaptureRecipe.read(draft.text, entity)) {'id': uuid.v4(), ...row},
    ];
    for (final row in rows) {
      if (row.remove(CaptureRecipe.parentRow) case final int parent) {
        row['parent_task_id'] = rows[parent]['id'];
      }
      // After those written before
      if (kind == CaptureKind.task) row['position'] = _nextPosition + (row['position'] as int);
    }
    // An earlier attempt may have created this very list, or this very note
    final samePlace = earlier != null &&
        earlier.kind == kind &&
        earlier.createsList &&
        earlier.groupId == groupId;
    if (kind == CaptureKind.event) {
      return EntityCapturePlan(
        kind: kind,
        userId: user,
        groupId: groupId,
        list: CaptureList(
          id: samePlace ? earlier.list.id : uuid.v4(),
          title: (rows.single['metadata'] as Map)['title'] as String,
        ),
        createsList: true,
        // The same until it has arrived: one document never holds two
        rows: [
          {...rows.single, if (samePlace) 'id': earlier.ids.single},
        ],
      );
    }
    if (kind.hasFolder) {
      return EntityCapturePlan(
        kind: kind,
        userId: user,
        groupId: groupId,
        list: CaptureList(
          id: samePlace ? earlier.list.id : uuid.v4(),
          title: NoteRecipe.read(draft.text)!.title,
        ),
        createsList: true,
        folder: list == CaptureList.noFolder ? null : list.title,
        rows: rows,
      );
    }
    final created = samePlace &&
        (list.id == earlier.list.id || list.id == null && list.title == earlier.list.title);
    return EntityCapturePlan(
      kind: kind,
      userId: user,
      groupId: groupId,
      list: created ? earlier.list : CaptureList(id: list.id ?? uuid.v4(), title: list.title),
      createsList: created || list.id == null,
      rows: rows,
    );
  }

  static bool _sameContent(EntityCapturePlan a, EntityCapturePlan b) {
    if (a.isMovement) return a.kind == b.kind && a.groupId == b.groupId && a.source == b.source;
    String content(EntityCapturePlan plan) => jsonEncode([
          for (final row in plan.rows)
            {
              ...row,
              // Ids are new at each reading: a parent among the rows is told by its place
              if (plan.ids.contains(row['parent_task_id']))
                'parent_task_id': plan.ids.indexOf(row['parent_task_id'] as String),
            }
              ..remove('id')
              // The order of the rows says it; for tasks it also counts those before
              ..remove('position'),
        ]);
    return a.kind == b.kind &&
        a.groupId == b.groupId &&
        a.list.id == b.list.id &&
        (!a.kind.hasFolder || a.list.title == b.list.title && a.folder == b.folder) &&
        content(a) == content(b);
  }

  void dismissReceipt(EntityCapturePlan plan) {
    if (receipt?.plan != plan || receipt!.undoing) return;
    receipt = null;
    notifyListeners();
  }

  /// Takes back what the [receipt] is about.
  Future<void> undoStored() async {
    final undone = receipt;
    if (undone == null || undone.undoing) return;
    final plan = undone.plan;
    receipt = CaptureReceipt(plan, undone.message, undoing: true);
    _capturing++;
    _updateBusy();
    notifyListeners();
    CaptureReceipt? after;
    try {
      await gateway!.undo(plan);
      _reportStored(plan);
    } catch (_) {
      after = CaptureReceipt(plan, 'Non annullato: ${undone.message}', undoFailed: true);
    }
    _capturing--;
    _updateBusy();
    if (receipt?.plan == plan) receipt = after;
    notifyListeners();
    if (after != null || kind != plan.kind) return;
    plan.createsList ? reloadLists() : unawaited(_loadToBuy());
  }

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
    _beforeFlow = null;
    hasUnkept = false;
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
      _collections = loaded.where((e) => e.isCollection && !e.isArchived).toList();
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
