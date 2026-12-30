import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/features/life_os/domain/capture/capture_reader.dart';
import 'package:solducci/features/life_os/presentation/widgets/symbol_input.dart';
import 'package:solducci/features/life_os/domain/services/seed_capture_service.dart';
import 'package:solducci/features/life_os/data/repositories/task_service_entity_tasks.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/project_hierarchy_service.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_action_dialogs.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/theme/app_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Interactive Hierarchical Folder View for a Project entity.
/// Displays multi-level nested structures with folding/unfolding chevrons,
/// indentation indicators, leaf inspection, and inline child creation.
class ProjectFolderView extends StatefulWidget {
  final LifeEntity rootProject;
  final ProjectHierarchyService? hierarchyService;
  final LifeEntityRepository? entityRepository;
  final EntityRelationRepository? relationRepository;
  final void Function(LifeEntity entity)? onEntitySelected;
  final double topInset;
  final double bottomInset;

  const ProjectFolderView({
    super.key,
    required this.rootProject,
    this.hierarchyService,
    this.entityRepository,
    this.relationRepository,
    this.onEntitySelected,
    this.topInset = 8,
    this.bottomInset = 96,
  });

  @override
  State<ProjectFolderView> createState() => _ProjectFolderViewState();
}

class _ProjectFolderViewState extends State<ProjectFolderView> {
  late final ProjectHierarchyService _hierarchyService;
  late final LifeEntityRepository _entityRepo;
  late final EntityRelationRepository _relationRepo;

  List<ProjectHierarchyNode> _tree = [];
  final Set<String> _collapsedNodeIds = {};
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _hierarchyService = widget.hierarchyService ?? getIt<ProjectHierarchyService>();
    _entityRepo = widget.entityRepository ?? getIt<LifeEntityRepository>();
    _relationRepo = widget.relationRepository ?? getIt<EntityRelationRepository>();
    _loadTree();
  }

  Future<void> _loadTree() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final nodes = await _hierarchyService.buildHierarchyTree(widget.rootProject.id);
      if (mounted) {
        setState(() {
          _tree = nodes;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Errore durante il caricamento della gerarchia: $e';
        });
      }
    }
  }

  void _toggleCollapse(String nodeId) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_collapsedNodeIds.contains(nodeId)) {
        _collapsedNodeIds.remove(nodeId);
      } else {
        _collapsedNodeIds.add(nodeId);
      }
    });
  }

  Future<void> _showAddChildDialog(String parentId, String parentTitle) async {
    bool linkExistingMode = false;
    String searchQuery = '';
    List<LifeEntity> existingCandidates = [];
    bool loadingCandidates = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            Future<void> loadCandidatesIfNeeded() async {
              if (existingCandidates.isNotEmpty || loadingCandidates) return;
              setSheetState(() => loadingCandidates = true);
              try {
                final all = await _entityRepo.getEntities(
                  groupId: widget.rootProject.groupId,
                  isPersonal: widget.rootProject.isPersonal,
                );
                final existingChildIds = <String>{
                  parentId,
                  widget.rootProject.id,
                  ..._tree.map((n) => n.entity.id),
                };
                setSheetState(() {
                  existingCandidates = all
                      .where((e) => e.isActive && !existingChildIds.contains(e.id))
                      .toList()
                    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
                  loadingCandidates = false;
                });
              } catch (_) {
                setSheetState(() => loadingCandidates = false);
              }
            }

            final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
            final filteredCandidates = existingCandidates.where((e) {
              if (searchQuery.isEmpty) return true;
              return e.title.toLowerCase().contains(searchQuery.toLowerCase());
            }).toList();

            return Container(
              padding: EdgeInsets.fromLTRB(20, 14, 20, 22 + bottomInset),
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
              decoration: const BoxDecoration(
                color: Color(0xFF18181B),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(top: BorderSide(color: Colors.white12)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: AppTheme.primary.withOpacity(0.16),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.create_new_folder_outlined,
                              color: AppTheme.primary, size: 18),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Aggiungi elemento',
                                style: TextStyle(
                                    color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                              ),
                              Text(
                                'Dentro "$parentTitle"',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white54, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Mode switcher: Crea nuovo vs Collega esistente
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: const Color(0xFF222228),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: () => setSheetState(() => linkExistingMode = false),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                decoration: BoxDecoration(
                                  color: !linkExistingMode
                                      ? AppTheme.primary.withOpacity(0.22)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Text(
                                  'Crea nuovo',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: !linkExistingMode ? Colors.white : Colors.white54,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: GestureDetector(
                              onTap: () {
                                setSheetState(() => linkExistingMode = true);
                                loadCandidatesIfNeeded();
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                decoration: BoxDecoration(
                                  color: linkExistingMode
                                      ? AppTheme.primary.withOpacity(0.22)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Text(
                                  'Collega esistente',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: linkExistingMode ? Colors.white : Colors.white54,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Kept while looking among the existing ones
                    Visibility(
                      visible: !linkExistingMode,
                      maintainState: true,
                      child: _NewChildForm(
                        parentTitle: parentTitle,
                        source: SymbolSource.of(
                          _entityRepo,
                          _relationRepo,
                          groupId: widget.rootProject.groupId,
                        ),
                        onCreate: (title, note, role) =>
                            _createChildUnder(parentId, title, note: note, role: role),
                        onDone: () => Navigator.pop(sheetCtx),
                      ),
                    ),
                    if (linkExistingMode) ...[
                      TextField(
                        autofocus: true,
                        style: const TextStyle(color: Colors.white, fontSize: 14),
                        decoration: InputDecoration(
                          hintText: 'Cerca seme o entità esistente...',
                          hintStyle: const TextStyle(color: Colors.white30, fontSize: 13),
                          prefixIcon: const Icon(Icons.search_rounded, color: Colors.white38, size: 18),
                          filled: true,
                          fillColor: const Color(0xFF27272A),
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        onChanged: (v) => setSheetState(() => searchQuery = v.trim()),
                      ),
                      const SizedBox(height: 10),
                      if (loadingCandidates)
                        const Padding(
                          padding: EdgeInsets.all(20),
                          child: Center(child: CircularProgressIndicator(color: AppTheme.primary)),
                        )
                      else if (filteredCandidates.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(20),
                          child: Text(
                            'Nessuna entità disponibile da collegare.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white38, fontSize: 13),
                          ),
                        )
                      else
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 240),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: filteredCandidates.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 6),
                            itemBuilder: (_, idx) {
                              final candidate = filteredCandidates[idx];
                              final color = LifeOsRoleStyle.roleColor(candidate.semanticRole);
                              return InkWell(
                                onTap: () async {
                                  Navigator.pop(sheetCtx);
                                  await _linkExistingChildUnder(parentId, candidate);
                                },
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF222228),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: Colors.white.withOpacity(0.06)),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(LifeOsRoleStyle.roleIcon(candidate.semanticRole),
                                          size: 15, color: color),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          candidate.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                      const Icon(Icons.add_link_rounded,
                                          size: 16, color: AppTheme.primary),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _linkExistingChildUnder(String parentId, LifeEntity candidate) async {
    String userId = 'local-user';
    try {
      final currentId = Supabase.instance.client.auth.currentUser?.id;
      if (currentId != null) userId = currentId;
    } catch (_) {}

    final targetParent = parentId == widget.rootProject.id
        ? widget.rootProject
        : (await _entityRepo.getEntityById(parentId)) ?? widget.rootProject;

    final result = await _hierarchyService.reparentNodeWithBlockSync(
      dragged: candidate,
      targetParent: targetParent,
      userId: userId,
    );
    if (!mounted) return;
    if (!result.success) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.errorMessage ?? 'Impossibile collegare il nodo.'),
          backgroundColor: AppTheme.error,
        ),
      );
      return;
    }
    await _loadTree();
  }

  /// Creates a child from [title] and then writes its [note], if any. Safe to
  /// repeat with the same submissions.
  Future<bool> _createChildUnder(
    String parentId,
    SeedSubmission title, {
    required SymbolInput note,
    required SemanticRole role,
  }) async {
    String userId = 'local-user';
    try {
      final currentId = Supabase.instance.client.auth.currentUser?.id;
      if (currentId != null) userId = currentId;
    } catch (_) {}

    final service = SeedCaptureService(
      entityRepository: _entityRepo,
      relationRepository: _relationRepo,
      taskGateway: TaskServiceEntityTasks.registered,
    );
    bool isStored(SeedCaptureResult r) => r.isDone && r.failedMentions.isEmpty;
    final result = await service.capture(
      SeedDraft(
        seedId: title.seedId,
        userId: userId,
        groupId: widget.rootProject.groupId,
        title: title.text,
        mentions: title.mentions,
        role: role,
        parentId: parentId,
      ),
      isRetry: title.isRetry,
    );
    result.throwIfRefused();
    final child = result.seed;
    if (child == null || !isStored(result)) return false;
    // Without a title it was added to an entity that has its own description
    if (!note.isUnchanged && result.appendedTo == null) {
      final written = await note.send((submission) async => isStored(await service.capture(
            submission.draftInto(child, userId: userId),
            isRetry: submission.isRetry,
          )));
      if (!written) return false;
    }
    if (mounted) await _loadTree();
    return true;
  }

  Future<void> _handleRemoveNode(LifeEntity nodeEntity) async {
    final choice = await showDeleteBlockDialog(
      context,
      blockPreview: nodeEntity.title,
      linkedChild: nodeEntity,
    );
    if (choice == BlockDeleteChoice.cancel) return;

    try {
      if (choice == BlockDeleteChoice.unlinkOnly) {
        final rels = await _relationRepo.getRelationsForSource(nodeEntity.id);
        for (final r in rels) {
          if (r.relationType == RelationType.partOf && r.targetType == TargetType.entity) {
            await _relationRepo.deleteRelation(r.id);
          }
        }
      } else if (choice == BlockDeleteChoice.deletePermanently) {
        await _entityRepo.deleteEntity(nodeEntity.id);
      }
      await _loadTree();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Errore: $e'), backgroundColor: AppTheme.error),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: CircularProgressIndicator(color: AppTheme.primary),
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, color: AppTheme.error, size: 32),
              const SizedBox(height: 12),
              Text(_errorMessage!, style: const TextStyle(color: AppTheme.error, fontSize: 13)),
              const SizedBox(height: 12),
              TextButton(onPressed: _loadTree, child: const Text('Ricarica')),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(16, widget.topInset, 16, widget.bottomInset),
      children: [
        // Root Folder Header
        _buildRootHeader(),
        const SizedBox(height: 8),

        // Children Tree
        if (_tree.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: const Color(0xFF18181B),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withOpacity(0.06)),
            ),
            child: Column(
              children: [
                const Icon(Icons.folder_open_rounded, color: Colors.white24, size: 40),
                const SizedBox(height: 12),
                const Text(
                  'Nessun elemento collegato',
                  style: TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Aggiungi sotto-idee o collezioni per strutturare il progetto.',
                  style: TextStyle(color: Colors.white38, fontSize: 12),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Aggiungi Primo Elemento'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.primary,
                    side: const BorderSide(color: AppTheme.primary),
                  ),
                  onPressed: () => _showAddChildDialog(widget.rootProject.id, widget.rootProject.title),
                ),
              ],
            ),
          )
        else ...[
          for (final node in _tree) _buildHierarchyNodeTile(node),
          const SizedBox(height: 12),
          // Add button at root level
          InkWell(
            onTap: () => _showAddChildDialog(widget.rootProject.id, widget.rootProject.title),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white.withOpacity(0.08), style: BorderStyle.solid),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_rounded, color: AppTheme.primary, size: 18),
                  SizedBox(width: 8),
                  Text(
                    'Aggiungi elemento alla radice',
                    style: TextStyle(color: AppTheme.primary, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRootHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF1F1F23),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.primary.withOpacity(0.2)),
      ),
      child: Row(
        children: [
          const Icon(Icons.folder_special_rounded, color: AppTheme.primary, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.rootProject.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                Text(
                  'Radice Progetto · ${_tree.length} rami principali',
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHierarchyNodeTile(ProjectHierarchyNode node) {
    final hasChildren = node.children.isNotEmpty;
    final isCollapsed = _collapsedNodeIds.contains(node.entity.id);
    final indent = (node.depthLevel - 1) * 20.0;

    return Padding(
      padding: EdgeInsets.only(left: indent, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFF18181B),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white.withOpacity(0.05)),
            ),
            child: InkWell(
              onTap: () {
                if (widget.onEntitySelected != null) {
                  widget.onEntitySelected!(node.entity);
                } else {
                  context.push('/life_os/entity/${node.entity.id}');
                }
              },
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  children: [
                    // Expand/collapse chevron
                    if (hasChildren)
                      GestureDetector(
                        onTap: () => _toggleCollapse(node.entity.id),
                        child: AnimatedRotation(
                          turns: isCollapsed ? 0.0 : 0.25,
                          duration: const Duration(milliseconds: 180),
                          child: const Icon(Icons.chevron_right_rounded, color: Colors.white54, size: 18),
                        ),
                      )
                    else
                      const SizedBox(width: 18),
                    const SizedBox(width: 6),

                    // Icon based on semantic role or children
                    Icon(
                      hasChildren ? Icons.folder_rounded : _getRoleIcon(node.entity.semanticRole),
                      color: hasChildren ? AppTheme.primary : Colors.white70,
                      size: 18,
                    ),
                    const SizedBox(width: 8),

                    // Title
                    Expanded(
                      child: Text(
                        node.entity.title,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: hasChildren ? FontWeight.w600 : FontWeight.normal,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),

                    // Descendant count badge if folder
                    if (hasChildren) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF27272A),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${node.totalDescendantCount}',
                          style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],

                    // Inline add sub-element button
                    IconButton(
                      icon: const Icon(Icons.add_rounded, size: 16, color: Colors.white38),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      tooltip: 'Aggiungi sotto-elemento',
                      onPressed: () => _showAddChildDialog(node.entity.id, node.entity.title),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 16, color: Colors.white30),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      tooltip: 'Rimuovi o scollega',
                      onPressed: () => _handleRemoveNode(node.entity),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Render children recursively if not collapsed
          if (hasChildren && !isCollapsed) ...[
            const SizedBox(height: 4),
            for (final childNode in node.children)
              _buildHierarchyNodeTile(childNode),
          ],
        ],
      ),
    );
  }

  IconData _getRoleIcon(SemanticRole role) {
    switch (role) {
      case SemanticRole.seed:
        return Icons.eco_outlined;
      case SemanticRole.idea:
        return Icons.lightbulb_outline_rounded;
      case SemanticRole.project:
        return Icons.account_tree_outlined;
      case SemanticRole.practice:
        return Icons.repeat_rounded;
      case SemanticRole.concept:
        return Icons.hub_outlined;
      case SemanticRole.entity:
        return Icons.category_rounded;
      case SemanticRole.collection:
        return Icons.folder_special_rounded;
    }
  }
}

/// The new element of a folder: its nature, its name and a note, both with the
/// capture symbols. It stays open until everything is stored.
class _NewChildForm extends StatefulWidget {
  final String parentTitle;
  final SymbolSource source;
  final Future<bool> Function(SeedSubmission title, SymbolInput note, SemanticRole role) onCreate;
  final VoidCallback onDone;

  const _NewChildForm({
    required this.parentTitle,
    required this.source,
    required this.onCreate,
    required this.onDone,
  });

  @override
  State<_NewChildForm> createState() => _NewChildFormState();
}

class _NewChildFormState extends State<_NewChildForm> {
  late final _title = SymbolInput.create(widget.source);
  late final _note = SymbolInput.edit(widget.source, CaptureField.description, '');
  bool _failed = false;

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_title.isEmpty || _title.isBusy) return;
    setState(() => _failed = false);
    final done = await _title.send((title) => widget.onCreate(title, _note, _title.role));
    if (!mounted) return;
    if (done) {
      widget.onDone();
    } else {
      setState(() => _failed = !_title.needsUser && !_note.needsUser);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Nature selector chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: SemanticRole.values.map((role) {
              final isSel = _title.role == role;
              final color = LifeOsRoleStyle.roleColor(role);
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  avatar: Icon(
                    LifeOsRoleStyle.roleIcon(role),
                    size: 14,
                    color: isSel ? Colors.white : color,
                  ),
                  label: Text(LifeOsRoleStyle.roleLabel(role)),
                  selected: isSel,
                  selectedColor: color.withOpacity(0.32),
                  backgroundColor: const Color(0xFF222228),
                  labelStyle: TextStyle(
                    color: isSel ? Colors.white : Colors.white70,
                    fontSize: 12,
                    fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                  ),
                  side: BorderSide(
                    color: isSel ? color : Colors.white.withOpacity(0.08),
                  ),
                  onSelected: (_) => setState(() => _title.role = role),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 12),
        SymbolField(
          input: _title,
          parentName: widget.parentTitle,
          autofocus: true,
          minLines: 1,
          maxLines: 4,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.next,
          style: const TextStyle(color: Colors.white, fontSize: 15),
          onSubmitted: (_) => _note.focus.requestFocus(),
          decoration: InputDecoration(
            hintText: 'Titolo del nuovo elemento...',
            hintStyle: const TextStyle(color: Colors.white30),
            filled: true,
            fillColor: const Color(0xFF27272A),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 10),
        SymbolField(
          input: _note,
          targetName: 'questo elemento',
          minLines: 2,
          maxLines: 4,
          style: const TextStyle(color: Colors.white70, fontSize: 13),
          decoration: InputDecoration(
            hintText: 'Nota o contesto iniziale (opzionale)...',
            hintStyle: const TextStyle(color: Colors.white24, fontSize: 12.5),
            filled: true,
            fillColor: const Color(0xFF222228),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        if (_failed)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Non salvato del tutto. Il testo è ancora qui: riprova.',
              style: TextStyle(color: AppTheme.error, fontSize: 12.5),
            ),
          ),
        const SizedBox(height: 14),
        ElevatedButton.icon(
          icon: const Icon(Icons.add_rounded, size: 18),
          label: Text(
            'Aggiungi ${LifeOsRoleStyle.roleLabel(_title.role)}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 13),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: _create,
        ),
      ],
    );
  }
}
