import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/life_os/domain/capture/capture_choices.dart';
import 'package:solducci/features/life_os/presentation/widgets/keyboard_dock.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_role_style.dart';
import 'package:solducci/features/life_os/presentation/widgets/life_os_symbol.dart';

/// The list beside a LifeOS field, open while a value that can be chosen is
/// being written: entities after `@`, collections, natures, postures, states,
/// properties and their values. The same for all of them.
class ChoicePicker extends StatelessWidget {
  final LifeOsSymbol symbol;
  final List<CaptureChoice> choices;
  final ValueChanged<CaptureChoice> onSelected;

  /// Said when there is nothing to choose. Null: then there is no list at all.
  final String? nothing;

  const ChoicePicker({
    super.key,
    required this.symbol,
    required this.choices,
    required this.onSelected,
    this.nothing,
  });

  /// What the keyboard and its symbols leave. Asked to the window: a page may
  /// have taken the keyboard out of its own insets already.
  static double freeHeight(BuildContext context) {
    MediaQuery.viewInsetsOf(context); // To be built again when it changes
    final view = View.of(context);
    final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    final height = view.physicalSize.height / view.devicePixelRatio;
    return keyboard == 0 ? height : height - keyboard - KeyboardDock.maxHeight;
  }

  @override
  Widget build(BuildContext context) {
    if (choices.isEmpty) {
      return nothing == null
          ? const SizedBox.shrink()
          : _box(
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Text(
                  nothing!,
                  style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 12),
                ),
              ),
            );
    }
    // Room for the field and what is above it, on the outer screen of a closed
    // phone. A row cut in half says that there is more
    final free = freeHeight(context);
    return _box(
      ConstrainedBox(
        constraints: BoxConstraints(maxHeight: math.min(free * 0.4, free - 140).clamp(52, 188)),
        child: ListView.separated(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 4),
          itemCount: choices.length,
          separatorBuilder: (_, __) => Divider(height: 1, color: Colors.white.withOpacity(0.06)),
          itemBuilder: (context, index) => _buildRow(choices[index]),
        ),
      ),
    );
  }

  Widget _box(Widget child) => Container(
        margin: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(
          color: const Color(0xFF18181B),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withOpacity(0.12)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.5),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(16), child: child),
      );

  Widget _buildRow(CaptureChoice choice) {
    // An entity says what it is
    final role = symbol == LifeOsSymbol.link ? choice.nature : null;
    final hint = role == null ? choice.hint : LifeOsRoleStyle.roleLabel(role);
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onSelected(choice);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            _buildMark(choice),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                choice.label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (hint.isNotEmpty) ...[
              const SizedBox(width: 8),
              Flexible(
                flex: 0,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 130),
                  child: Text(
                    hint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: choice.isNew ? symbol.color : Colors.white.withOpacity(0.6),
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ),
            ],
            if (choice.asksValue)
              Icon(Icons.chevron_right_rounded, size: 16, color: Colors.white.withOpacity(0.6)),
          ],
        ),
      ),
    );
  }

  Widget _buildMark(CaptureChoice choice) {
    final (icon, color) = switch (choice) {
      CaptureChoice(isNew: true) => (Icons.add_rounded, symbol.color),
      CaptureChoice(:final nature?) => (
          LifeOsRoleStyle.roleIcon(nature),
          LifeOsRoleStyle.roleColor(nature),
        ),
      CaptureChoice(:final posture?) => (
          LifeOsRoleStyle.modeIcon(posture),
          LifeOsRoleStyle.modeColor(posture),
        ),
      _ => (null, symbol.color),
    };
    if (icon == null) return SymbolBadge(symbol);
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, color: color, size: 14),
    );
  }
}
