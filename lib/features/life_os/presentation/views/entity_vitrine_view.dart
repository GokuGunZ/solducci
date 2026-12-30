import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';
import 'package:solducci/core/di/service_locator.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/domain/repositories/repositories.dart';
import 'package:solducci/features/life_os/domain/services/user_property_pack_service.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_cubit.dart';
import 'package:solducci/features/life_os/presentation/controllers/entity_vitrine_state.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_action_dialogs.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_lists_section.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_membership_panel.dart';
import 'package:solducci/features/life_os/presentation/widgets/collection_schema_panel.dart';
import 'package:solducci/features/life_os/domain/services/collection_schema.dart';
import 'package:solducci/features/life_os/presentation/widgets/meta_entity_access_row.dart';
import 'package:solducci/features/life_os/presentation/views/meta_entity_view.dart';
import 'package:solducci/features/life_os/domain/services/meta_entities.dart';
import 'package:solducci/features/life_os/data/repositories/task_service_entity_tasks.dart';
import 'package:solducci/service/task_service.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_connection_capture_sheet.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_connections_section.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_copy_modal.dart';
import 'package:solducci/features/life_os/presentation/widgets/entity_genealogy_hero.dart';
import 'package:solducci/features/life_os/presentation/widgets/human_intention_action_sheet.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/features/life_os/presentation/widgets/living_block_card.dart';
import 'package:solducci/features/life_os/presentation/widgets/mention_text_field.dart';
import 'package:solducci/theme/app_theme.dart';
import 'package:solducci/widgets/context_switcher.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';
import 'package:solducci/features/life_os/presentation/widgets/project_dashboard_view.dart';
import 'package:solducci/features/life_os/presentation/widgets/resume_note_card.dart';
import 'package:solducci/features/life_os/presentation/widgets/project_folder_view.dart';
import 'package:solducci/features/life_os/presentation/widgets/graph/project_graph_view.dart';
import 'package:solducci/features/life_os/presentation/widgets/project_discovery_sheet.dart';


class EntityVitrineView extends StatelessWidget {
  final String entityId;
  final LifeEntity? initialEntity;
  final bool showContextSwitcher;

  const EntityVitrineView({
    super.key,
    required this.entityId,
    this.initialEntity,
    this.showContextSwitcher = true,
  });

  /// The cubit of one entity, already loading.
  static EntityVitrineCubit createCubit(String entityId, {LifeEntity? initialEntity}) =>
      EntityVitrineCubit(
        entityId: entityId,
        entityRepository: getIt<LifeEntityRepository>(),
        relationRepository: getIt<EntityRelationRepository>(),
        overlayRepository: getIt<UserEntityOverlayRepository>(),
        taskGateway: getIt.isRegistered<TaskService>()
            ? TaskServiceEntityTasks(taskService: getIt<TaskService>())
            : null,
        initialEntity: initialEntity,
      )..load();

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => createCubit(entityId, initialEntity: initialEntity),
      child: _EntityVitrineContent(showContextSwitcher: showContextSwitcher),
    );
  }
}

class _EntityVitrineContent extends StatefulWidget {
  final bool showContextSwitcher;

  const _EntityVitrineContent({this.showContextSwitcher = true});

  @override
  State<_EntityVitrineContent> createState() => _EntityVitrineContentState();
}


enum ProjectTabMode { panoramica, cartelle, grafo }

class _EntityVitrineContentState extends State<_EntityVitrineContent> {
  ProjectTabMode _projectTabMode = ProjectTabMode.panoramica;
  final GlobalKey<ProjectGraphViewState> _graphKey = GlobalKey<ProjectGraphViewState>();
  final ScrollController _scrollController = ScrollController();
  final Key _centerSliverKey = const ValueKey<String>('vitrine_center_sliver');

  late TextEditingController _descController;
  late TextEditingController _composerController;

  final FocusNode _descFocusNode = FocusNode();
  final FocusNode _composerFocusNode = FocusNode();

  bool _isTechnicalDetailsExpanded = false;
  bool _isSiblingCarouselActive = false;

  void _toggleSiblingCarousel() {
    HapticFeedback.mediumImpact();
    setState(() => _isSiblingCarouselActive = !_isSiblingCarouselActive);
  }

  @override
  void initState() {
    super.initState();
    final cubit = context.read<EntityVitrineCubit>();
    final initial = cubit.state.entity;
    _descController = TextEditingController(text: initial?.description ?? '');
    _composerController = TextEditingController();

    _descFocusNode.addListener(() {
      if (!_descFocusNode.hasFocus) {
        _saveDescription();
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _descController.dispose();
    _composerController.dispose();
    _descFocusNode.dispose();
    _composerFocusNode.dispose();
    super.dispose();
  }

  void _saveDescription() {
    final entity = context.read<EntityVitrineCubit>().state.entity;
    if (entity == null) return;
    final clean = _descController.text.trim();
    if (clean != (entity.description ?? '')) {
      context.read<EntityVitrineCubit>().updateDetails(
            title: entity.title,
            description: clean,
          );
    }
  }

  void _openIdentityAndRoleSheet(BuildContext context, LifeEntity entity) {
    final cubit = context.read<EntityVitrineCubit>();
    EntityIdentityAndRoleSheet.show(
      context,
      currentTitle: entity.title,
      currentRole: entity.semanticRole,
      onRename: (newTitle) => cubit.updateDetails(
        title: newTitle,
        description: entity.description,
      ),
      onSelectRole: (role) => cubit.setRole(role),
      mentionSource: _mentionSource(context, entity),
    );
  }

  /// '@' in a title, description or block edit: suggests the other active
  /// entities of the same context and connects the one picked to [entity].
  MentionEntitySource _mentionSource(BuildContext context, LifeEntity entity) {
    final cubit = context.read<EntityVitrineCubit>();
    return MentionEntitySource(
      load: () async {
        final all = await getIt<LifeEntityRepository>().getEntities(
          groupId: entity.groupId,
          isPersonal: entity.isPersonal,
        );
        return all.where((e) => e.isActive && e.id != entity.id).toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      },
      onSelected: (target, {required blocker}) => cubit.connectMention(target, blocker: blocker),
    );
  }

  void _submitComposer() {
    final text = _composerController.text.trim();
    if (text.isEmpty) return;
    context.read<EntityVitrineCubit>().addBlock(text);
    _composerController.clear();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<EntityVitrineCubit, EntityVitrineState>(
      listener: (context, state) {
        if (state.successMessage != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.successMessage!),
              backgroundColor: AppTheme.success,
              duration: const Duration(seconds: 2),
            ),
          );
        }
        if (state.errorMessage != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.errorMessage!),
              backgroundColor: AppTheme.error,
            ),
          );
        }
      },
      builder: (context, state) {
        final entity = state.entity;

        if (state.isLoading && entity == null) {
          return const Scaffold(
            backgroundColor: Color(0xFF09090B),
            body: Center(
              child: CircularProgressIndicator(color: AppTheme.primary),
            ),
          );
        }

        if (entity == null) {
          return Scaffold(
            backgroundColor: const Color(0xFF09090B),
            appBar: SolducciAppBar(
              showContextSwitcher: widget.showContextSwitcher,
              titleText: 'Entità',
            ),
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Entità non trovata o non autorizzata.',
                      style: TextStyle(color: Colors.white54)),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Torna indietro'),
                  ),
                ],
              ),
            ),
          );
        }

        // Sync description if not focused
        if (!_descFocusNode.hasFocus &&
            _descController.text != (entity.description ?? '')) {
          _descController.text = entity.description ?? '';
        }

        final isInWeeklyRail = state.overlay?.isInWeeklyRail ?? false;
        final templateList = getIt.isRegistered<UserPropertyPackService>()
            ? getIt<UserPropertyPackService>().getCachedTemplatesForRole(entity.semanticRole)
            : RolePropertyPacks.getSuggestionsForRole(entity.semanticRole);
        final suggestedTemplates = templateList
            .where((t) => !t.isList && !entity.properties.any((p) => p.key == t.key))
            .toList();

        final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
        final safeBottom = MediaQuery.paddingOf(context).bottom;
        final safeTop = MediaQuery.paddingOf(context).top;
        final headerHeight = safeTop + kToolbarHeight;
        // Avoid double inset compensation: Scaffold(resizeToAvoidBottomInset: true)
        // already lifts body above keyboard. We anchor 8px above keyboard when open.
        final composerBottom = bottomInset > 0 ? 8.0 : (safeBottom > 0 ? safeBottom + 4.0 : 16.0);

        final isProject = entity.semanticRole == SemanticRole.project;
        final hasParents = state.parentEntities.isNotEmpty;
        final graphCanBack =
            isProject && _projectTabMode == ProjectTabMode.grafo && (_graphKey.currentState?.canNavigateBack ?? false);
        final canPopVitrine = !isProject || (_projectTabMode == ProjectTabMode.panoramica && !graphCanBack);

        return PopScope(
          canPop: canPopVitrine,
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) return;
            if (isProject) {
              if (_projectTabMode == ProjectTabMode.grafo &&
                  (_graphKey.currentState?.handleBackPress() ?? false)) {
                return;
              }
              if (_projectTabMode != ProjectTabMode.panoramica) {
                setState(() => _projectTabMode = ProjectTabMode.panoramica);
                return;
              }
            }
          },
          child: Scaffold(
          backgroundColor: const Color(0xFF09090B),
          body: Stack(
            children: [
              // Main body content
              if (isProject)
                Positioned.fill(
                  child: _buildProjectTabContent(entity, state, headerHeight, safeBottom),
                )
              else
                Positioned.fill(
                  child: Stack(
            children: [
              // 1. Bidirectional CustomScrollView:
              // - Parents live in the negative sliver BEFORE `_centerSliverKey` so loading them
              //   causes ZERO layout shift on the Current Entity Hero Chip!
              // - `_centerSliverKey` starts at `anchorY = headerHeight - 28`, so the 40px arrow
              //   peeks smoothly under the transparent header and CurrentEntityHeroChip is rock-solid at the top!
              LayoutBuilder(
                builder: (context, constraints) {
                  final viewportH = constraints.maxHeight > 0 ? constraints.maxHeight : 600.0;
                  final anchorY = (headerHeight - 28.0).clamp(16.0, viewportH * 0.35);
                  final anchorFraction = (anchorY / viewportH).clamp(0.0, 0.35);

                  return CustomScrollView(
                    controller: _scrollController,
                    center: _centerSliverKey,
                    anchor: anchorFraction,
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    slivers: [
                      // NEGATIVE SLIVER (above offset 0): Parents section, revealed smoothly by scrolling down!
                      if (hasParents)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(20, headerHeight + 14, 20, 0),
                            child: EntityParentsHeroSection(
                              parents: state.parentEntities,
                              onEntityReturned: () => context.read<EntityVitrineCubit>().load(),
                              onLongPressParent: _toggleSiblingCarousel,
                            ),
                          ),
                        ),

                      // CENTER SLIVER (anchored at offset 0.0 -> never shifts when parents load!)
                      SliverPadding(
                        key: _centerSliverKey,
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                        sliver: SliverList(
                          delegate: SliverChildListDelegate([
                            // --- Arrow Peek Slot + Current Entity Hero Chip + Animated Children ---
                            EntityCurrentAndChildrenHeroSection(
                              currentEntity: entity,
                              parents: state.parentEntities,
                              children: state.childEntities,
                              reserveParentArrowSlot: true,
                              siblings: state.siblingEntities,
                              isSiblingCarouselActive: _isSiblingCarouselActive,
                              onToggleSiblingCarousel: _toggleSiblingCarousel,
                              onTapCurrentEntity: () => _openIdentityAndRoleSheet(context, entity),
                              onAddConnection: () => _handleAddConnection(context, entity, state),
                              onEntityReturned: () => context.read<EntityVitrineCubit>().load(),
                            ),
                            const SizedBox(height: 22),
                            if (ResumeNote.readFrom(entity.customMetadata) case final note?) ...[
                              ResumeNoteCard(
                                note: note,
                                onDone: () => context.read<EntityVitrineCubit>().clearResumeNote(),
                              ),
                              const SizedBox(height: 18),
                            ],

                            // --- Inline Editable Description / Context ---
                            MentionTextField(
                              controller: _descController,
                              source: _mentionSource(context, entity),
                              focusNode: _descFocusNode,
                              maxLines: null,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 15,
                                height: 1.5,
                              ),
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                                hintText: 'Aggiungi una descrizione o contesto iniziale...',
                                hintStyle: TextStyle(color: Colors.white24),
                              ),
                              onSubmitted: (_) => _saveDescription(),
                            ),
                            const SizedBox(height: 16),

                            // --- Compact Controls ("Come la stai affrontando?" + "Focus ☆") ---
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _CompactSemanticChip(
                                  icon: LifeOsRoleStyle.modeIcon(entity.currentMode),
                                  label: LifeOsRoleStyle.modeLabel(entity.currentMode),
                                  color: LifeOsRoleStyle.modeColor(entity.currentMode),
                                  onTap: () => HumanModeActionSheet.show(
                                    context,
                                    currentMode: entity.currentMode,
                                    onSelectMode: (mode) =>
                                        context.read<EntityVitrineCubit>().setMode(mode),
                                  ),
                                ),
                                _CompactSemanticChip(
                                  icon: isInWeeklyRail ? Icons.star_rounded : Icons.star_outline_rounded,
                                  label: isInWeeklyRail ? 'Weekly Rail' : 'Focus ☆',
                                  color: isInWeeklyRail ? const Color(0xFFF59E0B) : Colors.white38,
                                  isActive: isInWeeklyRail,
                                  onTap: () =>
                                      context.read<EntityVitrineCubit>().toggleWeeklyRail(),
                                ),
                              ],
                            ),

                            // --- Progressive Properties Section (INT-D016) ---
                            const SizedBox(height: 24),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'PROPRIETÀ',
                                  style: TextStyle(
                                    color: Colors.white38,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 1.1,
                                  ),
                                ),
                                GestureDetector(
                                  onTap: () => _showAddCustomPropertyDialog(context),
                                  child: const Text(
                                    '+ Aggiungi',
                                    style: TextStyle(
                                      color: AppTheme.primary,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),

                            // MetaEntità: questions, decisions, tasks, sources
                            _buildMetaEntityRow(context, state),

                            // Collections: where it lives, or its members
                            _buildMembershipPanel(context, entity, state),

                            // Special Collection Connections (e.g. "Idee")
                            EntityListsSection(
                              connections: state.nonHierarchicalConnections,
                              roleTemplates: templateList,
                              onAddToCollection: (optionId) => _handleAddConnection(
                                context,
                                entity,
                                state,
                                initialOptionId: optionId,
                              ),
                              onEntityReturned: () => context.read<EntityVitrineCubit>().load(),
                            ),

                            // Base Property: Bilateral Connections (hidden when empty)
                            EntityConnectionsPropertyRow(
                              connections: state.nonHierarchicalConnections
                                  .where((c) => !EntityListsSection.isListConnection(
                                        c,
                                        {for (final t in templateList) if (t.isList) t.key},
                                      ))
                                  .toList(),
                              onAddConnection: () => _handleAddConnection(context, entity, state),
                              onConnectionReturned: () => context.read<EntityVitrineCubit>().load(),
                            ),

                            // Active Properties List
                            ...entity.properties.map((prop) {
                              return _PropertyItemRow(
                                property: prop,
                                onChanged: (newVal) {
                                  Object parsedVal = newVal;
                                  if (prop.type == PropertyType.number) {
                                    parsedVal = num.tryParse(newVal) ?? 0;
                                  }
                                  context.read<EntityVitrineCubit>().addOrUpdateProperty(
                                        prop.copyWith(value: parsedVal),
                                      );
                                },
                                onDelete: () {
                                  context.read<EntityVitrineCubit>().removeProperty(prop.key);
                                },
                              );
                            }),

                            // Suggested Role Property Packs
                            if (suggestedTemplates.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: suggestedTemplates.map((template) {
                                  return ActionChip(
                                    avatar: const Icon(Icons.add_rounded, size: 14, color: AppTheme.primary),
                                    label: Text(
                                      template.label,
                                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                                    ),
                                    backgroundColor: const Color(0xFF18181B),
                                    side: BorderSide(color: Colors.white.withOpacity(0.08)),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                    onPressed: () {
                                      _showAddPropertyDialog(context, template);
                                    },
                                  );
                                }).toList(),
                              ),
                            ],

                            // --- Living Evolvable Content Blocks (INT-D015) ---
                            if (entity.blocks.isNotEmpty) ...[
                              const SizedBox(height: 28),
                              const Text(
                                'FLUSSO EVOLUTIVO',
                                style: TextStyle(
                                  color: Colors.white38,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1.1,
                                ),
                              ),
                              const SizedBox(height: 12),
                              ...entity.blocks.map((block) {
                                final cubit = context.read<EntityVitrineCubit>();
                                final linked = cubit.findLinkedSubNodeForBlock(block);
                                final subChildren = linked != null
                                    ? (state.subChildrenByChildId[linked.entity.id] ?? const <LifeEntity>[])
                                    : const <LifeEntity>[];
                                return LivingBlockCard(
                                  block: block,
                                  linkedEntity: linked?.entity,
                                  children: subChildren,
                                  onUpdate: (newContent) {
                                    cubit.updateBlock(block.id, newContent);
                                  },
                                  onDelete: () => _handleDeleteBlock(context, block),
                                  onEntityReturned: () => cubit.load(),
                                  mentionSource: _mentionSource(context, entity),
                                );
                              }),
                            ],

                            // --- Collapsible Technical & Lifecycle Drawer ---
                            const SizedBox(height: 36),
                            Theme(
                              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                              child: ExpansionTile(
                                initiallyExpanded: _isTechnicalDetailsExpanded,
                                onExpansionChanged: (val) =>
                                    setState(() => _isTechnicalDetailsExpanded = val),
                                tilePadding: EdgeInsets.zero,
                                title: const Text(
                                  'Dettagli tecnici & Ciclo di vita',
                                  style: TextStyle(
                                    color: Colors.white38,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                children: [
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF131316),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: Colors.white.withOpacity(0.04)),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        _TechItem(label: 'ID', value: entity.id),
                                        _TechItem(label: 'Stato Tecnico', value: entity.lifecycleState.value),
                                        _TechItem(
                                          label: 'Visibilità',
                                          value: entity.isPersonal ? 'Personale' : 'Gruppo Condiviso',
                                        ),
                                        _TechItem(
                                          label: 'Creazione',
                                          value: entity.createdAt.toLocal().toString().split('.').first,
                                        ),
                                        if (entity.lastMeaningfulActivityAt != null)
                                          _TechItem(
                                            label: 'Ultima Attività Significativa',
                                            value: entity.lastMeaningfulActivityAt!
                                                .toLocal()
                                                .toString()
                                                .split('.')
                                                .first,
                                          ),
                                        const SizedBox(height: 12),
                                        Wrap(
                                          spacing: 10,
                                          runSpacing: 8,
                                          children: [
                                            OutlinedButton.icon(
                                              icon: Icon(
                                                entity.isArchived ? Icons.unarchive_outlined : Icons.archive_outlined,
                                                size: 16,
                                                color: Colors.amberAccent,
                                              ),
                                              label: Text(
                                                entity.isArchived ? 'Ripristina Entità' : 'Archivia Entità',
                                                style: const TextStyle(color: Colors.white70, fontSize: 13),
                                              ),
                                              style: OutlinedButton.styleFrom(
                                                side: BorderSide(color: Colors.white.withOpacity(0.12)),
                                              ),
                                              onPressed: () async {
                                                final nav = Navigator.of(context);
                                                final cubit = context.read<EntityVitrineCubit>();
                                                if (entity.isArchived) {
                                                  await cubit.unarchive();
                                                } else {
                                                  final ok = await cubit.archive();
                                                  if (ok && mounted) nav.pop(true);
                                                }
                                              },
                                            ),
                                            OutlinedButton.icon(
                                              icon: const Icon(Icons.delete_forever_rounded, size: 16, color: Colors.redAccent),
                                              label: const Text(
                                                'Elimina Entità',
                                                style: TextStyle(color: Colors.redAccent, fontSize: 13),
                                              ),
                                              style: OutlinedButton.styleFrom(
                                                side: BorderSide(color: Colors.redAccent.withOpacity(0.35)),
                                              ),
                                              onPressed: () async {
                                                final confirmed = await showDeleteEntityConfirmDialog(
                                                  context,
                                                  entityTitle: entity.title,
                                                );
                                                if (confirmed && mounted) {
                                                  final nav = Navigator.of(context);
                                                  final ok = await context.read<EntityVitrineCubit>().deleteEntity();
                                                  if (ok && mounted) nav.pop(true);
                                                }
                                              },
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ]),
                        ),
                      ),
                    ],
                  );
                },
              ),

              // 2. Bottom Floating Composer Bar (INT-D015 / Step 3.2 Refactor)
              Positioned(
                left: 16,
                right: 16,
                bottom: composerBottom,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A1A20),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: Colors.white.withOpacity(0.12)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.55),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.add_comment_rounded, color: AppTheme.primary, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _composerController,
                          focusNode: _composerFocusNode,
                          autofocus: false,
                          minLines: 1,
                          maxLines: 4,
                          style: const TextStyle(color: Colors.white, fontSize: 14),
                          decoration: const InputDecoration(
                            hintText: 'Aggiungi qualcosa a questa entità...',
                            hintStyle: TextStyle(color: Colors.white38, fontSize: 13),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(vertical: 8),
                          ),
                          onSubmitted: (_) => _submitComposer(),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.arrow_upward_rounded, color: AppTheme.primary, size: 20),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                        onPressed: _submitComposer,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
                ),

              // Transparent Click-Through Floating Header (middle empty area does NOT absorb taps!)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _buildTransparentFloatingHeader(
                  context,
                  entity: entity,
                  isProject: isProject,
                ),
              ),

              // Project Floating Bottom Navigation Bar
              if (isProject)
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: safeBottom > 0 ? safeBottom + 8 : 14,
                  child: _buildProjectTabSelector(),
                ),
            ],
          ),
        ),
        );
      },
    );
  }

  Widget _buildTransparentFloatingHeader(
    BuildContext context, {
    required LifeEntity entity,
    required bool isProject,
  }) {
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    return SafeArea(
      bottom: false,
      child: SizedBox(
        height: kToolbarHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              if (canPop) const BackButton(color: Colors.white),
              if (widget.showContextSwitcher)
                const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: ContextSwitcher(),
                ),
              // Expanded Spacer has no hit-test box, so taps pass straight through to Parents!
              const Spacer(),
              IconButton(
                tooltip: entity.isFavorite ? 'Rimuovi dai Preferiti' : 'Aggiungi ai Preferiti',
                icon: Icon(
                  entity.isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: entity.isFavorite ? const Color(0xFFF59E0B) : Colors.white70,
                ),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  context.read<EntityVitrineCubit>().toggleFavorite();
                },
              ),
              if (isProject)
                IconButton(
                  tooltip: 'Guida Progetti',
                  icon: const Icon(Icons.help_outline_rounded, color: Colors.white70),
                  onPressed: () => ProjectDiscoverySheet.show(context),
                ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert_rounded, color: Colors.white70),
                color: const Color(0xFF1E1E24),
                onSelected: (val) async {
                  final cubit = context.read<EntityVitrineCubit>();
                  if (val == 'copy') {
                    await EntityCopyModal.show(
                      context,
                      entity: entity,
                      connections: cubit.state.connectedEntities,
                    );
                  } else if (val == 'role') {
                    HumanRoleActionSheet.show(
                      context,
                      currentRole: entity.semanticRole,
                      onSelectRole: (role) => cubit.setRole(role),
                    );
                  } else if (val == 'archive') {
                    final nav = Navigator.of(context);
                    if (entity.isArchived) {
                      await cubit.unarchive();
                    } else {
                      final ok = await cubit.archive();
                      if (ok && mounted) nav.pop(true);
                    }
                  } else if (val == 'delete') {
                    final confirmed = await showDeleteEntityConfirmDialog(
                      context,
                      entityTitle: entity.title,
                    );
                    if (confirmed && mounted) {
                      final nav = Navigator.of(context);
                      final ok = await cubit.deleteEntity();
                      if (ok && mounted) nav.pop(true);
                    }
                  }
                },
                itemBuilder: (ctx) => [
                  const PopupMenuItem(
                    value: 'copy',
                    child: Row(
                      children: [
                        Icon(Icons.copy_all_rounded, size: 17, color: Colors.white70),
                        SizedBox(width: 10),
                        Text('Copia contenuto', style: TextStyle(color: Colors.white, fontSize: 13.5)),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'role',
                    child: Row(
                      children: [
                        Icon(Icons.category_outlined, size: 17, color: Colors.white70),
                        SizedBox(width: 10),
                        Text('Cambia natura', style: TextStyle(color: Colors.white, fontSize: 13.5)),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'archive',
                    child: Row(
                      children: [
                        Icon(
                          entity.isArchived ? Icons.unarchive_outlined : Icons.archive_outlined,
                          size: 17,
                          color: Colors.amberAccent,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          entity.isArchived ? 'Ripristina entità' : 'Archivia entità',
                          style: const TextStyle(color: Colors.white, fontSize: 13.5),
                        ),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(Icons.delete_forever_rounded, size: 17, color: Colors.redAccent),
                        SizedBox(width: 10),
                        Text('Elimina definitivamente', style: TextStyle(color: Colors.redAccent, fontSize: 13.5)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleDeleteBlock(BuildContext context, EntityBlock block) async {
    final cubit = context.read<EntityVitrineCubit>();
    final linked = cubit.findLinkedSubNodeForBlock(block);
    final choice = await showDeleteBlockDialog(
      context,
      blockPreview: block.content,
      linkedChild: linked?.entity,
    );
    if (!mounted || choice == BlockDeleteChoice.cancel) return;

    if (choice == BlockDeleteChoice.unlinkOnly) {
      await cubit.unlinkBlockSubNode(block.id, childEntityId: linked?.entity.id);
    } else if (choice == BlockDeleteChoice.deletePermanently) {
      if (linked != null) {
        await cubit.deleteBlockAndSubNode(block.id, childEntityId: linked.entity.id);
      } else {
        await cubit.deleteBlock(block.id);
      }
    }
  }

  Widget _buildMetaEntityRow(BuildContext context, EntityVitrineState state) {
    final cubit = context.read<EntityVitrineCubit>();
    return MetaEntityAccessRow(
      summary: state.metaSummary,
      addable: [
        for (final k in MetaEntityKind.values)
          if (k != MetaEntityKind.tasks || cubit.supportsTasks) k,
      ],
      onOpen: (kind) => MetaEntityView.open(context, kind),
      onAdd: (kind) => MetaEntityView.open(context, kind),
    );
  }

  Widget _buildMembershipPanel(
    BuildContext context,
    LifeEntity entity,
    EntityVitrineState state,
  ) {
    final cubit = context.read<EntityVitrineCubit>();
    final home = cubit.homeWithSchema;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EntityMembershipPanel(
          entity: entity,
          memberships: state.collectionMemberships,
          members: state.collectionMembers,
          onCatalog: () => _pickCollection(context, cubit, hasHome: state.collectionMemberships.isNotEmpty),
          onAddMember: () => _pickMember(context, cubit),
          onRemove: (item) => cubit.removeMembership(item),
          onEntityReturned: () => cubit.load(),
        ),
        if (entity.isCollection)
          CollectionSchemaPanel(
            schema: cubit.schema,
            suggestions: cubit.suggestedFields,
            onChanged: cubit.saveSchema,
          )
        else if (home != null)
          SchemaFieldsToFill(
            collection: home,
            missing: CollectionSchema.of(home).missingFor(entity),
            onFill: cubit.fillField,
          ),
      ],
    );
  }

  Future<void> _pickCollection(
    BuildContext context,
    EntityVitrineCubit cubit, {
    required bool hasHome,
  }) async {
    final candidates = await cubit.loadPickerCandidates(collections: true);
    if (!context.mounted) return;
    final pick = await showEntityPickerSheet(
      context,
      title: hasHome ? 'Sposta o aggiungi a una collezione' : 'Cataloga in una collezione',
      candidates: candidates,
      allowCreate: true,
      offerSecondary: hasHome,
    );
    if (pick == null) return;
    if (pick.newTitle != null) {
      await cubit.createCollectionAndCatalog(pick.newTitle!);
    } else if (pick.entity != null) {
      await cubit.catalogIn(pick.entity!, asHome: pick.asHome);
    }
  }

  Future<void> _pickMember(BuildContext context, EntityVitrineCubit cubit) async {
    final candidates = await cubit.loadPickerCandidates(collections: false);
    if (!context.mounted) return;
    final pick = await showEntityPickerSheet(
      context,
      title: 'Aggiungi alla collezione',
      candidates: candidates,
    );
    if (pick?.entity != null) await cubit.addCollectionMember(pick!.entity!);
  }

  Future<void> _handleAddConnection(
    BuildContext context,
    LifeEntity currentEntity,
    EntityVitrineState state, {
    String? initialOptionId,
  }) async {
    final cubit = context.read<EntityVitrineCubit>();
    try {
      final repo = getIt<LifeEntityRepository>();
      final all = await repo.getEntities(
        groupId: currentEntity.groupId,
        isPersonal: currentEntity.isPersonal,
      );
      final alreadyIds = {
        currentEntity.id,
        ...state.connectedEntities.map((c) => c.entity.id),
      };
      final candidates = all
          .where((e) => e.isActive && !alreadyIds.contains(e.id))
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

      final roleTemplates = getIt.isRegistered<UserPropertyPackService>()
          ? await getIt<UserPropertyPackService>().getTemplatesForRole(currentEntity.semanticRole)
          : RolePropertyPacks.getSuggestionsForRole(currentEntity.semanticRole);

      if (!mounted) return;
      final result = await EntityConnectionCaptureSheet.show(
        context,
        parentEntity: currentEntity,
        candidateEntities: candidates,
        roleTemplates: roleTemplates,
        initialOptionId: initialOptionId,
      );
      if (result == null || !mounted) return;

      if (result.existingEntity != null) {
        await cubit.addConnection(
          result.existingEntity!,
          relationType: result.option.relationType,
          metadata: result.option.metadata,
        );
      } else if (result.newTitle != null && result.newTitle!.isNotEmpty) {
        await cubit.createAndConnectEntity(
          title: result.newTitle!,
          role: result.newRole,
          relationType: result.option.relationType,
          metadata: result.option.metadata,
        );
      }
    } catch (_) {}
  }

  void _showAddPropertyDialog(BuildContext context, PropertyTemplate template) {
    final cubit = context.read<EntityVitrineCubit>();
    final textController = TextEditingController();
    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1A1A20),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(
            template.label,
            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
          ),
          content: TextField(
            controller: textController,
            autofocus: true,
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: InputDecoration(
              hintText: template.placeholder,
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
              border: const UnderlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Annulla', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primary),
              onPressed: () {
                final val = textController.text.trim();
                if (val.isNotEmpty) {
                  Object parsedVal = val;
                  if (template.defaultType == PropertyType.number) {
                    parsedVal = num.tryParse(val) ?? 0;
                  }
                  cubit.addOrUpdateProperty(
                    EntityProperty(
                      key: template.key,
                      label: template.label,
                      value: parsedVal,
                      type: template.defaultType,
                    ),
                  );
                }
                Navigator.pop(dialogContext);
              },
              child: const Text('Aggiungi', style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );
  }

  void _showAddCustomPropertyDialog(BuildContext context) {
    final cubit = context.read<EntityVitrineCubit>();
    final keyController = TextEditingController();
    final valController = TextEditingController();
    PropertyType selectedType = PropertyType.text;

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (builderContext, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF1A1A20),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              title: const Text(
                'Nuova Proprietà',
                style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: keyController,
                    autofocus: true,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    decoration: const InputDecoration(
                      hintText: 'Nome (es. Budget, Link, Scadenza)',
                      hintStyle: TextStyle(color: Colors.white38, fontSize: 13),
                      border: UnderlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: valController,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    decoration: const InputDecoration(
                      hintText: 'Valore iniziale',
                      hintStyle: TextStyle(color: Colors.white38, fontSize: 13),
                      border: UnderlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Text('Tipo: ', style: TextStyle(color: Colors.white54, fontSize: 12)),
                      const SizedBox(width: 8),
                      DropdownButton<PropertyType>(
                        value: selectedType,
                        dropdownColor: const Color(0xFF27272A),
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        underline: const SizedBox(),
                        items: PropertyType.values.map((t) {
                          return DropdownMenuItem(
                            value: t,
                            child: Text(t.name),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setDialogState(() => selectedType = val);
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Annulla', style: TextStyle(color: Colors.white54)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primary),
                  onPressed: () {
                    final label = keyController.text.trim();
                    final rawVal = valController.text.trim();
                    if (label.isNotEmpty && rawVal.isNotEmpty) {
                      String key = label.toLowerCase().trim().replaceAll(RegExp(r'\s+'), '_').replaceAll(RegExp(r'[^a-z0-9_]'), '');
                      if (key.isEmpty) key = 'prop_${DateTime.now().millisecondsSinceEpoch}';

                      Object parsedVal = rawVal;
                      if (selectedType == PropertyType.number) {
                        parsedVal = num.tryParse(rawVal) ?? 0;
                      }
                      cubit.addOrUpdateProperty(
                        EntityProperty(
                          key: key,
                          label: label,
                          value: parsedVal,
                          type: selectedType,
                        ),
                      );
                    }
                    Navigator.pop(dialogContext);
                  },
                  child: const Text('Aggiungi', style: TextStyle(color: Colors.white)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildProjectTabSelector() {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: const Color(0xEC18181B),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withOpacity(0.12)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.55),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          _buildTabItem('Panoramica', ProjectTabMode.panoramica, Icons.dashboard_outlined),
          _buildTabItem('Cartelle', ProjectTabMode.cartelle, Icons.folder_outlined),
          _buildTabItem('Grafo', ProjectTabMode.grafo, Icons.hub_outlined),
        ],
      ),
    );
  }

  Widget _buildTabItem(String label, ProjectTabMode mode, IconData icon) {
    final isSelected = _projectTabMode == mode;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _projectTabMode = mode);
        },
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: isSelected ? AppTheme.primary.withOpacity(0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(17),
            border: isSelected ? Border.all(color: AppTheme.primary.withOpacity(0.55)) : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: isSelected ? AppTheme.primary : Colors.white60),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? Colors.white : Colors.white60,
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProjectTabContent(
    LifeEntity entity,
    EntityVitrineState state,
    double headerHeight,
    double safeBottom,
  ) {
    final cubit = context.read<EntityVitrineCubit>();
    final floatingNavBottomOffset = (safeBottom > 0 ? safeBottom + 8 : 14.0) + 64.0;
    switch (_projectTabMode) {
      case ProjectTabMode.panoramica:
        final templateList = getIt.isRegistered<UserPropertyPackService>()
            ? getIt<UserPropertyPackService>().getCachedTemplatesForRole(entity.semanticRole)
            : RolePropertyPacks.getSuggestionsForRole(entity.semanticRole);
        return ProjectDashboardView(
          rootProject: entity,
          mentionSource: _mentionSource(context, entity),
          resumeNote: switch (ResumeNote.readFrom(entity.customMetadata)) {
            final note? => ResumeNoteCard(note: note, onDone: cubit.clearResumeNote),
            null => null,
          },
          parents: state.parentEntities,
          children: state.childEntities,
          siblings: state.siblingEntities,
          isSiblingCarouselActive: _isSiblingCarouselActive,
          onToggleSiblingCarousel: _toggleSiblingCarousel,
          connections: state.nonHierarchicalConnections,
          roleTemplates: templateList,
          collectionsPanel: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildMetaEntityRow(context, state),
              _buildMembershipPanel(context, entity, state),
            ],
          ),
          topHeaderHeight: headerHeight,
          bottomInset: floatingNavBottomOffset,
          onTapCurrentEntity: () => _openIdentityAndRoleSheet(context, entity),
          onAddConnection: () => _handleAddConnection(context, entity, state),
          onAddToCollection: (optionId) => _handleAddConnection(
            context,
            entity,
            state,
            initialOptionId: optionId,
          ),
          onConnectionReturned: () => cubit.load(),
          onSwitchToFolders: () => setState(() => _projectTabMode = ProjectTabMode.cartelle),
          onSwitchToGraph: () => setState(() => _projectTabMode = ProjectTabMode.grafo),
          onAddThought: (text) => cubit.addBlock(text),
          onUpdateThought: (blockId, text) => cubit.updateBlock(blockId, text),
          onDeleteThought: (blockId) => cubit.deleteBlock(blockId),
          onDeleteBlock: (block) => _handleDeleteBlock(context, block),
          linkedEntityResolver: (block) => cubit.findLinkedSubNodeForBlock(block)?.entity,
          subChildrenByChildId: state.subChildrenByChildId,
        );
      case ProjectTabMode.cartelle:
        return ProjectFolderView(
          rootProject: entity,
          topInset: headerHeight,
          bottomInset: floatingNavBottomOffset,
        );
      case ProjectTabMode.grafo:
        return ProjectGraphView(
          key: _graphKey,
          rootProject: entity,
          topInset: headerHeight,
          bottomInset: floatingNavBottomOffset,
          onNavigationStateChanged: () {
            if (mounted) setState(() {});
          },
        );
    }
  }
}

class _CompactSemanticChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool isActive;
  final VoidCallback onTap;

  const _CompactSemanticChip({
    required this.icon,
    required this.label,
    required this.color,
    this.isActive = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: color.withOpacity(0.3),
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Active Property Item Row with inline editing
class _PropertyItemRow extends StatefulWidget {
  final EntityProperty property;
  final ValueChanged<String> onChanged;
  final VoidCallback onDelete;

  const _PropertyItemRow({
    required this.property,
    required this.onChanged,
    required this.onDelete,
  });

  @override
  State<_PropertyItemRow> createState() => _PropertyItemRowState();
}

class _PropertyItemRowState extends State<_PropertyItemRow> {
  late TextEditingController _valController;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _valController = TextEditingController(text: widget.property.displayValue);
    _focusNode.addListener(() {
      if (!_focusNode.hasFocus) {
        widget.onChanged(_valController.text.trim());
      }
    });
  }

  @override
  void didUpdateWidget(covariant _PropertyItemRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.property.displayValue != widget.property.displayValue && !_focusNode.hasFocus) {
      _valController.text = widget.property.displayValue;
    }
  }

  @override
  void dispose() {
    _valController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // As it would be written in a capture
    final symbol =
        widget.property.type == PropertyType.date ? LifeOsSymbol.date : LifeOsSymbol.property;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.06)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: '${symbol.glyph} ',
                  style: TextStyle(color: symbol.color, fontWeight: FontWeight.bold),
                ),
                TextSpan(text: widget.property.label),
              ]),
              style: const TextStyle(
                color: Colors.white54,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _valController,
              focusNode: _focusNode,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: const InputDecoration(
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              onSubmitted: (val) => widget.onChanged(val.trim()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 14, color: Colors.white38),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: widget.onDelete,
          ),
        ],
      ),
    );
  }
}

class _TechItem extends StatelessWidget {
  final String label;
  final String value;

  const _TechItem({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(label, style: const TextStyle(color: Colors.white38, fontSize: 12)),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(color: Colors.white70, fontSize: 12, fontFamily: 'monospace'),
            ),
          ),
        ],
      ),
    );
  }
}
