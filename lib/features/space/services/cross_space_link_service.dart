import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:solducci/core/context/context_query_specification.dart';
import 'package:solducci/features/space/models/space_connection.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Service managing cross-space linked documents via `documents.metadata['space_origin']`.
///
/// Inherits 100% of existing `documents` RLS and context isolation without requiring
/// extra schema migrations.
class CrossSpaceLinkService {
  static final CrossSpaceLinkService _instance = CrossSpaceLinkService._internal();
  factory CrossSpaceLinkService() => _instance;
  CrossSpaceLinkService._internal();

  final _supabase = Supabase.instance.client;
  final _contextManager = ContextManager();

  final _refreshTrigger = StreamController<void>.broadcast();
  void notifyChanged() => _refreshTrigger.add(null);

  /// Fetches all linked documents whose `metadata.space_origin.source_document_id`
  /// matches [sourceDocumentId].
  Future<List<LinkedSpaceDocument>> getLinkedDocumentsForSource(
    String sourceDocumentId,
  ) async {
    try {
      final rows = await _supabase
          .from('documents')
          .select('id, title, description, document_type, metadata, updated_at')
          .eq('metadata->space_origin->>source_document_id', sourceDocumentId)
          .order('updated_at', ascending: false);

      return (rows as List)
          .map((r) => LinkedSpaceDocument.fromDocumentRow(r as Map<String, dynamic>))
          .whereType<LinkedSpaceDocument>()
          .toList();
    } catch (e) {
      debugPrint('CrossSpaceLinkService.getLinkedDocumentsForSource error: $e');
      return const <LinkedSpaceDocument>[];
    }
  }

  /// Creates a new document in [targetSpace] linked to [origin], inheriting
  /// the exact `(user_id, group_id)` ownership of [origin.sourceDocumentId].
  Future<LinkedSpaceDocument> createLinkedDocument({
    required SpaceOrigin origin,
    required SolducciSpaceType targetSpace,
    required String title,
    String? description,
  }) async {
    final parentDoc = await _supabase
        .from('documents')
        .select('user_id, group_id')
        .eq('id', origin.sourceDocumentId)
        .single();

    final nowIso = DateTime.now().toIso8601String();
    final metadata = <String, dynamic>{
      'space_origin': origin.toMap(),
      // Sets folder path so Notes/folders reflect "Time Management > Viaggi > Nome"
      'folder': origin.virtualPath,
    };

    final inserted = await _supabase
        .from('documents')
        .insert({
          'document_type': targetSpace.documentType,
          'title': title.trim(),
          'description': (description != null && description.trim().isNotEmpty)
              ? description.trim()
              : null,
          'user_id': parentDoc['user_id'],
          'group_id': parentDoc['group_id'],
          'created_at': nowIso,
          'updated_at': nowIso,
          'metadata': metadata,
        })
        .select('id, title, description, document_type, metadata, updated_at')
        .single();

    notifyChanged();
    return LinkedSpaceDocument.fromDocumentRow(inserted)!;
  }

  /// Fetches all cross-space linked documents belonging to [spaceType] in the
  /// active context, for rendering the Parallel Space World folder browser.
  Future<Map<String, List<LinkedSpaceDocument>>> getParallelWorldByPath(
    SolducciSpaceType spaceType, {
    ExpenseContext? contextOverride,
  }) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return const {};

    final ctx = contextOverride ?? _contextManager.currentContext;
    try {
      final rows = await _supabase
          .from('documents')
          .select('id, title, description, document_type, metadata, updated_at')
          .eq('document_type', spaceType.documentType)
          .filterByContext(ctx, currentUserId: userId)
          .order('updated_at', ascending: false);

      final linked = (rows as List)
          .map((r) => LinkedSpaceDocument.fromDocumentRow(r as Map<String, dynamic>))
          .whereType<LinkedSpaceDocument>()
          .toList();

      return groupByVirtualPath(linked);
    } catch (e) {
      debugPrint('CrossSpaceLinkService.getParallelWorldByPath error: $e');
      return const {};
    }
  }

  /// Pure helper grouping linked documents by their hierarchical `virtualPath`.
  static Map<String, List<LinkedSpaceDocument>> groupByVirtualPath(
    List<LinkedSpaceDocument> items,
  ) {
    final grouped = <String, List<LinkedSpaceDocument>>{};
    for (final item in items) {
      grouped.putIfAbsent(item.origin.virtualPath, () => []).add(item);
    }
    return grouped;
  }

  /// Pure helper grouping linked documents by [SolducciSpaceType].
  static Map<SolducciSpaceType, List<LinkedSpaceDocument>> groupBySpaceType(
    List<LinkedSpaceDocument> items,
  ) {
    final grouped = <SolducciSpaceType, List<LinkedSpaceDocument>>{};
    for (final item in items) {
      grouped.putIfAbsent(item.spaceType, () => []).add(item);
    }
    return grouped;
  }
}
