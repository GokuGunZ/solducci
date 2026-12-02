import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/theme/app_theme.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/presentation/widgets/chained_capture_overlay.dart';
import 'package:solducci/features/life_os/presentation/widgets/dynamic_capture_bar.dart';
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
/// When text grows beyond 1 line or the user types '@' to link a parent/mention,
/// smoothly morphs into a full-screen translucent overlay hosting [DynamicCaptureBar]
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
  bool _isExpandedOverlayOpen = false;
  String? _statusBanner;
  Timer? _bannerTimer;
  List<LifeEntity> _cachedEntities = const [];

  @override
  void initState() {
    super.initState();
    _textController.addListener(_onTextChanged);
    _prefetchAvailableEntities();
  }

  @override
  void dispose() {
    _textController.removeListener(_onTextChanged);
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
        _cachedEntities = fetched.where((e) => e.isActive).toList();
      }
    } catch (_) {}
  }

  void _onTextChanged() {
    if (_isExpandedOverlayOpen || _isSaving) return;
    final text = _textController.text;
    if (text.isEmpty) return;

    final size = widget.def.size;
    final is4x1 = size.crossAxisCellCount == 4 && size.mainAxisCellCount == 1;
    final wrapThreshold = is4x1 ? 32 : 20;

    final hasNewline = text.contains('\n');
    final exceedsSingleLine = text.length > wrapThreshold;

    // Detect '@' mention trigger at start or after whitespace
    bool hasAtTrigger = false;
    final selection = _textController.selection;
    final cursor = selection.isValid ? selection.baseOffset : text.length;
    if (cursor > 0 && cursor <= text.length) {
      final before = text.substring(0, cursor);
      final lastAt = before.lastIndexOf('@');
      if (lastAt >= 0) {
        final isStart =
            lastAt == 0 || before[lastAt - 1] == ' ' || before[lastAt - 1] == '\n';
        final query = before.substring(lastAt + 1);
        if (isStart && !query.contains(' ') && !query.contains('\n')) {
          hasAtTrigger = true;
        }
      }
    }

    if (hasNewline || exceedsSingleLine || hasAtTrigger) {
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

    if (currentContext?.isView == true) {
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
        _cachedEntities = fetched.where((e) => e.isActive).toList();
      } catch (_) {}
    }

    if (!mounted) {
      _isExpandedOverlayOpen = false;
      return;
    }

    _focusNode.unfocus();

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
              child: _BentoSeamlessCaptureOverlay(
                initialText: initialText,
                anchorTop: anchorTop,
                availableEntities: _cachedEntities,
                entityRepository: entityRepo,
                relationRepository: relationRepo,
                targetUserId: targetUserId,
                targetGroupId: targetGroupId,
                onTextSyncedBack: (remainingText) {
                  if (mounted) {
                    _textController.value = TextEditingValue(
                      text: remainingText,
                      selection: TextSelection.collapsed(offset: remainingText.length),
                    );
                  }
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

    _isExpandedOverlayOpen = false;
    if (didSubmit == true && mounted) {
      _textController.clear();
      setState(() => _statusBanner = '✓ Salvato');
      _bannerTimer?.cancel();
      _bannerTimer = Timer(const Duration(seconds: 2), () {
        if (mounted && _statusBanner != null) {
          setState(() => _statusBanner = null);
        }
      });
      _prefetchAvailableEntities();
    }
  }

  Future<void> _submitCapture() async {
    final text = _textController.text.trim();
    if (text.isEmpty || _isSaving) return;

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

      final newSeed = LifeEntity(
        id: _uuid.v4(),
        userId: targetUserId,
        groupId: targetGroupId,
        title: text,
        semanticRole: SemanticRole.seed,
        lifecycleState: LifecycleState.active,
        currentMode: OperationMode.exploration,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final createdSeed = await repository.createEntity(newSeed);

      List<LifeEntity> availableEntities = _cachedEntities;
      if (availableEntities.isEmpty) {
        try {
          final fetched = await repository.getEntities(
            groupId: targetGroupId,
            isPersonal: targetGroupId == null,
          );
          availableEntities = fetched.where((e) => e.isActive).toList();
          _cachedEntities = availableEntities;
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
          await ChainedCaptureOverlay.showModal(
            context,
            initialSeed: createdSeed,
            availableEntities: availableEntities,
            entityRepository: repository,
            relationRepository: getIt<EntityRelationRepository>(),
          );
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
    final created = await StructuredCaptureSheet.show(
      context,
      initialTitle: text.isNotEmpty ? text : null,
    );
    if (created != null && mounted) {
      _textController.clear();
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

/// Translucent full-screen overlay seamlessly expanding from the Bento [LifeOsCaptureWidget]:
/// 1. Hosts the exact [DynamicCaptureBar] (preserving the ∞ icon and pre-populated text/mentions)
/// 2. Upon submit, smoothly cross-transitions inside the same scrim directly into [ChainedCaptureOverlay].
class _BentoSeamlessCaptureOverlay extends StatefulWidget {
  final String initialText;
  final double anchorTop;
  final List<LifeEntity> availableEntities;
  final LifeEntityRepository entityRepository;
  final EntityRelationRepository? relationRepository;
  final String? targetUserId;
  final String? targetGroupId;
  final ValueChanged<String> onTextSyncedBack;
  final ValueChanged<bool> onClose;

  const _BentoSeamlessCaptureOverlay({
    required this.initialText,
    required this.anchorTop,
    required this.availableEntities,
    required this.entityRepository,
    required this.relationRepository,
    required this.targetUserId,
    required this.targetGroupId,
    required this.onTextSyncedBack,
    required this.onClose,
  });

  @override
  State<_BentoSeamlessCaptureOverlay> createState() =>
      _BentoSeamlessCaptureOverlayState();
}

class _BentoSeamlessCaptureOverlayState
    extends State<_BentoSeamlessCaptureOverlay> {
  final _uuid = const Uuid();
  late final TextEditingController _controller;
  final FocusNode _focusNode = FocusNode();

  bool _isCapturing = false;
  String? _errorMessage;

  // When non-null, transitions smoothly inside the exact same overlay to ChainedCaptureOverlay
  LifeEntity? _submittedRootSeed;
  List<SeedMention> _submittedMentions = const [];

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
    _controller.selection = TextSelection.collapsed(offset: widget.initialText.length);
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit(String title, List<SeedMention> mentions) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty && mentions.isEmpty) return;

    final actualTitle = cleanTitle.isNotEmpty
        ? cleanTitle
        : 'Seme collegato a ${mentions.map((m) => m.entityTitle).join(', ')}';

    setState(() {
      _isCapturing = true;
      _errorMessage = null;
    });

    final now = DateTime.now();
    final newSeed = LifeEntity(
      id: _uuid.v4(),
      userId: widget.targetUserId,
      groupId: widget.targetGroupId,
      title: actualTitle,
      semanticRole: SemanticRole.seed,
      lifecycleState: LifecycleState.active,
      currentMode: OperationMode.exploration,
      createdAt: now,
      updatedAt: now,
    );

    try {
      final createdEntity = await widget.entityRepository.createEntity(newSeed);

      if (widget.relationRepository != null && mentions.isNotEmpty) {
        for (final mention in mentions) {
          final rel = EntityRelation(
            id: _uuid.v4(),
            userId: widget.targetUserId ?? '',
            sourceId: createdEntity.id,
            targetType: TargetType.entity,
            targetId: mention.entityId,
            relationType: mention.relationType,
            createdAt: now,
          );
          try {
            await widget.relationRepository!.createRelation(rel);
          } catch (_) {}

          if (mention.relationType == RelationType.partOf) {
            try {
              final parent = await widget.entityRepository.getEntityById(mention.entityId);
              if (parent != null) {
                final parentBlock = EntityBlock(
                  id: _uuid.v4(),
                  content: createdEntity.title,
                  position: parent.blocks.length,
                  createdAt: now,
                  linkedEntityId: createdEntity.id,
                );
                await widget.entityRepository.updateEntity(
                  parent.copyWith(
                    blocks: [...parent.blocks, parentBlock],
                    updatedAt: now,
                  ),
                );
              }
            } catch (_) {}
          }
        }
      }

      if (!mounted) return;
      if (widget.relationRepository != null) {
        setState(() {
          _isCapturing = false;
          _submittedRootSeed = createdEntity;
          _submittedMentions = mentions;
        });
      } else {
        widget.onClose(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isCapturing = false;
          _errorMessage = 'Impossibile salvare: connessione assente o errore di rete.';
        });
      }
    }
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
              availableEntities: widget.availableEntities,
              entityRepository: widget.entityRepository,
              relationRepository: widget.relationRepository!,
              onDismiss: () => widget.onClose(true),
            )
          : PopScope(
              key: const ValueKey('bento_capture_bar_stage'),
              canPop: false,
              onPopInvokedWithResult: (didPop, result) {
                if (!didPop) _dismissBeforeSubmit();
              },
              child: Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      onTap: _dismissBeforeSubmit,
                      behavior: HitTestBehavior.opaque,
                      child: Container(color: const Color(0xCC09090B)),
                    ),
                  ),
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(height: topGap),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF8B5CF6).withOpacity(0.18),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Row(
                                  children: [
                                    Icon(Icons.all_inclusive_rounded,
                                        color: Color(0xFF8B5CF6), size: 14),
                                    SizedBox(width: 6),
                                    Text(
                                      'Cattura LifeOS',
                                      style: TextStyle(
                                        color: Color(0xFF8B5CF6),
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.close_rounded, color: Colors.white54),
                                onPressed: _dismissBeforeSubmit,
                                tooltip: 'Chiudi',
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          DynamicCaptureBar(
                            controller: _controller,
                            focusNode: _focusNode,
                            autofocus: true,
                            leadingIcon: Icons.all_inclusive_rounded,
                            leadingIconColor: const Color(0xFF8B5CF6),
                            availableEntities: widget.availableEntities,
                            isCapturing: _isCapturing,
                            errorMessage: _errorMessage,
                            onCaptureWithMentions: _handleSubmit,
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
}
