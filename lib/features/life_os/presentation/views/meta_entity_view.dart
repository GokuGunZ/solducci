import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_cubit.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_state.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/features/life_os/presentation/widgets/meta_entity_access_row.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_dialog.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_input.dart';

enum _QuestionFilter { open, answered, all }

/// The page of one MetaEntità of an entity: its questions, decisions, tasks
/// or sources. Questions can be filtered (open / answered) and answered in
/// place; blocks can also be read across the whole subtree.
class MetaEntityView extends StatefulWidget {
  final MetaEntityKind kind;

  /// The item to bring into view and mark, when coming from it.
  final String? highlightId;

  /// Shows a button to the entity itself, when the page is opened without it.
  final VoidCallback? onOpenEntity;

  const MetaEntityView({super.key, required this.kind, this.highlightId, this.onOpenEntity});

  /// Opens the page sharing the vitrine's cubit.
  static Future<void> open(BuildContext context, MetaEntityKind kind) {
    final cubit = context.read<EntityVitrineCubit>();
    return Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => BlocProvider.value(value: cubit, child: MetaEntityView(kind: kind)),
    ));
  }

  @override
  State<MetaEntityView> createState() => _MetaEntityViewState();
}

class _MetaEntityViewState extends State<MetaEntityView> {
  /// A line without a symbol is what the page is about.
  late final SymbolInput _input = SymbolInput.add(
    context.read<EntityVitrineCubit>().symbolSource,
    lineKind: switch (widget.kind) {
      MetaEntityKind.questions => CaptureLineKind.question,
      MetaEntityKind.decisions => CaptureLineKind.decision,
      MetaEntityKind.tasks => CaptureLineKind.task,
      MetaEntityKind.sources => CaptureLineKind.source,
    },
  );
  _QuestionFilter _filter = _QuestionFilter.open;
  bool _subtree = false;
  List<LifeEntity>? _subtreeEntities;
  Map<String, List<EntityTaskItem>> _subtreeTasks = const {};
  bool _loadingSubtree = false;
  bool _subtreeFailed = false;

  final _highlightKey = GlobalKey();
  bool _highlightShown = false;

  static const _answerColor = Color(0xFF10B981);

  MetaEntityKind get kind => widget.kind;
  Color get color => MetaEntityStyle.color(kind);

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _toggleSubtree(bool value) async {
    setState(() => _subtree = value);
    if (!value || _subtreeEntities != null) return;
    setState(() => _loadingSubtree = true);
    final cubit = context.read<EntityVitrineCubit>();
    final entities = await cubit.loadSubtree();
    if (kind == MetaEntityKind.tasks) await _loadSubtreeTasks(cubit, entities);
    if (!mounted) return;
    setState(() {
      _subtreeEntities = entities;
      _loadingSubtree = false;
    });
  }

  Future<void> _loadSubtreeTasks(EntityVitrineCubit cubit, List<LifeEntity> entities) async {
    try {
      _subtreeTasks = await cubit.loadTasksOf(entities.where((e) => e.id != cubit.entityId));
      _subtreeFailed = false;
    } catch (_) {
      _subtreeFailed = true;
    }
  }

  Future<void> _setTaskDone(EntityVitrineCubit cubit, EntityTaskItem task, bool done, bool isOwn) async {
    await cubit.setTaskDone(task.id, done);
    if (isOwn) return;
    await _loadSubtreeTasks(cubit, _subtreeEntities ?? const []);
    if (mounted) setState(() {});
  }

  /// Once the page has its items, scrolls to the one asked for.
  void _showHighlight(EntityVitrineState state) {
    final id = widget.highlightId;
    final entity = state.entity;
    if (id == null || _highlightShown || entity == null) return;
    if (state.status != VitrineStatus.success) return;
    _highlightShown = true;
    final block = entity.blocks.where((b) => b.id == id).firstOrNull;
    if (block != null && block.isQuestion && !block.isOpenQuestion) _filter = _QuestionFilter.all;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _highlightKey.currentContext;
      if (target == null || !target.mounted) return;
      Scrollable.ensureVisible(target, alignment: 0.3, duration: const Duration(milliseconds: 300));
    });
  }

  bool _isHighlighted(String id) => id == widget.highlightId;

  /// Whose item this is, when it comes from a child or a member.
  Widget _ownerChip(LifeEntity owner) {
    final color = LifeOsRoleStyle.roleColor(owner.semanticRole);
    return Container(
      key: Key('meta_owner_${owner.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LifeOsRoleStyle.roleIcon(owner.semanticRole), size: 12, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              'da ${owner.title}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    if (await _input.send(context.read<EntityVitrineCubit>().write) && mounted) {
      _subtreeEntities = null;
      if (_subtree) _toggleSubtree(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<EntityVitrineCubit, EntityVitrineState>(
      builder: (context, state) {
        final entity = state.entity;
        _showHighlight(state);
        return Scaffold(
          backgroundColor: const Color(0xFF09090B),
          appBar: AppBar(
            backgroundColor: const Color(0xFF141418),
            foregroundColor: Colors.white,
            title: Text('${kind.label} · ${entity?.title ?? ''}', overflow: TextOverflow.ellipsis),
            actions: [
              if (widget.onOpenEntity != null)
                IconButton(
                  key: const Key('meta_open_entity'),
                  tooltip: 'Apri ${entity?.title ?? 'entità'}',
                  icon: const Icon(Icons.open_in_new_rounded, size: 20),
                  onPressed: widget.onOpenEntity,
                ),
            ],
          ),
          body: entity == null
              ? Center(
                  child: state.status == VitrineStatus.failure
                      ? Text(
                          state.errorMessage ?? 'Entità non trovata.',
                          style: const TextStyle(color: Colors.white54),
                        )
                      : const CircularProgressIndicator(),
                )
              : Column(
                  children: [
                    _buildFilters(),
                    if (state.errorMessage != null)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(state.errorMessage!, style: const TextStyle(color: Colors.redAccent)),
                      ),
                    Expanded(child: _buildList(context, state, entity)),
                    _buildComposer(),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildFilters() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (kind == MetaEntityKind.questions)
            for (final f in _QuestionFilter.values)
              ChoiceChip(
                key: Key('question_filter_${f.name}'),
                label: Text(switch (f) {
                  _QuestionFilter.open => 'Aperte',
                  _QuestionFilter.answered => 'Risolte',
                  _QuestionFilter.all => 'Tutte',
                }),
                selected: _filter == f,
                onSelected: (_) => setState(() => _filter = f),
              ),
          FilterChip(
            key: const Key('meta_subtree_toggle'),
            label: const Text('Anche figli e collezioni'),
            selected: _subtree,
            onSelected: _toggleSubtree,
          ),
        ],
      ),
    );
  }

  Widget _buildList(BuildContext context, EntityVitrineState state, LifeEntity entity) {
    if (_subtree && _loadingSubtree) {
      return const Center(child: CircularProgressIndicator());
    }
    if (kind == MetaEntityKind.tasks) return _buildTasks(context, state, entity);
    final entities = _subtree && _subtreeEntities != null
        ? [entity, ..._subtreeEntities!.where((e) => e.id != entity.id)]
        : [entity];
    var items = MetaEntities.collect(entities, kind.blockKind!);
    if (kind == MetaEntityKind.questions) {
      items = items.where((o) => switch (_filter) {
            _QuestionFilter.open => o.block.isOpenQuestion,
            _QuestionFilter.answered => !o.block.isOpenQuestion,
            _QuestionFilter.all => true,
          }).toList();
    }
    if (items.isEmpty) {
      return Center(
        child: Text(
          'Niente qui.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.4)),
        ),
      );
    }
    // Not lazy: the highlighted item must exist to be scrolled to.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final item in items)
            Padding(
              key: _isHighlighted(item.block.id) ? _highlightKey : null,
              padding: const EdgeInsets.only(bottom: 8),
              child: _buildBlockItem(context, item, item.owner.id == entity.id),
            ),
        ],
      ),
    );
  }

  Widget _buildBlockItem(BuildContext context, OwnedBlock item, bool isOwn) {
    final block = item.block;
    final cubit = context.read<EntityVitrineCubit>();
    final answered = block.isQuestion && !block.isOpenQuestion;
    final highlighted = _isHighlighted(block.id);
    return Container(
      key: Key('meta_item_${block.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: highlighted ? 0.22 : (answered ? 0.04 : 0.09)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: color.withValues(alpha: highlighted ? 1 : 0.25),
          width: highlighted ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isOwn)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _ownerChip(item.owner),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SymbolBadge(MetaEntityStyle.symbol(kind)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  block.content,
                  style: TextStyle(
                    color: answered ? Colors.white60 : Colors.white,
                    fontSize: 14,
                  ),
                ),
              ),
              if (isOwn) _menu(context, cubit, block),
            ],
          ),
          if (block.answer != null)
            Padding(
              key: Key('meta_answer_${block.id}'),
              padding: const EdgeInsets.only(left: 18, top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.subdirectory_arrow_right_rounded, size: 18, color: _answerColor),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      block.answer!,
                      style: const TextStyle(color: Colors.white, fontSize: 13.5),
                    ),
                  ),
                ],
              ),
            ),
          if (block.linkedEntityId != null)
            const Padding(
              padding: EdgeInsets.only(left: 18, top: 6),
              child: Text('Diventato un seme figlio', style: TextStyle(color: Colors.white38, fontSize: 11)),
            ),
          if (isOwn && block.isOpenQuestion)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: Key('answer_${block.id}'),
                onPressed: () => _answer(context, cubit, block),
                child: const Text('Rispondi'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _menu(BuildContext context, EntityVitrineCubit cubit, EntityBlock block) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert_rounded, color: Colors.white38, size: 18),
      color: const Color(0xFF1E1E24),
      onSelected: (action) {
        switch (action) {
          case 'answer':
            _answer(context, cubit, block);
          case 'reopen':
            cubit.setQuestionOpen(block.id, true);
          case 'close':
            cubit.setQuestionOpen(block.id, false);
          case 'promote':
            cubit.promoteBlock(block.id);
          case 'text':
            cubit.setBlockKind(block.id, BlockKind.text);
        }
      },
      itemBuilder: (_) => [
        if (block.isQuestion) ...[
          const PopupMenuItem(value: 'answer', child: Text('Rispondi', style: TextStyle(color: Colors.white))),
          if (block.isOpenQuestion)
            const PopupMenuItem(value: 'close', child: Text('Segna risolta', style: TextStyle(color: Colors.white)))
          else
            const PopupMenuItem(value: 'reopen', child: Text('Riapri', style: TextStyle(color: Colors.white))),
        ],
        if (block.linkedEntityId == null && kind != MetaEntityKind.sources)
          const PopupMenuItem(
            value: 'promote',
            child: Text('Fanne un seme figlio', style: TextStyle(color: Colors.white)),
          ),
        const PopupMenuItem(value: 'text', child: Text('Torna testo semplice', style: TextStyle(color: Colors.white))),
      ],
    );
  }

  Future<void> _answer(BuildContext context, EntityVitrineCubit cubit, EntityBlock block) =>
      showDialog<void>(
        context: context,
        builder: (_) => SymbolDialog(
          title: block.content,
          input: () => SymbolInput.edit(
            cubit.symbolSource,
            CaptureField.answer,
            block.answer ?? '',
            blockId: block.id,
          ),
          store: cubit.write,
          targetName: cubit.state.entity?.title ?? '',
          hint: 'Risposta (vuota = riapre la domanda)',
          fieldKey: const Key('answer_field'),
          saveKey: const Key('answer_save'),
        ),
      );

  Widget _buildTasks(BuildContext context, EntityVitrineState state, LifeEntity entity) {
    final cubit = context.read<EntityVitrineCubit>();
    if (!cubit.supportsTasks) {
      return const Center(
        child: Text('Task non disponibili qui.', style: TextStyle(color: Colors.white38)),
      );
    }
    final groups = [
      (owner: entity, tasks: state.tasks),
      if (_subtree)
        for (final e in _subtreeEntities ?? const <LifeEntity>[])
          if (e.id != entity.id) (owner: e, tasks: _subtreeTasks[e.id] ?? const <EntityTaskItem>[]),
    ];
    final failed = _subtree && _subtreeFailed;
    if (!failed && groups.every((g) => g.tasks.isEmpty)) {
      return const Center(child: Text('Niente qui.', style: TextStyle(color: Colors.white38)));
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (failed)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Impossibile leggere i task di figli e collezioni.',
                style: TextStyle(color: Colors.redAccent),
              ),
            ),
          for (final g in groups)
            for (final (:task, :depth) in EntityTaskItem.asTree(g.tasks))
              _buildTask(cubit, g.owner, task, depth, isOwn: g.owner.id == entity.id),
        ],
      ),
    );
  }

  Widget _buildTask(
    EntityVitrineCubit cubit,
    LifeEntity owner,
    EntityTaskItem task,
    int depth, {
    required bool isOwn,
  }) {
    final highlighted = _isHighlighted(task.id);
    return Padding(
      key: highlighted ? _highlightKey : null,
      padding: EdgeInsets.only(left: 24.0 * depth.clamp(0, 5)),
      child: CheckboxListTile(
        key: Key('task_${task.id}'),
        value: task.isDone,
        onChanged: (v) => _setTaskDone(cubit, task, v ?? false, isOwn),
        tileColor: highlighted ? color.withValues(alpha: 0.22) : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: highlighted ? BorderSide(color: color, width: 2) : BorderSide.none,
        ),
        title: Text(
          task.title,
          style: TextStyle(
            color: task.isDone ? Colors.white38 : Colors.white,
            decoration: task.isDone ? TextDecoration.lineThrough : null,
          ),
        ),
        subtitle: isOwn
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Align(alignment: Alignment.centerLeft, child: _ownerChip(owner)),
              ),
        controlAffinity: ListTileControlAffinity.leading,
      ),
    );
  }

  Widget _buildComposer() {
    final canAdd = kind != MetaEntityKind.tasks || context.read<EntityVitrineCubit>().supportsTasks;
    if (!canAdd) return const SizedBox.shrink();
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            SymbolBadge(MetaEntityStyle.symbol(kind)),
            const SizedBox(width: 8),
            Expanded(
              child: SymbolField(
                fieldKey: const Key('meta_composer'),
                input: _input,
                targetName: context.read<EntityVitrineCubit>().state.entity?.title ?? '',
                helpAbove: true,
                minLines: 1,
                maxLines: 4,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.send,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'Nuova ${MetaEntityStyle.singular(kind)}',
                  hintStyle: const TextStyle(color: Colors.white38),
                ),
                onSubmitted: (_) => _submit(),
              ),
            ),
            IconButton(
              key: const Key('meta_composer_send'),
              icon: Icon(Icons.send_rounded, color: color),
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }
}
