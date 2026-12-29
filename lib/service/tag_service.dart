import 'package:flutter/foundation.dart';
import 'package:solducci/core/context/context_query_specification.dart';
import 'package:solducci/models/tag.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The tag is gone, or belongs to a context the user is no longer part of.
class TagUnavailableException implements Exception {
  const TagUnavailableException();
  @override
  String toString() => 'Questo tag non è più disponibile';
}

class TagNameTakenException implements Exception {
  const TagNameTakenException();
  @override
  String toString() => 'Esiste già un tag con questo nome';
}

/// The rows of [context]: personal tags of [userId], or tags of its groups.
List<Map<String, dynamic>> tagRowsOf(
  List<Map<String, dynamic>> rows,
  ExpenseContext context,
  String userId,
) =>
    rows.where((row) {
      final groupId = row['group_id'] as String?;
      return context.covers(groupId) && (groupId != null || row['user_id'] == userId);
    }).toList();

/// What a picker offers: the tags of the context, plus those already on the item.
/// Without these, saving would silently take off what the picker does not know.
List<Tag> tagsToOffer(List<Tag> ofContext, List<Tag> onItem) => [
      ...ofContext,
      ...onItem.where((tag) => !ofContext.any((t) => t.id == tag.id)),
    ];

/// Service for managing tags with hierarchical support
/// Tags can be organized in parent-child relationships forming a tree structure
class TagService {
  // Singleton pattern
  static final TagService _instance = TagService._internal();
  factory TagService() => _instance;
  TagService._internal();

  final _supabase = Supabase.instance.client;

  /// Real-time tags of [context] with hierarchy built.
  Stream<List<Tag>> stream(ExpenseContext context) =>
      _watch(context).map(_buildTagTree);

  /// Real-time flat list of the tags of [context] (without hierarchy structure)
  Stream<List<Tag>> flatStream(ExpenseContext context) =>
      _watch(context).map(_parseTags);

  Stream<List<Map<String, dynamic>>> _watch(ExpenseContext context) {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return Stream.value([]);

    // A stream takes one plain filter only, and the server already limits the rows
    // to those the user can see: the context is applied here.
    return _supabase
        .from('tags')
        .stream(primaryKey: ['id'])
        .order('name')
        .map((rows) => tagRowsOf(rows, context, userId));
  }

  /// Get a single tag by ID
  Future<Tag?> getTagById(String tagId) async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) return null;

      // Note: we don't filter by user_id here to allow seeing tags on shared tasks
      final response = await _supabase
          .from('tags')
          .select()
          .eq('id', tagId)
          .maybeSingle();

      if (response == null) return null;

      return Tag.fromMap(response);
    } catch (e) {
      return null;
    }
  }

  /// Root tags (without parent) of [context].
  Future<List<Tag>> getRootTags(ExpenseContext context) async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) return [];

      final response = await _supabase
          .from('tags')
          .select()
          .filterByContext(context, currentUserId: userId)
          .isFilter('parent_tag_id', null)
          .order('name');

      return _parseTags(response);
    } catch (e) {
      return [];
    }
  }

  /// Tags that can be put on the items of a document: those of its own context,
  /// whatever the active one is.
  /// Tags already on the items of a document are added, whatever context they are of.
  Future<List<Tag>> getTagsForDocument(String documentId) async {
    final document = await _supabase
        .from('documents')
        .select('group_id')
        .eq('id', documentId)
        .maybeSingle();
    if (document == null) return [];
    final ofContext =
        await getRootTags(ExpenseContext.owning(document['group_id'] as String?));
    return withTagsInUse(ofContext, documentId);
  }

  /// [tags] plus those already on the tasks and resources of a document.
  Future<List<Tag>> withTagsInUse(List<Tag> tags, String documentId) async {
    try {
      final rows = await Future.wait([
        _supabase
            .from('tags')
            .select('*, task_tags!inner(tasks!inner(document_id))')
            .eq('task_tags.tasks.document_id', documentId),
        _supabase
            .from('tags')
            .select('*, resource_item_tags!inner(resource_items!inner(document_id))')
            .eq('resource_item_tags.resource_items.document_id', documentId),
      ]);
      return rows.fold<List<Tag>>(tags, (all, part) => tagsToOffer(all, _parseTags(part)));
    } catch (e) {
      debugPrint('Tags in use not loaded: $e');
      return tags;
    }
  }

  /// Get child tags of a specific parent tag
  Future<List<Tag>> getChildTags(String parentTagId) async {
    try {
      // Note: we don't filter by user_id here as we already have the parentTagId
      final response = await _supabase
          .from('tags')
          .select()
          .eq('parent_tag_id', parentTagId)
          .order('name');

      return _parseTags(response);
    } catch (e) {
      return [];
    }
  }

  /// Get full path of a tag (e.g., "Work > Projects > Client X")
  Future<String> getTagPath(String tagId) async {
    final tag = await getTagById(tagId);
    if (tag == null) return '';

    if (tag.parentTagId == null) {
      return tag.name;
    }

    final parentPath = await getTagPath(tag.parentTagId!);
    return '$parentPath > ${tag.name}';
  }

  /// Get all ancestor tags (parent, grandparent, etc.)
  Future<List<Tag>> getAncestorTags(String tagId) async {
    final ancestors = <Tag>[];
    String? currentId = tagId;

    while (currentId != null) {
      final tag = await getTagById(currentId);
      if (tag == null) break;

      if (tag.parentTagId != null) {
        final parent = await getTagById(tag.parentTagId!);
        if (parent != null) {
          ancestors.insert(0, parent); // Insert at beginning for correct order
        }
      }

      currentId = tag.parentTagId;
    }

    return ancestors;
  }

  /// Get all descendant tags (children, grandchildren, etc.)
  Future<List<Tag>> getDescendantTags(String tagId) async {
    final descendants = <Tag>[];
    final children = await getChildTags(tagId);

    for (final child in children) {
      descendants.add(child);
      final grandchildren = await getDescendantTags(child.id);
      descendants.addAll(grandchildren);
    }

    return descendants;
  }

  /// Create a new tag
  Future<Tag> createTag(Tag tag) async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) {
        throw Exception('User not authenticated');
      }

      // Verify parent tag exists if specified
      if (tag.parentTagId != null) {
        final parent = await getTagById(tag.parentTagId!);
        if (parent == null) {
          throw Exception('Parent tag not found');
        }
      }

      final dataToInsert = tag.toInsertMap();
      dataToInsert['user_id'] = userId;

      final response = await _supabase
          .from('tags')
          .insert(dataToInsert)
          .select()
          .single();

      return Tag.fromMap(response);
    } on PostgrestException catch (e) {
      throw _readable(e);
    } catch (e) {
      rethrow;
    }
  }

  Object _readable(PostgrestException e) =>
      e.code == '23505' ? const TagNameTakenException() : e;

  /// Update an existing tag
  Future<void> updateTag(Tag tag) async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) {
        throw Exception('User not authenticated');
      }

      // Prevent circular reference in hierarchy
      if (tag.parentTagId != null) {
        final descendants = await getDescendantTags(tag.id);
        final descendantIds = descendants.map((t) => t.id).toSet();
        if (descendantIds.contains(tag.parentTagId)) {
          throw Exception('Cannot set parent to a descendant tag (circular reference)');
        }
      }

      final dataToUpdate = tag.toUpdateMap();

      // Who can edit a tag is up to the database: its owner, or any member of its
      // group. A refused change touches no row and raises nothing.
      final changed = await _supabase
          .from('tags')
          .update(dataToUpdate)
          .eq('id', tag.id)
          .select('id');
      if (changed.isEmpty) throw const TagUnavailableException();
    } on PostgrestException catch (e) {
      throw _readable(e);
    } catch (e) {
      rethrow;
    }
  }

  /// Delete a tag
  /// Note: This will set parent_tag_id to null for child tags (via ON DELETE SET NULL)
  Future<void> deleteTag(String tagId) async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) {
        throw Exception('User not authenticated');
      }

      final deleted = await _supabase
          .from('tags')
          .delete()
          .eq('id', tagId)
          .select('id');
      if (deleted.isEmpty) throw const TagUnavailableException();
    } catch (e) {
      rethrow;
    }
  }

  /// Search tags by name
  Future<List<Tag>> searchTags(String query) async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) return [];

      final response = await _supabase
          .from('tags')
          .select()
          .filterByContext(ContextManager().currentContext, currentUserId: userId)
          .ilike('name', '%$query%')
          .order('name');

      return _parseTags(response);
    } catch (e) {
      return [];
    }
  }

  /// Get tags by color
  Future<List<Tag>> getTagsByColor(String color) async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) return [];

      final response = await _supabase
          .from('tags')
          .select()
          .filterByContext(ContextManager().currentContext, currentUserId: userId)
          .eq('color', color)
          .order('name');

      return _parseTags(response);
    } catch (e) {
      return [];
    }
  }

  /// Get tags with advanced states enabled
  Future<List<Tag>> getTagsWithAdvancedStates() async {
    try {
      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) return [];

      final response = await _supabase
          .from('tags')
          .select()
          .filterByContext(ContextManager().currentContext, currentUserId: userId)
          .eq('use_advanced_states', true)
          .order('name');

      return _parseTags(response);
    } catch (e) {
      return [];
    }
  }

  /// Build tag tree structure from flat list
  /// Returns only root tags with childTags populated recursively
  List<Tag> _buildTagTree(List<Map<String, dynamic>> data) {
    if (data.isEmpty) return [];

    // Parse all tags
    final allTags = _parseTags(data);

    // Create a map for quick lookup
    final tagMap = <String, Tag>{};
    for (final tag in allTags) {
      tagMap[tag.id] = tag;
    }

    // Build tree by assigning children to parents
    final rootTags = <Tag>[];

    for (final tag in allTags) {
      if (tag.parentTagId == null) {
        // Root tag
        rootTags.add(tag);
      } else {
        // Child tag - add to parent's childTags
        final parent = tagMap[tag.parentTagId];
        if (parent != null) {
          parent.childTags ??= [];
          parent.childTags!.add(tag);
        } else {
          // Parent not found, treat as root (orphaned)
          rootTags.add(tag);
        }
      }
    }

    // Sort children recursively
    void sortChildren(Tag tag) {
      if (tag.childTags != null && tag.childTags!.isNotEmpty) {
        tag.childTags!.sort((a, b) => a.name.compareTo(b.name));
        for (final child in tag.childTags!) {
          sortChildren(child);
        }
      }
    }

    for (final root in rootTags) {
      sortChildren(root);
    }

    return rootTags;
  }

  /// Parse list of tag maps to Tag objects (flat, no hierarchy)
  List<Tag> _parseTags(List<Map<String, dynamic>> data) {
    final tags = <Tag>[];
    for (final map in data) {
      try {
        tags.add(Tag.fromMap(map));
      } catch (e) {
        // Skip tags that fail to parse
      }
    }
    return tags;
  }

  /// Flatten a tag tree into a list (for display purposes)
  List<Tag> flattenTagTree(List<Tag> rootTags) {
    final flattened = <Tag>[];

    void addTagAndChildren(Tag tag, int depth) {
      flattened.add(tag);
      if (tag.childTags != null) {
        for (final child in tag.childTags!) {
          addTagAndChildren(child, depth + 1);
        }
      }
    }

    for (final root in rootTags) {
      addTagAndChildren(root, 0);
    }

    return flattened;
  }

  /// Get depth level of a tag in the hierarchy (0 = root)
  Future<int> getTagDepth(String tagId) async {
    int depth = 0;
    String? currentId = tagId;

    while (currentId != null) {
      final tag = await getTagById(currentId);
      if (tag == null) break;

      if (tag.parentTagId != null) {
        depth++;
      }

      currentId = tag.parentTagId;
    }

    return depth;
  }
}
