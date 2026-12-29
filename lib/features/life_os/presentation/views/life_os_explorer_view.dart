import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/project_hierarchy_service.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_action_dialogs.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_entity_tile.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/theme/app_theme.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum ExplorerSortOption {
  newest('Più recenti'),
  oldest('Meno recenti'),
  alphabetical('Alfabetico (A-Z)');

  final String label;
  const ExplorerSortOption(this.label);
}

class LifeOsExplorerView extends StatefulWidget {
  final SemanticRole? initialRole;
  final LifeEntityRepository? entityRepository;
  final EntityRelationRepository? relationRepository;
  final ContextManager? contextManager;

  const LifeOsExplorerView({
    super.key,
    this.initialRole,
    this.entityRepository,
    this.relationRepository,
    this.contextManager,
  });

  @override
  State<LifeOsExplorerView> createState() => _LifeOsExplorerViewState();
}

class _LifeOsExplorerViewState extends State<LifeOsExplorerView> {
  late final LifeEntityRepository _entityRepository;
  late final ContextManager _contextManager = widget.contextManager ?? ContextManager();
  EntityRelationRepository? _relationRepository;

  List<LifeEntity> _entities = [];
  Map<String, String> _childToParentMap = {};
  bool _isLoading = true;
  String? _errorMessage;

  String _searchQuery = '';
  SemanticRole? _selectedRole;
  OperationMode? _selectedMode;
  bool _favoritesOnly = false;
  bool _showArchived = false;
  ExplorerSortOption _sortOption = ExplorerSortOption.newest;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _entityRepository = widget.entityRepository ?? getIt<LifeEntityRepository>();
    _relationRepository = widget.relationRepository ??
        (getIt.isRegistered<EntityRelationRepository>() ? getIt<EntityRelationRepository>() : null);
    _selectedRole = widget.initialRole;
    _contextManager.addListener(_loadEntities);
    _loadEntities();
  }

  @override
  void dispose() {
    _contextManager.removeListener(_loadEntities);
    _searchController.dispose();
    super.dispose();
  }

  String get _currentUserId {
    try {
      return Supabase.instance.client.auth.currentUser?.id ?? 'local-user';
    } catch (_) {
      return 'local-user';
    }
  }

  Future<void> _loadEntities() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final activeContext = _contextManager.currentContext;
      final items = (await _entityRepository.getEntities())
          .where((e) => activeContext.covers(e.groupId))
          .toList();
      final Map<String, String> parentMap = {};
      if (_relationRepository != null && items.isNotEmpty) {
        try {
          final rels = await _relationRepository!.getRelationsForSources(
            items.map((e) => e.id).toList(),
          );
          for (final rel in rels) {
            if (rel.relationType == RelationType.partOf && rel.targetType == TargetType.entity) {
              parentMap.putIfAbsent(rel.sourceId, () => rel.targetId);
            }
          }
        } catch (_) {}
      }

      // The context changed meanwhile: another load is on its way.
      if (activeContext != _contextManager.currentContext) return;
      if (mounted) {
        setState(() {
          _entities = items;
          _childToParentMap = parentMap;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Impossibile caricare le entità: $e';
          _isLoading = false;
        });
      }
    }
  }

  List<LifeEntity> get _filteredEntities {
    return _entities.where((entity) {
      if (_showArchived) {
        if (!entity.isArchived) return false;
      } else {
        if (entity.isArchived) return false;
      }

      if (_favoritesOnly && !entity.isFavorite) {
        return false;
      }

      if (_selectedRole != null && entity.semanticRole != _selectedRole) {
        return false;
      }

      if (_selectedMode != null && entity.currentMode != _selectedMode) {
        return false;
      }

      if (_searchQuery.isNotEmpty) {
        final query = _searchQuery.toLowerCase();
        final titleMatch = entity.title.toLowerCase().contains(query);
        final descMatch = entity.description?.toLowerCase().contains(query) ?? false;
        final blocksMatch = entity.blocks.any((b) => b.content.toLowerCase().contains(query));
        if (!titleMatch && !descMatch && !blocksMatch) {
          return false;
        }
      }

      return true;
    }).toList()
      ..sort((a, b) {
        switch (_sortOption) {
          case ExplorerSortOption.newest:
            return b.createdAt.compareTo(a.createdAt);
          case ExplorerSortOption.oldest:
            return a.createdAt.compareTo(b.createdAt);
          case ExplorerSortOption.alphabetical:
            return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        }
      });
  }

  /// Groups filtered entities into 1-level tiles when browsing without an active text search,
  /// using the exact same visual hierarchy as Semi Recenti.
  List<({LifeEntity root, List<LifeEntity> children, Map<String, int> grandchildCounts})>
      _buildDisplayTiles(List<LifeEntity> filtered) {
    if (_searchQuery.isNotEmpty || _showArchived || _favoritesOnly || _childToParentMap.isEmpty) {
      return filtered
          .map((e) => (root: e, children: const <LifeEntity>[], grandchildCounts: const <String, int>{}))
          .toList();
    }

    final filteredIds = filtered.map((e) => e.id).toSet();
    final Map<String, List<LifeEntity>> directChildren = {};
    final Map<String, int> grandCounts = {};
    final Set<String> nestedIds = {};

    for (final entity in filtered) {
      final parentId = _childToParentMap[entity.id];
      if (parentId == null || !filteredIds.contains(parentId) || parentId == entity.id) {
        continue;
      }
      final grandParentId = _childToParentMap[parentId];
      if (grandParentId != null && filteredIds.contains(grandParentId) && grandParentId != parentId) {
        // Level 2+: count on parent badge
        grandCounts[parentId] = (grandCounts[parentId] ?? 0) + 1;
        nestedIds.add(entity.id);
      } else {
        directChildren.putIfAbsent(parentId, () => []).add(entity);
        nestedIds.add(entity.id);
      }
    }

    final result = <({LifeEntity root, List<LifeEntity> children, Map<String, int> grandchildCounts})>[];
    for (final entity in filtered) {
      if (nestedIds.contains(entity.id)) continue;
      final kids = List<LifeEntity>.from(directChildren[entity.id] ?? const [])
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      final localGrand = <String, int>{};
      for (final kid in kids) {
        final gc = grandCounts[kid.id];
        if (gc != null && gc > 0) localGrand[kid.id] = gc;
      }
      result.add((root: entity, children: kids, grandchildCounts: localGrand));
    }
    return result;
  }

  Future<void> _handleDropNode(LifeEntity dragged, LifeEntity target) async {
    if (_relationRepository == null) return;
    final hierarchyService = ProjectHierarchyService(
      entityRepository: _entityRepository,
      relationRepository: _relationRepository!,
    );
    final result = await hierarchyService.reparentNodeWithBlockSync(
      dragged: dragged,
      targetParent: target,
      userId: _currentUserId,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.success
              ? 'Spostato "${dragged.title}" dentro "${target.title}"'
              : (result.errorMessage ?? 'Impossibile spostare il nodo.'),
        ),
        backgroundColor: result.success ? AppTheme.success : AppTheme.error,
        duration: const Duration(seconds: 2),
      ),
    );
    if (result.success) {
      await _loadEntities();
    }
  }

  Future<void> _toggleFavorite(LifeEntity entity) async {
    HapticFeedback.selectionClick();
    final updated = entity.copyWith(isFavorite: !entity.isFavorite, updatedAt: DateTime.now());
    try {
      await _entityRepository.updateEntity(updated);
      await _loadEntities();
    } catch (_) {}
  }

  Future<void> _toggleArchive(LifeEntity entity) async {
    final nextState = entity.isArchived ? LifecycleState.active : LifecycleState.archived;
    try {
      await _entityRepository.updateEntity(
        entity.copyWith(lifecycleState: nextState, updatedAt: DateTime.now()),
      );
      await _loadEntities();
    } catch (_) {}
  }

  Future<void> _deleteEntity(LifeEntity entity) async {
    final confirmed = await showDeleteEntityConfirmDialog(
      context,
      entityTitle: entity.title,
    );
    if (!confirmed) return;
    try {
      await _entityRepository.deleteEntity(entity.id);
      await _loadEntities();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredEntities;
    final displayTiles = _buildDisplayTiles(filtered);

    return Scaffold(
      backgroundColor: const Color(0xFF09090B),
      appBar: SolducciAppBar(
        showContextSwitcher: false,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Esploratore LifeOS',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 18,
                letterSpacing: -0.3,
              ),
            ),
            Text(
              'Esplora, filtra e trascina semi ed entità',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white70),
            onPressed: _loadEntities,
            tooltip: 'Ricarica',
          ),
        ],
      ),
      body: Column(
        children: [
          // 1. Search Bar & Filters Header
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            decoration: BoxDecoration(
              color: const Color(0xFF141418),
              border: Border(bottom: BorderSide(color: Colors.white.withOpacity(0.06))),
            ),
            child: Column(
              children: [
                // Search Input Field
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E24),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white.withOpacity(0.08)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.search_rounded, color: Colors.white38, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          style: const TextStyle(color: Colors.white, fontSize: 14),
                          decoration: const InputDecoration(
                            hintText: 'Cerca per titolo, contenuto o pensieri...',
                            hintStyle: TextStyle(color: Colors.white38, fontSize: 13),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(vertical: 10),
                          ),
                          onChanged: (val) => setState(() => _searchQuery = val.trim()),
                        ),
                      ),
                      if (_searchQuery.isNotEmpty)
                        GestureDetector(
                          onTap: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                          child: const Icon(Icons.close_rounded, color: Colors.white38, size: 18),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // Role Filter Chips Row
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    children: [
                      _buildRoleFilterChip(label: 'Tutti', role: null),
                      const SizedBox(width: 6),
                      _buildRoleFilterChip(label: 'Semi', role: SemanticRole.seed),
                      const SizedBox(width: 6),
                      _buildRoleFilterChip(label: 'Progetti', role: SemanticRole.project),
                      const SizedBox(width: 6),
                      _buildRoleFilterChip(label: 'Pratiche', role: SemanticRole.practice),
                      const SizedBox(width: 6),
                      _buildRoleFilterChip(label: 'Conoscenza', role: SemanticRole.concept),
                      const SizedBox(width: 6),
                      _buildRoleFilterChip(label: 'Idee', role: SemanticRole.idea),
                      const SizedBox(width: 6),
                      _buildRoleFilterChip(label: 'Entità', role: SemanticRole.entity),
                      const SizedBox(width: 6),
                      _buildToggleFilterChip(
                        label: 'Preferiti',
                        icon: Icons.star_rounded,
                        color: const Color(0xFFF59E0B),
                        isSelected: _favoritesOnly,
                        onTap: () => setState(() => _favoritesOnly = !_favoritesOnly),
                      ),
                      const SizedBox(width: 6),
                      _buildToggleFilterChip(
                        label: 'Archiviati',
                        icon: Icons.archive_outlined,
                        color: Colors.white60,
                        isSelected: _showArchived,
                        onTap: () => setState(() => _showArchived = !_showArchived),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                // Secondary Filter & Sort Row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${filtered.length} ${filtered.length == 1 ? "risultato" : "risultati"}',
                      style: const TextStyle(color: Colors.white54, fontSize: 12, fontWeight: FontWeight.w500),
                    ),
                    DropdownButtonHideUnderline(
                      child: DropdownButton<ExplorerSortOption>(
                        value: _sortOption,
                        dropdownColor: const Color(0xFF1E1E24),
                        icon: const Icon(Icons.sort_rounded, color: Colors.white54, size: 18),
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                        onChanged: (newSort) {
                          if (newSort != null) setState(() => _sortOption = newSort);
                        },
                        items: ExplorerSortOption.values.map((opt) {
                          return DropdownMenuItem(
                            value: opt,
                            child: Text(opt.label),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // 2. Results List (Unified LifeEntityTile + Drag & Drop)
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
                : _errorMessage != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.error_outline_rounded, color: AppTheme.error, size: 36),
                              const SizedBox(height: 12),
                              Text(
                                _errorMessage!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white70, fontSize: 13),
                              ),
                              const SizedBox(height: 14),
                              ElevatedButton(
                                onPressed: _loadEntities,
                                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primary),
                                child: const Text('Riprova', style: TextStyle(color: Colors.white)),
                              ),
                            ],
                          ),
                        ),
                      )
                    : displayTiles.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(32),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _searchQuery.isNotEmpty ? Icons.search_off_rounded : Icons.inbox_outlined,
                                    color: Colors.white24,
                                    size: 48,
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    _searchQuery.isNotEmpty
                                        ? 'Nessun elemento corrisponde a "$_searchQuery"'
                                        : 'Nessuna entità trovata per questa categoria.',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: Colors.white54, fontSize: 14),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _loadEntities,
                            color: AppTheme.primary,
                            backgroundColor: const Color(0xFF18181B),
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                              physics: const AlwaysScrollableScrollPhysics(
                                parent: BouncingScrollPhysics(),
                              ),
                              itemCount: displayTiles.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final tile = displayTiles[index];
                                return LifeEntityTile(
                                  entity: tile.root,
                                  children: tile.children,
                                  grandchildCounts: tile.grandchildCounts,
                                  showModeBadge: true,
                                  showBlockCount: true,
                                  enableDragAndDrop: _relationRepository != null && !_showArchived,
                                  onDropNode: _handleDropNode,
                                  onToggleFavorite: _toggleFavorite,
                                  onArchive: _toggleArchive,
                                  onDelete: _deleteEntity,
                                  onEntityReturned: _loadEntities,
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoleFilterChip({required String label, required SemanticRole? role}) {
    final isSelected = _selectedRole == role;
    final color = role != null ? LifeOsRoleStyle.roleColor(role) : AppTheme.primary;

    return InkWell(
      onTap: () => setState(() => _selectedRole = role),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? color.withOpacity(0.2) : Colors.white.withOpacity(0.04),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? color : Colors.white.withOpacity(0.08),
            width: isSelected ? 1.2 : 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (role != null) ...[
              Icon(LifeOsRoleStyle.roleIcon(role), size: 12, color: isSelected ? color : Colors.white54),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                color: isSelected ? Colors.white : Colors.white60,
                fontSize: 11.5,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToggleFilterChip({
    required String label,
    required IconData icon,
    required Color color,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? color.withOpacity(0.2) : Colors.white.withOpacity(0.04),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? color : Colors.white.withOpacity(0.08),
            width: isSelected ? 1.2 : 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: isSelected ? color : Colors.white54),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? Colors.white : Colors.white60,
                fontSize: 11.5,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
