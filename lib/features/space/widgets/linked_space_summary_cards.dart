import 'package:flutter/material.dart';
import 'package:solducci/features/space/models/space_connection.dart';
import 'package:solducci/features/space/services/cross_space_link_service.dart';

/// Dynamically renders one summary card per Space that has at least one
/// [LinkedSpaceDocument] associated with the current entity (e.g. Trip/Event/Outing).
///
/// Renders nothing when [linkedDocuments] is empty.
class LinkedSpaceSummaryCards extends StatelessWidget {
  final List<LinkedSpaceDocument> linkedDocuments;
  final ValueChanged<SolducciSpaceType> onAddForSpace;
  final ValueChanged<LinkedSpaceDocument> onOpenDocument;

  const LinkedSpaceSummaryCards({
    super.key,
    required this.linkedDocuments,
    required this.onAddForSpace,
    required this.onOpenDocument,
  });

  @override
  Widget build(BuildContext context) {
    if (linkedDocuments.isEmpty) {
      return const SizedBox.shrink();
    }

    final grouped = CrossSpaceLinkService.groupBySpaceType(linkedDocuments);
    final orderedSpaces = SolducciSpaceType.linkableDocumentSpaces
        .where((s) => grouped.containsKey(s))
        .toList();

    return Column(
      children: orderedSpaces.map((space) {
        final docs = grouped[space]!;
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Container(
            key: Key('linked_space_card_${space.key}'),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFF141417),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: space.color.withOpacity(0.32), width: 1.2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: space.color.withOpacity(0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(space.icon, color: space.color, size: 18),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${space.label} collegate',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: space.color.withOpacity(0.18),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${docs.length}',
                        style: TextStyle(
                          color: space.color,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Aggiungi ${space.singularLabel}',
                      icon: Icon(Icons.add_circle_outline, color: space.color, size: 20),
                      onPressed: () => onAddForSpace(space),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ...docs.map(
                  (doc) => InkWell(
                    key: Key('linked_doc_${doc.id}'),
                    onTap: () => onOpenDocument(doc),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E1E22),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: space.color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  doc.title,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (doc.description != null &&
                                    doc.description!.isNotEmpty)
                                  Text(
                                    doc.description!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 12,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: Colors.white38,
                            size: 18,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}
