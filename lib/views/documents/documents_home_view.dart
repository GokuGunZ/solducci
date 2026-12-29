import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/features/space/widgets/space_ring_icon.dart';
import 'package:solducci/models/document.dart';
import 'package:solducci/models/tag.dart';
import 'package:solducci/models/task.dart';
import 'package:solducci/service/context_manager.dart';
import 'package:solducci/service/document_service.dart';
import 'package:solducci/service/tag_service.dart';
import 'package:solducci/widgets/documents/tag_form_dialog.dart';
import 'package:solducci/widgets/documents/task_form.dart';
import 'package:solducci/views/documents/tag_management_view.dart';
import 'package:solducci/widgets/common/glassmorphic_fab.dart';
import 'package:solducci/widgets/common/view_group_picker_sheet.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// NEW: Import new components
import 'package:solducci/core/components/category_scroll_bar/controllers/category_scroll_bar_controller.dart';
import 'package:solducci/views/documents/all_tasks_view.dart';
import 'package:solducci/views/documents/tag_view.dart';

/// Main ToDo List view with tasks organized by tags
///
/// Features:
/// - CategoryScrollBar for tag navigation
/// - All Tasks view + individual tag views
/// - Inline task creation with glassmorphic FAB
/// - Tag management
/// - Swipe navigation between views
class DocumentsHomeView extends StatefulWidget {
  final String? documentId;
  const DocumentsHomeView({super.key, this.documentId});

  @override
  State<DocumentsHomeView> createState() => _DocumentsHomeViewState();
}

class _DocumentsHomeViewState extends State<DocumentsHomeView> {
  final _documentService = DocumentService();
  final _tagService = TagService();

  TodoDocument? _currentDocument;
  List<Tag> _tags = [];
  ExpenseContext? _tagsContext;
  bool _isLoadingTags = true;
  late CategoryScrollBarController<Task, Tag> _categoryController;
  final ValueNotifier<bool> _showAllTaskPropertiesNotifier =
      ValueNotifier<bool>(false);

  StreamSubscription<List<Tag>>? _tagsSubscription;

  // Refresh key to force rebuild of pages
  int _refreshKey = 0;

  // Callback for inline creation (set by AllTasksView)
  VoidCallback? _onStartInlineCreation;

  // Map of tag ID -> inline creation callback (set by TagView instances)
  final Map<String, VoidCallback?> _tagViewCallbacks = {};

  @override
  void initState() {
    super.initState();
    _initializeController();
    _loadTags();
    if (widget.documentId != null) {
      _loadSpecificDocument();
    }
  }

  Future<void> _loadSpecificDocument() async {
    final doc = await _documentService.getDocumentById(widget.documentId!);
    if (doc is TodoDocument && mounted) {
      setState(() {
        _currentDocument = doc;
      });
    }
  }

  void _initializeController() {
    _categoryController = CategoryScrollBarController<Task, Tag>(
      pageController: PageController(initialPage: 0),
      categories: _tags,
      showAllCategory: true,
      onCategoryChanged: (tag, index) {
        debugPrint('Selected category: ${tag?.name ?? "All"}');
      },
      // Don't pass callback - we handle it manually in _buildAddTagButton
    );
  }

  /// The tags shown are those of the list on screen, also when a view mixes contexts.
  ExpenseContext get _documentContext => _currentDocument == null
      ? ContextManager().currentContext
      : ExpenseContext.owning(_currentDocument!.groupId);

  Future<void> _loadTags() async {
    final tagsContext = _documentContext;
    _tagsContext = tagsContext;
    setState(() => _isLoadingTags = true);

    _tagsSubscription?.cancel();

    // Create a completer to wait for first stream emission
    final completer = Completer<void>();
    bool isFirstEmission = true;

    _tagsSubscription = _tagService.stream(tagsContext).listen(
      (tags) {
        if (mounted) {
          setState(() {
            _tags = tags;
            _isLoadingTags = false;
          });
          _categoryController.updateCategories(tags);

          // Complete on first emission
          if (isFirstEmission) {
            isFirstEmission = false;
            if (!completer.isCompleted) {
              completer.complete();
            }
          }
        }
      },
      onError: (error) {
        debugPrint('Error loading tags: $error');
        if (mounted) {
          setState(() => _isLoadingTags = false);
        }
        if (!completer.isCompleted) {
          completer.completeError(error);
        }
      },
    );

    // Wait for first emission
    return completer.future;
  }

  void _refreshCurrentPage() {
    setState(() {
      _refreshKey++;
    });
  }

  Future<dynamic> _showCreateTagDialog() async {
    return await showGeneralDialog<dynamic>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, animation, secondaryAnimation) {
        return TagFormDialog(groupId: _documentContext.groupId);
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        );
      },
    );
  }

  Future<void> _createFirstDocument() async {
    try {
      final currentContext = ContextManager().currentContext;
      String? targetGroupId = currentContext.groupId;
      String? targetUserId = currentContext.isPersonal ? Supabase.instance.client.auth.currentUser?.id : null;

      if (currentContext.isView) {
        final choice = await ViewGroupPickerSheet.show(
          context,
          title: 'My Tasks',
          subtitle: 'Scegli in quale contesto creare questa lista',
        );
        if (choice == null) return;
        if (choice.isPersonal) {
          targetUserId = Supabase.instance.client.auth.currentUser?.id;
          targetGroupId = null;
        } else {
          targetGroupId = choice.groupId;
          targetUserId = null;
        }
      }

      final doc = TodoDocument.create(
        userId: targetUserId,
        groupId: targetGroupId,
        title: targetGroupId != null ? 'Task di Gruppo' : 'Le mie task',
        description: targetGroupId != null ? 'Attività condivise del gruppo' : 'Default todo list',
      );

      final created = await _documentService.createDocument(doc);
      setState(() {
        _currentDocument = created as TodoDocument;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Errore: $e')));
      }
    }
  }

  @override
  void dispose() {
    _tagsSubscription?.cancel();
    _categoryController.dispose();
    _showAllTaskPropertiesNotifier.dispose();
    super.dispose();
  }

  void _showCreateTaskDialog() {
    if (_currentDocument == null) return;

    final currentIndex = _categoryController.currentIndex;

    // If we're on "All Tasks" page (index 0) and have inline creation callback, use it
    if (currentIndex == 0 && _onStartInlineCreation != null) {
      _onStartInlineCreation!();
      return;
    }

    // If we're on a tag page (index > 0) and have inline creation callback for that tag, use it
    if (currentIndex > 0 && currentIndex <= _tags.length) {
      final tag = _tags[currentIndex - 1];
      final tagCallback = _tagViewCallbacks[tag.id];
      if (tagCallback != null) {
        tagCallback();
        return;
      }
    }

    // Fallback: Get current tag if we're on a tag page
    Tag? initialTag;
    if (currentIndex > 0 && currentIndex <= _tags.length) {
      // We're on a tag page (index 1-N are tags)
      initialTag = _tags[currentIndex - 1];
    }

    // For tag pages without inline creation, open the full form with the tag pre-selected
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => TaskForm(
          document: _currentDocument!,
          initialTags: initialTag != null ? [initialTag] : null,
          onTaskSaved: _refreshCurrentPage,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: StreamBuilder<List<TodoDocument>>(
        stream: _documentService
            .watchDocumentsForContext(ContextManager().currentContext, 'todo')
            .map((docs) => docs.cast<TodoDocument>()),
        builder: (context, docSnapshot) {
          // Loading
          if (docSnapshot.connectionState == ConnectionState.waiting && _currentDocument == null) {
            return const Center(child: CircularProgressIndicator());
          }

          // Error
          if (docSnapshot.hasError && _currentDocument == null) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.error_outline, size: 64, color: Colors.red),
                  const SizedBox(height: 16),
                  Text('Errore: ${docSnapshot.error}'),
                ],
              ),
            );
          }

          // Get documents and ensure _currentDocument is included even if cross-context
          final rawDocuments = docSnapshot.data ?? [];
          final documents = List<TodoDocument>.from(rawDocuments);
          if (_currentDocument != null && !documents.any((d) => d.id == _currentDocument!.id)) {
            documents.insert(0, _currentDocument!);
          }

          if (documents.isEmpty) {
            return _buildWelcomeScreen();
          }

          // Ensure _currentDocument is set and valid
          if (_currentDocument == null || !documents.any((d) => d.id == _currentDocument!.id)) {
            if (widget.documentId != null) {
              _currentDocument = documents.firstWhere(
                (d) => d.id == widget.documentId,
                orElse: () => documents.first,
              );
            } else {
              _currentDocument = documents.first;
            }
          }

          if (_tagsContext != _documentContext) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _tagsContext != _documentContext) _loadTags();
            });
          }

          // Loading tags
          if (_isLoadingTags) {
            return const Center(child: CircularProgressIndicator());
          }

          // Main UI with CategoryScrollBar
          return _buildMainUI(documents);
        },
      ),
      floatingActionButton: GlassmorphicFAB(
        onPressed: _showCreateTaskDialog,
        primaryColor: const Color(0xFF6366F1),
      ),
    );
  }

  Widget _buildWelcomeScreen() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.check_circle_outline,
              size: 120,
              color: Colors.purple[300],
            ),
            const SizedBox(height: 32),
            Text(
              'Benvenuto in ToDo Lists!',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: Colors.purple[700],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Questa versione usa i nuovi componenti riutilizzabili',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 32),
            ElevatedButton(
              onPressed: _createFirstDocument,
              child: const Text('Crea la tua prima lista'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMainUI(List<TodoDocument> documents) {
    return Container(
      color: const Color(0xFF09090B),
      child: Column(
        children: [
          // Frosted glass AppBar with integrated page indicators
          _buildAppBar(documents),

          // PageView with lists (using controller from CategoryScrollBar)
          Expanded(
            child: PageView.builder(
              key: ValueKey('page_view_${_currentDocument?.id}_$_refreshKey'),
              controller: _categoryController.pageController,
              onPageChanged: _categoryController.onPageChanged,
              itemCount: _categoryController.totalPages,
              itemBuilder: (context, index) {
                // Get category for this page
                final category = _categoryController.getCategoryAtIndex(
                  index,
                );

                // All tasks
                if (category == null) {
                  return AllTasksView(
                    key: ValueKey(
                      'all_tasks_${_currentDocument?.id}_$_refreshKey',
                    ),
                    document: _currentDocument!,
                    showAllPropertiesNotifier: _showAllTaskPropertiesNotifier,
                    availableTags: _tags,
                    onInlineCreationCallbackChanged: (callback) {
                      _onStartInlineCreation = callback;
                    },
                  );
                }

                // Tag-specific view
                return TagView(
                  key: ValueKey('tag_view_${category.id}_$_refreshKey'),
                  document: _currentDocument!,
                  tag: category,
                  showAllPropertiesNotifier: _showAllTaskPropertiesNotifier,
                  availableTags: _tags,
                  onInlineCreationCallbackChanged: (callback) {
                    _tagViewCallbacks[category.id] = callback;
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppBar(List<TodoDocument> documents) {
    final contextManager = ContextManager();

    return ClipRRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF09090B).withOpacity(0.85),
            border: const Border(
              bottom: BorderSide(color: Colors.white10, width: 1.0),
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Back button, title and toggle button
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      // Back to space button
                      IconButton(
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                        onPressed: () {
                          if (Navigator.of(context).canPop()) {
                            Navigator.of(context).pop();
                          }
                        },
                      ),
                      const SizedBox(width: 4),
                      // Title & Context subtitle with interactive document switcher
                      Expanded(
                        child: InkWell(
                          onTap: () => _showDocumentPicker(documents),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        _currentDocument?.title ?? 'Task e Attività',
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                          letterSpacing: -0.4,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Container(
                                      padding: const EdgeInsets.all(2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF6366F1).withOpacity(0.2),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Icon(
                                        Icons.keyboard_arrow_down,
                                        color: Color(0xFF818CF8),
                                        size: 16,
                                      ),
                                    ),
                                  ],
                                ),
                                ListenableBuilder(
                                  listenable: contextManager,
                                  builder: (context, _) {
                                    final contextName = contextManager.contextDisplayName;
                                    final listCount = documents.length;
                                    final subtitle = '$contextName • $listCount ${listCount == 1 ? 'lista' : 'liste'}';
                                    return Text(
                                      subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Colors.white54,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      // Parallel Space World (Circular Ring)
                      SpaceRingIconButton(
                        buttonKey: const Key('tasks_parallel_space_btn'),
                        tooltip: 'Task da altri Spazi',
                        onPressed: () => context.push('/space/parallel/todo'),
                      ),
                      // Switch list folder button
                      IconButton(
                        icon: const Icon(
                          Icons.folder_open_outlined,
                          color: Color(0xFF818CF8),
                          size: 20,
                        ),
                        tooltip: 'Cambia lista',
                        onPressed: () => _showDocumentPicker(documents),
                      ),
                      // Toggle button for showing all properties
                      ValueListenableBuilder<bool>(
                        valueListenable: _showAllTaskPropertiesNotifier,
                        builder: (context, showAll, child) {
                          return IconButton(
                            icon: Icon(
                              showAll ? Icons.edit_off : Icons.edit,
                              color: showAll
                                  ? const Color(0xFF6366F1)
                                  : Colors.white70,
                              size: 20,
                            ),
                            onPressed: () {
                              _showAllTaskPropertiesNotifier.value = !showAll;
                            },
                            tooltip: showAll
                                ? 'Nascondi proprietà vuote'
                                : 'Mostra tutte le proprietà',
                          );
                        },
                      ),
                      // Tag management button
                      IconButton(
                        icon: const Icon(
                          Icons.label_outline,
                          color: Color(0xFF818CF8),
                          size: 20,
                        ),
                        tooltip: 'Gestione Tag',
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const TagManagementView(),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                // Page indicators (integrated dot necklace)
                _buildPageIndicator(),
                const SizedBox(height: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPageIndicator() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
        height: 56, // Fixed height to prevent vertical oscillation
        child: Center(
          child: ListenableBuilder(
            listenable: _categoryController,
            builder: (context, _) {
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // "Tutte" indicator (page 0)
                    _buildDot(0, 'Tutte', null, null),

                    // Tag indicators (pages 1 to N)
                    for (int i = 0; i < _tags.length; i++)
                      _buildDot(
                        i + 1,
                        _tags[i].name,
                        _tags[i].iconData,
                        _tags[i].colorObject,
                      ),

                    // Add tag button
                    _buildAddTagButton(),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildDot(int index, String label, IconData? icon, Color? color) {
    final isActive = _categoryController.currentIndex == index;
    final dotColor = color ?? const Color(0xFF6366F1);

    return GestureDetector(
      onTap: () {
        _categoryController.selectCategoryByIndex(index);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: EdgeInsets.symmetric(
          horizontal: isActive ? 12 : 0,
          vertical: isActive ? 6 : 0,
        ),
        decoration: BoxDecoration(
          gradient: isActive
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    dotColor.withOpacity(0.7),
                    dotColor.withOpacity(0.5),
                  ],
                )
              : null,
          borderRadius: BorderRadius.circular(20),
          boxShadow: isActive
              ? [
                  BoxShadow(
                    color: dotColor.withOpacity(0.5),
                    blurRadius: 12,
                    spreadRadius: 1,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Icon inside glass circle
            ClipOval(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                child: Container(
                  width: isActive ? 24 : 32,
                  height: isActive ? 24 : 32,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isActive
                          ? [
                              Colors.white.withOpacity(0.4),
                              Colors.white.withOpacity(0.2),
                            ]
                          : [
                              dotColor.withOpacity(0.8),
                              dotColor.withOpacity(0.6),
                            ],
                    ),
                    border: Border.all(
                      color: isActive
                          ? Colors.white.withOpacity(0.7)
                          : Color.lerp(
                              dotColor,
                              Colors.white,
                              0.3,
                            )!.withOpacity(0.7),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: dotColor.withOpacity(isActive ? 0.3 : 0.5),
                        blurRadius: isActive ? 6 : 8,
                        offset: Offset(0, isActive ? 2 : 3),
                      ),
                    ],
                  ),
                  child: Icon(
                    icon ?? Icons.list,
                    color: Colors.white,
                    size: isActive ? 14 : 18,
                    shadows: const [
                      Shadow(
                        color: Colors.black26,
                        blurRadius: 3,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Label (only when active)
            if (isActive) ...[
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  shadows: [
                    Shadow(
                      color: Colors.black26,
                      blurRadius: 3,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAddTagButton() {
    return GestureDetector(
      onTap: () async {
        // Store current tag IDs before opening dialog
        final tagIdsBefore = _tags.map((t) => t.id).toSet();

        final result = await _showCreateTagDialog();

        // If dialog returned true (success), reload tags and navigate
        if (result == true && mounted) {
          debugPrint('Tag created successfully, reloading tags...');

          // Force reload tags (like AllTasksView does with TaskListRefreshRequested)
          // This will wait for the stream to emit updated tags
          await _loadTags();

          debugPrint('Tags reloaded, searching for new tag...');

          // Now find the new tag and navigate to it
          try {
            final newTag = _tags.firstWhere(
              (t) => !tagIdsBefore.contains(t.id),
            );
            final newTagIndex =
                _tags.indexOf(newTag) + 1; // +1 because index 0 is "All"
            debugPrint('New tag found: ${newTag.name} at index $newTagIndex');
            _categoryController.selectCategoryByIndex(newTagIndex);
          } catch (e) {
            debugPrint('New tag not found after reload: $e');
          }
        }
      },
      child: ClipOval(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 4),
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFF6366F1).withOpacity(0.8),
                  const Color(0xFF4F46E5).withOpacity(0.6),
                ],
              ),
              border: Border.all(
                color: Colors.white.withOpacity(0.6),
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF6366F1).withOpacity(0.4),
                  blurRadius: 6,
                  spreadRadius: 0.5,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: const Icon(
              Icons.add,
              color: Colors.white,
              size: 14,
              shadows: [
                Shadow(
                  color: Colors.black26,
                  blurRadius: 2,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showDocumentPicker(List<TodoDocument> documents) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141417),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Liste Task',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        _showCreateDocumentDialog();
                      },
                      icon: const Icon(Icons.add, size: 18, color: Color(0xFF818CF8)),
                      label: const Text(
                        'Nuova Lista',
                        style: TextStyle(
                          color: Color(0xFF818CF8),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.45,
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: documents.length,
                    separatorBuilder: (_, __) => const Divider(color: Colors.white10, height: 1),
                    itemBuilder: (context, index) {
                      final doc = documents[index];
                      final isSelected = doc.id == _currentDocument?.id;

                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        leading: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFF6366F1).withOpacity(0.2)
                                : const Color(0xFF1C1C21),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF6366F1).withOpacity(0.5)
                                  : Colors.white12,
                            ),
                          ),
                          child: Icon(
                            Icons.checklist_rounded,
                            color: isSelected ? const Color(0xFF818CF8) : Colors.white54,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          doc.title,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                            color: isSelected ? Colors.white : Colors.white70,
                          ),
                        ),
                        subtitle: doc.description != null && doc.description!.isNotEmpty
                            ? Text(
                                doc.description!,
                                style: const TextStyle(fontSize: 12, color: Colors.white38),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              )
                            : null,
                        trailing: isSelected
                            ? const Icon(Icons.check_circle, color: Color(0xFF6366F1), size: 22)
                            : null,
                        onTap: () {
                          Navigator.pop(context);
                          if (!isSelected) {
                            setState(() {
                              _currentDocument = doc;
                              _refreshKey++;
                            });
                          }
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showCreateDocumentDialog() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF18181D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Nuova Lista Task', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Nome lista (es. Progetti)',
            hintStyle: TextStyle(color: Colors.white38),
            border: UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFF6366F1))),
          ),
          onSubmitted: (val) => Navigator.pop(context, val.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annulla', style: TextStyle(color: Colors.white54)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text(
              'Crea',
              style: TextStyle(color: Color(0xFF818CF8), fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (result != null && result.isNotEmpty) {
      final currentContext = ContextManager().currentContext;
      String? targetGroupId = currentContext.groupId;
      String? targetUserId = currentContext.isPersonal ? Supabase.instance.client.auth.currentUser?.id : null;

      if (currentContext.isView) {
        if (!mounted) return;
        final choice = await ViewGroupPickerSheet.show(
          context,
          title: 'Nuova Lista',
          subtitle: 'Scegli in quale contesto creare questa lista',
        );
        if (choice == null) return;
        if (choice.isPersonal) {
          targetUserId = Supabase.instance.client.auth.currentUser?.id;
          targetGroupId = null;
        } else {
          targetGroupId = choice.groupId;
          targetUserId = null;
        }
      }

      final newDoc = Document.fromMap({
        'id': '',
        'user_id': targetUserId,
        'group_id': targetGroupId,
        'document_type': 'todo',
        'title': result,
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });

      final created = await _documentService.createDocument(newDoc);
      if (mounted && created is TodoDocument) {
        setState(() {
          _currentDocument = created;
          _refreshKey++;
        });
      }
    }
  }
}
