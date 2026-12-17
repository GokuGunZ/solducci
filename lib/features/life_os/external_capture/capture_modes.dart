import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/external_capture/capture_controller.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';

/// What the floating icon opens on, in the order of the wheel.
enum CaptureMode {
  capture(
    name: 'Cattura',
    icon: Icons.edit_note_rounded,
    color: Color(0xFF8B5CF6),
    purpose: 'Metti al sicuro un pensiero',
    explanation: 'Scrivi e invia, senza decidere subito che cosa sia. '
        'La forma arriva dopo, se serve.',
  ),
  recent(
    name: 'Recenti',
    icon: Icons.history_rounded,
    color: Color(0xFF3B82F6),
    purpose: 'Riprendi il filo',
    explanation: 'Le ultime cose che hai toccato. Aprine una, '
        'oppure aggiungile un pensiero prima che sfugga.',
  ),
  favorites(
    name: 'Preferiti',
    icon: Icons.star_rounded,
    color: Color(0xFFF59E0B),
    purpose: 'Torna a ciò che hai scelto',
    explanation: 'Le entità che hai segnato come importanti, '
        'a portata di mano da qualsiasi app.',
  ),
  review(
    name: 'Raccolta',
    icon: Icons.eco_outlined,
    color: Color(0xFF10B981),
    purpose: 'Dai uno sguardo ai semi',
    explanation: 'Pochi semi alla volta: collegali, falli crescere o lasciali riposare. '
        'Nessuna scadenza, nessun arretrato.',
    available: false,
  ),
  resume(
    name: 'Riprendi da qui',
    icon: Icons.bookmark_outline_rounded,
    color: Color(0xFFEC4899),
    purpose: 'Lascia un segno prima di staccare',
    explanation: 'Annota dove sei arrivato in un progetto: '
        'sarà la prima cosa che vedi quando lo riapri.',
    available: false,
  ),
  week(
    name: 'Settimana',
    icon: Icons.calendar_view_week_rounded,
    color: Color(0xFF6366F1),
    purpose: 'Ricorda la direzione',
    explanation: 'I due o tre fuochi che hai scelto per la settimana. '
        'Binari da seguire, non un\'agenda da rispettare.',
    available: false,
  );

  const CaptureMode({
    required this.name,
    required this.icon,
    required this.color,
    required this.purpose,
    required this.explanation,
    this.available = true,
  });

  final String name;
  final IconData icon;
  final Color color;
  final String purpose;
  final String explanation;

  /// False for what is announced but not there yet.
  final bool available;
}

/// A mode's face on the wheel, shaped like the capture bar it takes the place of.
class CaptureModeCard extends StatelessWidget {
  final CaptureMode mode;
  final bool isFront;
  final VoidCallback onTap;

  const CaptureModeCard({
    super.key,
    required this.mode,
    required this.isFront,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isFront,
      label: 'Modalità ${mode.name}',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: const Color(0xFF18181B),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: mode.color.withOpacity(isFront ? 0.85 : 0.4),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(color: mode.color.withOpacity(isFront ? 0.25 : 0.08), blurRadius: 14),
            ],
          ),
          child: Row(
            children: [
              Icon(mode.icon, color: mode.color, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  mode.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (!mode.available)
                const Text('In arrivo', style: TextStyle(color: Colors.white54, fontSize: 11)),
            ],
          ),
        ),
      ),
    );
  }
}

/// What a mode is for and, once it exists, its content.
class CaptureModePanel extends StatelessWidget {
  final CaptureMode mode;
  final CaptureController controller;
  final ValueChanged<LifeEntity> onAddTo;

  const CaptureModePanel({
    super.key,
    required this.mode,
    required this.controller,
    required this.onAddTo,
  });

  @override
  Widget build(BuildContext context) {
    final hasContent = mode == CaptureMode.recent || mode == CaptureMode.favorites;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF18181B),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: mode.color.withOpacity(0.35)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          children: [
            _buildExplanation(),
            if (hasContent) ..._buildContent(),
          ],
        ),
      ),
    );
  }

  Widget _buildExplanation() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(mode.icon, color: mode.color, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  mode.purpose,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            mode.explanation,
            style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.4),
          ),
          if (!mode.available) ...[
            const SizedBox(height: 8),
            Text(
              'Questa modalità non è ancora disponibile.',
              style: TextStyle(color: mode.color, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildContent() {
    final isRecent = mode == CaptureMode.recent;
    final entities = isRecent ? controller.recentEntities : controller.favoriteEntities;
    if (entities.isNotEmpty) return [for (final entity in entities) _buildEntity(entity)];
    return switch (controller.entitiesStatus) {
      LoadStatus.loading => [_message('Carico…')],
      LoadStatus.failed => [
          _message('Non riesco a caricare l\'elenco.'),
          TextButton(onPressed: controller.reloadEntities, child: const Text('Riprova')),
        ],
      LoadStatus.ready => [
          _message(isRecent
              ? 'Ancora niente in "${controller.destinationName}".'
              : 'Nessun preferito in "${controller.destinationName}". '
                  'Segnane uno con la stella, nell\'app.'),
        ],
    };
  }

  Widget _message(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Text(text, style: const TextStyle(color: Colors.white54, fontSize: 13)),
      );

  Widget _buildEntity(LifeEntity entity) {
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      leading: Icon(
        LifeOsRoleStyle.roleIcon(entity.semanticRole),
        color: LifeOsRoleStyle.roleColor(entity.semanticRole),
        size: 20,
      ),
      title: Text(
        entity.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white, fontSize: 14),
      ),
      subtitle: Text(
        LifeOsRoleStyle.roleLabel(entity.semanticRole),
        style: const TextStyle(color: Colors.white38, fontSize: 11),
      ),
      onTap: () => controller.openEntity(entity),
      trailing: IconButton(
        icon: const Icon(Icons.add_rounded, color: Colors.white54, size: 20),
        tooltip: 'Cattura dentro "${entity.title}"',
        onPressed: () => onAddTo(entity),
      ),
    );
  }
}
