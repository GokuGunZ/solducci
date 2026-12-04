import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/space/models/space_connection.dart';
import 'package:solducci/features/space/services/cross_space_link_service.dart';
import 'package:solducci/features/space/widgets/space_ring_icon.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/widgets/solducci_app_bar.dart';

/// Parallel Space World browser: displays all documents of [spaceType] that were
/// created from other Spaces, organized by hierarchical virtual folder path
/// (e.g. `Time Management > Viaggi > Weekend a Lisbona`).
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

    if (_foldersByPath.isEmpty) {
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
                'Apri un Viaggio o un Evento e tocca la corona circolare nell\'header per creare elementi collegati.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white54, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    final paths = _foldersByPath.keys.toList()..sort();

    return RefreshIndicator(
      color: space.color,
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: paths.length,
        itemBuilder: (context, index) {
          final path = paths[index];
          final docs = _foldersByPath[path]!;

          return Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF141417),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: space.color.withOpacity(0.28)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.folder_special_rounded, color: space.color, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        path,
                        style: TextStyle(
                          color: space.color,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      '${docs.length}',
                      style: const TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ...docs.map(
                  (doc) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(space.icon, color: space.color, size: 18),
                    title: Text(
                      doc.title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: (doc.description != null && doc.description!.isNotEmpty)
                        ? Text(
                            doc.description!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white54, fontSize: 12),
                          )
                        : null,
                    trailing: const Icon(
                      Icons.chevron_right_rounded,
                      color: Colors.white38,
                      size: 18,
                    ),
                    onTap: () => context.push(doc.detailRoute),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
