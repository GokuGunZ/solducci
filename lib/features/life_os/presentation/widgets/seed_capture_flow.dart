import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/domain/services/seed_flow_writer.dart';
import 'package:solducci/features/life_os/presentation/widgets/chained_capture_overlay.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';

/// Lets somebody outliving [SeedCaptureFlow] own its unsaved content: the window
/// opened over other apps has no screen underneath to hand it back to.
abstract interface class SeedCaptureHost {
  void draftChanged(CaptureDraft draft);

  /// Stores [draft]. Failed links are already queued in the seed's [writerFor].
  Future<SeedCaptureResult> capture(SeedDraft draft, {required bool isRetry});

  SeedFlowWriter writerFor(LifeEntity root);

  /// Keeps for the next opening the text being written in the flow, at every
  /// change of it: an empty one was sent or deleted. False when it cannot,
  /// having another one already.
  bool keepUnsent(CaptureDraft draft);

  /// What to tell the user about the last failed [capture].
  String get failureMessage;
}

/// Places the parts of the capture bar somewhere else than at the top.
typedef CaptureStageBuilder = Widget Function(
  BuildContext context, {
  required Widget header,
  required Widget bar,
  Widget? notice,
});

/// The complete seed capture experience on a dimmed background, ready to be shown
/// over anything:
/// 1. Hosts the exact [DynamicCaptureBar] (preserving the ∞ icon and pre-populated text/mentions)
/// 2. Upon submit, smoothly cross-transitions inside the same scrim directly into [ChainedCaptureOverlay].
class SeedCaptureFlow extends StatefulWidget {
  final String initialText;
  final double anchorTop;
  final List<LifeEntity> availableEntities;
  final LifeEntityRepository entityRepository;
  final EntityRelationRepository? relationRepository;
  final String? targetUserId;
  final String? targetGroupId;

  /// The collections for `<Name`, null while they are not known.
  final List<LifeEntity>? collections;
  final ValueChanged<String> onTextSyncedBack;

  /// Told of what is in the bar, for whoever takes it back without a [host].
  final ValueChanged<CaptureDraft>? onDraftChanged;
  final ValueChanged<bool> onClose;

  /// Called when a submission succeeds after the user already closed this flow,
  /// so the text handed back through [onTextSyncedBack] is now a duplicate.
  final VoidCallback? onSavedAfterClose;

  /// Opens an entity created from the bar. Defaults to the app's own route.
  final OpenEntityCallback? onOpenEntity;

  final SeedCaptureHost? host;

  /// Without a [host], the same as [SeedCaptureHost.keepUnsent].
  final bool Function(CaptureDraft unsent)? keepUnsent;

  /// Stores `[ ]` lines as tasks when the flow stores the seed itself.
  final CapturedTaskStore? taskGateway;

  /// Takes precedence over [initialText].
  final CaptureDraft? initialDraft;

  /// Where the seed goes, shown beside the title.
  final Widget? destination;

  /// Something to tell the user, shown under the bar.
  final Widget? notice;
  final String? mentionStatus;

  /// For whoever draws the floating icon beside the bar: it also provides the
  /// dimmed background, and learns from [onStored] that the bar gave way to the
  /// flow, whose composer leaves [composerInset] free.
  final CaptureStageBuilder? stageBuilder;
  final EdgeInsets? composerInset;
  final VoidCallback? onStored;
  final bool suggestionsBelow;
  final FocusNode? focusNode;

  /// Starts directly in the flow of this existing entity, as if it had just
  /// been written, to add under it what comes to mind.
  final LifeEntity? openedEntity;

  /// Takes the place of the label "Cattura LifeOS".
  final Widget? title;

  /// Outside the app: makes "(Life OS)" in the label open the app.
  final VoidCallback? onOpenApp;

  const SeedCaptureFlow({
    super.key,
    required this.initialText,
    required this.anchorTop,
    required this.availableEntities,
    required this.entityRepository,
    required this.relationRepository,
    required this.targetUserId,
    required this.targetGroupId,
    required this.onTextSyncedBack,
    required this.onClose,
    this.onSavedAfterClose,
    this.collections,
    this.onDraftChanged,
    this.onOpenEntity,
    this.host,
    this.keepUnsent,
    this.taskGateway,
    this.initialDraft,
    this.destination,
    this.notice,
    this.mentionStatus,
    this.stageBuilder,
    this.composerInset,
    this.onStored,
    this.suggestionsBelow = false,
    this.focusNode,
    this.openedEntity,
    this.onOpenApp,
    this.title,
  });

  @override
  State<SeedCaptureFlow> createState() => _SeedCaptureFlowState();
}

const _labelStyle = TextStyle(
  color: Color(0xFF8B5CF6),
  fontSize: 11,
  fontWeight: FontWeight.bold,
);

class _SeedCaptureFlowState extends State<SeedCaptureFlow> {
  late final TextEditingController _controller;
  final _barKey = GlobalKey();
  FocusNode? _ownFocusNode;
  FocusNode get _focusNode => widget.focusNode ?? (_ownFocusNode ??= FocusNode());

  bool _isCapturing = false;
  String? _errorMessage;

  // When non-null, transitions smoothly inside the exact same overlay to ChainedCaptureOverlay
  LifeEntity? _submittedRootSeed;
  List<SeedMention> _submittedMentions = const [];
  SeedCaptureResult? _captured;

  @override
  void initState() {
    super.initState();
    final text = widget.initialDraft?.text ?? widget.initialText;
    _controller = TextEditingController(text: text);
    _controller.selection = TextSelection.collapsed(offset: text.length);
    _submittedRootSeed = widget.openedEntity;
  }

  @override
  void dispose() {
    _controller.dispose();
    _ownFocusNode?.dispose();
    super.dispose();
  }

  Future<bool> _handleSubmit(SeedSubmission submission) async {
    final onSavedAfterClose = widget.onSavedAfterClose;
    setState(() {
      _isCapturing = true;
      _errorMessage = null;
    });

    final draft = SeedDraft(
      seedId: submission.seedId,
      userId: widget.targetUserId,
      groupId: widget.targetGroupId,
      title: submission.text,
      mentions: submission.mentions,
    );
    final host = widget.host;
    final result = host != null
        ? await host.capture(draft, isRetry: submission.isRetry)
        : await SeedCaptureService(
            entityRepository: widget.entityRepository,
            relationRepository: widget.relationRepository,
            taskGateway: widget.taskGateway,
          ).capture(draft, isRetry: submission.isRetry);

    final seed = result.seed;
    if (result.refusal != null) {
      if (mounted) setState(() => _isCapturing = false);
      result.throwIfRefused();
    }
    if (!mounted) {
      if (result.isDone) onSavedAfterClose?.call();
      return result.isDone;
    }
    if (seed == null || result.isIncomplete) {
      setState(() {
        _isCapturing = false;
        _errorMessage = seed != null ? SeedCaptureResult.incompleteMessage : host?.failureMessage ??
            'Non salvato: connessione assente o errore di rete. Il testo è ancora qui.';
      });
      return false;
    }

    if (widget.relationRepository != null) {
      setState(() {
        _isCapturing = false;
        _submittedRootSeed = seed;
        _submittedMentions = submission.mentions;
        _captured = result;
      });
      widget.onStored?.call();
    } else {
      widget.onClose(true);
    }
    return true;
  }

  void _dismissBeforeSubmit() {
    widget.onTextSyncedBack(_controller.text);
    widget.onClose(false);
  }

  @override
  Widget build(BuildContext context) {
    final safeTop = MediaQuery.paddingOf(context).top;
    final topGap = (widget.anchorTop - safeTop).clamp(16.0, 140.0);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: _submittedRootSeed != null && widget.relationRepository != null
          ? ChainedCaptureOverlay(
              key: ValueKey('chained_${_submittedRootSeed!.id}'),
              initialSeed: _submittedRootSeed!,
              initialMentions: _submittedMentions,
              collections: widget.collections,
              taskStore: widget.taskGateway,
              captured: _captured,
              onOpenEntity: widget.onOpenEntity,
              keepUnsent: widget.host?.keepUnsent ?? widget.keepUnsent,
              writerFor: widget.host?.writerFor,
              mentionStatus: widget.mentionStatus,
              composerInset: widget.composerInset,
              availableEntities: widget.availableEntities,
              entityRepository: widget.entityRepository,
              relationRepository: widget.relationRepository!,
              continuing: identical(_submittedRootSeed, widget.openedEntity),
              onDismiss: () => widget.onClose(true),
            )
          : PopScope(
              key: const ValueKey('capture_bar_stage'),
              canPop: false,
              onPopInvokedWithResult: (didPop, result) {
                if (!didPop) _dismissBeforeSubmit();
              },
              child: widget.stageBuilder?.call(
                    context,
                    header: _buildHeader(),
                    bar: _buildBar(),
                    notice: widget.notice,
                  ) ??
                  Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      onTap: _dismissBeforeSubmit,
                      behavior: HitTestBehavior.opaque,
                      child: Container(color: const Color(0xCC09090B)),
                    ),
                  ),
                  SafeArea(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(height: topGap),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: _buildHeader(),
                        ),
                        // A long text scrolls above the keyboard
                        Flexible(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildBar(),
                                if (widget.notice != null) ...[
                                  const SizedBox(height: 8),
                                  widget.notice!,
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildHeader() {
    final openApp = widget.onOpenApp;
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF8B5CF6).withOpacity(0.18),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          if (widget.stageBuilder == null) ...const [
            Icon(Icons.all_inclusive_rounded, color: Color(0xFF8B5CF6), size: 14),
            SizedBox(width: 6),
          ],
          if (openApp == null)
            const Text('Cattura LifeOS', style: _labelStyle)
          else ...const [
            Text('Cattura ', style: _labelStyle),
            Text(
              '(Life OS)',
              style: TextStyle(
                color: Color(0xFFA78BFA),
                fontSize: 11,
                fontWeight: FontWeight.bold,
                decoration: TextDecoration.underline,
                decorationColor: Color(0xFFA78BFA),
              ),
            ),
          ],
        ],
      ),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        if (widget.title case final title?)
          Flexible(flex: 3, child: title)
        else if (openApp == null)
          chip
        else
          // The whole label opens the app: the words alone are too small a target.
          Semantics(
            button: true,
            label: 'Apri Life OS',
            excludeSemantics: true,
            child: GestureDetector(
              key: const Key('open_app_link'),
              behavior: HitTestBehavior.opaque,
              onTap: openApp,
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: chip),
            ),
          ),
        if (widget.destination != null) ...[
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerLeft,
              child: widget.destination!,
            ),
          ),
        ],
        IconButton(
          icon: const Icon(Icons.close_rounded, color: Colors.white54),
          onPressed: _dismissBeforeSubmit,
          tooltip: 'Chiudi',
        ),
      ],
    );
  }

  Widget _buildBar() {
    final beside = widget.stageBuilder != null;
    return DynamicCaptureBar(
      key: _barKey,
      controller: _controller,
      focusNode: _focusNode,
      autofocus: true,
      leadingIcon: beside ? null : Icons.all_inclusive_rounded,
      borderRadius: beside ? 24 : 16,
      minHeight: beside ? 48 : 0,
      suggestionsBelow: widget.suggestionsBelow,
      leadingIconColor: const Color(0xFF8B5CF6),
      availableEntities: widget.availableEntities,
      isCapturing: _isCapturing,
      errorMessage: _errorMessage,
      groupId: widget.targetGroupId,
      onOpenEntity: widget.onOpenEntity,
      onSubmit: _handleSubmit,
      initialDraft: widget.initialDraft,
      onDraftChanged: widget.host?.draftChanged ?? widget.onDraftChanged,
      collections: widget.collections,
      mentionStatus: widget.mentionStatus,
      entityRepository: widget.entityRepository,
      relationRepository: widget.relationRepository,
      taskStore: widget.taskGateway,
      userId: widget.targetUserId,
    );
  }
}
