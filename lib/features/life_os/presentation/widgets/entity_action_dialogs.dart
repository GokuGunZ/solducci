import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/theme/app_theme.dart';

enum BlockDeleteChoice { cancel, unlinkOnly, deletePermanently }

/// Shows the AlertDialog when deleting a block/sub-node inside a parent entity.
/// If [linkedChild] is provided (this block corresponds to a child node/entity),
/// asks whether to permanently delete the entity/node OR unlink it from the parent.
Future<BlockDeleteChoice> showDeleteBlockDialog(
  BuildContext context, {
  required String blockPreview,
  LifeEntity? linkedChild,
}) async {
  final isSubNode = linkedChild != null;
  final result = await showDialog<BlockDeleteChoice>(
    context: context,
    builder: (dialogCtx) {
      return AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: Colors.white.withOpacity(0.08)),
        ),
        title: Row(
          children: [
            Icon(
              isSubNode ? Icons.account_tree_outlined : Icons.delete_outline_rounded,
              color: isSubNode ? AppTheme.warning : AppTheme.error,
              size: 22,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isSubNode ? 'Elimina sottonodo' : 'Elimina blocco',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF121216),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white.withOpacity(0.06)),
              ),
              child: Text(
                linkedChild?.title ?? blockPreview,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              isSubNode
                  ? 'Questo blocco corrisponde a un nodo/entità figlio. Vuoi scollegarlo dal nodo padre mantenendolo come entità indipendente, oppure eliminarlo definitivamente?'
                  : 'Vuoi eliminare definitivamente questo blocco dal flusso evolutivo?',
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ],
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        actions: [
          if (isSubNode)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.link_off_rounded, size: 17, color: AppTheme.primary),
                  label: const Text(
                    'Scollega dal padre',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: AppTheme.primary.withOpacity(0.6)),
                    backgroundColor: AppTheme.primary.withOpacity(0.12),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => Navigator.of(dialogCtx).pop(BlockDeleteChoice.unlinkOnly),
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  icon: const Icon(Icons.delete_forever_rounded, size: 17, color: Colors.white),
                  label: const Text(
                    'Elimina definitivamente',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.error,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => Navigator.of(dialogCtx).pop(BlockDeleteChoice.deletePermanently),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(BlockDeleteChoice.cancel),
                  child: const Text('Annulla', style: TextStyle(color: Colors.white54)),
                ),
              ],
            )
          else ...[
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(BlockDeleteChoice.cancel),
              child: const Text('Annulla', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.error,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => Navigator.of(dialogCtx).pop(BlockDeleteChoice.deletePermanently),
              child: const Text('Elimina', style: TextStyle(color: Colors.white)),
            ),
          ],
        ],
      );
    },
  );
  return result ?? BlockDeleteChoice.cancel;
}

/// Confirmation dialog for permanently deleting a Seed or LifeEntity.
Future<bool> showDeleteEntityConfirmDialog(
  BuildContext context, {
  required String entityTitle,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) {
      return AlertDialog(
        backgroundColor: const Color(0xFF1A1A20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: Colors.white.withOpacity(0.08)),
        ),
        title: const Row(
          children: [
            Icon(Icons.delete_forever_rounded, color: AppTheme.error, size: 22),
            SizedBox(width: 8),
            Text(
              'Elimina definitivamente',
              style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Text(
          'Sei sicuro di voler eliminare definitivamente "$entityTitle"? Questa azione non può essere annullata.',
          style: const TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Annulla', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.error,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Elimina', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}
