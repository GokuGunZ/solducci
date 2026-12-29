import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_cubit.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_state.dart';
import 'package:solducci/features/life_os/presentation/widgets/meta_entity_access_row.dart';

enum _QuestionFilter { open, answered, all }

/// The page of one MetaEntità of an entity: its questions, decisions, tasks
/// or sources. Questions can be filtered (open / answered) and answered in
/// place; blocks can also be read across the whole subtree.
class MetaEntityView extends StatefulWidget {
  final MetaEntityKind kind;

  const MetaEntityView({super.key, required this.kind});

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
  final _input = TextEditingController();
  _QuestionFilter _filter = _QuestionFilter.open;
  bool _subtree = false;
  List<LifeEntity>? _subtreeEntities;
  bool _loadingSubtree = false;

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
    final entities = await context.read<EntityVitrineCubit>().loadSubtree();
    if (!mounted) return;
    setState(() {
      _subtreeEntities = entities;
      _loadingSubtree = false;
    });
  }

  Future<void> _submit() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    final cubit = context.read<EntityVitrineCubit>();
    final ok = kind == MetaEntityKind.tasks
        ? await cubit.addTask(text)
        : await cubit.addTypedBlock(kind.blockKind!, text);
    if (ok) {
      _input.clear();
      _subtreeEntities = null;
      if (_subtree) _toggleSubtree(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<EntityVitrineCubit, EntityVitrineState>(
      builder: (context, state) {
        final entity = state.entity;
        return Scaffold(
          backgroundColor: const Color(0xFF09090B),
          appBar: AppBar(
            backgroundColor: const Color(0xFF141418),
            foregroundColor: Colors.white,
            title: Text('${kind.label} · ${entity?.title ?? ''}', overflow: TextOverflow.ellipsis),
          ),
          body: entity == null
              ? const SizedBox.shrink()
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
          if (kind != MetaEntityKind.tasks)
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
    if (kind == MetaEntityKind.tasks) return _buildTasks(context, state);
    if (_subtree && _loadingSubtree) {
      return const Center(child: CircularProgressIndicator());
    }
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
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) => _buildBlockItem(context, items[i], items[i].owner.id == entity.id),
    );
  }

  Widget _buildBlockItem(BuildContext context, OwnedBlock item, bool isOwn) {
    final block = item.block;
    final cubit = context.read<EntityVitrineCubit>();
    final answered = block.isQuestion && !block.isOpenQuestion;
    return Container(
      key: Key('meta_item_${block.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: answered ? 0.04 : 0.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isOwn)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(item.owner.title, style: const TextStyle(color: Colors.white38, fontSize: 11)),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(kind.symbol, style: TextStyle(color: color, fontWeight: FontWeight.bold)),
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
              padding: const EdgeInsets.only(left: 18, top: 6),
              child: Text('→ ${block.answer}', style: const TextStyle(color: Colors.white70, fontSize: 13)),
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

  Future<void> _answer(BuildContext context, EntityVitrineCubit cubit, EntityBlock block) async {
    final controller = TextEditingController(text: block.answer ?? '');
    final answer = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF18181B),
        title: Text(block.content, style: const TextStyle(color: Colors.white, fontSize: 15)),
        content: TextField(
          key: const Key('answer_field'),
          controller: controller,
          autofocus: true,
          maxLines: null,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Risposta (vuota = riapre la domanda)',
            hintStyle: TextStyle(color: Colors.white38),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annulla')),
          TextButton(
            key: const Key('answer_save'),
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Salva'),
          ),
        ],
      ),
    );
    if (answer != null) await cubit.answerQuestion(block.id, answer);
  }

  Widget _buildTasks(BuildContext context, EntityVitrineState state) {
    final cubit = context.read<EntityVitrineCubit>();
    if (!cubit.supportsTasks) {
      return const Center(
        child: Text('Task non disponibili qui.', style: TextStyle(color: Colors.white38)),
      );
    }
    if (state.tasks.isEmpty) {
      return const Center(child: Text('Niente qui.', style: TextStyle(color: Colors.white38)));
    }
    final tasks = [...state.tasks]..sort((a, b) => (a.isDone ? 1 : 0).compareTo(b.isDone ? 1 : 0));
    return ListView(
      padding: const EdgeInsets.all(8),
      children: [
        for (final t in tasks)
          CheckboxListTile(
            key: Key('task_${t.id}'),
            value: t.isDone,
            onChanged: (v) => cubit.setTaskDone(t.id, v ?? false),
            title: Text(
              t.title,
              style: TextStyle(
                color: t.isDone ? Colors.white38 : Colors.white,
                decoration: t.isDone ? TextDecoration.lineThrough : null,
              ),
            ),
            controlAffinity: ListTileControlAffinity.leading,
          ),
      ],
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
          children: [
            Text(kind.symbol, style: TextStyle(color: color, fontWeight: FontWeight.bold)),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const Key('meta_composer'),
                controller: _input,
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
