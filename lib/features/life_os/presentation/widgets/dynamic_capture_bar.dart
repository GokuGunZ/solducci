import 'package:solducci/features/life_os/presentation/widgets/capture_symbol_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/capture/collection_match.dart';
import 'package:solducci/features/life_os/domain/capture/tag_resolver.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/collection_service.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_mention_picker.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';
import 'package:solducci/features/life_os/presentation/widgets/mention_text_field.dart';
import 'package:solducci/features/life_os/presentation/widgets/seed_relation_switcher_sheet.dart';
import 'package:solducci/features/life_os/presentation/widgets/structured_capture_sheet.dart';
import 'package:solducci/theme/app_theme.dart';
import 'package:uuid/uuid.dart';

/// Callback delivering the captured seed text and any associated @mentions.
typedef SeedCaptureCallback = void Function(String text, List<SeedMention> mentions);

/// One confirmed seed, as handed to [DynamicCaptureBar.onSubmit].
class SeedSubmission {
  /// Identity of the seed, the same for every attempt to store it.
  final String seedId;
  final String text;
  final List<SeedMention> mentions;

  /// True when an earlier attempt failed and may still have reached the server.
  final bool isRetry;

  const SeedSubmission({
    required this.seedId,
    required this.text,
    required this.mentions,
    required this.isRetry,
  });
}

/// Stores a submission and tells whether the seed is safe. Must not throw.
typedef SeedSubmitCallback = Future<bool> Function(SeedSubmission submission);

/// Redesigned LifeOS Universal Capture Bar with:
/// 1. Dynamic Multiline Spatial Morphing (1-line inline ↔ multiline full-width).
/// 2. Slide-in action label ("Raccogli seme ") emerging from behind the send icon.
/// 3. Native '@' Mention Receptor with position-based default:
///    - Leading tag → "Figlio di" (partOf)
///    - Mid-text tag → "Semplice" (relatesTo)
/// 4. Top-row Tag Chip Tray with interactive type-switcher popover.
class DynamicCaptureBar extends StatefulWidget {
  final ValueChanged<String>? onCapture;
  final SeedCaptureCallback? onCaptureWithMentions;

  /// Awaited before clearing the bar: text and mentions stay in place, and can
  /// be sent again, until this returns true. Takes precedence over [onCapture]
  /// and [onCaptureWithMentions], which clear the bar immediately and suit only
  /// callers that keep the text themselves.
  final SeedSubmitCallback? onSubmit;
  final ValueChanged<String>? onStructuredCapture;
  final List<LifeEntity> availableEntities;

  /// Group that owns what is created from here; null means personal.
  final String? groupId;

  /// Opens an entity created from here. Defaults to the app's own route.
  final ValueChanged<LifeEntity>? onOpenEntity;

  /// Content to start from, e.g. what was left unsent last time. Its text must
  /// already be in [controller], when one is given.
  final CaptureDraft? initialDraft;

  /// Told whenever text, mentions or seed identity change, so that the content
  /// can be kept. The destination is [groupId].
  final ValueChanged<CaptureDraft>? onDraftChanged;

  /// Shown instead of the suggestions when [availableEntities] is not usable yet.
  final String? mentionStatus;

  /// Used by the structured capture; default to the app's own.
  final LifeEntityRepository? entityRepository;
  final EntityRelationRepository? relationRepository;
  final String? userId;
  final bool isCapturing;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final String hintText;
  final FocusNode? focusNode;
  final TextEditingController? controller;
  /// None where the same icon is already beside the bar.
  final IconData? leadingIcon;
  final Color leadingIconColor;
  final bool autofocus;
  final double borderRadius;
  final double minHeight;

  /// Puts errors and suggestions under the bar, where there is no room above it.
  final bool suggestionsBelow;

  /// Shows the symbols of the capture syntax on the keyboard and, while writing, what the
  /// text will create.
  final bool showSyntaxHelp;

  /// The collections `<Name` can stand for. Null while they are not known:
  /// then nothing is said of a name, new or not.
  final List<LifeEntity>? collections;

  const DynamicCaptureBar({
    super.key,
    this.onCapture,
    this.onCaptureWithMentions,
    this.onSubmit,
    this.onStructuredCapture,
    this.availableEntities = const [],
    this.groupId,
    this.onOpenEntity,
    this.initialDraft,
    this.onDraftChanged,
    this.mentionStatus,
    this.entityRepository,
    this.relationRepository,
    this.userId,
    this.isCapturing = false,
    this.errorMessage,
    this.onRetry,
    this.hintText = 'Cattura un pensiero, seme o @entità...',
    this.focusNode,
    this.controller,
    this.leadingIcon = Icons.eco_outlined,
    this.leadingIconColor = Colors.white38,
    this.autofocus = false,
    this.borderRadius = 16,
    this.minHeight = 0,
    this.suggestionsBelow = false,
    this.showSyntaxHelp = true,
    this.collections,
  });

  @override
  State<DynamicCaptureBar> createState() => _DynamicCaptureBarState();
}

class _DynamicCaptureBarState extends State<DynamicCaptureBar> with SingleTickerProviderStateMixin {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  bool _ownsController = false;
  bool _ownsFocusNode = false;

  bool _isMultiline = false;
  final List<SeedMention> _mentions = [];

  /// The one field of both layouts: moved, never rebuilt, so the keyboard stays.
  final _fieldKey = GlobalKey();

  // Set from the first failed attempt until the seed is stored or discarded.
  String? _unsavedSeedId;
  bool _isSubmitting = false;

  // The controller also notifies for cursor movements.
  String _reportedText = '';

  bool get _isBusy => widget.isCapturing || _isSubmitting;

  // Mention picker overlay state
  bool _showMentionPicker = false;
  String _mentionQuery = '';
  int _mentionStartIndex = -1;

  /// `~` for `@~Name` (simple link), `!` for `@!Name` (blocker), else null.
  String? _mentionModifier;

  /// What each collection is part of, asked only to tell apart those of the
  /// same name.
  final Map<String, Set<String>> _collectionOwners = {};
  Future<void>? _readingOwners;

  /// The user tried to send without saying which collection.
  bool _mustChoose = false;

  // Animation controller for the slide-in "Raccogli seme " label
  late final AnimationController _labelAnimController;
  late final Animation<Offset> _labelSlideAnimation;
  late final Animation<double> _labelFadeAnimation;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      _controller = widget.controller!;
    } else {
      _controller = TextEditingController(text: widget.initialDraft?.text);
      _ownsController = true;
    }

    if (widget.focusNode != null) {
      _focusNode = widget.focusNode!;
    } else {
      _focusNode = FocusNode();
      _ownsFocusNode = true;
    }

    final initialDraft = widget.initialDraft;
    if (initialDraft != null) {
      _mentions.addAll(initialDraft.mentions);
      _unsavedSeedId = initialDraft.seedId;
    }
    _reportedText = _controller.text;

    _controller.addListener(_handleTextChanged);
    _focusNode.addListener(_handleFocusChanged);

    _labelAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );

    _labelSlideAnimation = Tween<Offset>(
      begin: const Offset(0.45, 0.0),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _labelAnimController,
      curve: Curves.easeOutCubic,
    ));

    _labelFadeAnimation = CurvedAnimation(
      parent: _labelAnimController,
      curve: Curves.easeIn,
    );

    // Evaluate initial text (e.g. when seamlessly handed off from Bento widget)
    if (_controller.text.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleTextChanged();
      });
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_handleTextChanged);
    _focusNode.removeListener(_handleFocusChanged);
    _labelAnimController.dispose();
    if (_ownsController) _controller.dispose();
    if (_ownsFocusNode) _focusNode.dispose();
    super.dispose();
  }

  void _handleFocusChanged() {
    if (!_focusNode.hasFocus && _showMentionPicker) {
      setState(() => _showMentionPicker = false);
    }
  }

  void _handleTextChanged() {
    final text = _controller.text;
    _forgetDiscardedSeed();
    if (text != _reportedText) _reportDraft();

    // 1. Line count calculation
    final newlineCount = '\n'.allMatches(text).length;
    // Estimated line wrap based on average character length (~34 chars per line on mobile)
    final estimatedLines = (text.length / 32).floor();
    final isMulti = newlineCount >= 1 || estimatedLines >= 1;

    if (isMulti != _isMultiline) {
      setState(() {
        _isMultiline = isMulti;
      });

      if (_isMultiline) {
        _labelAnimController.forward();
      } else {
        _labelAnimController.reverse();
      }
    }

    // 2. Mention trigger (@) detection
    final trigger = detectMentionTrigger(text, _controller.selection);
    if (trigger != null) {
      setState(() {
        _showMentionPicker = true;
        _mentionQuery = trigger.query;
        _mentionStartIndex = trigger.start;
        _mentionModifier = trigger.modifier;
      });
      return;
    }

    if (_showMentionPicker) {
      setState(() => _showMentionPicker = false);
    }
  }

  void _selectMention(LifeEntity entity) {
    HapticFeedback.lightImpact();
    final text = _controller.text;
    final cursor = _controller.selection.baseOffset;

    final modifier = _mentionModifier;
    final before0 = text.substring(0, _mentionStartIndex);
    final after0 = cursor <= text.length ? text.substring(cursor) : '';
    if (modifier == '!') {
      // `@!Name` is a blocker: kept as text, linked when the seed is stored.
      final inserted = '$before0@!${entity.title.contains(' ') ? '"${entity.title}"' : entity.title} ';
      setState(() => _showMentionPicker = false);
      _controller.text = '$inserted$after0';
      _controller.selection = TextSelection.collapsed(offset: inserted.length);
      _reportDraft();
      return;
    }

    // Determine if this mention is at the very start of the text
    final isLeading = modifier == null &&
        (_mentionStartIndex == 0 || text.substring(0, _mentionStartIndex).trim().isEmpty);

    // Heuristic rule: Leading tag defaults to 'partOf', mid-text defaults to 'relatesTo'
    final relationType = isLeading ? RelationType.partOf : RelationType.relatesTo;

    final newMention = SeedMention(
      entityId: entity.id,
      entityTitle: entity.title,
      role: entity.semanticRole,
      relationType: relationType,
      isLeadingTag: isLeading,
    );

    // Replace @query in text with clean title or remove if leading
    String before = text.substring(0, _mentionStartIndex);
    String after = cursor <= text.length ? text.substring(cursor) : '';

    String updatedText;
    if (isLeading) {
      // Clean leading space if present
      updatedText = after.trimLeft();
    } else {
      updatedText = '$before@${entity.title} $after';
    }

    setState(() {
      _mentions.add(newMention);
      _showMentionPicker = false;
    });

    _controller.text = updatedText;
    _controller.selection = TextSelection.collapsed(offset: updatedText.length);
    _reportDraft();
  }

  /// What the `<Name` of the text stands for and the entity a new one goes in.
  /// [same] are those still to be told apart by their owner.
  ({CollectionMatch? match, LifeEntity? owner, List<LifeEntity> same}) _readCollection() {
    const nothing = (match: null, owner: null, same: <LifeEntity>[]);
    final collections = widget.collections;
    if (collections == null || _mentions.any((m) => m.isHomeCollection)) return nothing;
    final text = _controller.text;
    final reading = CaptureReader.read(text);
    final ref = reading.collections.firstOrNull;
    if (ref == null) return nothing;

    // One may be in both
    final all = {
      for (final e in [...widget.availableEntities, ...collections]) e.id: e,
    }.values;
    LifeEntity? named(String name) {
      final key = TagResolver.normalize(name);
      final found = all.where((e) => TagResolver.normalize(e.title) == key).toList();
      return found.length == 1 ? found.single : null;
    }

    final chip = SeedMention.ownerAmong(_mentions);
    final typed = reading.owner?.name;
    final owner = chip != null
        ? all.where((e) => e.id == chip.entityId).firstOrNull
        : (typed == null ? null : named(typed));
    // Added to its owner, the capture goes in no collection
    if ((chip != null || owner != null) &&
        CaptureReader.readAll(text).every((r) => r.title == null)) {
      return nothing;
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

  Future<void> _readOwners(List<LifeEntity> collections) => _readingOwners ??= () async {
        var owners = <String, Set<String>>{};
        try {
          final relations = widget.relationRepository ??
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
        if (!mounted) return;
        setState(() {
          for (final c in collections) {
            _collectionOwners[c.id] = owners[c.id] ?? const {};
          }
        });
      }();

  String? _ownerNameOf(LifeEntity collection) {
    final owners = _collectionOwners[collection.id];
    return [...widget.availableEntities, ...?widget.collections]
        .where((e) => owners?.contains(e.id) ?? false)
        .firstOrNull
        ?.title;
  }

  /// The collection becomes a chip like those of `@`, so that it stays that one.
  void _chooseCollection(LifeEntity collection) {
    HapticFeedback.lightImpact();
    setState(() {
      _mustChoose = false;
      _mentions
        ..removeWhere((m) => m.isHomeCollection)
        ..add(SeedMention(
          entityId: collection.id,
          entityTitle: collection.title,
          role: collection.semanticRole,
          relationType: RelationType.memberOf,
          isLeadingTag: true,
        ));
    });
    _removeCollection();
    _reportDraft();
  }

  void _removeCollection() {
    final ref = CaptureReader.read(_controller.text).collections.firstOrNull;
    if (ref != null) _controller.value = CaptureSymbols.withoutCollection(_controller.value, ref);
  }

  void _removeMention(int index) {
    HapticFeedback.selectionClick();
    setState(() => _mentions.removeAt(index));
    _forgetDiscardedSeed();
    _reportDraft();
  }

  void _openMentionSwitcher(int index) async {
    HapticFeedback.selectionClick();
    final current = _mentions[index];
    final result = await SeedRelationSwitcherSheet.show(context, mention: current);

    if (!mounted || result == null) {
      // Dismissed or dragged down: Keep existing tag intact!
      return;
    }
    setState(() {
      if (result.remove) {
        _mentions.removeAt(index);
      } else if (result.updatedMention != null) {
        _mentions[index] = result.updatedMention!;
      }
    });
    _forgetDiscardedSeed();
    _reportDraft();
  }

  void _reportDraft() {
    _reportedText = _controller.text;
    widget.onDraftChanged?.call(CaptureDraft(
      text: _controller.text,
      mentions: List.of(_mentions),
      groupId: widget.groupId,
      seedId: _unsavedSeedId,
    ));
  }

  /// Emptying the bar means the next text is a different seed: it must not
  /// overwrite the previous one.
  void _forgetDiscardedSeed() {
    if (!_isSubmitting && _controller.text.trim().isEmpty && _mentions.isEmpty) {
      _unsavedSeedId = null;
    }
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty && _mentions.isEmpty) return;
    if (_isBusy) return;

    HapticFeedback.mediumImpact();

    var collection = _readCollection();
    if (collection.same.isNotEmpty) {
      setState(() => _isSubmitting = true);
      await _readOwners(collection.same);
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      collection = _readCollection();
    }
    if (collection.match?.kind == CollectionMatchKind.ambiguous) {
      setState(() => _mustChoose = true);
      return;
    }

    final capturedText = text.isNotEmpty ? text : (_mentions.isNotEmpty ? 'Seme collegato a ${_mentions.map((m) => m.entityTitle).join(', ')}' : '');
    final capturedMentions = List<SeedMention>.from(_mentions);

    if (widget.onSubmit != null) {
      final isRetry = _unsavedSeedId != null;
      final seedId = _unsavedSeedId ??= const Uuid().v4();
      setState(() => _isSubmitting = true);
      _reportDraft();
      var saved = false;
      try {
        saved = await widget.onSubmit!(SeedSubmission(
          seedId: seedId,
          text: capturedText,
          mentions: capturedMentions,
          isRetry: isRetry,
        ));
      } finally {
        if (mounted) setState(() => _isSubmitting = false);
      }
      if (!mounted || !saved) return;
    } else if (widget.onCaptureWithMentions != null) {
      widget.onCaptureWithMentions!(capturedText, capturedMentions);
    } else if (widget.onCapture != null) {
      widget.onCapture!(capturedText);
    }

    // The next text is another seed
    _unsavedSeedId = null;
    _controller.clear();
    setState(() {
      _mentions.clear();
      _collectionOwners.clear();
      _mustChoose = false;
      _isMultiline = false;
      _showMentionPicker = false;
    });
    _labelAnimController.reverse();
  }

  void _insertSymbol(CaptureSymbol symbol) =>
      _edit((value) => CaptureSymbols.insert(value, symbol));

  /// An edit made by a key of ours: the field follows it as it does typing.
  void _edit(TextEditingValue Function(TextEditingValue value) change) {
    if (_isBusy) return;
    _controller.value = change(_controller.value);
    if (!_focusNode.hasFocus) _focusNode.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = _fieldKey.currentState;
      if (field is! TextSelectionGestureDetectorBuilderDelegate) return;
      (field as TextSelectionGestureDetectorBuilderDelegate)
          .editableTextKey
          .currentState
          ?.bringIntoView(_controller.selection.extent);
    });
  }

  Future<void> _handleLongPress() async {
    if (_isBusy) return;
    final text = _controller.text.trim();
    HapticFeedback.mediumImpact();
    if (widget.onStructuredCapture != null) {
      widget.onStructuredCapture!(text);
      _controller.clear();
      return;
    }

    final created = await StructuredCaptureSheet.show(
      context,
      initialTitle: text.isNotEmpty ? text : null,
      groupId: widget.groupId,
      userId: widget.userId,
      entityRepository: widget.entityRepository,
      relationRepository: widget.relationRepository,
    );

    if (created != null && mounted) {
      _controller.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Progetto "${created.title}" creato!'),
          backgroundColor: const Color(0xFF27272A),
          action: SnackBarAction(
            label: 'Apri',
            textColor: AppTheme.primary,
            onPressed: () {
              if (widget.onOpenEntity != null) {
                widget.onOpenEntity!(created);
              } else if (mounted) {
                context.push('/life_os/entity/${created.id}');
              }
            },
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = [
        // 1. Error Banner (if any)
        if (widget.errorMessage != null)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppTheme.error.withOpacity(0.15),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.error.withOpacity(0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.wifi_off_rounded, color: AppTheme.error, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.errorMessage!,
                    style: const TextStyle(color: AppTheme.error, fontSize: 12),
                  ),
                ),
                if (widget.onSubmit != null || widget.onRetry != null)
                  TextButton(
                    onPressed: widget.onSubmit != null ? _submit : widget.onRetry,
                    child: const Text('Riprova', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
              ],
            ),
          ),

        // 2. Floating Entity Mention Picker (when @ is active)
        if (_showMentionPicker)
          EntityMentionPicker(
            entities: widget.availableEntities,
            query: _mentionQuery,
            status: widget.mentionStatus,
            onSelected: _selectMention,
          ),

        if (widget.showSyntaxHelp)
          ListenableBuilder(
            listenable: Listenable.merge([_controller, _focusNode]),
            builder: (context, _) {
              if (!_focusNode.hasFocus && _controller.text.trim().isEmpty) {
                return const SizedBox.shrink();
              }
              final owner = SeedMention.ownerAmong(_mentions)?.entityTitle;
              final collection = _readCollection();
              if (collection.same.isNotEmpty && _readingOwners == null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _readOwners(collection.same);
                });
              }
              final home = _mentions.where((m) => m.isHomeCollection).firstOrNull;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CaptureFeedback(
                    text: _controller.text,
                    ownerName: owner,
                    onEscape: _isBusy
                        ? (_) {}
                        : (offset) => _controller.value = CaptureSymbols.escape(_controller.value, offset),
                    collections: widget.collections ?? const [],
                    match: collection.match,
                    matchOwner: collection.owner?.title,
                    chosenCollection: home == null
                        ? null
                        : widget.collections?.where((c) => c.id == home.entityId).firstOrNull,
                    ownerNameOf: _ownerNameOf,
                    onChooseCollection: _isBusy ? null : _chooseCollection,
                    onRemoveCollection: _isBusy ? null : _removeCollection,
                    mustChoose: _mustChoose,
                    onAddLines: _isBusy
                        ? null
                        : (lines) {
                            _controller.value = CaptureSymbols.appendLines(_controller.value, lines);
                            if (!_focusNode.hasFocus) _focusNode.requestFocus();
                          },
                  ),
                ],
              );
            },
          ),

    ];
    // 3. Dynamic Morphing Capture Container
    final field = AnimatedContainer(
          key: const ValueKey('capture_container'),
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeInOutCubic,
          constraints: BoxConstraints(minHeight: widget.minHeight),
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: widget.minHeight > 0 ? 4 : 6),
          decoration: BoxDecoration(
            color: const Color(0xFF18181B),
            borderRadius: BorderRadius.circular(widget.borderRadius),
            border: Border.all(
              color: _focusNode.hasFocus ? AppTheme.primary : Colors.white.withOpacity(0.12),
              width: 1.2,
            ),
            boxShadow: [
              if (_focusNode.hasFocus)
                BoxShadow(
                  color: AppTheme.primary.withOpacity(0.12),
                  blurRadius: 12,
                  offset: const Offset(0, 2),
                ),
            ],
          ),
          child: _isMultiline || _mentions.isNotEmpty ? _buildMultiLineLayout() : _buildSingleLineLayout(),
        );
    final bar = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: widget.suggestionsBelow
          ? [field, ...suggestions.reversed]
          : [...suggestions, field],
    );
    if (!widget.showSyntaxHelp) return bar;
    return DockedSymbols(
      focusNode: _focusNode,
      symbols: CaptureSymbols.all,
      onInsert: _insertSymbol,
      onNewLine: () => _edit(CaptureSymbols.newLine),
      onIndent: () => _edit(CaptureSymbols.indent),
      child: bar,
    );
  }

  /// Single-line (Compact inline) layout: [ Icon ] [ TextField ] [ Send Arrow ]
  Widget _buildSingleLineLayout() {
    return Row(
      children: [
        if (widget.leadingIcon != null) ...[
          Icon(widget.leadingIcon, color: widget.leadingIconColor, size: 20),
          const SizedBox(width: 10),
        ],
        Expanded(child: _buildField(multiline: false)),
        const SizedBox(width: 6),
        _buildSendButton(),
      ],
    );
  }

  /// Multi-line (Two-tier spatial morphing) layout:
  /// Row 1: [ Leaf ] [ Tag Chips Tray ] [ Slide-in "Raccogli seme " ] [ Send Arrow ]
  /// Row 2: [ Full Width Wrapping TextField ]
  Widget _buildMultiLineLayout() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Tier 1: Action & Tag Tray Row
        Row(
          children: [
            if (widget.leadingIcon != null) ...[
              Icon(widget.leadingIcon, color: widget.leadingIconColor, size: 20),
              const SizedBox(width: 8),
            ],

            // Tag Chips Tray
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                // Room for the glow
                padding: const EdgeInsets.all(5),
                child: Row(
                  children: [
                    for (int i = 0; i < _mentions.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _buildMentionChip(_mentions[i], i),
                      ),
                  ],
                ),
              ),
            ),

            // Slide-in Text Label: "Raccogli seme "
            ClipRect(
              child: SlideTransition(
                position: _labelSlideAnimation,
                child: FadeTransition(
                  opacity: _labelFadeAnimation,
                  child: const Padding(
                    padding: EdgeInsets.only(right: 6),
                    child: Text(
                      'Raccogli seme ',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Send Button
            _buildSendButton(),
          ],
        ),
        const SizedBox(height: 6),

        // Tier 2: Full-width Multiline TextField (Zero Horizontal Margin Restrictions)
        ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: 48,
            maxHeight: 180,
          ),
          child: _buildField(multiline: true),
        ),
      ],
    );
  }

  /// The keyboard keeps the settings it opened with, so they are the same in both
  /// layouts: the send key always collects.
  Widget _buildField({required bool multiline}) {
    return TextField(
      key: _fieldKey,
      controller: _controller,
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      readOnly: _isSubmitting,
      maxLines: multiline ? null : 1,
      keyboardType: TextInputType.text,
      textInputAction: TextInputAction.send,
      onSubmitted: (_) => _submit(),
      // A bar that stays for the next thought keeps the keyboard; one handing
      // over to something else lets it go.
      onEditingComplete: widget.onSubmit == null ? () {} : null,
      style: multiline
          ? const TextStyle(color: Colors.white, fontSize: 14.5, height: 1.4)
          : const TextStyle(color: Colors.white, fontSize: 14),
      decoration: InputDecoration(
        hintText: widget.hintText,
        hintStyle: const TextStyle(color: Colors.white30, fontSize: 14),
        border: InputBorder.none,
        isDense: true,
        contentPadding: EdgeInsets.symmetric(vertical: multiline ? 4 : 8),
      ),
    );
  }

  Widget _buildMentionChip(SeedMention mention, int index) {
    if (mention.isHomeCollection) {
      return SymbolChip(
        key: const Key('capture_chosen_collection'),
        symbol: LifeOsSymbol.collection,
        text: ' ${mention.entityTitle}',
        trailing: const Icon(Icons.close_rounded, size: 12, color: Colors.white54),
        onTap: _isBusy ? null : () => _removeMention(index),
      );
    }
    final isChild = mention.relationType == RelationType.partOf;
    return SymbolChip(
      symbol: LifeOsSymbol.link,
      text: mention.entityTitle,
      leading: Icon(
        isChild ? Icons.subdirectory_arrow_right_rounded : Icons.link_rounded,
        color: LifeOsSymbol.link.color,
        size: 13,
      ),
      onTap: _isBusy ? null : () => _openMentionSwitcher(index),
    );
  }

  Widget _buildSendButton() {
    if (_isBusy) {
      return const SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primary),
      );
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _submit,
        onLongPress: _handleLongPress,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: const Color(0xFF8B5CF6).withOpacity(0.2),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Icon(
            Icons.arrow_upward_rounded,
            color: AppTheme.primary,
            size: 20,
          ),
        ),
      ),
    );
  }
}
