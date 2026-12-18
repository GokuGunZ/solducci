import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';

/// Where work on an entity stopped, left with "Riprendi da qui" from the bubble.
class ResumeNoteCard extends StatelessWidget {
  static const _color = Color(0xFFEC4899);

  final ResumeNote note;

  /// Removes the note, once work has been taken up again.
  final VoidCallback onDone;

  const ResumeNoteCard({super.key, required this.note, required this.onDone});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      decoration: BoxDecoration(
        color: _color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _color.withOpacity(0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(Icons.bookmark_rounded, color: _color, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Riprendi da qui · ${_when(note.at)}',
                  style: const TextStyle(color: _color, fontSize: 11.5, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  note.text,
                  style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onDone,
            style: TextButton.styleFrom(foregroundColor: Colors.white60),
            child: const Text('Ripreso'),
          ),
        ],
      ),
    );
  }

  static String _when(DateTime at) {
    final local = at.toLocal();
    final now = DateTime.now();
    final days = DateTime(now.year, now.month, now.day)
        .difference(DateTime(local.year, local.month, local.day))
        .inDays;
    final time = DateFormat.Hm('it_IT').format(local);
    return switch (days) {
      0 => 'oggi alle $time',
      1 => 'ieri alle $time',
      _ => DateFormat('d MMM', 'it_IT').format(local),
    };
  }
}
