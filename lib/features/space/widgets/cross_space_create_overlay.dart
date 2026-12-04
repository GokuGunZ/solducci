import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/space/models/space_connection.dart';
import 'package:solducci/features/space/services/cross_space_link_service.dart';
import 'package:solducci/features/space/widgets/space_ring_icon.dart';

/// Opens the Cross-Space creation overlay triggered by the Circular Ring icon
/// (`SpaceRingIconButton`) in a Trip, Event, or Outing header.
///
/// Returns the newly created [LinkedSpaceDocument], or `null` if dismissed.
Future<LinkedSpaceDocument?> showCrossSpaceCreateOverlay(
  BuildContext context, {
  required SpaceOrigin origin,
  SolducciSpaceType? preselectedSpace,
  CrossSpaceLinkService? service,
}) {
  final effectiveService = service ?? CrossSpaceLinkService();

  return showModalBottomSheet<LinkedSpaceDocument>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF141417),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) => _CrossSpaceOverlayBody(
      origin: origin,
      initialSpace: preselectedSpace,
      service: effectiveService,
    ),
  );
}

class _CrossSpaceOverlayBody extends StatefulWidget {
  final SpaceOrigin origin;
  final SolducciSpaceType? initialSpace;
  final CrossSpaceLinkService service;

  const _CrossSpaceOverlayBody({
    required this.origin,
    this.initialSpace,
    required this.service,
  });

  @override
  State<_CrossSpaceOverlayBody> createState() => _CrossSpaceOverlayBodyState();
}

class _CrossSpaceOverlayBodyState extends State<_CrossSpaceOverlayBody> {
  SolducciSpaceType? _selectedSpace;
  final _titleController = TextEditingController();
  final _descController = TextEditingController();
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedSpace = widget.initialSpace;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final space = _selectedSpace;
    final title = _titleController.text.trim();
    if (space == null || title.isEmpty) return;

    setState(() {
      _isSaving = true;
      _error = null;
    });

    try {
      final created = await widget.service.createLinkedDocument(
        origin: widget.origin,
        targetSpace: space,
        title: title,
        description: _descController.text.trim(),
      );
      if (mounted) {
        Navigator.pop(context, created);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final linkableSpaces = SolducciSpaceType.linkableDocumentSpaces;

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SpaceRingIcon(size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Collega uno Spazio',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        widget.origin.virtualPath,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: linkableSpaces.map((space) {
                final isSelected = _selectedSpace == space;
                return InkWell(
                  key: Key('cross_space_pick_${space.key}'),
                  onTap: _isSaving
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedSpace = space);
                        },
                  borderRadius: BorderRadius.circular(14),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? space.color.withOpacity(0.22)
                          : const Color(0xFF1E1E22),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isSelected ? space.color : Colors.white12,
                        width: isSelected ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: space.color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(space.icon, color: space.color, size: 17),
                        const SizedBox(width: 6),
                        Text(
                          space.label,
                          style: TextStyle(
                            color: isSelected ? Colors.white : Colors.white70,
                            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
            if (_selectedSpace != null) ...[
              const SizedBox(height: 20),
              TextField(
                key: const Key('cross_space_title_field'),
                controller: _titleController,
                autofocus: true,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                decoration: InputDecoration(
                  labelText: 'Titolo ${_selectedSpace!.singularLabel}',
                  labelStyle: const TextStyle(color: Colors.white54),
                  hintText: 'Es. Itinerario giorno 1, Documenti volo...',
                  hintStyle: const TextStyle(color: Colors.white30),
                  filled: true,
                  fillColor: const Color(0xFF1E1E22),
                  border: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                    borderSide: BorderSide.none,
                  ),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _descController,
                style: const TextStyle(color: Colors.white70, fontSize: 14),
                decoration: const InputDecoration(
                  labelText: 'Nota / Descrizione (opzionale)',
                  labelStyle: TextStyle(color: Colors.white54),
                  filled: true,
                  fillColor: Color(0xFF1E1E22),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Errore: $_error',
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  key: const Key('cross_space_create_btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _selectedSpace!.color,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: (_isSaving || _titleController.text.trim().isEmpty)
                      ? null
                      : _create,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : Icon(_selectedSpace!.icon, size: 18),
                  label: Text(
                    'Crea ${_selectedSpace!.singularLabel} collegata',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
