import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/features/life_os/domain/capture/capture_refusal.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/data/repositories/task_service_entity_tasks.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_input.dart';
import 'package:solducci/theme/app_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Modal BottomSheet for rapid structured creation of a Project (or other container entity)
/// with immediate nested child thoughts/ideas connected via 'part_of' relations.
class StructuredCaptureSheet extends StatefulWidget {
  final String? initialTitle;

  /// The names already chosen for it.
  final List<SeedMention> initialMentions;

  /// Group that owns the project and its children; null means personal.
  final String? groupId;

  /// Owner of what is created; defaults to the signed-in user.
  final String? userId;
  final LifeEntityRepository? entityRepository;
  final EntityRelationRepository? relationRepository;

  /// Stores the `[ ]` lines; defaults to the tasks of the app.
  final CapturedTaskStore? taskStore;

  const StructuredCaptureSheet({
    super.key,
    this.initialTitle,
    this.initialMentions = const [],
    this.groupId,
    this.userId,
    this.entityRepository,
    this.relationRepository,
    this.taskStore,
  });

  static Future<LifeEntity?> show(
    BuildContext context, {
    String? initialTitle,
    List<SeedMention> initialMentions = const [],
    String? groupId,
    String? userId,
    LifeEntityRepository? entityRepository,
    EntityRelationRepository? relationRepository,
    CapturedTaskStore? taskStore,
  }) {
    return showModalBottomSheet<LifeEntity>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StructuredCaptureSheet(
        initialTitle: initialTitle,
        initialMentions: List.of(initialMentions),
        groupId: groupId,
        userId: userId,
        entityRepository: entityRepository,
        relationRepository: relationRepository,
        taskStore: taskStore,
      ),
    );
  }

  @override
  State<StructuredCaptureSheet> createState() => _StructuredCaptureSheetState();
}

class _StructuredCaptureSheetState extends State<StructuredCaptureSheet> {
  late final LifeEntityRepository _entities =
      widget.entityRepository ?? getIt<LifeEntityRepository>();
  late final EntityRelationRepository _relations =
      widget.relationRepository ?? getIt<EntityRelationRepository>();
  late final SymbolSource _source =
      SymbolSource.of(_entities, _relations, groupId: widget.groupId);
  late final SymbolInput _title;
  late final SymbolInput _subIdea = SymbolInput.create(_source);

  SemanticRole _selectedRole = SemanticRole.project;

  /// Each keeps its identity, as the title does, so that retrying after a
  /// partial failure completes the same project instead of creating a second one.
  final List<SeedSubmission> _subIdeas = [];
  bool _hasAttempted = false;
  bool _isSaving = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _title = SymbolInput.create(_source, initial: widget.initialTitle ?? '');
    _title.mentions.addAll(widget.initialMentions);
  }

  @override
  void dispose() {
    _title.dispose();
    _subIdea.dispose();
    super.dispose();
  }

  Future<void> _addSubIdea() async {
    if (_isSaving) return;
    final added = await _subIdea.send((submission) async {
      // Only the collection it would go in
      if (submission.text.isEmpty) throw const CaptureRefused(CaptureRefusal.noTitle);
      _subIdeas.add(submission);
      return true;
    });
    if (!mounted) return;
    if (added) HapticFeedback.lightImpact();
    setState(() {});
    _subIdea.focus.requestFocus();
  }

  void _removeSubIdea(int index) {
    HapticFeedback.lightImpact();
    setState(() {
      _subIdeas.removeAt(index);
    });
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    if (_title.isEmpty) {
      setState(() => _errorMessage = 'Inserisci un titolo per il progetto.');
      return;
    }

    HapticFeedback.mediumImpact();
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });
    LifeEntity? created;
    final done = await _title.send((submission) async {
      final root = await _store(submission);
      created = root;
      return root != null;
    });
    if (!mounted) return;
    if (done) {
      Navigator.of(context).pop(created);
      return;
    }
    setState(() {
      _isSaving = false;
      _errorMessage = _title.needsUser
          ? null
          : 'Non salvato del tutto: verifica la connessione. È ancora tutto qui, riprova.';
    });
  }

  /// The project with everything in it, or null when something is missing.
  Future<LifeEntity?> _store(SeedSubmission title) async {
    final service = SeedCaptureService(
      entityRepository: _entities,
      relationRepository: _relations,
      taskGateway: widget.taskStore ?? TaskServiceEntityTasks.registered,
    );
    var userId = widget.userId ?? 'local-user';
    if (widget.userId == null) {
      try {
        userId = Supabase.instance.client.auth.currentUser?.id ?? userId;
      } catch (_) {}
    }
    final isRetry = _hasAttempted;
    _hasAttempted = true;
    bool isStored(SeedCaptureResult r) => r.isDone && r.failedMentions.isEmpty;

    final root = await service.capture(
      SeedDraft(
        seedId: title.seedId,
        userId: userId,
        groupId: widget.groupId,
        title: title.text,
        mentions: title.mentions,
        role: _selectedRole,
      ),
      isRetry: isRetry,
    );
    if (root.refusal != null) _hasAttempted = isRetry;
    root.throwIfRefused();
    final project = root.seed;
    if (project == null || !isStored(root)) return null;
    for (final (i, idea) in _subIdeas.indexed) {
      final child = await service.capture(
        SeedDraft(
          seedId: idea.seedId,
          userId: userId,
          groupId: widget.groupId,
          title: idea.text,
          mentions: idea.mentions,
          parentId: project.id,
          parentMetadata: {'order_index': i},
        ),
        isRetry: isRetry,
      );
      if (!isStored(child)) return null;
    }
    return project;
  }

  @override
  Widget build(BuildContext context) {
    _title.role = _selectedRole;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
      decoration: const BoxDecoration(
        color: Color(0xFF18181B),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
          top: BorderSide(color: Colors.white12, width: 1),
        ),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.account_tree_rounded, color: AppTheme.primary, size: 20),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Nuovo Progetto Strutturato',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Role Selection Pills
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildRoleChip(SemanticRole.project, 'Progetto', Icons.account_tree_outlined),
                  const SizedBox(width: 8),
                  _buildRoleChip(SemanticRole.idea, 'Idea', Icons.lightbulb_outline_rounded),
                  const SizedBox(width: 8),
                  _buildRoleChip(SemanticRole.practice, 'Pratica', Icons.repeat_rounded),
                  const SizedBox(width: 8),
                  _buildRoleChip(SemanticRole.concept, 'Concetto', Icons.hub_outlined),
                  const SizedBox(width: 8),
                  _buildRoleChip(SemanticRole.entity, 'Entità', Icons.category_rounded),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Title Input Field
            SymbolField(
              input: _title,
              minLines: 1,
              maxLines: 4,
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.done,
              autofocus: widget.initialTitle == null || widget.initialTitle!.isEmpty,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
              decoration: InputDecoration(
                hintText: 'Titolo del progetto...',
                hintStyle: const TextStyle(color: Colors.white30, fontSize: 16),
                filled: true,
                fillColor: const Color(0xFF27272A),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.white.withOpacity(0.08)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.white.withOpacity(0.08)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppTheme.primary, width: 1.5),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Sub-ideas section label
            const Row(
              children: [
                Icon(Icons.subdirectory_arrow_right_rounded, color: Colors.white54, size: 16),
                SizedBox(width: 6),
                Text(
                  'Sotto-idee o pensieri inclusi (opzionale)',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Inline Sub-Idea Adder
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: SymbolField(
                    input: _subIdea,
                    parentName: 'questo progetto',
                    minLines: 1,
                    maxLines: 4,
                    keyboardType: TextInputType.text,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _addSubIdea(),
                    decoration: InputDecoration(
                      hintText: 'Aggiungi una prima sotto-idea o nota...',
                      hintStyle: const TextStyle(color: Colors.white30, fontSize: 13),
                      filled: true,
                      fillColor: const Color(0xFF202024),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  icon: const Icon(Icons.add_rounded, size: 20),
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFF3F3F46),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _addSubIdea,
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Sub-ideas chips list
            if (_subIdeas.isNotEmpty) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _subIdeas.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final text = entry.value.text;
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF27272A),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.circle, size: 6, color: AppTheme.primary),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            text,
                            style: const TextStyle(color: Colors.white, fontSize: 13),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () => _removeSubIdea(idx),
                          child: const Icon(Icons.close_rounded, size: 14, color: Colors.white54),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
            ],

            if (_errorMessage != null) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  _errorMessage!,
                  style: const TextStyle(color: AppTheme.error, fontSize: 13),
                ),
              ),
            ],

            // Submit Button
            SizedBox(
              height: 48,
              child: ElevatedButton(
                onPressed: _isSaving ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.black,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                      )
                    : Text(
                        _subIdeas.isEmpty
                            ? 'Crea Progetto'
                            : 'Crea Progetto con ${_subIdeas.length} ${_subIdeas.length == 1 ? "elemento" : "elementi"}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoleChip(SemanticRole role, String label, IconData icon) {
    final isSelected = _selectedRole == role;
    return ChoiceChip(
      avatar: Icon(
        icon,
        size: 14,
        color: isSelected ? Colors.black : Colors.white70,
      ),
      label: Text(label),
      selected: isSelected,
      selectedColor: AppTheme.primary,
      backgroundColor: const Color(0xFF27272A),
      labelStyle: TextStyle(
        color: isSelected ? Colors.black : Colors.white70,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12,
      ),
      onSelected: (_) => setState(() => _selectedRole = role),
    );
  }
}
