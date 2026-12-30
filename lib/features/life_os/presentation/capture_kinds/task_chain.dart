import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/capture_kind.dart';
import 'package:solducci/features/life_os/domain/capture_kinds/task_choices.dart';
import 'package:solducci/features/life_os/domain/services/flow_tree.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/presentation/capture_kinds/task_chips.dart';
import 'package:solducci/features/life_os/presentation/widgets/flow_drag.dart';

/// The tasks written one after the other, as the flow of a seed: each with what
/// is inside it, ready to have more added. A long press picks one up, with what is
/// inside it, to move it.
class TaskChain extends StatefulWidget {
  final CaptureController controller;

  /// Puts the cursor back in the bar.
  final VoidCallback onBack;
  final VoidCallback? onDone;

  const TaskChain({super.key, required this.controller, required this.onBack, this.onDone});

  @override
  State<TaskChain> createState() => _TaskChainState();
}

class _TaskChainState extends State<TaskChain> with FlowDrag<TaskChain> {
  static final _color = CaptureKind.task.color;
  static const _indent = 16.0;
  static const _maxIndentedDepth = 4;

  final _scroll = ScrollController();
  final _title = TextEditingController();
  String? _editing;
  int _shown = 0;

  CaptureController get _controller => widget.controller;

  @override
  FlowTree get flowTree => _controller.taskTree;

  @override
  ScrollController get flowScroll => _scroll;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_followLast);
    _followLast();
  }

  @override
  void dispose() {
    _controller.removeListener(_followLast);
    _scroll.dispose();
    _title.dispose();
    super.dispose();
  }

  /// The one just written may be in the middle, inside another.
  void _followLast() {
    final count = _controller.tasks.length;
    final grown = count > _shown;
    _shown = count;
    if (!grown) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_controller.tasks.isEmpty) return;
      final card = flowRowKeys[_controller.tasks.last.id]?.currentContext?.findRenderObject();
      // Only this list moves, not the bar around it
      if (!mounted || card == null || !_scroll.hasClients) return;
      final viewport = RenderAbstractViewport.of(card);
      final position = _scroll.position;
      final start = viewport.getOffsetToReveal(card, 0).offset;
      final end = viewport.getOffsetToReveal(card, 1).offset;
      final double target = position.pixels
          .clamp(math.min(start, end), math.max(start, end))
          .toDouble()
          .clamp(position.minScrollExtent, position.maxScrollExtent);
      if (MediaQuery.disableAnimationsOf(context)) return _scroll.jumpTo(target);
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      );
    });
  }

  void _toggleParent(CapturedTask task) {
    final choices = _controller.entity.task;
    final chosen = choices.parent?.id == task.id;
    _controller.chooseForTask(choices.copyWith(
      parent: () => chosen ? null : TaskParent(id: task.id, title: task.title),
    ));
    widget.onBack();
  }

  void _edit(CapturedTask task) {
    _title.text = task.title;
    setState(() => _editing = task.id);
  }

  void _stopEditing() {
    setState(() => _editing = null);
    widget.onBack();
  }

  void _saveTitle(CapturedTask task) {
    if (_controller.isStoring) return;
    _controller.renameTask(task, _title.text);
    _stopEditing();
  }

  void _move(String id, FlowPlace? wanted) {
    final place = allowedPlace(flowTree, id, wanted);
    final task = _controller.tasks.where((t) => t.id == id).firstOrNull;
    if (place == null || task == null || _controller.isStoring) return;
    HapticFeedback.lightImpact();
    _controller.moveTask(task, place);
  }

  Future<void> _remove(CapturedTask task, int inside) async {
    if (inside > 0) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Eliminare la task?'),
          content: Text(inside == 1
              ? 'Verrà eliminata anche quella che contiene.'
              : 'Verranno eliminate anche le $inside che contiene.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annulla'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Elimina'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (sure != true) return widget.onBack();
    }
    await _controller.removeTask(task);
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQueryData.fromView(View.of(context));
    final free = screen.size.height - screen.viewInsets.bottom - screen.viewPadding.vertical;
    final rows = _controller.taskRows;
    final titles = {for (final task in _controller.tasks) task.id: task.title};
    final open = _controller.openTasks;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(Icons.task_alt_rounded, color: _color, size: 16),
            const SizedBox(width: 6),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  '${rows.length} salvat${rows.length == 1 ? 'a' : 'e'}'
                  ' in ${_controller.tasksList?.title ?? 'Task'}',
                  key: const Key('task_chain_title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            if (open != null)
              TextButton(
                onPressed: open,
                child: const Text('Apri', style: TextStyle(color: Colors.white70)),
              ),
            if (widget.onDone case final done?)
              TextButton.icon(
                key: const Key('task_chain_done'),
                onPressed: done,
                icon: Icon(Icons.check_rounded, color: _color, size: 16),
                label: const Text(
                  'Fatto',
                  style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold),
                ),
              ),
          ],
        ),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: (free * 0.35).clamp(96.0, 420.0)),
          // A drag the system cancels never gets here, so it moves nothing
          child: DragTarget<DraggedFlowRow>(
            key: flowAreaKey,
            onAcceptWithDetails: (details) => _move(details.data.id, dropPlace.value),
            builder: (context, _, __) => SingleChildScrollView(
              key: const Key('task_chain'),
              controller: _scroll,
              // Not lazy: a card scrolled away while dragged must stay alive
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (rows.length > 1)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 6),
                      child: Text(
                        'Tieni premuta una task per spostarla',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54, fontSize: 11),
                      ),
                    ),
                  for (final (i, row) in rows.indexed)
                    _buildRow(row, titles[row.task.parentId], isLast: i == rows.length - 1),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  double _indentOf(int depth) => _indent * math.min(depth, _maxIndentedDepth);

  Widget _buildRow(
    ({CapturedTask task, int depth, int inside}) row,
    String? parentTitle, {
    required bool isLast,
  }) {
    final (:task, :depth, :inside) = row;
    final dragged = draggedId;
    final moving = dragged != null && flowTree.subtreeOf(dragged).contains(task.id);
    final place = dropPlace.value;
    final lineHere = place != null &&
        !place.inside &&
        (place.lineBeforeId == task.id || place.lineBeforeId == null && isLast);
    final line = FlowDropLine(color: _color);
    return Stack(
      key: ValueKey('task_${task.id}'),
      clipBehavior: Clip.none,
      children: [
        Opacity(
          opacity: moving ? 0.35 : 1,
          child: Padding(
            padding: EdgeInsets.only(left: _indentOf(depth), bottom: 6),
            child: LongPressDraggable<DraggedFlowRow>(
              data: DraggedFlowRow(task.id),
              delay: const Duration(milliseconds: 300),
              // One at a time, and never while something is being written
              maxSimultaneousDrags: _controller.isStoring ||
                      _controller.tasks.length < 2 ||
                      _editing == task.id ||
                      (dragged != null && dragged != task.id)
                  ? 0
                  : 1,
              dragAnchorStrategy: pointerDragAnchorStrategy,
              feedback: FlowDragFeedback(
                title: inside == 0 ? task.title : '${task.title}  (+$inside)',
                color: _color,
                place: dropPlace,
                describe: _describe,
              ),
              onDragStarted: () => flowDragStarted(task.id),
              onDragUpdate: flowDragUpdate,
              onDragEnd: (_) => flowDragEnd(),
              child: Semantics(
                container: true,
                customSemanticsActions: flowMoveActions(
                  task.id,
                  (place) => _move(task.id, place),
                  insidePrevious: 'Sposta dentro la task precedente',
                ),
                child: KeyedSubtree(
                  key: flowRowKeys.putIfAbsent(task.id, GlobalKey.new),
                  child: _buildCard(task, parentTitle, inside),
                ),
              ),
            ),
          ),
        ),
        if (lineHere)
          Positioned(
            top: place.lineBeforeId == null ? null : -5,
            bottom: place.lineBeforeId == null ? 1 : null,
            left: _indentOf(place.depth),
            right: 0,
            child: line,
          ),
      ],
    );
  }

  String _describe(FlowPlace place) {
    final parent = _controller.tasks.where((t) => t.id == place.parentId).firstOrNull;
    return parent == null ? 'Fuori dalle altre' : 'Dentro "${parent.title}"';
  }

  Widget _buildCard(CapturedTask task, String? parentTitle, int inside) {
    final isParent = _controller.entity.task.parent?.id == task.id;
    final editing = _editing == task.id;
    final lit = isParent || (dropPlace.value?.parentId == task.id && draggedId != null);
    final about = [
      if (task.due case final due?) TaskChips.dayLabel(due),
      if (task.priority case final priority?) 'Priorità ${priority.label.toLowerCase()}',
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        color: Color.alphaBlend(_color.withOpacity(lit ? 0.16 : 0), const Color(0xFF141418)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: lit ? _color : Colors.white12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (parentTitle != null) ...[
                Icon(Icons.subdirectory_arrow_right_rounded, color: _color, size: 14),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: editing
                    ? TextField(
                        key: const Key('task_title_field'),
                        controller: _title,
                        autofocus: true,
                        textInputAction: TextInputAction.done,
                        onEditingComplete: () {},
                        onSubmitted: (_) => _saveTitle(task),
                        style: const TextStyle(color: Colors.white, fontSize: 13.5),
                        decoration: const InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      )
                    : Tooltip(
                        message: 'Modifica ${task.title}',
                        excludeFromSemantics: true,
                        // A long press moves the card
                        triggerMode: TooltipTriggerMode.manual,
                        child: Semantics(
                          button: true,
                          label:
                              '${task.title}${parentTitle == null ? '' : ', dentro $parentTitle'}. '
                              'Tocca per modificare',
                          excludeSemantics: true,
                          onTap: () => _edit(task),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _controller.isStoring ? null : () => _edit(task),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(0, 8, 12, 4),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      task.title,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13.5,
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.edit_outlined,
                                    size: 13,
                                    color: Colors.white38,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
              if (editing) ...[
                _action(Icons.close_rounded, 'Annulla', _stopEditing),
                _action(Icons.check_rounded, 'Salva il titolo', () => _saveTitle(task)),
              ],
            ],
          ),
          if (!editing)
            Row(
              children: [
                Expanded(
                  child: Text(
                    about,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                ),
                Semantics(
                  button: true,
                  selected: isParent,
                  label: isParent
                      ? 'Aggiungi fuori da ${task.title}'
                      : 'Aggiungi dentro ${task.title}',
                  excludeSemantics: true,
                  onTap: () => _toggleParent(task),
                  child: InkWell(
                    key: ValueKey('add_inside_${task.id}'),
                    onTap: _controller.isStoring ? null : () => _toggleParent(task),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 36),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isParent
                                ? Icons.check_circle_rounded
                                : Icons.subdirectory_arrow_right_rounded,
                            size: 14,
                            color: _color,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            isParent ? 'Selezionata' : 'Aggiungi dentro',
                            style: TextStyle(
                              color: _color,
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                _action(
                  Icons.delete_outline_rounded,
                  'Elimina ${task.title}',
                  () => _remove(task, inside),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _action(IconData icon, String tooltip, VoidCallback onPressed) => IconButton(
        onPressed: _controller.isStoring ? null : onPressed,
        tooltip: tooltip,
        icon: Icon(icon, size: 16, color: Colors.white54),
        constraints: const BoxConstraints(minWidth: 40, minHeight: 36),
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
      );
}
