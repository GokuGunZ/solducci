import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/collection_index.dart';
import 'package:solducci/features/life_os/domain/services/collection_service.dart';
import 'package:solducci/features/life_os/domain/services/hierarchy_index.dart';
import 'package:solducci/features/life_os/domain/services/project_hierarchy_service.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_action_dialogs.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_entity_tile.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/theme/app_theme.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// "Radici": only what has no home collection and no parent, plus the Base
/// collections. "In linea": every entity in one list, collections left out.
enum ExplorerViewMode { roots, inline }

/// One row of the explorer list.
class _ExplorerRow {
  final LifeEntity? entity;
  final List<LifeEntity> children;
  final Map<String, int> grandchildCounts;
  final List<String> path;
  final String? header;
  final BaseCollection? base;

  const _ExplorerRow.entity(
    LifeEntity this.entity, {
    this.children = const [],
    this.grandchildCounts = const {},
    this.path = const [],
  })  : header = null,
        base = null;

  const _ExplorerRow.header(String this.header)
      : entity = null,
        children = const [],
        grandchildCounts = const {},
        path = const [],
        base = null;

  const _ExplorerRow.base(BaseCollection this.base)
      : entity = null,
        children = const [],
        grandchildCounts = const {},
        path = const [],
        header = null;
}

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

  const LifeOsExplorerView({
    super.key,
    this.initialRole,
    this.entityRepository,
    this.relationRepository,
  });

  @override
  State<LifeOsExplorerView> createState() => _LifeOsExplorerViewState();
}

class _LifeOsExplorerViewState extends State<LifeOsExplorerView> {
  late final LifeEntityRepository _entityRepository;
  EntityRelationRepository? _relationRepository;

  List<LifeEntity> _entities = [];
  HierarchyIndex _hierarchy = HierarchyIndex.empty;
  CollectionIndex _collectionIndex = CollectionIndex.empty;
  ExplorerViewMode _viewMode = ExplorerViewMode.roots;
  bool _includeSeedsInline = true;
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
    _loadEntities();
  }

  @override
  void dispose() {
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
      final items = await _entityRepository.getEntities();
      var hierarchy = HierarchyIndex.empty;
      var collectionIndex = CollectionIndex.empty;
      if (_relationRepository != null && items.isNotEmpty) {
        try {
          final rels = await _relationRepository!.getRelationsForSources(
            items.map((e) => e.id).toList(),
          );
          hierarchy = HierarchyIndex.fromRelations(rels);
          collectionIndex = CollectionIndex.fromRelations(rels);
        } catch (_) {}
      }

      if (mounted) {
        setState(() {
          _entities = items;
          _hierarchy = hierarchy;
          _collectionIndex = collectionIndex;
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

  /// Rows to show. With a search, favourites or archived on, a flat list
  /// (with paths). Otherwise the chosen view: roots (each with what it
  /// contains, then the Base collections and any orphans) or in linea.
  List<_ExplorerRow> _buildRows(List<LifeEntity> filtered) {
    final library = EntityLibrary(
      entities: filtered,
      hierarchy: _hierarchy,
      collections: _collectionIndex,
    );
    final flat = _searchQuery.isNotEmpty || _showArchived || _favoritesOnly;
    if (flat || _viewMode == ExplorerViewMode.inline) {
      final entries = flat
          ? [for (final e in filtered) InlineEntry(e, library.pathOf(e.id))]
          : library.inline(includeSeeds: _includeSeedsInline);
      return [for (final entry in entries) _ExplorerRow.entity(entry.entity, path: entry.path)];
    }

    final childrenOf = <String, List<LifeEntity>>{};
    for (final e in filtered) {
      final container = library.containerOf(e.id);
      if (container != null) childrenOf.putIfAbsent(container, () => []).add(e);
    }
    _ExplorerRow tile(LifeEntity e) {
      final kids = List<LifeEntity>.from(childrenOf[e.id] ?? const [])
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return _ExplorerRow.entity(
        e,
        children: kids,
        grandchildCounts: {
          for (final kid in kids)
            if ((childrenOf[kid.id]?.length ?? 0) > 0) kid.id: childrenOf[kid.id]!.length,
        },
      );
    }

    final rows = [for (final root in library.roots) tile(root)];
    final orphans = library.orphans;
    if (orphans.isNotEmpty) {
      rows
        ..add(const _ExplorerRow.header('Orfani: dentro un anello di collegamenti'))
        ..addAll(orphans.map((e) => _ExplorerRow.entity(e, path: library.pathOf(e.id))));
    }
    if (_selectedRole == null) {
      final bases = library.baseCollections;
      if (bases.isNotEmpty) {
        rows
          ..add(const _ExplorerRow.header('Collezioni Base'))
          ..addAll(bases.map(_ExplorerRow.base));
      }
    }
    return rows;
  }

  String? get _currentGroupId {
    try {
      final context = ContextManager().currentContext;
      return context.isGroup ? context.groupId : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _createCollection() async {
    final relations = _relationRepository;
    if (relations == null) return;
    final controller = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF18181B),
        title: const Text('Nuova collezione', style: TextStyle(color: Colors.white)),
        content: TextField(
          key: const Key('new_collection_title'),
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Es. Da leggere, Moduli, Persone',
            hintStyle: TextStyle(color: Colors.white38),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annulla')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Crea'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.trim().isEmpty) return;
    try {
      await CollectionService(
        entityRepository: _entityRepository,
        relationRepository: relations,
      ).createCollection(title: title, userId: _currentUserId, groupId: _currentGroupId);
      await _loadEntities();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Impossibile creare la collezione.'),
          backgroundColor: AppTheme.error,
        ),
      );
    }
  }

  Future<void> _handleDropNode(LifeEntity dragged, LifeEntity target) async {
    if (_relationRepository == null) return;
    if (target.isCollection) {
      final result = await CollectionService(
        entityRepository: _entityRepository,
        relationRepository: _relationRepository!,
      ).setHome(member: dragged, collection: target, userId: _currentUserId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.success
                ? '"${dragged.title}" ora vive in "${target.title}"'
                : 'Impossibile: "${target.title}" è già dentro "${dragged.title}".',
          ),
          backgroundColor: result.success ? AppTheme.success : AppTheme.error,
          duration: const Duration(seconds: 2),
        ),
      );
      if (result.success) await _loadEntities();
      return;
    }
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
    final rows = _buildRows(filtered);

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
          if (_relationRepository != null)
            IconButton(
              key: const Key('explorer_new_collection'),
              icon: const Icon(Icons.create_new_folder_outlined, color: Colors.white70),
              onPressed: _createCollection,
              tooltip: 'Nuova collezione',
            ),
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
                      _buildRoleFilterChip(label: 'Collezioni', role: SemanticRole.collection),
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

                // View: roots or in linea
                Row(
                  children: [
                    _buildToggleFilterChip(
                      label: 'Radici',
                      icon: Icons.account_tree_outlined,
                      color: AppTheme.primary,
                      isSelected: _viewMode == ExplorerViewMode.roots,
                      onTap: () => setState(() => _viewMode = ExplorerViewMode.roots),
                    ),
                    const SizedBox(width: 6),
                    _buildToggleFilterChip(
                      label: 'In linea',
                      icon: Icons.view_list_rounded,
                      color: AppTheme.primary,
                      isSelected: _viewMode == ExplorerViewMode.inline,
                      onTap: () => setState(() => _viewMode = ExplorerViewMode.inline),
                    ),
                    if (_viewMode == ExplorerViewMode.inline) ...[
                      const SizedBox(width: 6),
                      _buildToggleFilterChip(
                        label: 'Con i semi',
                        icon: Icons.eco_outlined,
                        color: const Color(0xFF10B981),
                        isSelected: _includeSeedsInline,
                        onTap: () => setState(() => _includeSeedsInline = !_includeSeedsInline),
                      ),
                    ],
                  ],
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
                    : rows.isEmpty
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
                              itemCount: rows.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final row = rows[index];
                                if (row.header != null) return _buildSectionHeader(row.header!);
                                if (row.base != null) return _buildBaseCollectionTile(row.base!);
                                final tile = LifeEntityTile(
                                  entity: row.entity!,
                                  children: row.children,
                                  grandchildCounts: row.grandchildCounts,
                                  showModeBadge: true,
                                  showBlockCount: true,
                                  enableDragAndDrop: _relationRepository != null && !_showArchived,
                                  onDropNode: _handleDropNode,
                                  onToggleFavorite: _toggleFavorite,
                                  onArchive: _toggleArchive,
                                  onDelete: _deleteEntity,
                                  onEntityReturned: _loadEntities,
                                );
                                if (row.path.isEmpty) return tile;
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(left: 4, bottom: 3),
                                      child: Text(
                                        row.path.join(' › '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: Colors.white38, fontSize: 11),
                                      ),
                                    ),
                                    tile,
                                  ],
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, left: 4),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: Colors.white38,
          fontSize: 11,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.1,
        ),
      ),
    );
  }

  /// A Base collection opens the "in linea" view filtered by its nature.
  Widget _buildBaseCollectionTile(BaseCollection base) {
    final color = LifeOsRoleStyle.roleColor(base.role);
    return InkWell(
      key: Key('base_collection_${base.role.name}'),
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() {
        _selectedRole = base.role;
        _viewMode = ExplorerViewMode.inline;
        _includeSeedsInline = true;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            Icon(Icons.folder_outlined, color: color, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                LifeOsRoleStyle.rolePluralLabel(base.role),
                style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
            Text('${base.count}', style: TextStyle(color: color, fontSize: 12)),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded, color: Colors.white24, size: 18),
          ],
        ),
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
