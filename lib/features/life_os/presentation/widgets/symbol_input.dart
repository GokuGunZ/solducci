import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/features/life_os/domain/capture/capture_choices.dart';
import 'package:solducci/features/life_os/domain/capture/capture_plan.dart';
import 'package:solducci/features/life_os/domain/capture/capture_preview.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/capture_refusal.dart';
import 'package:solducci/features/life_os/domain/capture/collection_match.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/capture/written_text.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/collection_schema.dart';
import 'package:solducci/features/life_os/domain/services/collection_service.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/presentation/widgets/capture_symbol_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/choice_picker.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';
import 'package:solducci/features/life_os/presentation/widgets/mention_trigger.dart';
import 'package:solducci/features/life_os/presentation/widgets/seed_relation_switcher_sheet.dart';
import 'package:uuid/uuid.dart';

/// Where the names a field can use (`@`, `<`) come from. Read only when one is
/// being written.
class SymbolSource {
  /// Active entities of the destination, collections included.
  final Future<List<LifeEntity>> Function() load;
  final EntityRelationRepository? relations;

  const SymbolSource({required this.load, this.relations});

  /// Those of [groupId] (null: personal) without [except], latest first.
  factory SymbolSource.of(
    LifeEntityRepository entities,
    EntityRelationRepository? relations, {
    String? groupId,
    String? except,
  }) =>
      SymbolSource(
        relations: relations,
        load: () async {
          final all = await entities.getEntities(groupId: groupId, isPersonal: groupId == null);
          return all.where((e) => e.isActive && e.id != except).toList()
            ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        },
      );
}

/// What the text of a field is for.
enum _Use { create, add, edit }

/// What is written in a LifeOS field, and what its symbols stand for: the one
/// engine of every field. It knows the chosen names, the collection of `<Name`
/// and, for a saved text, what was written now; [send] hands all of it over to
/// be stored by [SeedCaptureService].
class SymbolInput extends ChangeNotifier {
  final TextEditingController text;
  final FocusNode focus;
  final _Use _use;

  /// What a line without a symbol is, when it is added to an entity.
  final CaptureLineKind? lineKind;

  /// The saved text being changed.
  final CaptureField? field;
  final String? blockId;

  /// Told when text, names or identity change, so that they can be kept.
  final VoidCallback? onChanged;

  final SymbolSource? _source;
  final bool _owned;

  /// To be put in what is created. For [SymbolInput.new].
  SymbolInput({
    required this.text,
    required this.focus,
    this.onChanged,
    List<SeedMention>? mentions,
    this.unsavedId,
  })  : _use = _Use.create,
        lineKind = null,
        field = null,
        blockId = null,
        _source = null,
        _owned = false,
        mentions = [...?mentions] {
    _start();
  }

  SymbolInput._(this._use, this._source, {String saved = '', this.lineKind, this.field, this.blockId})
      : text = TextEditingController(text: saved),
        focus = FocusNode(),
        onChanged = null,
        _owned = true,
        mentions = [] {
    if (_use == _Use.edit) _written = WrittenText.saved(saved);
    _start();
  }

  /// For a form that creates an entity.
  SymbolInput.create(SymbolSource? source, {String initial = ''})
      : this._(_Use.create, source, saved: initial);

  /// For a form that adds to an open entity.
  SymbolInput.add(SymbolSource? source, {CaptureLineKind? lineKind})
      : this._(_Use.add, source, lineKind: lineKind);

  /// For a form that changes a [saved] text of an entity.
  SymbolInput.edit(SymbolSource? source, CaptureField field, String saved, {String? blockId})
      : this._(_Use.edit, source, saved: saved, field: field, blockId: blockId);

  /// What is created when the text does not say.
  SemanticRole role = SemanticRole.seed;

  /// The chosen names, each with its link.
  final List<SeedMention> mentions;

  /// Identity of what is being sent, from the first failed attempt until it is
  /// stored or discarded.
  String? unsavedId;

  /// The value being written, when it is one to choose among those there are.
  ChoiceTrigger? trigger;

  List<LifeEntity> _entities = const [];

  /// Null while they are not known: then nothing is said of a name, new or not.
  List<LifeEntity>? _collections;
  String? _status;
  EntityRelationRepository? _relations;
  Future<void>? _loading;
  bool _loaded = false;

  WrittenText? _written;
  bool _isBusy = false;
  bool _mustChoose = false;
  bool _disposed = false;

  // The controller also notifies for cursor movements.
  String _reportedText = '';

  /// What each collection is part of, asked only to tell apart those of the
  /// same name.
  final Map<String, Set<String>> _collectionOwners = {};
  Future<void>? _readingOwners;

  List<LifeEntity> get entities => _entities;
  List<LifeEntity>? get collections => _collections;
  String? get status => _status;

  bool get isBusy => _isBusy;

  /// The user tried to send without saying which collection.
  bool get mustChoose => _mustChoose;

  /// Why what was sent was not taken, until the text changes.
  CaptureRefusal? refusal;

  /// It is up to the user, and the field says what: trying again is no use.
  bool get needsUser => _mustChoose || refusal != null;
  bool get isEmpty => text.text.trim().isEmpty && mentions.isEmpty;
  bool get isEdit => _use == _Use.edit;
  bool get createsEntity => _use == _Use.create;

  /// The saved text is as it was.
  bool get isUnchanged => _written?.isUnchanged ?? false;

  void _start() {
    _reportedText = text.text;
    text.addListener(_onText);
    focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _disposed = true;
    text.removeListener(_onText);
    focus.removeListener(_onFocus);
    if (_owned) {
      text.dispose();
      focus.dispose();
    }
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// The names, for a field whose host already has them. Does not notify.
  void giveNames({
    required List<LifeEntity> entities,
    required List<LifeEntity>? collections,
    required String? status,
    required EntityRelationRepository? relations,
  }) {
    _entities = entities;
    _collections = collections;
    _status = status;
    _relations = relations;
  }

  /// The saved text changed elsewhere, or a change is given up.
  void reset(String saved) {
    mentions.clear();
    unsavedId = null;
    _mustChoose = false;
    refusal = null;
    if (isEdit) _written = WrittenText.saved(saved);
    if (text.text != saved) text.text = saved;
    _notify();
  }

  void _onFocus() {
    if (!focus.hasFocus) {
      trigger = null;
    } else if (!isEdit) {
      // Handed over from another field, with a symbol just written
      trigger = _readTrigger();
      if (trigger != null) _ensureLoaded();
    }
    _notify();
  }

  void _onText() {
    final changed = text.text != _reportedText;
    final selection = text.selection;
    if (changed) {
      _written = _written?.edited(
        text.text,
        cursor: selection.isValid && selection.isCollapsed ? selection.baseOffset : null,
      );
      _mustChoose = false;
      refusal = null;
      _forgetDiscarded();
      _report();
    }
    final before = trigger;
    trigger = _readTrigger();
    if (trigger != null || (changed && text.text.contains(RegExp('[@<]')))) _ensureLoaded();
    if (trigger != null || before != null) _notify();
  }

  /// Not for a symbol that would stay text: one in the middle of a sentence, or
  /// in a text saved before.
  ChoiceTrigger? _readTrigger() {
    final found = detectTrigger(text.text, text.selection);
    if (found == null || found.symbol == '@') return found;
    final written = _written;
    if (written != null && !written.isNew(found.start)) return null;
    final isRead = found.isRead(
      text.text,
      (sample) => switch (_use) {
        _Use.create => ChoiceTrigger.readCapture(sample),
        _Use.add => CaptureReader.read(sample, into: true, lineKind: lineKind),
        _Use.edit => CaptureEdit.of(
            sample,
            field!,
            written: (i) => i >= found.start || written!.isNew(i),
          ).marked,
      },
    );
    return isRead ? found : null;
  }

  void _report() {
    _reportedText = text.text;
    onChanged?.call();
  }

  /// Emptying the field means the next text is another one: it must not
  /// overwrite the previous.
  void _forgetDiscarded() {
    if (!_isBusy && !isEdit && isEmpty) unsavedId = null;
  }

  Future<void> _ensureLoaded() {
    final source = _source;
    if (source == null || _loaded) return Future.value();
    return _loading ??= () async {
      _status = 'Carico le entità...';
      try {
        final all = await source.load();
        _relations = source.relations;
        _entities = all;
        _collections = all.where((e) => e.isCollection).toList();
        _status = null;
        _loaded = true;
      } catch (_) {
        // Asked again at the next symbol
        _status = 'Impossibile caricare le entità.';
      }
      _loading = null;
      _notify();
    }();
  }

  // --- What is written ---------------------------------------------------

  /// What a change to a saved text means.
  CaptureEdit? get edit {
    final written = _written;
    return written == null ? null : CaptureEdit.of(written.text, field!, written: written.isNew);
  }

  CaptureReading get reading => switch (_use) {
        _Use.create => CaptureReader.read(text.text),
        _Use.add => CaptureReader.read(text.text, into: true, lineKind: lineKind),
        _Use.edit => edit!.marked,
      };

  /// What it will do to the entity [name], for a field that does not create.
  String? summary(String name, {String? newCollection}) {
    final now = DateTime.now();
    return switch (_use) {
      _Use.create => null,
      _Use.add => CapturePreview.describeAddition(
          CapturePlan.of(reading, now: now),
          name: name,
          newCollection: newCollection,
          now: now,
        ),
      _Use.edit => CapturePreview.describeEdit(edit!, name: name, now: now),
    };
  }

  // --- Choosing ------------------------------------------------------------

  /// What can be chosen for the value being written. Empty when nothing there
  /// is fits: what is written stays as it is.
  List<CaptureChoice> get choices {
    final t = trigger;
    if (t == null) return const [];
    final found = CaptureChoices.of(
      t,
      entities: _entities,
      collections: _collections,
      schema: _schema,
      placeOf: _placeOf,
    );
    // `@Owner/Two words` is not read as one name
    if (text.text[t.start] != '/') return found;
    return [for (final c in found) if (!c.isNew || !c.written!.contains('"')) c];
  }

  /// The fields of the collection what is written goes in.
  CollectionSchema get _schema {
    final chosen = mentions.where((m) => m.isHomeCollection).firstOrNull;
    final collection = chosen == null
        ? readCollection().match?.collection
        : _collections?.where((c) => c.id == chosen.entityId).firstOrNull;
    return collection == null ? CollectionSchema.empty : CollectionSchema.of(collection);
  }

  /// Where [collection] is, when there are others with its name.
  String? _placeOf(LifeEntity collection) {
    if (CollectionMatch.named(collection.title, _collections!).length < 2) return null;
    return ownerNameOf(collection) ??
        (_collectionOwners.containsKey(collection.id) ? 'primo livello' : null);
  }

  /// Those among the choices that need their owner to be told apart.
  List<LifeEntity> get choicesToPlace => [
        for (final c in trigger?.symbol == '<' ? choices : const <CaptureChoice>[])
          if (c.entity case final collection?)
            if (!_collectionOwners.containsKey(collection.id) &&
                CollectionMatch.named(collection.title, _collections!).length > 1)
              collection,
      ];

  void choose(CaptureChoice choice) {
    final t = trigger;
    if (t == null) return;
    final entity = choice.entity;
    if (t.symbol == '@') {
      if (entity != null) selectMention(entity);
      return;
    }
    if (entity != null) {
      chooseCollection(entity, at: t);
      return;
    }
    HapticFeedback.lightImpact();
    // `@Owner/Name` keeps its own sign
    final written = '${text.text[t.start]}${choice.written!.substring(1)}';
    trigger = null;
    text.value = applyChoice(text.value, t, written, open: choice.asksValue);
    _notify();
  }

  // --- Names ---------------------------------------------------------------

  void selectMention(LifeEntity entity) {
    final t = trigger;
    if (t == null) return;
    HapticFeedback.lightImpact();
    trigger = null;
    if (t.modifier == '!') {
      // `@!Name` is a blocker: kept as text, linked when it is stored.
      final title = entity.title.contains(' ') ? '"${entity.title}"' : entity.title;
      text.value = applyMention(text.value, t, title, prefix: '@!');
      _notify();
      return;
    }

    // Heuristic rule: Leading tag defaults to 'partOf', mid-text defaults to
    // 'relatesTo'. An entity already there does not move.
    final isLeading = _use == _Use.create &&
        t.modifier == null &&
        text.text.substring(0, t.start).trim().isEmpty;
    if (!mentions.any((m) => _use != _Use.create && m.entityId == entity.id)) {
      mentions.add(SeedMention(
        entityId: entity.id,
        entityTitle: entity.title,
        role: entity.semanticRole,
        relationType: isLeading ? RelationType.partOf : RelationType.relatesTo,
        isLeadingTag: isLeading,
      ));
    }
    if (isLeading) {
      final cursor = text.selection.baseOffset.clamp(0, text.text.length);
      final rest = text.text.substring(cursor).trimLeft();
      text.value = TextEditingValue(
        text: rest,
        selection: TextSelection.collapsed(offset: rest.length),
      );
    } else {
      text.value = applyMention(text.value, t, entity.title);
    }
    _report();
    _notify();
  }

  void removeMention(int index) {
    HapticFeedback.selectionClick();
    mentions.removeAt(index);
    _forgetDiscarded();
    _report();
    _notify();
  }

  void replaceMention(int index, SeedMention mention) {
    mentions[index] = mention;
    _report();
    _notify();
  }

  /// Those whose name is still in the text, for a field without their chips.
  List<SeedMention> get _writtenMentions => [
        for (final m in mentions)
          if (m.isHomeCollection || _isWritten(m.entityTitle)) m,
      ];

  bool _isWritten(String title) {
    for (final match in '@$title'.allMatches(text.text)) {
      if (match.start == 0 || text.text[match.start - 1].trim().isEmpty) return true;
    }
    return false;
  }

  // --- The collection ------------------------------------------------------

  /// What the `<Name` of the text stands for and the entity a new one goes in.
  /// [same] are those still to be told apart by their owner.
  ({CollectionMatch? match, LifeEntity? owner, List<LifeEntity> same}) readCollection() {
    const nothing = (match: null, owner: null, same: <LifeEntity>[]);
    final collections = _collections;
    if (collections == null || mentions.any((m) => m.isHomeCollection)) return nothing;
    final reading = this.reading;
    final ref = reading.collections.firstOrNull;
    if (ref == null) return nothing;

    // One may be in both
    final all = {
      for (final e in [..._entities, ...collections]) e.id: e,
    }.values;
    LifeEntity? named(String name) {
      final key = TagResolver.normalize(name);
      final found = all.where((e) => TagResolver.normalize(e.title) == key).toList();
      return found.length == 1 ? found.single : null;
    }

    LifeEntity? owner;
    if (_use == _Use.create) {
      final chip = SeedMention.ownerAmong(mentions);
      final typed = reading.owner?.name;
      owner = chip != null
          ? all.where((e) => e.id == chip.entityId).firstOrNull
          : (typed == null ? null : named(typed));
      // Added to its owner, the capture goes in no collection
      if ((chip != null || owner != null) &&
          CaptureReader.readAll(text.text).every((r) => r.title == null)) {
        return nothing;
      }
    }
    final inside = ref.ownerName == null ? owner : named(ref.ownerName!);
    final explicit = CollectionMatch.isExplicit(reading, ref);
    final same = CollectionMatch.named(ref.name, collections);
    if (CollectionMatch.needsOwners(same, ownerId: inside?.id, explicit: explicit)) {
      final unknown = same.where((c) => !_collectionOwners.containsKey(c.id)).toList();
      if (unknown.isNotEmpty) return (match: null, owner: inside, same: unknown);
    }
    return (
      match: CollectionMatch.of(
        ref.name,
        collections,
        ownerId: inside?.id,
        explicit: explicit,
        ownersOf: _collectionOwners,
      ),
      owner: inside,
      same: const [],
    );
  }

  bool get isReadingOwners => _readingOwners != null;

  Future<void> readOwners(List<LifeEntity> collections) => _readingOwners ??= () async {
        var owners = <String, Set<String>>{};
        try {
          final relations = _relations ??
              (getIt.isRegistered<EntityRelationRepository>()
                  ? getIt<EntityRelationRepository>()
                  : null);
          if (relations != null) {
            owners = await CollectionService.ownersOf(relations, collections);
          }
        } catch (_) {
          // They can still be chosen, without saying where they are
        }
        _readingOwners = null;
        for (final c in collections) {
          _collectionOwners[c.id] = owners[c.id] ?? const {};
        }
        _notify();
      }();

  String? ownerNameOf(LifeEntity collection) {
    final owners = _collectionOwners[collection.id];
    return [..._entities, ...?_collections]
        .where((e) => owners?.contains(e.id) ?? false)
        .firstOrNull
        ?.title;
  }

  /// The collection becomes a chip like those of `@`, so that it stays that
  /// one. [at] is where its name was being written.
  void chooseCollection(LifeEntity collection, {ChoiceTrigger? at}) {
    HapticFeedback.lightImpact();
    _mustChoose = false;
    refusal = null;
    trigger = null;
    if (at != null) {
      text.value = CaptureSymbols.withoutCollection(
        text.value,
        CaptureCollectionRef(name: at.query, start: at.start, end: endOfTrigger(text.value, at)),
      );
    }
    mentions
      ..removeWhere((m) => m.isHomeCollection)
      ..add(SeedMention(
        entityId: collection.id,
        entityTitle: collection.title,
        role: collection.semanticRole,
        relationType: RelationType.memberOf,
        isLeadingTag: true,
      ));
    removeCollection();
    _report();
    _notify();
  }

  void removeCollection() {
    final ref = reading.collections.firstOrNull;
    if (ref != null) text.value = CaptureSymbols.withoutCollection(text.value, ref);
  }

  // --- Sending ---------------------------------------------------------------

  /// Hands what is written to [store], which tells whether it is safe and must
  /// not throw, but for [CaptureRefused]. Until it is, text and names stay in place and can be sent again
  /// with the same identity. True once stored; false also when the user has to
  /// choose the collection first.
  Future<bool> send(
    Future<bool> Function(SeedSubmission submission) store, {
    bool keepsIdentity = true,
  }) async {
    if (_isBusy || (!isEdit && isEmpty)) return false;
    _isBusy = true;
    refusal = null;
    final cursor = text.selection;
    final current = reading;
    if (!_loaded && (current.collections.isNotEmpty || current.links.isNotEmpty)) {
      await _ensureLoaded();
    }
    var collection = readCollection();
    if (collection.same.isNotEmpty) {
      _notify();
      await readOwners(collection.same);
      collection = readCollection();
    }
    // Also when the page is already gone: what was confirmed is stored
    if (collection.match?.kind == CollectionMatchKind.ambiguous) {
      _isBusy = false;
      _mustChoose = true;
      _notify();
      return false;
    }

    final isRetry = unsavedId != null;
    final id = unsavedId ?? const Uuid().v4();
    if (keepsIdentity) {
      unsavedId = id;
      _report();
    }
    final written = _written;
    final submission = SeedSubmission(
      seedId: id,
      text: isEdit ? text.text : SeedDraft.resolveTitle(text.text, mentions),
      mentions: _use == _Use.create ? List.of(mentions) : _writtenMentions,
      isRetry: isRetry,
      lineKind: lineKind,
      change: written == null ? null : TextChange(field!, written, blockId: blockId),
    );
    _notify();
    var stored = false;
    try {
      stored = await store(submission);
    } on CaptureRefused catch (e) {
      // Nothing was tried: what is sent next is a first attempt
      if (keepsIdentity && !isRetry) {
        unsavedId = null;
        _report();
      }
      refusal = e.refusal;
      _backToWriting(cursor);
    } finally {
      _isBusy = false;
      if (!stored) _notify();
    }
    if (_disposed || !stored) return stored;

    // The next text is another one
    unsavedId = null;
    mentions.clear();
    _collectionOwners.clear();
    _mustChoose = false;
    trigger = null;
    if (_source != null) {
      // What was just stored may have a name now
      _loaded = false;
    }
    if (isEdit) {
      _written = WrittenText.saved(text.text);
    } else {
      text.clear();
    }
    _notify();
    return true;
  }

  /// The send key may have closed the keyboard. Once the field can be written
  /// in again.
  void _backToWriting(TextSelection cursor) {
    final written = text.text;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || text.text != written) return;
      focus.requestFocus();
      if (cursor.isValid) text.selection = cursor;
    });
  }

  /// An edit made by a key of ours: the field follows it as it does typing.
  void apply(TextEditingValue Function(TextEditingValue value) change, [GlobalKey? fieldKey]) {
    if (_isBusy) return;
    text.value = change(text.value);
    if (!focus.hasFocus) focus.requestFocus();
    if (fieldKey == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = fieldKey.currentState;
      if (_disposed || field is! TextSelectionGestureDetectorBuilderDelegate) return;
      (field as TextSelectionGestureDetectorBuilderDelegate)
          .editableTextKey
          .currentState
          ?.bringIntoView(text.selection.extent);
    });
  }
}

/// Beside a field: the values to pick after a symbol and, while writing, the chips
/// and the line that tell what the text will do.
class SymbolHelp extends StatelessWidget {
  final SymbolInput input;
  final bool isBusy;
  final bool showSyntax;

  /// Under the field: the names come first, close to it.
  final bool below;

  /// The entity added to or changed, for a field that does not create.
  final String? targetName;

  /// What a new entity goes in, when the text names nobody.
  final String? parentName;

  const SymbolHelp({
    super.key,
    required this.input,
    this.isBusy = false,
    this.showSyntax = true,
    this.below = false,
    this.targetName,
    this.parentName,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([input, input.text]),
      builder: (context, _) {
        final trigger = input.trigger;
        final toPlace = input.choicesToPlace;
        if (toPlace.isNotEmpty && !input.isReadingOwners) {
          WidgetsBinding.instance.addPostFrameCallback((_) => input.readOwners(toPlace));
        }
        final parts = [
          if (input.refusal case final refusal?) _buildRefusal(refusal),
          if (trigger != null)
            ChoicePicker(
              symbol: LifeOsSymbol.of(trigger.symbol),
              choices: input.choices,
              // Only an entity has to be there already
              nothing: switch (trigger.symbol) {
                '@' => input.status ?? 'Nessuna entità trovata per "@${trigger.query}"',
                '<' => input.status,
                _ => null,
              },
              onSelected: input.choose,
            ),
          // While choosing, a small screen has room for the list only
          if (showSyntax &&
              (trigger == null || input.choices.isEmpty || ChoicePicker.freeHeight(context) >= 240))
            _buildFeedback(),
        ];
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: below ? parts.reversed.toList() : parts,
        );
      },
    );
  }

  Widget _buildRefusal(CaptureRefusal refusal) => Semantics(
        liveRegion: true,
        child: Container(
          key: const Key('capture_refusal'),
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF27272A),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFF59E0B).withOpacity(0.6)),
          ),
          child: Row(
            children: [
              const Icon(Icons.edit_outlined, color: Color(0xFFF59E0B), size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  refusal.message,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _buildFeedback() {
    final text = input.text;
    if (text.text.trim().isEmpty && !input.focus.hasFocus) return const SizedBox.shrink();
    final target = targetName;
    final collection = input.readCollection();
    if (collection.same.isNotEmpty && !input.isReadingOwners) {
      WidgetsBinding.instance.addPostFrameCallback((_) => input.readOwners(collection.same));
    }
    final home = input.mentions.where((m) => m.isHomeCollection).firstOrNull;
    final feedback = CaptureFeedback(
      text: text.text,
      reading: target == null ? null : input.reading,
      mentions: target == null ? const [] : input.mentions,
      summary: target == null
          ? null
          : input.summary(
              target,
              newCollection: collection.match?.kind == CollectionMatchKind.creates
                  ? collection.match!.name
                  : null,
            ),
      ownerName: SeedMention.ownerAmong(input.mentions)?.entityTitle ??
          (parentName == null || input.reading.owner != null ? null : parentName),
      role: input.role,
      onEscape:
          isBusy ? (_) {} : (offset) => text.value = CaptureSymbols.escape(text.value, offset),
      collections: input.collections ?? const [],
      match: collection.match,
      matchOwner: collection.owner?.title,
      chosenCollection: home == null
          ? null
          : input.collections?.where((c) => c.id == home.entityId).firstOrNull,
      ownerNameOf: input.ownerNameOf,
      onChooseCollection: isBusy ? null : input.chooseCollection,
      onRemoveCollection: isBusy ? null : input.removeCollection,
      mustChoose: input.mustChoose,
      onAddLines: isBusy || target != null
          ? null
          : (lines) {
              text.value = CaptureSymbols.appendLines(text.value, lines);
              if (!input.focus.hasFocus) input.focus.requestFocus();
            },
    );
    return feedback;
  }
}

/// The names chosen for what is created: a tap changes the link or removes it.
/// A field that adds or changes keeps them in its text, except the collection.
class MentionChips extends StatelessWidget {
  final SymbolInput input;
  final bool isBusy;
  const MentionChips({super.key, required this.input, this.isBusy = false});

  static bool hasAny(SymbolInput input) =>
      input.mentions.any((m) => input.createsEntity || m.isHomeCollection);

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        // Room for the glow
        padding: const EdgeInsets.all(5),
        child: Row(
          children: [
            for (final (i, mention) in input.mentions.indexed)
              if (input.createsEntity || mention.isHomeCollection)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _buildChip(context, mention, i),
                ),
          ],
        ),
      );

  Widget _buildChip(BuildContext context, SeedMention mention, int index) {
    if (mention.isHomeCollection) {
      return SymbolChip(
        key: const Key('capture_chosen_collection'),
        symbol: LifeOsSymbol.collection,
        text: ' ${mention.entityTitle}',
        trailing: const Icon(Icons.close_rounded, size: 12, color: Colors.white54),
        onTap: isBusy ? null : () => input.removeMention(index),
      );
    }
    return SymbolChip(
      symbol: LifeOsSymbol.link,
      text: mention.entityTitle,
      leading: Icon(
        mention.isChildRelation ? Icons.subdirectory_arrow_right_rounded : Icons.link_rounded,
        color: LifeOsSymbol.link.color,
        size: 13,
      ),
      onTap: isBusy ? null : () => _switchRelation(context, index),
    );
  }

  Future<void> _switchRelation(BuildContext context, int index) async {
    HapticFeedback.selectionClick();
    final result =
        await SeedRelationSwitcherSheet.show(context, mention: input.mentions[index]);
    // Dismissed or dragged down: Keep existing tag intact!
    if (!context.mounted || result == null) return;
    if (result.remove) {
      input.removeMention(index);
    } else if (result.updatedMention != null) {
      input.replaceMention(index, result.updatedMention!);
    }
  }
}

/// A text field of a LifeOS form, with everything the capture bar has: names,
/// chips, preview, and the symbols on the keyboard.
class SymbolField extends StatefulWidget {
  final SymbolInput input;

  /// The entity added to or changed; null for a field that creates one.
  final String? targetName;

  /// What a new entity goes in, when the text names nobody.
  final String? parentName;

  /// The help goes above, for a field at the bottom of the page.
  final bool helpAbove;
  final Key? fieldKey;
  final bool autofocus;
  final int? minLines;
  final int? maxLines;
  final TextStyle? style;
  final InputDecoration? decoration;
  final TextInputAction? textInputAction;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onSubmitted;

  const SymbolField({
    super.key,
    required this.input,
    this.targetName,
    this.parentName,
    this.helpAbove = false,
    this.fieldKey,
    this.autofocus = false,
    this.minLines,
    this.maxLines = 1,
    this.style,
    this.decoration,
    this.textInputAction,
    this.keyboardType,
    this.onSubmitted,
  });

  @override
  State<SymbolField> createState() => _SymbolFieldState();
}

class _SymbolFieldState extends State<SymbolField> {
  final _editable = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final input = widget.input;
    final hasLines = widget.maxLines != 1;
    return ListenableBuilder(
      listenable: input,
      builder: (context, _) {
        final help = SymbolHelp(
          input: input,
          isBusy: input.isBusy,
          targetName: widget.targetName,
          parentName: widget.parentName,
          below: !widget.helpAbove,
        );
        final field = KeyedSubtree(
          key: widget.fieldKey,
          child: TextField(
            key: _editable,
            controller: input.text,
            focusNode: input.focus,
            autofocus: widget.autofocus,
            readOnly: input.isBusy,
            // Also what is right under it: what it will do, and the buttons
            scrollPadding: EdgeInsets.fromLTRB(20, 20, 20, widget.helpAbove ? 20 : 150),
            minLines: widget.minLines,
            maxLines: widget.maxLines,
            style: widget.style,
            decoration: widget.decoration,
            textInputAction: widget.textInputAction,
            keyboardType: widget.keyboardType,
            onSubmitted: widget.onSubmitted,
          ),
        );
        return DockedSymbols(
          focusNode: input.focus,
          symbols: input.field == CaptureField.title ? CaptureSymbols.title : CaptureSymbols.all,
          onInsert: (symbol) =>
              input.apply((value) => CaptureSymbols.insert(value, symbol), _editable),
          onNewLine: hasLines ? () => input.apply(CaptureSymbols.newLine, _editable) : null,
          onIndent: hasLines ? () => input.apply(CaptureSymbols.indent, _editable) : null,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.helpAbove) help,
              if (MentionChips.hasAny(input)) MentionChips(input: input, isBusy: input.isBusy),
              field,
              if (!widget.helpAbove) help,
            ],
          ),
        );
      },
    );
  }
}
