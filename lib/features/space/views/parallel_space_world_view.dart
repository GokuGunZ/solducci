import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/space/models/space_connection.dart';
import 'package:solducci/features/space/services/cross_space_link_service.dart';
import 'package:solducci/features/space/widgets/space_ring_icon.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';

/// Parallel Space World browser: displays all documents of [spaceType] created
/// from other Spaces as a real 3-level nested folder tree:
/// `Time Management` -> `Viaggi` / `Serate` / `Evento` -> `<Nome>` -> items.
class ParallelSpaceWorldView extends StatefulWidget {
  final SolducciSpaceType spaceType;
  final CrossSpaceLinkService? service;

  const ParallelSpaceWorldView({
    super.key,
    required this.spaceType,
    this.service,
  });

  @override
  State<ParallelSpaceWorldView> createState() => _ParallelSpaceWorldViewState();
}

class _ParallelSpaceWorldViewState extends State<ParallelSpaceWorldView> {
  late final CrossSpaceLinkService _service;
  final _contextManager = ContextManager();
  bool _isLoading = true;
  Map<String, List<LinkedSpaceDocument>> _foldersByPath = const {};

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? CrossSpaceLinkService();
    _contextManager.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _contextManager.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _isLoading = true);
    final grouped = await _service.getParallelWorldByPath(widget.spaceType);
    if (!mounted) return;
    setState(() {
      _foldersByPath = grouped;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final space = widget.spaceType;

    return Scaffold(
      backgroundColor: const Color(0xFF09090B),
      appBar: SolducciAppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Row(
          children: [
            const SpaceRingIcon(size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${space.label} · Spazi Collegati',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: _buildBody(space),
    );
  }

  Widget _buildBody(SolducciSpaceType space) {
    if (_isLoading) {
      return Center(child: CircularProgressIndicator(color: space.color));
    }

    final allDocs = _foldersByPath.values.expand((list) => list).toList();
    if (allDocs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SpaceRingIcon(size: 48),
              const SizedBox(height: 16),
              Text(
                'Nessuna ${space.singularLabel.toLowerCase()} collegata da altri Spazi',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Apri un Viaggio, una Serata o un Evento e tocca la corona circolare nell\'header per creare elementi collegati.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white54, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    final tree = CrossSpaceLinkService.buildNestedFolderTree(allDocs);
    final rootNames = tree.keys.toList()..sort();

    return RefreshIndicator(
      color: space.color,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: rootNames.map((rootName) {
          final categories = tree[rootName]!;
          final catNames = categories.keys.toList()..sort();

          return Container(
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: const Color(0xFF141417),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: space.color.withOpacity(0.28)),
            ),
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                initiallyExpanded: true,
                leading: Icon(Icons.folder_special_rounded, color: space.color, size: 22),
                title: Text(
                  rootName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                iconColor: Colors.white54,
                collapsedIconColor: Colors.white38,
                childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                children: catNames.map((catName) {
                  final itemsByEvent = categories[catName]!;
                  final eventNames = itemsByEvent.keys.toList()..sort();

                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1B1B20),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: ExpansionTile(
                      initiallyExpanded: true,
                      leading: Icon(
                        _iconForCategory(catName),
                        color: space.color.withOpacity(0.9),
                        size: 18,
                      ),
                      title: Text(
                        catName,
                        style: TextStyle(
                          color: space.color,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      iconColor: Colors.white54,
                      collapsedIconColor: Colors.white38,
                      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                      children: eventNames.map((eventName) {
                        final docs = itemsByEvent[eventName]!;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF141417),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white10),
                          ),
                          child: ExpansionTile(
                            initiallyExpanded: true,
                            leading: const Icon(
                              Icons.subdirectory_arrow_right_rounded,
                              color: Colors.white54,
                              size: 16,
                            ),
                            title: Text(
                              eventName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            trailing: Text(
                              '${docs.length}',
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 12,
                              ),
                            ),
                            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                            children: docs
                                .map(
                                  (doc) => ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: Icon(space.icon, color: space.color, size: 17),
                                    title: Text(
                                      doc.title,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w500,
                                        fontSize: 13,
                                      ),
                                    ),
                                    subtitle: (doc.description != null &&
                                            doc.description!.isNotEmpty)
                                        ? Text(
                                            doc.description!,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white54,
                                              fontSize: 11,
                                            ),
                                          )
                                        : null,
                                    trailing: const Icon(
                                      Icons.chevron_right_rounded,
                                      color: Colors.white38,
                                      size: 18,
                                    ),
                                    onTap: () => context.push(doc.detailRoute),
                                  ),
                                )
                                .toList(),
                          ),
                        );
                      }).toList(),
                    ),
                  );
                }).toList(),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  IconData _iconForCategory(String category) {
    switch (category) {
      case 'Viaggi':
        return Icons.flight_takeoff_rounded;
      case 'Serate':
        return Icons.local_bar_rounded;
      case 'Evento':
      case 'Eventi':
        return Icons.event_rounded;
      default:
        return Icons.folder_rounded;
    }
  }
}
