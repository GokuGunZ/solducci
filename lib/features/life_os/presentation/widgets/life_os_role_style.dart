import 'package:flutter/material.dart';
import 'package:solducci/features/life_os/domain/models/models.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';

/// Centralized visual tokens (color, icon, localized label) for [SemanticRole] and [OperationMode].
class LifeOsRoleStyle {
  static Color roleColor(SemanticRole role) {
    switch (role) {
      case SemanticRole.project:
        return const Color(0xFF6366F1); // Indigo
      case SemanticRole.practice:
        return const Color(0xFF10B981); // Emerald
      case SemanticRole.concept:
        return const Color(0xFF3B82F6); // Blue
      case SemanticRole.idea:
        return const Color(0xFFF59E0B); // Amber
      case SemanticRole.entity:
        return const Color(0xFFEC4899); // Pink
      case SemanticRole.seed:
        return const Color(0xFF10B981); // Emerald
      case SemanticRole.collection:
        return LifeOsSymbol.collection.color; // Cyan
    }
  }

  static IconData roleIcon(SemanticRole role) {
    switch (role) {
      case SemanticRole.project:
        return Icons.rocket_launch_rounded;
      case SemanticRole.practice:
        return Icons.repeat_rounded;
      case SemanticRole.concept:
        return Icons.menu_book_rounded;
      case SemanticRole.idea:
        return Icons.lightbulb_outline_rounded;
      case SemanticRole.entity:
        return Icons.category_rounded;
      case SemanticRole.seed:
        return Icons.eco_outlined;
      case SemanticRole.collection:
        return Icons.folder_special_rounded;
    }
  }

  static String roleLabel(SemanticRole role) {
    switch (role) {
      case SemanticRole.project:
        return 'Progetto';
      case SemanticRole.practice:
        return 'Pratica';
      case SemanticRole.concept:
        return 'Conoscenza';
      case SemanticRole.idea:
        return 'Idea';
      case SemanticRole.entity:
        return 'Entità';
      case SemanticRole.seed:
        return 'Seme';
      case SemanticRole.collection:
        return 'Collezione';
    }
  }

  /// Plural label, used for the Base collections ("Idee", "Progetti", ...).
  static String rolePluralLabel(SemanticRole role) {
    switch (role) {
      case SemanticRole.project:
        return 'Progetti';
      case SemanticRole.practice:
        return 'Pratiche';
      case SemanticRole.concept:
        return 'Conoscenze';
      case SemanticRole.idea:
        return 'Idee';
      case SemanticRole.entity:
        return 'Entità';
      case SemanticRole.seed:
        return 'Semi';
      case SemanticRole.collection:
        return 'Collezioni';
    }
  }

  static String modeLabel(OperationMode? mode) {
    if (mode == null) return 'A riposo';
    switch (mode) {
      case OperationMode.exploration:
        return 'In esplorazione';
      case OperationMode.execution:
        return 'Esecuzione';
      case OperationMode.practice:
        return 'In pratica';
      case OperationMode.reflection:
        return 'Riflessione';
    }
  }

  static Color modeColor(OperationMode? mode) {
    if (mode == null) return Colors.white38;
    switch (mode) {
      case OperationMode.exploration:
        return const Color(0xFFF59E0B);
      case OperationMode.execution:
        return const Color(0xFF6366F1);
      case OperationMode.practice:
        return const Color(0xFF10B981);
      case OperationMode.reflection:
        return const Color(0xFF3B82F6);
    }
  }

  static IconData modeIcon(OperationMode? mode) {
    if (mode == null) return Icons.pause_circle_outline_rounded;
    switch (mode) {
      case OperationMode.exploration:
        return Icons.search_rounded;
      case OperationMode.execution:
        return Icons.bolt_rounded;
      case OperationMode.practice:
        return Icons.fitness_center_rounded;
      case OperationMode.reflection:
        return Icons.self_improvement_rounded;
    }
  }

  static String formatRelativeDate(DateTime date) {
    final now = DateTime.now();
    final diff = now.difference(date);
    if (diff.inMinutes < 60) {
      return 'Poco fa';
    } else if (diff.inHours < 24 && date.day == now.day) {
      return 'Oggi';
    } else if (diff.inDays < 2) {
      return 'Ieri';
    } else if (diff.inDays < 30) {
      return '${diff.inDays} gg fa';
    } else {
      return '${date.day}/${date.month}/${date.year}';
    }
  }
}
