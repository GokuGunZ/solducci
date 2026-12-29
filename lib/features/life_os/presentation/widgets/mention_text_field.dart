import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_mention_picker.dart';

/// An '@' being typed: where it starts and what follows it up to the cursor.
class MentionTrigger {
  final int start;
  final String query;

  /// `~` (weak link) or `!` (blocked by), when written right after the '@'.
  final String? modifier;
  const MentionTrigger(this.start, this.query, {this.modifier});
}

/// The '@' mention the cursor is in, if any: the '@' starts the text or follows
/// a space or a newline, and no space or newline comes between it and the cursor.
/// `@~` and `@!` count too, with the symbol left out of the query. The capture
/// bar ([DynamicCaptureBar]) uses this same rule.
MentionTrigger? detectMentionTrigger(String text, TextSelection selection) {
  if (!selection.isValid || !selection.isCollapsed) return null;
  final cursor = selection.baseOffset;
  if (cursor <= 0 || cursor > text.length) return null;
  final before = text.substring(0, cursor);
  final at = before.lastIndexOf('@');
  if (at < 0) return null;
  final isStart = at == 0 || before[at - 1] == ' ' || before[at - 1] == '\n';
  var query = before.substring(at + 1);
  if (!isStart || query.contains(' ') || query.contains('\n')) return null;
  String? modifier;
  if (query.startsWith('~') || query.startsWith('!')) {
    modifier = query[0];
    query = query.substring(1);
  }
  return MentionTrigger(at, query, modifier: modifier);
}

/// Replaces the '@query' of [trigger] with '@Title ' and returns the new value.
TextEditingValue applyMention(TextEditingValue value, MentionTrigger trigger, String title) {
  final text = value.text;
  final cursor = value.selection.baseOffset.clamp(0, text.length);
  final rest = text.substring(cursor);
  final inserted = rest.startsWith(' ') ? '@$title' : '@$title ';
  final updated = text.substring(0, trigger.start) + inserted + rest;
  return TextEditingValue(
    text: updated,
    selection: TextSelection.collapsed(offset: trigger.start + inserted.length),
  );
}

/// Where the entities an edit field can mention come from, and what to do with
/// the one the user picks (usually: connect it to the entity being edited).
class MentionEntitySource {
  final Future<List<LifeEntity>> Function() load;

  /// [blocker] when it was written `@!Name`.
  final void Function(LifeEntity entity, {required bool blocker}) onSelected;
  const MentionEntitySource({required this.load, required this.onSelected});
}

/// A [TextField] with the capture bar's '@' entity picker, for editing titles,
/// descriptions and blocks. Without a [source] it is a plain text field.
class MentionTextField extends StatefulWidget {
  final TextEditingController controller;
  final MentionEntitySource? source;
  final FocusNode? focusNode;
  final bool autofocus;
  final int? maxLines;
  final TextStyle? style;
  final InputDecoration? decoration;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  const MentionTextField({
    super.key,
    required this.controller,
    this.source,
    this.focusNode,
    this.autofocus = false,
    this.maxLines = 1,
    this.style,
    this.decoration,
    this.textInputAction,
    this.onSubmitted,
  });

  @override
  State<MentionTextField> createState() => _MentionTextFieldState();
}

class _MentionTextFieldState extends State<MentionTextField> {
  MentionTrigger? _trigger;
  List<LifeEntity>? _entities;
  String? _status;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant MentionTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onChanged);
      widget.controller.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (widget.source == null) return;
    final trigger = detectMentionTrigger(widget.controller.text, widget.controller.selection);
    if (trigger?.start != _trigger?.start || trigger?.query != _trigger?.query ||
        trigger?.modifier != _trigger?.modifier) {
      setState(() => _trigger = trigger);
    }
    if (trigger != null) _ensureLoaded();
  }

  Future<void> _ensureLoaded() async {
    if (_entities != null || _loading) return;
    _loading = true;
    setState(() => _status = 'Carico le entità...');
    try {
      final list = await widget.source!.load();
      if (!mounted) return;
      setState(() {
        _entities = list;
        _status = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _status = 'Impossibile caricare le entità.');
    } finally {
      _loading = false;
    }
  }

  void _select(LifeEntity entity) {
    final trigger = _trigger;
    if (trigger == null) return;
    HapticFeedback.lightImpact();
    widget.controller.value = applyMention(widget.controller.value, trigger, entity.title);
    setState(() => _trigger = null);
    widget.source?.onSelected(entity, blocker: trigger.modifier == '!');
  }

  @override
  Widget build(BuildContext context) {
    final trigger = _trigger;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: widget.controller,
          focusNode: widget.focusNode,
          autofocus: widget.autofocus,
          maxLines: widget.maxLines,
          style: widget.style,
          decoration: widget.decoration,
          textInputAction: widget.textInputAction,
          onSubmitted: widget.onSubmitted,
        ),
        if (trigger != null && widget.source != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: EntityMentionPicker(
              entities: _entities ?? const [],
              query: trigger.query,
              status: _status,
              onSelected: _select,
            ),
          ),
      ],
    );
  }
}
