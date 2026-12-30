import 'package:solducci/features/life_os/data/repositories/task_service_entity_tasks.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/theme/app_theme.dart';
import 'package:solducci/features/life_os/domain/capture/capture_choices.dart';
import 'package:solducci/features/life_os/domain/capture/capture_preview.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/external_capture/external_seed_changes.dart';
import 'package:solducci/features/life_os/presentation/widgets/chained_capture_overlay.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/presentation/widgets/seed_capture_flow.dart';
import 'package:solducci/features/life_os/presentation/widgets/structured_capture_sheet.dart';
import 'package:solducci/models/dashboard_config.dart';
import 'package:solducci/widgets/common/view_group_picker_sheet.dart';
import 'package:solducci/widgets/dashboard/bento_widget_container.dart';
import 'package:solducci/widgets/dashboard/context/dashboard_context_scope.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

/// Bento Universal Capture Widget (INT-D014 / Step 3.2 Refactor)
/// Incarnates a single capability: write and send something immediately.
/// Dimension-aware composition according to WIDGET_DESIGN_PHILOSOPHY_AND_DIMENSIONS:
/// - 2x1 & 4x1 (H1 ~54px): Pure composer row [ ∞  Scrivi qualcosa...  ↑ ] with zero chrome.
/// - 2x2 (H2 ~124px): Dominant spacious composer with ambient ∞ signature.
///
/// Seamless Expansion:
/// When text grows beyond 1 line or the user types a symbol,
/// smoothly morphs into [SeedCaptureFlow], a full-screen translucent overlay
/// (preserving the ∞ icon seamlessly), which upon submit transitions directly into
/// [ChainedCaptureOverlay].
class LifeOsCaptureWidget extends StatefulWidget {
  final BentoWidgetDef def;

  const LifeOsCaptureWidget({super.key, required this.def});

  @override
  State<LifeOsCaptureWidget> createState() => _LifeOsCaptureWidgetState();
}

class _LifeOsCaptureWidgetState extends State<LifeOsCaptureWidget> {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final GlobalKey _widgetAnchorKey = GlobalKey();
  final _uuid = const Uuid();

  bool _isSaving = false;

  // Set from the first failed quick save until the seed is stored or discarded.
  String? _unsavedSeedId;

  /// What the text handed back by the full bar goes in. Shown there only, so
  /// it is sent from there.
  List<SeedMention> _links = const [];
  String? _linksGroupId;
  bool _isExpandedOverlayOpen = false;
  String? _statusBanner;

  /// The text [_statusBanner] says something is missing in.
  String? _refusedText;
  Timer? _bannerTimer;
  List<LifeEntity> _cachedEntities = const [];

  /// Null until they have been read.
  List<LifeEntity>? _collections;

  @override
  void initState() {
    super.initState();
    _textController.addListener(_onTextChanged);
    ExternalSeedChanges.instance.addListener(_prefetchAvailableEntities);
    _prefetchAvailableEntities();
  }

  @override
  void dispose() {
    _textController.removeListener(_onTextChanged);
    ExternalSeedChanges.instance.removeListener(_prefetchAvailableEntities);
    _bannerTimer?.cancel();
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _prefetchAvailableEntities() async {
    if (!getIt.isRegistered<LifeEntityRepository>()) return;
    try {
      ExpenseContext? currentContext;
      try {
        currentContext = DashboardContextScope.of(context);
      } catch (_) {}
      final targetGroupId = currentContext?.groupId;
      final fetched = await getIt<LifeEntityRepository>().getEntities(
        groupId: targetGroupId,
        isPersonal: targetGroupId == null,
      );
      if (mounted) {
        _keepEntities(fetched);
      }
    } catch (_) {}
  }

  void _keepEntities(List<LifeEntity> all) {
    _cachedEntities = all.where((e) => e.isActive).toList();
    _collections = all.where((e) => e.isCollection && !e.isArchived).toList();
  }

  EntityTaskGateway? get _tasks => TaskServiceEntityTasks.registered;

  void _onTextChanged() {
    if (_isExpandedOverlayOpen || _isSaving) return;
    final text = _textController.text;
    // What was missing may be there now
    if (_refusedText != null && _refusedText != text) {
      setState(() {
        _refusedText = null;
        _statusBanner = null;
      });
    }
    if (text.isEmpty) {
      _unsavedSeedId = null;
      if (_links.isNotEmpty) setState(() => _links = const []);
      return;
    }

    final size = widget.def.size;
    final is4x1 = size.crossAxisCellCount == 4 && size.mainAxisCellCount == 1;
    final wrapThreshold = is4x1 ? 32 : 20;

    final hasNewline = text.contains('\n');
    final exceedsSingleLine = text.length > wrapThreshold;

    // Something to choose from a list, which is in the full bar
    final selection = _textController.selection;
    final trigger =
        ChoiceTrigger.at(text, selection.isValid ? selection.baseOffset : text.length);
    final hasTrigger = trigger != null &&
        (trigger.symbol == '@' || trigger.isRead(text, ChoiceTrigger.readCapture));

    // A symbol: there are its chips and what it will do
    final hasSymbol = CapturePreview.marks(text).isNotEmpty;
    if (_links.isNotEmpty || hasNewline || exceedsSingleLine || hasTrigger || hasSymbol) {
      _openSeamlessCaptureOverlay();
    }
  }

  Future<void> _openSeamlessCaptureOverlay() async {
    if (_isExpandedOverlayOpen || !mounted) return;
    _isExpandedOverlayOpen = true;

    final initialText = _textController.text;
    final renderBox = _widgetAnchorKey.currentContext?.findRenderObject() as RenderBox?;
    final anchorTop = renderBox != null ? renderBox.localToGlobal(Offset.zero).dy : 120.0;

    // Resolve context & groupId before opening overlay
    ExpenseContext? currentContext;
    try {
      currentContext = DashboardContextScope.of(context);
    } catch (_) {}

    String? targetGroupId = currentContext?.groupId;
    String? targetUserId;
    try {
      targetUserId = Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {}

    // Already on its way somewhere: there is nothing to ask
    if (currentContext?.isView == true && _links.isNotEmpty) {
      targetGroupId = _linksGroupId;
    } else if (currentContext?.isView == true) {
      if (!mounted) {
        _isExpandedOverlayOpen = false;
        return;
      }
      final choice = await ViewGroupPickerSheet.show(
        context,
        title: 'Life OS',
        subtitle: 'Scegli in quale contesto salvare questo seme',
      );
      if (choice == null) {
        _isExpandedOverlayOpen = false;
        return;
      }
      targetGroupId = choice.groupId;
    }

    if (!mounted) {
      _isExpandedOverlayOpen = false;
      return;
    }

    final entityRepo = getIt<LifeEntityRepository>();
    final relationRepo = getIt.isRegistered<EntityRelationRepository>()
        ? getIt<EntityRelationRepository>()
        : null;

    if (_cachedEntities.isEmpty) {
      try {
        final fetched = await entityRepo.getEntities(
          groupId: targetGroupId,
          isPersonal: targetGroupId == null,
        );
        _keepEntities(fetched);
      } catch (_) {}
    }

    if (!mounted) {
      _isExpandedOverlayOpen = false;
      return;
    }

    // The links belong to the context they were made in
    var draft = CaptureDraft(
      text: initialText,
      mentions: _linksGroupId == targetGroupId ? _links : const [],
      groupId: targetGroupId,
      // An earlier attempt may have stored part of it
      seedId: _unsavedSeedId,
    );
    var unsent = const CaptureDraft();

    _focusNode.unfocus();
    String? textHandedBack;

    final didSubmit = await Navigator.of(context, rootNavigator: true).push<bool>(
      PageRouteBuilder<bool>(
        opaque: false,
        barrierDismissible: false,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (routeCtx, animation, secondaryAnimation) {
          return FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
            child: Material(
              type: MaterialType.transparency,
              child: SeedCaptureFlow(
                initialText: initialText,
                initialDraft: draft,
                onDraftChanged: (changed) {
                  draft = changed;
                  _unsavedSeedId = changed.seedId;
                },
                keepUnsent: (changed) {
                  unsent = changed;
                  return true;
                },
                // Those read are of the current context, not of a group picked now
                collections: currentContext?.isView == true && targetGroupId != null
                    ? null
                    : _collections,
                anchorTop: anchorTop,
                availableEntities: _cachedEntities,
                entityRepository: entityRepo,
                relationRepository: relationRepo,
                taskGateway: _tasks,
                targetUserId: targetUserId,
                targetGroupId: targetGroupId,
                onTextSyncedBack: (remainingText) {
                  textHandedBack = remainingText;
                  if (mounted) _takeBack(draft.withText(remainingText));
                },
                onSavedAfterClose: () {
                  if (!mounted) return;
                  if (_textController.text == textHandedBack) {
                    _unsavedSeedId = null;
                    _takeBack(const CaptureDraft());
                  }
                  _showSavedBanner();
                },
                onClose: (submitted) {
                  if (Navigator.of(routeCtx).canPop()) {
                    Navigator.of(routeCtx).pop(submitted);
                  }
                },
              ),
            ),
          );
        },
      ),
    );

    if (didSubmit == true && mounted) _takeBack(unsent);
    _isExpandedOverlayOpen = false;
    if (didSubmit == true && mounted) {
      // It may have created collections
      unawaited(_prefetchAvailableEntities());
      _showSavedBanner();
    }
  }

  /// The text of the full bar or of the flow, without opening either again.
  void _takeBack(CaptureDraft draft) {
    final wasOpen = _isExpandedOverlayOpen;
    _isExpandedOverlayOpen = true;
    _textController.value = TextEditingValue(
      text: draft.text,
      selection: TextSelection.collapsed(offset: draft.text.length),
    );
    _isExpandedOverlayOpen = wasOpen;
    setState(() {
      _links = draft.mentions;
      _linksGroupId = draft.groupId;
    });
  }

  void _showSavedBanner() {
    setState(() => _statusBanner = '✓ Salvato');
    _bannerTimer?.cancel();
    _bannerTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && _statusBanner != null) {
        setState(() => _statusBanner = null);
      }
    });
    _prefetchAvailableEntities();
  }

  Future<void> _submitCapture() async {
    final text = _textController.text.trim();
    if (_isSaving) return;
    if (_links.isNotEmpty) return _openSeamlessCaptureOverlay();
    if (text.isEmpty) return;

    HapticFeedback.lightImpact();
    setState(() {
      _isSaving = true;
      _statusBanner = null;
    });

    try {
      final repository = getIt<LifeEntityRepository>();
      ExpenseContext? currentContext;
      try {
        currentContext = DashboardContextScope.of(context);
      } catch (_) {}

      String? targetGroupId = currentContext?.groupId;
      String? targetUserId;
      try {
        targetUserId = Supabase.instance.client.auth.currentUser?.id;
      } catch (_) {}

      if (currentContext?.isView == true) {
        if (!mounted) return;
        final choice = await ViewGroupPickerSheet.show(
          context,
          title: 'Life OS',
          subtitle: 'Scegli in quale contesto salvare questo seme',
        );
        if (choice == null) {
          setState(() => _isSaving = false);
          return;
        }
        targetGroupId = choice.groupId;
      }

      final isRetry = _unsavedSeedId != null;
      final seedId = _unsavedSeedId ??= _uuid.v4();
      final result = await SeedCaptureService(
        entityRepository: repository,
        relationRepository: getIt.isRegistered<EntityRelationRepository>()
            ? getIt<EntityRelationRepository>()
            : null,
        taskGateway: _tasks,
      ).capture(
        SeedDraft(
          seedId: seedId,
          userId: targetUserId,
          groupId: targetGroupId,
          title: text,
        ),
        isRetry: isRetry,
      );
      if (result.refusal case final refusal?) {
        if (!isRetry) _unsavedSeedId = null;
        if (mounted) {
          setState(() {
            _isSaving = false;
            _refusedText = _textController.text;
            _statusBanner = refusal.short;
          });
        }
        return;
      }
      final createdSeed = result.seed;
      if (createdSeed == null || result.isIncomplete) {
        if (mounted) {
          setState(() {
            _isSaving = false;
            _statusBanner = createdSeed == null ? 'Errore' : 'Salvato in parte: riprova';
          });
        }
        return;
      }
      _unsavedSeedId = null;

      List<LifeEntity> availableEntities = _cachedEntities;
      if (availableEntities.isEmpty) {
        try {
          final fetched = await repository.getEntities(
            groupId: targetGroupId,
            isPersonal: targetGroupId == null,
          );
          _keepEntities(fetched);
          availableEntities = _cachedEntities;
        } catch (_) {}
      }

      if (mounted) {
        _focusNode.unfocus();
        setState(() {
          _isSaving = false;
          _statusBanner = '✓ Salvato';
          _textController.clear();
        });

        _bannerTimer?.cancel();
        _bannerTimer = Timer(const Duration(seconds: 2), () {
          if (mounted && _statusBanner != null) {
            setState(() => _statusBanner = null);
          }
        });

        // Open the exact same ChainedCaptureOverlay experience as LifeOS Center
        if (getIt.isRegistered<EntityRelationRepository>()) {
          var unsent = const CaptureDraft();
          await ChainedCaptureOverlay.showModal(
            context,
            keepUnsent: (changed) {
              unsent = changed;
              return true;
            },
            initialSeed: createdSeed,
            captured: result,
            availableEntities: availableEntities,
            collections: currentContext?.isView == true && targetGroupId != null
                ? null
                : _collections,
            taskStore: _tasks,
            entityRepository: repository,
            relationRepository: getIt<EntityRelationRepository>(),
          );
          if (mounted && !unsent.isEmpty) _takeBack(unsent);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _statusBanner = 'Errore';
        });
      }
    }
  }

  Future<void> _handleStructuredCapture() async {
    final text = _textController.text.trim();
    HapticFeedback.mediumImpact();
    ExpenseContext? currentContext;
    try {
      currentContext = DashboardContextScope.of(context);
    } catch (_) {}
    String? targetGroupId = currentContext?.groupId;
    if (currentContext?.isView == true && _links.isNotEmpty) {
      targetGroupId = _linksGroupId;
    } else if (currentContext?.isView == true) {
      final choice = await ViewGroupPickerSheet.show(
        context,
        title: 'Life OS',
        subtitle: 'Scegli in quale contesto creare questo progetto',
      );
      if (choice == null || !mounted) return;
      targetGroupId = choice.groupId;
    }
    if (!mounted) return;
    final created = await StructuredCaptureSheet.show(
      context,
      initialTitle: text.isNotEmpty ? text : null,
      initialMentions: _linksGroupId == targetGroupId ? _links : const [],
      groupId: targetGroupId,
    );
    if (created != null && mounted) {
      _takeBack(const CaptureDraft());
      setState(() {
        _statusBanner = '✓ Progetto creato';
      });
      _bannerTimer?.cancel();
      _bannerTimer = Timer(const Duration(seconds: 3), () {
        if (mounted && _statusBanner != null) {
          setState(() => _statusBanner = null);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.def.size;
    final isH1 = size.mainAxisCellCount == 1; // 2x1 or 4x1 (~54px)
    final is4x1 = size.crossAxisCellCount == 4 && isH1;

    return Container(
      key: _widgetAnchorKey,
      child: BentoWidgetContainer(
        size: size,
        child: isH1
            ? _buildH1Composer(is4x1: is4x1)
            : _buildH2Composer(),
      ),
    );
  }

  /// H1 (~54px) Mini-Banner: Pure composer row with zero chrome or nested cards
  Widget _buildH1Composer({required bool is4x1}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Ambient ∞ LifeOS Glyph
          const Icon(
            Icons.all_inclusive_rounded,
            size: 17,
            color: Color(0xFF8B5CF6),
          ),
          const SizedBox(width: 10),
          if (_links.isNotEmpty) ...[
            _buildDestination(is4x1 ? 120 : 64),
            const SizedBox(width: 8),
          ],

          // Direct input line
          Expanded(
            child: TextField(
              controller: _textController,
              focusNode: _focusNode,
              autofocus: false,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
              decoration: InputDecoration(
                hintText: is4x1
                    ? 'Cattura un pensiero al volo...'
                    : 'Scrivi qualcosa...',
                hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _submitCapture(),
            ),
          ),

          const SizedBox(width: 8),

          // Submit action / Transient status feedback
          if (_statusBanner != null)
            Text(
              _statusBanner!,
              style: TextStyle(
                color: _statusBanner!.contains('✓') ? AppTheme.success : AppTheme.error,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            )
          else if (_isSaving)
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF8B5CF6)),
            )
          else
            GestureDetector(
              onTap: _submitCapture,
              onLongPress: _handleStructuredCapture,
              behavior: HitTestBehavior.opaque,
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: const Color(0xFF8B5CF6).withOpacity(0.18),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.arrow_upward_rounded,
                  size: 15,
                  color: Color(0xFF8B5CF6),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Where the text left in the flow was going.
  Widget _buildDestination(double maxWidth) {
    final to = SeedMention.ownerAmong(_links) ?? _links.first;
    return ConstrainedBox(
      key: const Key('capture_destination'),
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Text(
        '@${to.entityTitle}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        semanticsLabel: 'Va in ${to.entityTitle}',
        style: const TextStyle(
          color: Color(0xFFA5B4FC),
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  /// H2 (~124px) Banner: Dominant spacious composer with ambient watermark
  Widget _buildH2Composer() {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: discrete ∞ brand mark + status
          Row(
            children: [
              const Icon(
                Icons.all_inclusive_rounded,
                size: 15,
                color: Color(0xFF8B5CF6),
              ),
              const SizedBox(width: 6),
              const Text(
                'Cattura Rapida',
                style: TextStyle(
                  color: Colors.white60,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              if (_statusBanner != null)
                Text(
                  _statusBanner!,
                  style: TextStyle(
                    color: _statusBanner!.contains('✓') ? AppTheme.success : AppTheme.error,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                )
              else if (_isSaving)
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF8B5CF6)),
                ),
            ],
          ),
          const SizedBox(height: 10),

          // Spacious input area
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF141418),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withOpacity(0.06)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: TextField(
                controller: _textController,
                focusNode: _focusNode,
                autofocus: false,
                maxLines: null,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: const InputDecoration(
                  hintText: 'Cattura un pensiero, intuizione o seme...',
                  hintStyle: TextStyle(color: Colors.white30, fontSize: 12),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _submitCapture(),
              ),
            ),
          ),
          const SizedBox(height: 8),

          // Action row
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (_links.isNotEmpty) ...[
                Flexible(child: _buildDestination(160)),
                const SizedBox(width: 8),
              ],
              GestureDetector(
                onTap: _submitCapture,
                onLongPress: _handleStructuredCapture,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF8B5CF6),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Salva',
                        style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                      SizedBox(width: 4),
                      Icon(Icons.arrow_upward_rounded, size: 12, color: Colors.white),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
