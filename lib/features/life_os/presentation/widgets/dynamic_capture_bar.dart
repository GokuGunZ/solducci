import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/presentation/widgets/capture_symbol_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';
import 'package:solducci/features/life_os/presentation/widgets/structured_capture_sheet.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_input.dart';
import 'package:solducci/theme/app_theme.dart';

export 'package:solducci/features/life_os/domain/services/seed_capture_service.dart' show SeedSubmission;

/// Callback delivering the captured seed text and any associated @mentions.
typedef SeedCaptureCallback = void Function(String text, List<SeedMention> mentions);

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
  final CapturedTaskStore? taskStore;
  final String? userId;

  /// What the capture goes in, when the text names nobody.
  final String? parentName;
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
    this.taskStore,
    this.userId,
    this.parentName,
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

  /// What is written and what it stands for, the same as in every other field.
  late final SymbolInput _input;

  bool _isMultiline = false;

  /// The one field of both layouts: moved, never rebuilt, so the keyboard stays.
  final _fieldKey = GlobalKey();

  bool get _isBusy => widget.isCapturing || _input.isBusy;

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

    _input = SymbolInput(
      text: _controller,
      focus: _focusNode,
      onChanged: _reportDraft,
      mentions: widget.initialDraft?.mentions,
      unsavedId: widget.initialDraft?.seedId,
    );
    _giveNames();
    _input.addListener(_handleInputChanged);
    _controller.addListener(_handleTextChanged);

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
  void didUpdateWidget(DynamicCaptureBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _giveNames();
  }

  void _giveNames() => _input.giveNames(
        entities: widget.availableEntities,
        collections: widget.collections,
        status: widget.mentionStatus,
        relations: widget.relationRepository,
      );

  @override
  void dispose() {
    _controller.removeListener(_handleTextChanged);
    _input.dispose();
    _labelAnimController.dispose();
    if (_ownsController) _controller.dispose();
    if (_ownsFocusNode) _focusNode.dispose();
    super.dispose();
  }

  void _handleInputChanged() {
    if (mounted) setState(() {});
  }

  void _handleTextChanged() {
    final text = _controller.text;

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

  }

  void _reportDraft() {
    widget.onDraftChanged?.call(CaptureDraft(
      text: _controller.text,
      mentions: List.of(_input.mentions),
      groupId: widget.groupId,
      seedId: _input.unsavedId,
    ));
  }

  Future<void> _submit() async {
    if (_isBusy || _input.isEmpty) return;
    HapticFeedback.mediumImpact();
    final onSubmit = widget.onSubmit;
    final sent = await _input.send(
      onSubmit ??
          (submission) async {
            if (widget.onCaptureWithMentions != null) {
              widget.onCaptureWithMentions!(submission.text, submission.mentions);
            } else {
              widget.onCapture?.call(submission.text);
            }
            return true;
          },
      keepsIdentity: onSubmit != null,
    );
    if (!mounted || !sent) return;
    setState(() => _isMultiline = false);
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
      initialMentions: _input.mentions,
      taskStore: widget.taskStore,
      groupId: widget.groupId,
      userId: widget.userId,
      entityRepository: widget.entityRepository,
      relationRepository: widget.relationRepository,
    );

    if (created != null && mounted) {
      _input.reset('');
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

        // 2. Names to pick, and what the symbols will do
        SymbolHelp(
          input: _input,
          isBusy: _isBusy,
          showSyntax: widget.showSyntaxHelp,
          below: widget.suggestionsBelow,
          parentName: widget.parentName,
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
          child: _isMultiline || _input.mentions.isNotEmpty ? _buildMultiLineLayout() : _buildSingleLineLayout(),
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
              child: MentionChips(input: _input, isBusy: _isBusy),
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
      readOnly: _input.isBusy,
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
