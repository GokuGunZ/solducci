import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/space/services/space_service.dart';
import 'package:solducci/models/space_items.dart';

const _accent = Color(0xFF10B981);
const _previewLimit = 5;

/// Trip "Dispensa Viaggio" card: open action in the header, a live preview of
/// the pantry list and an inline field to quickly add an item.
class TripPantryCard extends StatefulWidget {
  /// The trip's ghost pantry document, or `null` when not activated yet.
  final String? pantryDocumentId;
  final bool isBusy;

  /// Opens (or, when [pantryDocumentId] is null, creates) the pantry.
  final VoidCallback onOpenOrCreate;

  /// Test seams; default to [SpaceService].
  final Stream<List<PantryItem>> Function(String documentId)? watchItems;
  final Future<void> Function(String documentId, String name)? addItem;

  const TripPantryCard({
    super.key,
    required this.pantryDocumentId,
    required this.isBusy,
    required this.onOpenOrCreate,
    this.watchItems,
    this.addItem,
  });

  @override
  State<TripPantryCard> createState() => _TripPantryCardState();
}

class _TripPantryCardState extends State<TripPantryCard> {
  final _controller = TextEditingController();
  Stream<List<PantryItem>>? _items;
  bool _adding = false;

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(covariant TripPantryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pantryDocumentId != widget.pantryDocumentId) _subscribe();
  }

  void _subscribe() {
    final id = widget.pantryDocumentId;
    _items = (id == null || id.isEmpty)
        ? null
        : (widget.watchItems ?? SpaceService().watchPantryItems)(id);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _quickAdd() async {
    final id = widget.pantryDocumentId;
    final name = _controller.text.trim();
    if (id == null || name.isEmpty || _adding) return;

    setState(() => _adding = true);
    try {
      final add = widget.addItem ?? _defaultAdd;
      await add(id, name);
      HapticFeedback.lightImpact();
      _controller.clear();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Errore aggiunta in dispensa: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  static Future<void> _defaultAdd(String documentId, String name) async {
    final now = DateTime.now();
    await SpaceService().createPantryItem(PantryItem(
      id: '',
      documentId: documentId,
      name: name,
      createdAt: now,
      updatedAt: now,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final hasPantry = _items != null;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF141417),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _accent.withOpacity(0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.kitchen_outlined, color: _accent, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Dispensa Viaggio',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (hasPantry)
                TextButton.icon(
                  key: const Key('ghost_pantry_open_btn'),
                  onPressed: widget.isBusy ? null : widget.onOpenOrCreate,
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Apri'),
                  style: TextButton.styleFrom(
                    foregroundColor: _accent,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (!hasPantry) ..._buildActivate() else ..._buildPreviewAndQuickAdd(),
        ],
      ),
    );
  }

  List<Widget> _buildActivate() => [
        const Text(
          'Crea una dispensa isolata dedicata a questo viaggio senza mischiarla con quella di casa.',
          style: TextStyle(color: Colors.white60, fontSize: 13),
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            key: const Key('ghost_pantry_action_btn'),
            style: ElevatedButton.styleFrom(
              backgroundColor: _accent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: widget.isBusy ? null : widget.onOpenOrCreate,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text(
              'Attiva Dispensa Viaggio',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ];

  List<Widget> _buildPreviewAndQuickAdd() => [
        StreamBuilder<List<PantryItem>>(
          stream: _items,
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(minHeight: 2, color: _accent),
              );
            }
            final items = snapshot.data!;
            if (items.isEmpty) {
              return const Text(
                'La dispensa è vuota: aggiungi cosa portare.',
                style: TextStyle(color: Colors.white54, fontSize: 13),
              );
            }
            final extra = items.length - _previewLimit;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...items.take(_previewLimit).map(
                      (item) => Padding(
                        key: Key('pantry_preview_${item.id}'),
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            const Icon(Icons.circle, size: 6, color: _accent),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                item.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 14),
                              ),
                            ),
                            if (item.category != null && item.category!.isNotEmpty)
                              Text(
                                item.category!,
                                style: const TextStyle(color: Colors.white38, fontSize: 11),
                              ),
                          ],
                        ),
                      ),
                    ),
                if (extra > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      extra == 1 ? '+1 altro elemento' : '+$extra altri elementi',
                      style: const TextStyle(color: Colors.white38, fontSize: 12),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('pantry_quick_add_field'),
                controller: _controller,
                enabled: !_adding,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _quickAdd(),
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: const InputDecoration(
                  hintText: 'Aggiungi alla dispensa…',
                  hintStyle: TextStyle(color: Colors.white30),
                  isDense: true,
                  filled: true,
                  fillColor: Color(0xFF1E1E22),
                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            IconButton(
              key: const Key('pantry_quick_add_btn'),
              tooltip: 'Aggiungi',
              onPressed: _adding ? null : _quickAdd,
              icon: _adding
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: _accent),
                    )
                  : const Icon(Icons.add_circle, color: _accent),
            ),
          ],
        ),
      ];
}
